import Darwin
import RESP

/// One visible line of the key list: a key, or a folder that stands for a range of keys.
public struct KeyRow: Sendable, Hashable {
    public var lower: UInt32
    public var upper: UInt32
    /// The bytes that the parent rows already show.
    public var parentLength: UInt32
    /// The length of the folder name with its separator, or zero for a key.
    public var prefixLength: UInt32
    public var level: UInt16
    public var isExpanded: Bool

    public var isFolder: Bool { prefixLength > 0 }
    public var count: Int { Int(upper - lower) }
    public var range: Range<Int> { Int(lower) ..< Int(upper) }
}

public extension KeyIndex {
    /// The visible rows for the expanded folders. No tree exists: each folder is found by galloping over sorted keys.
    func rows(separator: UInt8?, expanded: Set<Bytes> = []) -> [KeyRow] {
        guard let separator else {
            return (0 ..< UInt32(count)).map {
                KeyRow(lower: $0, upper: $0 + 1, parentLength: 0, prefixLength: 0, level: 0, isExpanded: false)
            }
        }
        var rows: [KeyRow] = []
        withUnsafeKeys { keys in
            appendChildren(of: 0 ..< count, prefix: 0, level: 0, separator, expanded, keys, &rows)
        }
        return rows
    }

    func children(of row: KeyRow, separator: UInt8, expanded: Set<Bytes> = []) -> [KeyRow] {
        var rows: [KeyRow] = []
        withUnsafeKeys { keys in
            appendChildren(of: row.range, prefix: Int(row.prefixLength), level: row.level + 1, separator, expanded, keys, &rows)
        }
        return rows
    }

    func prefix(of row: KeyRow) -> Bytes {
        Bytes(self[Int(row.lower)].prefix(Int(row.prefixLength)))
    }

    /// The text to show for a row, without what its parents show.
    func title(of row: KeyRow) -> String {
        let position = Int(row.lower)
        if row.isFolder {
            let start = Int(offsets[position])
            return String(decoding: bytes[start + Int(row.parentLength) ..< start + Int(row.prefixLength) - 1], as: UTF8.self)
        }
        let title = string(at: position, from: Int(row.parentLength))
        return title.isEmpty ? string(at: position) : title
    }

    private func appendChildren(
        of range: Range<Int>,
        prefix: Int,
        level: UInt16,
        _ separator: UInt8,
        _ expanded: Set<Bytes>,
        _ keys: UnsafeKeys,
        _ rows: inout [KeyRow]
    ) {
        var index = range.lowerBound
        while index < range.upperBound {
            let key = keys[index]
            guard let folder = Self.folderLength(key, from: prefix, separator) else {
                rows.append(KeyRow(lower: UInt32(index), upper: UInt32(index + 1), parentLength: UInt32(prefix), prefixLength: 0, level: level, isExpanded: false))
                index += 1
                continue
            }
            let end = Self.endOfPrefix(key, folder, index, range.upperBound, keys)
            if end - index == 1 {
                rows.append(KeyRow(lower: UInt32(index), upper: UInt32(end), parentLength: UInt32(prefix), prefixLength: 0, level: level, isExpanded: false))
            } else {
                let length = Self.compactedLength(key, keys[end - 1], folder, separator)
                let isExpanded = !expanded.isEmpty && expanded.contains(Bytes(key.prefix(length)))
                rows.append(KeyRow(lower: UInt32(index), upper: UInt32(end), parentLength: UInt32(prefix), prefixLength: UInt32(length), level: level, isExpanded: isExpanded))
                if isExpanded {
                    appendChildren(of: index ..< end, prefix: length, level: level + 1, separator, expanded, keys, &rows)
                }
            }
            index = end
        }
    }

    private static func folderLength(_ key: UnsafeBufferPointer<UInt8>, from start: Int, _ separator: UInt8) -> Int? {
        guard start < key.count, let base = key.baseAddress,
              let found = memchr(base + start, Int32(separator), key.count - start)
        else { return nil }
        let length = UnsafePointer(found.assumingMemoryBound(to: UInt8.self)) - base + 1
        // A separator at the start of the remaining text would give a folder without a name.
        return length == start + 1 ? folderLength(key, from: start + 1, separator) : length
    }

    /// Extends a folder through levels that have only one child, so `app:prod:cache:` is one row.
    private static func compactedLength(
        _ first: UnsafeBufferPointer<UInt8>,
        _ last: UnsafeBufferPointer<UInt8>,
        _ length: Int,
        _ separator: UInt8
    ) -> Int {
        var result = length
        var index = length
        let limit = min(first.count, last.count)
        while index < limit, first[index] == last[index] {
            if first[index] == separator { result = index + 1 }
            index += 1
        }
        return result
    }

    private static func endOfPrefix(
        _ key: UnsafeBufferPointer<UInt8>,
        _ length: Int,
        _ start: Int,
        _ limit: Int,
        _ keys: UnsafeKeys
    ) -> Int {
        @inline(__always)
        func hasPrefix(_ index: Int) -> Bool {
            let other = keys[index]
            return other.count >= length && memcmp(other.baseAddress!, key.baseAddress!, length) == 0
        }
        var low = start
        var step = 1
        while low + step < limit, hasPrefix(low + step) {
            low += step
            step *= 2
        }
        var high = min(low + step, limit)
        while high - low > 1 {
            let middle = (low + high) / 2
            if hasPrefix(middle) { low = middle } else { high = middle }
        }
        return high
    }
}
