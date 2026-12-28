import Dependencies
import DependenciesMacros
import RedisClient
import RESP

/// An open connection, as the features see it.
@DependencyClient
public struct RedisSession: Sendable {
    public var server: ServerInfo = ServerInfo()
    public var isReadOnly: Bool = false
    public var send: @Sendable (_ commands: [Command], _ lane: RedisClient.Lane) async throws -> ReplyBatch
    public var watch: @Sendable (_ commands: [Command]) async throws -> ReplyBatch
    public var select: @Sendable (_ database: Int) async throws -> Void
    public var subscribe: @Sendable (_ channels: [String], _ patterns: [String]) -> AsyncThrowingStream<PubSubMessage, any Error> = { _, _ in .finished() }
    public var invalidations: @Sendable () -> AsyncStream<[Bytes]> = { .finished }
    public var close: @Sendable () async -> Void

    public init(client: RedisClient, server: ServerInfo) {
        self.init(
            server: server,
            isReadOnly: client.configuration.isReadOnly,
            send: { try await client.send($0, lane: $1) },
            watch: { try await client.watch($0) },
            select: { try await client.select(database: $0) },
            subscribe: { client.subscribe(channels: $0, patterns: $1) },
            invalidations: { client.invalidations },
            close: { await client.close() }
        )
    }

    public func run(_ command: Command) async throws -> Reply {
        try await send([command], .interactive)[0].checked()
    }
}

@DependencyClient
public struct RedisConnector: Sendable {
    public var connect: @Sendable (RedisConfiguration) async throws -> RedisSession
}

extension RedisConnector: DependencyKey {
    public static var liveValue: RedisConnector {
        RedisConnector { configuration in
            let client = RedisClient(configuration: configuration)
            do {
                return try await RedisSession(client: client, server: client.connect())
            } catch {
                await client.close()
                throw error
            }
        }
    }

    public static var testValue: RedisConnector { RedisConnector() }
}

public extension DependencyValues {
    var redis: RedisConnector {
        get { self[RedisConnector.self] }
        set { self[RedisConnector.self] = newValue }
    }
}
