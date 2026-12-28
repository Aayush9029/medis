public enum RESPKind: UInt8, Sendable {
    case simple
    case error
    case integer
    case bulk
    case null
    case double
    case boolean
    case bigNumber
    case verbatim
    case array
    case set
    case map
    case push
    case attribute

    @inlinable public var isAggregate: Bool { rawValue >= RESPKind.array.rawValue }
}

/// One entry on the reply tape. Aggregates are followed by their descendants, and `end` is the index just past the last one.
@frozen
public struct RESPNode: Sendable {
    /// Byte offset for text kinds, the value for integers and booleans, the bit pattern for doubles.
    public var payload: Int
    /// Byte length for text kinds, the child count for aggregates.
    public var length: Int
    public var end: Int32
    public var kind: RESPKind

    @inlinable
    init(kind: RESPKind, payload: Int, length: Int, end: Int) {
        self.payload = payload
        self.length = length
        self.end = Int32(truncatingIfNeeded: end)
        self.kind = kind
    }
}
