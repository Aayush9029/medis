import Foundation

public enum RESPError: Error, Equatable, Sendable {
    case malformed(String)
    case server(String)
}

extension RESPError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case let .malformed(detail): "The server sent a reply that Medis can’t read: \(detail)."
        case let .server(message): message
        }
    }
}
