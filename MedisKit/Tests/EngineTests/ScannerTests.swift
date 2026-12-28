import Foundation
import Keyspace
import RedisClient
import RESP
import Synchronization
import Testing

/// Runs against a real server. Start one with `redis-server --port 6399` and set MEDIS_TEST_PORT=6399.
/// The tests flush databases 9 to 14 of that server.
@Suite(.serialized, .timeLimit(.minutes(1)), .enabled(if: ProcessInfo.processInfo.environment["MEDIS_TEST_PORT"] != nil))
struct ScannerTests {
    private func client(database: Int, isReadOnly: Bool = false) -> RedisClient {
        let port = Int(ProcessInfo.processInfo.environment["MEDIS_TEST_PORT"] ?? "") ?? 6399
        return RedisClient(configuration: RedisConfiguration(port: port, database: database, isReadOnly: isReadOnly))
    }

    private func scan(_ client: RedisClient, _ options: KeyScanner.Options) async throws -> KeyScanner.Progress {
        let server = try await client.connect()
        let last = Mutex<KeyScanner.Progress?>(nil)
        try await KeyScanner(options: options, supportsPartitions: server.supportsPartitionedScan) {
            try await client.send($0, lane: .bulk)
        }.run(every: .milliseconds(20)) { progress in last.withLock { $0 = progress } }
        return try #require(last.withLock { $0 })
    }

    @Test(arguments: [0, 1, 999, 1025, 5000, 40000, 300_000])
    func `partitions find every key exactly once`(count: Int) async throws {
        let client = client(database: 9)
        try await client.connect()
        _ = try await client.send(Command("FLUSHDB"))
        if count > 0 {
            _ = try await client.send((0 ..< count).map { Command("SET", .text("key:\($0)"), "x") }, lane: .bulk)
        }
        let result = try await scan(client, .init(count: 500))
        #expect(result.index.count == count)
        #expect(result.isFinished && !result.isPartial)
        await client.close()
    }

    @Test func `finds stable keys while the table grows`() async throws {
        let client = client(database: 10)
        try await client.connect()
        _ = try await client.send(Command("FLUSHDB"))
        _ = try await client.send((0 ..< 60000).map { Command("SET", .text("stable:\($0)"), "x") }, lane: .bulk)
        async let growth: Void = {
            for batch in 0 ..< 60 {
                _ = try await client.send((0 ..< 5000).map { Command("SET", .text("new:\(batch):\($0)"), "x") })
            }
        }()
        let result = try await scan(client, .init(count: 200, maximumInFlight: 8))
        try await growth
        #expect(result.index.filtered(by: "stable:").count == 60000)
        await client.close()
    }

    @Test func `applies pattern, type and limit`() async throws {
        let client = client(database: 11)
        try await client.connect()
        _ = try await client.send(Command("FLUSHDB"))
        _ = try await client.send((0 ..< 5000).map { Command("SET", .text("s:\($0)"), "x") } + [Command("SADD", "set:1", "a")])
        #expect(try await scan(client, .init(pattern: "s:42*")).index.count == 111)
        #expect(try await scan(client, .init(type: "set")).index.count == 1)
        let limited = try await scan(client, .init(limit: 1000, count: 100))
        #expect(limited.isPartial)
        await client.close()
    }

    @Test func `read-only connections refuse writes before they are sent`() async throws {
        let client = client(database: 12, isReadOnly: true)
        try await client.connect()
        await #expect(throws: RedisClientError.readOnly("SET")) { try await client.send(Command("SET", "a", "b")) }
        await #expect(throws: RedisClientError.readOnly("FLUSHALL")) { try await client.watch([Command("FLUSHALL")]) }
        await #expect(throws: RedisClientError.readOnly("CONFIG")) { try await client.send(Command("CONFIG", "SET", "maxmemory", "1")) }
        await client.close()
    }

    @Test func `reports changes to a watched key`() async throws {
        let reader = client(database: 13)
        let writer = client(database: 13)
        _ = try await writer.send(Command("SET", "watched", "1"))
        #expect(try await reader.watch([Command("GET", "watched")])[0].string == "1")
        _ = try await writer.send(Command("SET", "other", "1"))
        _ = try await writer.send(Command("SET", "watched", "2"))
        var changes = reader.invalidations.makeAsyncIterator()
        #expect(await changes.next() == [Bytes("watched".utf8)])
        await reader.close()
        await writer.close()
    }

    @Test func `reconnects after the server closes the socket`() async throws {
        let client = client(database: 14)
        try await client.connect()
        _ = try? await client.send(Command("CLIENT", "KILL", "TYPE", "normal", "SKIPME", "no"))
        try await Task.sleep(for: .milliseconds(100))
        #expect(try await client.send(Command("PING")).string == "PONG")
        await client.close()
    }

    @Test func `delivers published messages`() async throws {
        let client = client(database: 14)
        try await client.connect()
        let task = Task { () -> PubSubMessage? in
            for try await message in client.subscribe(channels: ["news"], patterns: ["o*"]) { return message }
            return nil
        }
        while try await client.send(Command("PUBSUB", "NUMSUB", "news")).children[1].int == 0 { try await Task.sleep(for: .milliseconds(10)) }
        _ = try await client.send(Command("PUBLISH", "news", "hello"))
        #expect(try await task.value == PubSubMessage(channel: "news", payload: Bytes("hello".utf8)))
        await client.close()
    }
}
