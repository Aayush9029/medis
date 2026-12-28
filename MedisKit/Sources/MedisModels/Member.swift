import Foundation
import RESP

/// One row of a collection value.
public struct Member: Equatable, Identifiable, Sendable {
    /// The row number, which stays valid while more pages load.
    public var id: Int
    /// The hash field, list index, set member, sorted set member, stream ID or timestamp.
    public var name: Bytes
    public var value: Bytes?
    public var score: Double?
    /// Milliseconds until this field or member expires.
    public var expiration: Int?

    public init(id: Int, name: Bytes, value: Bytes? = nil, score: Double? = nil, expiration: Int? = nil) {
        self.id = id
        self.name = name
        self.value = value
        self.score = score
        self.expiration = expiration
    }

    /// The bytes that the editor shows.
    public var content: Bytes { value ?? name }
}

public struct MemberPage: Equatable, Sendable {
    public enum Cursor: Equatable, Sendable {
        case scan(UInt64)
        case offset(Int)
        case before(String)
    }

    public var members: [Member]
    /// Nil when every member is loaded.
    public var next: Cursor?

    public init(members: [Member], next: Cursor? = nil) {
        self.members = members
        self.next = next
    }
}
