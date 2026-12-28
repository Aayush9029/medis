import Foundation
import Keyspace
import RedisClient
import RESP

/// Usage:
///   medis-bench micro [keys]
///   medis-bench seed <keys>                      writes synthetic keys, localhost only
///   medis-bench scan [--no-partitions] [--count N] [--in-flight N]
///   medis-bench latency
///
/// The server comes from REDIS_HOST, REDIS_PORT, REDIS_PASSWORD and REDIS_TLS. Every mode except `seed` is read-only.
@main
struct Bench {
    static let clock = ContinuousClock()

    static func main() async throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        switch arguments.first {
        case "micro": try micro(count: arguments.dropFirst().first.flatMap { Int($0) } ?? 1_000_000)
        case "seed": try await seed(count: arguments.dropFirst().first.flatMap { Int($0) } ?? 1_000_000)
        case "scan": try await scan(arguments)
        case "latency": try await latency()
        default: print("usage: medis-bench micro | seed | scan | latency")
        }
    }

    static func client(isReadOnly: Bool) -> RedisClient {
        let environment = ProcessInfo.processInfo.environment
        return RedisClient(configuration: RedisConfiguration(
            host: environment["REDIS_HOST"] ?? "localhost",
            port: environment["REDIS_PORT"].flatMap { Int($0) } ?? 6379,
            password: environment["REDIS_PASSWORD"] ?? "",
            tls: environment["REDIS_TLS"] == nil ? nil : .init(),
            isReadOnly: isReadOnly
        ))
    }

    static func measure<R>(_ name: String, runs: Int = 7, _ body: () throws -> R) rethrows -> R {
        var samples: [Duration] = []
        var result: R!
        for _ in 0 ..< runs {
            let start = clock.now
            result = try body()
            samples.append(clock.now - start)
        }
        samples.sort()
        report(name, samples[runs / 2], best: samples[0])
        return result
    }

    static func report(_ name: String, _ median: Duration, best: Duration? = nil, _ note: String = "") {
        let text = "\(name.padding(toLength: 34, withPad: " ", startingAt: 0)) \(milliseconds(median).leftPadded(10)) ms"
        print(text + (best.map { "  best \(milliseconds($0)) ms" } ?? "") + (note.isEmpty ? "" : "  \(note)"))
    }

    static func milliseconds(_ duration: Duration) -> String {
        String(format: "%.2f", duration / .milliseconds(1))
    }

    static func syntheticKey(_ index: Int) -> String {
        let id = (index &* 2_654_435_761) % 4_294_967_291
        return switch index % 5 {
        case 0: "user:\(id):profile"
        case 1: "session:\(String(id, radix: 16)):\(index % 97)"
        case 2: "cache:prod:api:v2:response:\(id)"
        case 3: "queue:emails:\(index % 512):job:\(id)"
        default: "feature-flag:\(index % 64):user:\(id)"
        }
    }

    static func micro(count: Int) throws {
        var encoded = Bytes("*2\r\n$1\r\n0\r\n*\(count)\r\n".utf8)
        for index in 0 ..< count {
            let key = syntheticKey(index)
            encoded.append(contentsOf: "$\(key.utf8.count)\r\n\(key)\r\n".utf8)
        }
        print("\(count) keys, \(encoded.count / 1_000_000) MB of RESP")
        let batch = try measure("parse reply") { try ReplyBatch(parsing: encoded) }
        let run = try measure("copy keys to arena") {
            var run = KeyRun()
            _ = try run.append(scanReply: batch)
            return run
        }
        let index = measure("sort and build index") { KeyIndex.empty.merging(run) }
        let rows = measure("root folders") { index.rows(separator: UInt8(ascii: ":")) }
        _ = measure("expand all users") { index.children(of: rows.last!, separator: UInt8(ascii: ":")) }
        _ = measure("flat rows") { index.rows(separator: nil) }
        _ = measure("filter, rare match") { index.filtered(by: "777777") }
        _ = measure("filter, 20% match") { index.filtered(by: "Session") }
        _ = measure("filter, no match") { index.filtered(by: "zzzz") }
        _ = measure("filter, glob") { index.filtered(by: "user:*7:profile") }
        print("index \(index.count) keys, \(index.byteCount / 1_000_000) MB, \(rows.count) root rows")
    }

    static func seed(count: Int) async throws {
        let client = client(isReadOnly: false)
        guard ["localhost", "127.0.0.1"].contains(client.configuration.host) else {
            print("seed only writes to localhost")
            return
        }
        let start = clock.now
        for lower in stride(from: 0, to: count, by: 10000) {
            let batch = (lower ..< min(lower + 10000, count)).map { Command("SET", .text(syntheticKey($0)), .text("value \($0)")) }
            _ = try await client.send(batch, lane: .bulk)
        }
        report("seed \(count)", clock.now - start)
        await client.close()
    }

    static func scan(_ arguments: [String]) async throws {
        func option(_ name: String) -> Int? {
            arguments.firstIndex(of: name).flatMap { Int(arguments[$0 + 1]) }
        }
        let client = client(isReadOnly: true)
        let start = clock.now
        let server = try await client.connect()
        report("connect", clock.now - start, "\(server.product.rawValue) \(server.version)")
        let scanner = KeyScanner(
            options: .init(
                limit: 20_000_000,
                count: option("--count") ?? 1000,
                maximumInFlight: option("--in-flight") ?? 64,
                usesPartitions: !arguments.contains("--no-partitions")
            ),
            supportsPartitions: server.supportsPartitionedScan
        ) { try await client.send($0, lane: .bulk) }
        _ = try await client.send([Command("PING")], lane: .bulk)

        for _ in 0 ..< 3 {
            let begin = clock.now
            var first: Duration?
            var last: KeyScanner.Progress?
            for try await progress in scanner.progress() {
                if first == nil { first = clock.now - begin }
                last = progress
            }
            guard let last else { continue }
            report(
                "scan", clock.now - begin,
                "\(last.index.count) of \(last.total) keys, \(last.calls) calls, peak \(last.peakInFlight), first paint \(milliseconds(first!)) ms"
            )
        }
        await client.close()
    }

    static func latency() async throws {
        let client = client(isReadOnly: true)
        try await client.connect()
        var samples: [Duration] = []
        for _ in 0 ..< 50 {
            let start = clock.now
            _ = try await client.send(Command("PING"))
            samples.append(clock.now - start)
        }
        samples.sort()
        report("ping", samples[25], best: samples[0], "p95 \(milliseconds(samples[47])) ms")
        await client.close()
    }
}

private extension String {
    func leftPadded(_ width: Int) -> String {
        String(repeating: " ", count: max(0, width - count)) + self
    }
}
