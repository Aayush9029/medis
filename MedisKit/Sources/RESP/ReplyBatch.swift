/// The replies to one pipeline: the raw bytes from the socket and one tape that describes them.
public struct ReplyBatch: Sendable {
    @usableFromInline let bytes: [UInt8]
    /// Subtracted from each node offset, because the tape can address a buffer that was trimmed.
    @usableFromInline let origin: Int
    @usableFromInline let nodes: [RESPNode]
    @usableFromInline let roots: [Int32]

    public init(bytes: [UInt8], origin: Int = 0, nodes: [RESPNode], roots: [Int32]) {
        self.bytes = bytes
        self.origin = origin
        self.nodes = nodes
        self.roots = roots
    }

    /// Parses a complete buffer. Trailing incomplete data is an error.
    public init(parsing bytes: [UInt8]) throws(RESPError) {
        var parser = RESPParser()
        var roots: [Int32] = []
        while parser.position < bytes.count {
            let root = Int32(parser.nodes.count)
            let isComplete = try bytes.withUnsafeBufferPointer { buffer throws(RESPError) in
                try parser.parseValue(buffer.baseAddress!, count: buffer.count)
            }
            guard isComplete else { throw .malformed("incomplete reply") }
            roots.append(root)
        }
        self.init(bytes: bytes, nodes: parser.takeNodes(), roots: roots)
    }

    public var byteCount: Int { bytes.count }

    /// Direct access for hot loops. Add `origin` only through the base pointer that is passed in.
    @inlinable
    public func withUnsafeTape<R>(
        _ body: (_ base: UnsafePointer<UInt8>, _ nodes: UnsafeBufferPointer<RESPNode>, _ roots: UnsafeBufferPointer<Int32>) throws -> R
    ) rethrows -> R {
        try bytes.withUnsafeBufferPointer { bytes in
            try nodes.withUnsafeBufferPointer { nodes in
                try roots.withUnsafeBufferPointer { roots in
                    let placeholder = UnsafePointer<UInt8>(bitPattern: 1)!
                    return try body((bytes.baseAddress ?? placeholder) - origin, nodes, roots)
                }
            }
        }
    }
}

extension ReplyBatch: RandomAccessCollection {
    public var startIndex: Int { 0 }
    public var endIndex: Int { roots.count }

    public subscript(position: Int) -> Reply {
        Reply(batch: self, index: Int(roots[position]))
    }
}

public extension ReplyBatch {
    /// The replies inside an EXEC result, addressed as if they were a plain pipeline.
    init(transaction: Reply) throws(RESPError) {
        try transaction.checked()
        guard transaction.kind == .array else { throw .server("The server discarded the read.") }
        self.init(
            bytes: transaction.batch.bytes,
            origin: transaction.batch.origin,
            nodes: transaction.batch.nodes,
            roots: transaction.children.map { Int32($0.index) }
        )
    }
}
