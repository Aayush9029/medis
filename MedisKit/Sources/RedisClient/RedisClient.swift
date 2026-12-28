import Foundation
import Network
import RESP

/// A logical server connection. Bulk work has its own socket, so a long scan never delays a click.
public actor RedisClient {
    public enum Lane: Sendable, CaseIterable {
        case interactive
        case bulk
    }

    public nonisolated let configuration: RedisConfiguration
    /// Keys that changed on the server after `watch(_:)`. An empty array means that everything can be stale.
    public nonisolated let invalidations: AsyncStream<[Bytes]>

    private let invalidationSink: AsyncStream<[Bytes]>.Continuation
    private var lanes: [Lane: Task<RedisConnection, any Error>] = [:]
    private var tunnel: Task<SSHTunnel, any Error>?
    private var subscribers: [UUID: RedisConnection] = [:]
    private var database: Int
    private var isClosed = false
    private var isTracking = false
    public private(set) var server = ServerInfo()

    public init(configuration: RedisConfiguration) {
        self.configuration = configuration
        database = configuration.database
        (invalidations, invalidationSink) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(64))
    }

    @discardableResult
    public func connect() async throws -> ServerInfo {
        _ = try await connection(.interactive)
        return server
    }

    public func send(_ command: Command, lane: Lane = .interactive) async throws -> Reply {
        try await send([command], lane: lane)[0].checked()
    }

    public func send(_ commands: [Command], lane: Lane = .interactive) async throws -> ReplyBatch {
        try authorize(commands)
        return try await connection(lane).pipeline(commands)
    }

    private func authorize(_ commands: [Command]) throws(RedisClientError) {
        guard configuration.isReadOnly, let refused = commands.first(where: { !CommandPolicy.isReadOnly($0) }) else { return }
        throw .readOnly(refused.name)
    }

    public func select(database: Int) async throws {
        guard database != self.database else { return }
        for lane in Lane.allCases {
            guard let connection = try await lanes[lane]?.value else { continue }
            try await connection.pipeline([Command("SELECT", .int(database))])[0].checked()
        }
        self.database = database
    }

    /// Asks the server to report the next change to a key that `commands` read.
    public func watch(_ commands: [Command]) async throws -> ReplyBatch {
        try authorize(commands)
        let connection = try await connection(.interactive)
        guard server.usesRESP3 else { return try await send(commands) }
        if !isTracking {
            isTracking = true
            let reply = try await connection.pipeline([Command("CLIENT", "TRACKING", "ON", "OPTIN", "NOLOOP")])[0]
            isTracking = reply.error == nil
        }
        guard isTracking else { return try await send(commands) }
        // CACHING YES covers only the next command, so MULTI makes the whole read one tracked unit.
        let reply = try await connection.pipeline(
            [Command("CLIENT", "CACHING", "YES"), Command("MULTI")] + commands + [Command("EXEC")]
        )
        return try ReplyBatch(transaction: reply[reply.count - 1])
    }

    public nonisolated func subscribe(channels: [String], patterns: [String]) -> AsyncThrowingStream<PubSubMessage, any Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(10000)) { continuation in
            let id = UUID()
            let task = Task {
                do {
                    let connection = try await self.openSubscriber(id: id) { push in
                        if let message = PubSubMessage(push) { continuation.yield(message) }
                    }
                    if !channels.isEmpty {
                        try await connection.post(Command("SUBSCRIBE", arguments: channels.map(Command.Argument.text)))
                    }
                    if !patterns.isEmpty {
                        try await connection.post(Command("PSUBSCRIBE", arguments: patterns.map(Command.Argument.text)))
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { await self.closeSubscriber(id: id) }
            }
        }
    }

    public func close() async {
        isClosed = true
        invalidationSink.finish()
        let lanes = lanes.values
        self.lanes = [:]
        for lane in lanes {
            lane.cancel()
            try? await lane.value.close()
        }
        for subscriber in subscribers.values { await subscriber.close() }
        subscribers = [:]
        tunnel?.cancel()
        try? await tunnel?.value.stop()
        tunnel = nil
    }

    private func connection(_ lane: Lane) async throws -> RedisConnection {
        guard !isClosed else { throw RedisClientError.closed }
        if let existing = lanes[lane] {
            do {
                let connection = try await existing.value
                if await connection.isOpen { return connection }
            } catch {}
            if lanes[lane] == existing { lanes[lane] = nil }
            if lane == .interactive { isTracking = false }
        }
        if let replacement = lanes[lane] { return try await replacement.value }
        let task = Task { try await open(lane) }
        lanes[lane] = task
        do {
            return try await task.value
        } catch {
            if lanes[lane] == task { lanes[lane] = nil }
            throw error
        }
    }

    private func open(_ lane: Lane) async throws -> RedisConnection {
        let sink = invalidationSink
        let connection = try await makeConnection { push in
            let parts = push.children
            guard parts.count == 2, parts[0].string == "invalidate" else { return }
            sink.yield(parts[1].children.compactMap(\.bytes))
        }
        do {
            let info = try await handshake(connection)
            if lane == .interactive { server = info }
            return connection
        } catch {
            await connection.close()
            throw error
        }
    }

    private func makeConnection(
        treatsRepliesAsPushes: Bool = false,
        onPush: @escaping @Sendable (Reply) -> Void
    ) async throws -> RedisConnection {
        let connection = try await RedisConnection(
            endpoint: endpoint(),
            parameters: TLSParameters.make(configuration.tls, serverName: configuration.host),
            treatsRepliesAsPushes: treatsRepliesAsPushes,
            onPush: onPush
        )
        try await connection.open()
        return connection
    }

    private func endpoint() async throws -> NWEndpoint {
        guard let ssh = configuration.ssh else {
            if configuration.host.hasPrefix("/") { return .unix(path: configuration.host) }
            guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: configuration.port)) else {
                throw RedisClientError.unreachable("The port isn’t valid.")
            }
            return .hostPort(host: NWEndpoint.Host(configuration.host), port: port)
        }
        if let tunnel {
            if let open = try? await tunnel.value, open.isRunning { return open.endpoint }
            if self.tunnel == tunnel { self.tunnel = nil }
        }
        let configuration = configuration
        let task = tunnel ?? Task { try await SSHTunnel.open(ssh, host: configuration.host, port: configuration.port) }
        tunnel = task
        return try await task.value.endpoint
    }

    /// Greets, authenticates, selects the database and reads INFO in one round trip.
    private func handshake(_ connection: RedisConnection) async throws -> ServerInfo {
        var hello: [Command.Argument] = [3]
        if !configuration.password.isEmpty {
            hello += ["AUTH", .text(configuration.username.isEmpty ? "default" : configuration.username), .text(configuration.password)]
        }
        hello += ["SETNAME", "medis"]
        let select = Command("SELECT", .int(database))
        let setup = [
            Command("CLIENT", "SETINFO", "LIB-NAME", "medis"),
            // Browsing must not make cold keys look recently used on a server that evicts by LRU or LFU.
            Command("CLIENT", "NO-TOUCH", "ON"),
            select,
            Command("INFO"),
        ]
        let replies = try await connection.pipeline([Command("HELLO", arguments: hello)] + setup)
        if let error = replies[0].error {
            guard case let .server(message) = error,
                  message.hasPrefix("ERR unknown command") || message.hasPrefix("NOPROTO") || message.hasPrefix("ERR Syntax error in HELLO")
            else { throw error }
            return try await legacyHandshake(connection, select: select)
        }
        if database != 0 { try replies[3].checked() }
        return ServerInfo(info: replies[4].string ?? "", usesRESP3: true)
    }

    private func legacyHandshake(_ connection: RedisConnection, select: Command) async throws -> ServerInfo {
        if !configuration.password.isEmpty {
            let credentials: [Command.Argument] = configuration.username.isEmpty
                ? [.text(configuration.password)]
                : [.text(configuration.username), .text(configuration.password)]
            try await connection.pipeline([Command("AUTH", arguments: credentials)])[0].checked()
        }
        let replies = try await connection.pipeline([select, Command("INFO")])
        if database != 0 { try replies[0].checked() }
        return try ServerInfo(info: replies[1].checked().string ?? "", usesRESP3: false)
    }

    private func openSubscriber(id: UUID, onPush: @escaping @Sendable (Reply) -> Void) async throws -> RedisConnection {
        guard !isClosed else { throw RedisClientError.closed }
        let connection = try await makeConnection(treatsRepliesAsPushes: true, onPush: onPush)
        if !configuration.password.isEmpty {
            let credentials: [Command.Argument] = configuration.username.isEmpty
                ? [.text(configuration.password)]
                : [.text(configuration.username), .text(configuration.password)]
            try await connection.post(Command("AUTH", arguments: credentials))
        }
        guard !Task.isCancelled, !isClosed else {
            await connection.close()
            throw RedisClientError.closed
        }
        subscribers[id] = connection
        return connection
    }

    private func closeSubscriber(id: UUID) async {
        await subscribers.removeValue(forKey: id)?.close()
    }
}
