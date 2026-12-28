import Foundation

public enum RedisClientError: Error, Equatable, Sendable {
    case closed
    case timedOut
    case unreachable(String)
    case readOnly(String)
    case ssh(String)
    case tls(String)
}

extension RedisClientError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .closed: "The connection to the server closed."
        case .timedOut: "The server didn’t answer in time."
        case let .unreachable(detail): "Medis can’t reach the server. \(detail)"
        case let .readOnly(command): "\(command) can change data, and this connection is read-only."
        case let .ssh(detail): "The SSH tunnel failed. \(detail)"
        case let .tls(detail): "The secure connection failed. \(detail)"
        }
    }
}
