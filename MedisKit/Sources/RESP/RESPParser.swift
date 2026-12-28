/// An incremental RESP2 and RESP3 parser that writes a flat tape of nodes instead of a tree of values.
///
/// It resumes at the last unfinished token, so a large reply that arrives in many reads is never scanned twice.
public struct RESPParser: Sendable {
    public private(set) var nodes: [RESPNode] = []
    /// Offset of the next unread byte.
    public var position = 0
    /// The buffer length needed before the current token can finish, when it is known.
    public private(set) var needed = 0

    private struct Frame {
        var node: Int32
        var remaining: Int
    }

    private var stack: [Frame] = []

    public init() {
        nodes.reserveCapacity(64)
        stack.reserveCapacity(8)
    }

    public var isMidValue: Bool { !stack.isEmpty }

    public mutating func takeNodes() -> [RESPNode] {
        let taken = nodes
        nodes = []
        return taken
    }

    public mutating func truncateNodes(to count: Int) {
        nodes.removeSubrange(count...)
    }

    /// Advances until one top-level value is complete. Returns `false` when more bytes are necessary.
    public mutating func parseValue(_ base: UnsafePointer<UInt8>, count: Int) throws(RESPError) -> Bool {
        var cursor = position
        while cursor < count {
            let marker = base[cursor]
            var scan = cursor + 1

            switch marker {
            case UInt8(ascii: "$"), UInt8(ascii: "="), UInt8(ascii: "!"):
                guard let length = try Self.integer(base, count, &scan) else { return suspend(cursor) }
                if length < 0 {
                    nodes.append(RESPNode(kind: .null, payload: 0, length: 0, end: nodes.count + 1))
                } else {
                    let end = scan + length + 2
                    guard end <= count else { return suspend(cursor, needed: end) }
                    let kind: RESPKind = marker == UInt8(ascii: "$") ? .bulk : marker == UInt8(ascii: "=") ? .verbatim : .error
                    let skip = kind == .verbatim && length >= 4 ? 4 : 0
                    nodes.append(RESPNode(kind: kind, payload: scan + skip, length: length - skip, end: nodes.count + 1))
                    scan = end
                }

            case UInt8(ascii: ":"):
                guard let value = try Self.integer(base, count, &scan) else { return suspend(cursor) }
                nodes.append(RESPNode(kind: .integer, payload: value, length: 0, end: nodes.count + 1))

            case UInt8(ascii: "*"), UInt8(ascii: "~"), UInt8(ascii: "%"), UInt8(ascii: ">"), UInt8(ascii: "|"):
                guard let length = try Self.integer(base, count, &scan) else { return suspend(cursor) }
                if length < 0 {
                    nodes.append(RESPNode(kind: .null, payload: 0, length: 0, end: nodes.count + 1))
                } else {
                    let kind: RESPKind = switch marker {
                    case UInt8(ascii: "*"): .array
                    case UInt8(ascii: "~"): .set
                    case UInt8(ascii: "%"): .map
                    case UInt8(ascii: ">"): .push
                    default: .attribute
                    }
                    let children = kind == .map || kind == .attribute ? length * 2 : length
                    nodes.append(RESPNode(kind: kind, payload: 0, length: children, end: nodes.count + 1))
                    if children > 0 {
                        stack.append(Frame(node: Int32(nodes.count - 1), remaining: children))
                        cursor = scan
                        continue
                    }
                    if kind == .attribute {
                        nodes.removeLast()
                        cursor = scan
                        continue
                    }
                }

            case UInt8(ascii: "+"), UInt8(ascii: "-"), UInt8(ascii: "("), UInt8(ascii: ","), UInt8(ascii: "#"), UInt8(ascii: "_"):
                guard let end = Self.lineEnd(base, count, scan) else { return suspend(cursor) }
                let length = end - scan
                switch marker {
                case UInt8(ascii: "+"):
                    nodes.append(RESPNode(kind: .simple, payload: scan, length: length, end: nodes.count + 1))
                case UInt8(ascii: "-"):
                    nodes.append(RESPNode(kind: .error, payload: scan, length: length, end: nodes.count + 1))
                case UInt8(ascii: "("):
                    nodes.append(RESPNode(kind: .bigNumber, payload: scan, length: length, end: nodes.count + 1))
                case UInt8(ascii: ","):
                    let text = String(decoding: UnsafeBufferPointer(start: base + scan, count: length), as: UTF8.self)
                    guard let value = Double(text) else { throw .malformed("invalid double") }
                    nodes.append(RESPNode(kind: .double, payload: Int(bitPattern: UInt(value.bitPattern)), length: 0, end: nodes.count + 1))
                case UInt8(ascii: "#"):
                    nodes.append(RESPNode(kind: .boolean, payload: base[scan] == UInt8(ascii: "t") ? 1 : 0, length: 0, end: nodes.count + 1))
                default:
                    nodes.append(RESPNode(kind: .null, payload: 0, length: 0, end: nodes.count + 1))
                }
                scan = end + 2

            default:
                throw .malformed("unexpected byte \(marker)")
            }

            cursor = scan
            if closeValue() {
                position = cursor
                needed = 0
                return true
            }
        }
        return suspend(cursor)
    }

    private mutating func suspend(_ cursor: Int, needed: Int = 0) -> Bool {
        position = cursor
        self.needed = needed
        return false
    }

    private mutating func closeValue() -> Bool {
        while let last = stack.indices.last {
            stack[last].remaining -= 1
            if stack[last].remaining > 0 { return false }
            let node = Int(stack[last].node)
            stack.removeLast()
            if nodes[node].kind == .attribute {
                nodes.removeSubrange(node...)
                return false
            }
            nodes[node].end = Int32(nodes.count)
        }
        return true
    }

    @inline(__always)
    private static func integer(_ base: UnsafePointer<UInt8>, _ count: Int, _ cursor: inout Int) throws(RESPError) -> Int? {
        var index = cursor
        guard index < count else { return nil }
        var isNegative = false
        if base[index] == UInt8(ascii: "-") {
            isNegative = true
            index += 1
        } else if base[index] == UInt8(ascii: "+") {
            index += 1
        }
        var value = 0
        while index < count {
            let digit = base[index] &- UInt8(ascii: "0")
            if digit > 9 {
                guard base[index] == UInt8(ascii: "\r") else { throw .malformed("invalid length") }
                guard index + 1 < count else { return nil }
                cursor = index + 2
                return isNegative ? 0 &- value : value
            }
            value = value &* 10 &+ Int(digit)
            index += 1
        }
        return nil
    }

    @inline(__always)
    private static func lineEnd(_ base: UnsafePointer<UInt8>, _ count: Int, _ start: Int) -> Int? {
        var index = start
        while index + 1 < count {
            if base[index] == UInt8(ascii: "\r"), base[index + 1] == UInt8(ascii: "\n") { return index }
            index += 1
        }
        return nil
    }
}
