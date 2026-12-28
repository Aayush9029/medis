import Dependencies
import Foundation
import MedisModels
import Observation
import RedisClient
import RESP

@Observable
public final class MonitorModel {
    public struct Sample: Equatable, Identifiable, Sendable {
        public let id: Int
        public let date: Date
        public let operations: Double
        public let memory: Double
        public let clients: Double
        public let input: Double
        public let output: Double
    }

    public struct SlowCommand: Equatable, Identifiable, Sendable {
        public let id: Int
        public let date: Date
        public let microseconds: Int
        public let command: String
        public let client: String
    }

    public struct Client: Equatable, Identifiable, Sendable {
        public let id: String
        public let address: String
        public let name: String
        public let library: String
        public let database: String
        public let idle: Int
        public let command: String
    }

    public private(set) var samples: [Sample] = []
    public private(set) var info: ServerInfo
    public private(set) var slowCommands: [SlowCommand] = []
    public private(set) var clients: [Client] = []
    public private(set) var failure: String?

    @ObservationIgnored private var nextID = 0
    @ObservationIgnored let session: RedisSession
    @ObservationIgnored @Dependency(\.continuousClock) private var clock
    @ObservationIgnored @Dependency(\.date.now) private var now

    public init(session: RedisSession) {
        self.session = session
        info = session.server
    }

    public var hitRate: Double? {
        guard let hits = info.fields["keyspace_hits"].flatMap(Double.init), let misses = info.fields["keyspace_misses"].flatMap(Double.init), hits + misses > 0 else { return nil }
        return hits / (hits + misses)
    }

    /// Polls only while the monitor is on the screen.
    public func task() async {
        while !Task.isCancelled {
            await refresh()
            do { try await clock.sleep(for: .seconds(2)) } catch { return }
        }
    }

    func refresh() async {
        do {
            let replies = try await session.send([
                Command("INFO"),
                Command("SLOWLOG", "GET", 50),
                Command("CLIENT", "LIST"),
            ], .interactive)
            info = try ServerInfo(info: replies[0].checked().string ?? "", usesRESP3: session.server.usesRESP3)
            func number(_ field: String) -> Double { info.fields[field].flatMap(Double.init) ?? 0 }
            samples.append(Sample(
                id: nextID,
                date: now,
                operations: number("instantaneous_ops_per_sec"),
                memory: number("used_memory"),
                clients: number("connected_clients"),
                input: number("instantaneous_input_kbps"),
                output: number("instantaneous_output_kbps")
            ))
            nextID += 1
            if samples.count > 150 { samples.removeFirst(samples.count - 150) }
            slowCommands = Self.slowCommands(replies[1])
            clients = Self.clients(replies[2].string ?? "")
            failure = nil
        } catch {
            guard !Task.isCancelled else { return }
            failure = error.localizedDescription
        }
    }

    private static func slowCommands(_ reply: Reply) -> [SlowCommand] {
        reply.children.compactMap { entry in
            let parts = entry.children
            guard parts.count >= 4, let id = parts[0].int, let time = parts[1].int, let duration = parts[2].int else { return nil }
            return SlowCommand(
                id: id,
                date: Date(timeIntervalSince1970: TimeInterval(time)),
                microseconds: duration,
                command: parts[3].children.compactMap(\.string).joined(separator: " "),
                client: parts.count > 4 ? parts[4].string ?? "" : ""
            )
        }
    }

    private static func clients(_ text: String) -> [Client] {
        text.split(separator: "\n").compactMap { line in
            var fields: [Substring: Substring] = [:]
            for pair in line.split(separator: " ") {
                guard let equals = pair.firstIndex(of: "=") else { continue }
                fields[pair[..<equals]] = pair[pair.index(after: equals)...]
            }
            guard let id = fields["id"] else { return nil }
            return Client(
                id: String(id),
                address: String(fields["addr"] ?? ""),
                name: String(fields["name"] ?? ""),
                library: String(fields["lib-name"] ?? ""),
                database: String(fields["db"] ?? ""),
                idle: fields["idle"].flatMap { Int($0) } ?? 0,
                command: String(fields["cmd"] ?? "")
            )
        }
    }
}
