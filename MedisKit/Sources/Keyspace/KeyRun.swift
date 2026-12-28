import RESP

/// Keys in arrival order, before they are sorted into a `KeyIndex`.
public struct KeyRun: Sendable {
    public private(set) var bytes: Bytes = []
    public private(set) var offsets: [UInt32] = [0]

    public init() {}

    public var count: Int { offsets.count - 1 }
    public var isEmpty: Bool { count == 0 }

    public mutating func append(_ key: Bytes) {
        bytes.append(contentsOf: key)
        offsets.append(UInt32(bytes.count))
    }

    public mutating func append(_ other: KeyRun) {
        let shift = UInt32(bytes.count)
        bytes.append(contentsOf: other.bytes)
        offsets.append(contentsOf: other.offsets.dropFirst().lazy.map { $0 + shift })
    }

    public mutating func removeAll() {
        bytes.removeAll(keepingCapacity: true)
        offsets.removeAll(keepingCapacity: true)
        offsets.append(0)
    }

    /// Copies the keys of a SCAN reply from the socket buffer without creating a value for each one.
    /// - Returns: The next cursor.
    public mutating func append(scanReply batch: ReplyBatch, at root: Int = 0) throws(RESPError) -> UInt64 {
        let reply = try batch[root].checked()
        guard reply.count == 2 else { throw .malformed("unexpected SCAN reply") }
        var cursor: UInt64?
        batch.withUnsafeTape { base, nodes, roots in
            let first = Int(roots[root]) + 1
            let text = nodes[first]
            cursor = UInt64(String(decoding: UnsafeBufferPointer(start: base + text.payload, count: text.length), as: UTF8.self))
            let list = nodes[first + 1]
            guard list.length > 0 else { return }

            let start = first + 2
            let end = Int(list.end)
            var total = 0
            for index in start ..< end { total += nodes[index].length }
            bytes.reserveCapacity(Swift.max(bytes.count + total, bytes.capacity))
            var offset = UInt32(bytes.count)
            for index in start ..< end {
                let node = nodes[index]
                bytes.append(contentsOf: UnsafeBufferPointer(start: base + node.payload, count: node.length))
                offset += UInt32(node.length)
                offsets.append(offset)
            }
        }
        guard let cursor else { throw .malformed("invalid SCAN cursor") }
        return cursor
    }

    func withUnsafeKeys<R>(_ body: (UnsafeKeys) throws -> R) rethrows -> R {
        try bytes.withUnsafeBufferPointer { bytes in
            try offsets.withUnsafeBufferPointer { offsets in
                try body(UnsafeKeys(bytes: bytes, offsets: offsets))
            }
        }
    }
}
