import MedisModels
import RESP

public struct KeyForm: Equatable, Identifiable {
    public enum Purpose: Equatable {
        case create
        case rename(Bytes)
        case duplicate(Bytes)
    }

    public let id = 0
    public let purpose: Purpose
    public var name: String
    public var type = KeyType.string

    public init(purpose: Purpose) {
        self.purpose = purpose
        name = switch purpose {
        case .create: ""
        case let .rename(key): String(decoding: key, as: UTF8.self)
        case let .duplicate(key): String(decoding: key, as: UTF8.self) + ":copy"
        }
    }

    public var title: String {
        switch purpose {
        case .create: "New Key"
        case .rename: "Rename Key"
        case .duplicate: "Duplicate Key"
        }
    }
}
