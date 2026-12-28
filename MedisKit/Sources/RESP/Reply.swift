import Foundation

/// A view of one value inside a `ReplyBatch`.
public struct Reply: Sendable {
    let batch: ReplyBatch
    let index: Int

    private var node: RESPNode { batch.nodes[index] }

    public var kind: RESPKind { node.kind }
    public var isNull: Bool { node.kind == .null }

    /// The raw bytes of a text value. Integers and doubles are formatted.
    public var bytes: [UInt8]? {
        switch node.kind {
        case .simple, .bulk, .verbatim, .bigNumber, .error:
            Array(slice)
        case .integer:
            Array(String(node.payload).utf8)
        case .double:
            Array(Reply.format(doubleValue).utf8)
        case .boolean:
            Array((node.payload == 1 ? "true" : "false").utf8)
        case .null, .array, .set, .map, .push, .attribute:
            nil
        }
    }

    public var string: String? {
        switch node.kind {
        case .simple, .bulk, .verbatim, .bigNumber, .error:
            String(decoding: slice, as: UTF8.self)
        default:
            bytes.map { String(decoding: $0, as: UTF8.self) }
        }
    }

    public var int: Int? {
        switch node.kind {
        case .integer, .boolean: node.payload
        case .double: Int(exactly: doubleValue)
        case .simple, .bulk, .bigNumber, .verbatim: string.flatMap(Int.init)
        default: nil
        }
    }

    public var double: Double? {
        switch node.kind {
        case .integer: Double(node.payload)
        case .double: doubleValue
        case .simple, .bulk, .verbatim: string.flatMap(Double.init)
        default: nil
        }
    }

    public var error: RESPError? {
        node.kind == .error ? .server(String(decoding: slice, as: UTF8.self)) : nil
    }

    @discardableResult
    public func checked() throws(RESPError) -> Reply {
        if let error { throw error }
        return self
    }

    public var count: Int { node.kind.isAggregate ? node.length : 0 }

    public var children: [Reply] {
        guard node.kind.isAggregate else { return [] }
        var result: [Reply] = []
        result.reserveCapacity(node.length)
        var next = index + 1
        let end = Int(node.end)
        while next < end {
            result.append(Reply(batch: batch, index: next))
            next = Int(batch.nodes[next].end)
        }
        return result
    }

    /// Field and value pairs from a RESP3 map, a flat RESP2 array, or an array of two-item arrays.
    public var pairs: [(key: Reply, value: Reply)] {
        let items = children
        if kind == .array, let first = items.first, first.kind == .array, items.allSatisfy({ $0.count == 2 }) {
            return items.map { item in
                let pair = item.children
                return (pair[0], pair[1])
            }
        }
        return stride(from: 0, to: items.count - 1, by: 2).map { (items[$0], items[$0 + 1]) }
    }

    public subscript(field: String) -> Reply? {
        pairs.first { $0.key.string?.caseInsensitiveCompare(field) == .orderedSame }?.value
    }

    private var slice: ArraySlice<UInt8> {
        let start = node.payload - batch.origin
        return batch.bytes[start ..< start + node.length]
    }

    private var doubleValue: Double { Double(bitPattern: UInt64(UInt(bitPattern: node.payload))) }

    public static func format(_ value: Double) -> String {
        if value.isInfinite { return value < 0 ? "-inf" : "inf" }
        if let whole = Int(exactly: value) { return String(whole) }
        return "\(value)"
    }
}
