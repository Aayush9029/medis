import DependenciesTestSupport
import Foundation
import MedisModels
import RedisClient
import RESP
import Testing

@Suite(.serialized, .dependencies {
    $0.uuid = .incrementing
    $0.date.now = Date(timeIntervalSince1970: 1_234_567_890)
    $0.secrets = .previewValue
})
struct BaseSuite {}

extension RedisSession {
    /// Answers each command with RESP text from `reply`.
    nonisolated static func fake(isReadOnly: Bool = false, server: ServerInfo = ServerInfo(product: .redis, version: "8.12.2"), reply: @escaping @Sendable (Command) -> String) -> RedisSession {
        var session = RedisSession(server: server, isReadOnly: isReadOnly)
        session.send = { commands, _ in try ReplyBatch(parsing: Bytes(commands.map(reply).joined().utf8)) }
        session.watch = { commands in try ReplyBatch(parsing: Bytes(commands.map(reply).joined().utf8)) }
        session.close = {}
        return session
    }
}
