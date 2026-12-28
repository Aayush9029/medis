import RESP

/// An immutable, sorted, de-duplicated set of key names in one byte arena.
///
/// A million keys cost two allocations. Every key that shares a prefix is in one contiguous range, so folders are ranges.
public struct KeyIndex: Sendable {
    let bytes: Bytes
    /// `count + 1` offsets into `bytes`.
    let offsets: [UInt32]

    public static let empty = KeyIndex(bytes: [], offsets: [0])

    init(bytes: Bytes, offsets: [UInt32]) {
        self.bytes = bytes
        self.offsets = offsets
    }

    public init(_ keys: some Sequence<Bytes>) {
        var run = KeyRun()
        for key in keys { run.append(key) }
        self = KeyIndex.empty.merging(run)
    }

    public var count: Int { offsets.count - 1 }
    public var isEmpty: Bool { count == 0 }
    public var byteCount: Int { bytes.count + offsets.count * MemoryLayout<UInt32>.stride }

    public subscript(position: Int) -> Bytes {
        Bytes(bytes[Int(offsets[position]) ..< Int(offsets[position + 1])])
    }

    public func string(at position: Int, from prefix: Int = 0, limit: Int = 512) -> String {
        let start = Int(offsets[position]) + prefix
        let end = min(Int(offsets[position + 1]), start + limit)
        return String(decoding: bytes[min(start, end) ..< end], as: UTF8.self)
    }

    public func length(at position: Int) -> Int {
        Int(offsets[position + 1] - offsets[position])
    }

    /// The position of `key`, or where it would be inserted.
    public func position(of key: Bytes) -> (index: Int, isFound: Bool) {
        withUnsafeKeys { keys in
            key.withUnsafeBufferPointer { target in
                var low = 0
                var high = keys.count
                while low < high {
                    let middle = (low + high) / 2
                    if KeySort.compare(keys[middle], target) < 0 { low = middle + 1 } else { high = middle }
                }
                return (low, low < keys.count && KeySort.compare(keys[low], target) == 0)
            }
        }
    }

    public func contains(_ key: Bytes) -> Bool { position(of: key).isFound }

    public func removing(_ range: Range<Int>) -> KeyIndex {
        guard !range.isEmpty else { return self }
        let start = offsets[range.lowerBound]
        let end = offsets[range.upperBound]
        var bytes = bytes
        bytes.removeSubrange(Int(start) ..< Int(end))
        var offsets = offsets
        offsets.removeSubrange(range)
        let removed = end - start
        for index in range.lowerBound ..< offsets.count { offsets[index] -= removed }
        return KeyIndex(bytes: bytes, offsets: offsets)
    }

    public func removing(_ key: Bytes) -> KeyIndex {
        let match = position(of: key)
        return match.isFound ? removing(match.index ..< match.index + 1) : self
    }

    public func inserting(_ key: Bytes) -> KeyIndex {
        var run = KeyRun()
        run.append(key)
        return merging(run)
    }

    /// Sorts `run` and merges it into this index. The work is linear in the size of the result.
    public func merging(_ run: KeyRun) -> KeyIndex {
        guard !run.isEmpty else { return self }
        let order = KeySort.order(run)
        var output = Bytes()
        var ends: [UInt32] = []

        output = Bytes(unsafeUninitializedCapacity: bytes.count + run.bytes.count) { destination, initialized in
            let base = destination.baseAddress!
            var written = 0
            ends = [UInt32](unsafeUninitializedCapacity: count + run.count + 1) { offsets, offsetCount in
                offsets[0] = 0
                var total = 1
                withUnsafeKeys { left in
                    run.withUnsafeKeys { right in
                        var i = 0
                        var j = 0
                        var last = UnsafeBufferPointer<UInt8>(start: nil, count: 0)
                        var hasLast = false

                        @inline(__always)
                        func emit(_ key: UnsafeBufferPointer<UInt8>) {
                            if hasLast, last.count == key.count, KeySort.compare(last, key) == 0 { return }
                            let target = base + written
                            if let source = key.baseAddress, !key.isEmpty { target.update(from: source, count: key.count) }
                            last = UnsafeBufferPointer(start: target, count: key.count)
                            hasLast = true
                            written += key.count
                            offsets[total] = UInt32(truncatingIfNeeded: written)
                            total += 1
                        }

                        while i < left.count, j < order.count {
                            let a = left[i]
                            let b = right[Int(order[j])]
                            if KeySort.compare(a, b) <= 0 {
                                emit(a)
                                i += 1
                            } else {
                                emit(b)
                                j += 1
                            }
                        }
                        while i < left.count {
                            emit(left[i])
                            i += 1
                        }
                        while j < order.count {
                            emit(right[Int(order[j])])
                            j += 1
                        }
                    }
                }
                offsetCount = total
            }
            initialized = written
        }
        return KeyIndex(bytes: output, offsets: ends)
    }

    func withUnsafeKeys<R>(_ body: (UnsafeKeys) throws -> R) rethrows -> R {
        try bytes.withUnsafeBufferPointer { bytes in
            try offsets.withUnsafeBufferPointer { offsets in
                try body(UnsafeKeys(bytes: bytes, offsets: offsets))
            }
        }
    }
}

struct UnsafeKeys: @unchecked Sendable {
    let bytes: UnsafeBufferPointer<UInt8>
    let offsets: UnsafeBufferPointer<UInt32>

    @inline(__always) var count: Int { offsets.count - 1 }

    @inline(__always)
    subscript(index: Int) -> UnsafeBufferPointer<UInt8> {
        let start = Int(offsets[index])
        return UnsafeBufferPointer(rebasing: bytes[start ..< Int(offsets[index + 1])])
    }
}
