import Dispatch
import Foundation
import RESP

public extension KeyIndex {
    /// Keys that contain `query`, or that match it as a glob when it has `*`, `?` or `[`.
    ///
    /// ASCII letters match without case. The search runs over the arena on all cores.
    func filtered(by query: String) -> KeyIndex {
        let needle = Bytes(query.utf8)
        guard !needle.isEmpty, !isEmpty else { return self }
        let isGlob = needle.contains { $0 == UInt8(ascii: "*") || $0 == UInt8(ascii: "?") || $0 == UInt8(ascii: "[") }
        let folded = needle.map(KeyFilter.fold)

        return withUnsafeKeys { keys in
            let shards = count < 20000 ? 1 : ProcessInfo.processInfo.activeProcessorCount * 2
            let size = (count + shards - 1) / shards
            var matches = [[UInt32]](repeating: [], count: shards)
            matches.withUnsafeMutableBufferPointer { matches in
                nonisolated(unsafe) let matches = matches
                DispatchQueue.concurrentPerform(iterations: shards) { shard in
                    let range = min(shard * size, keys.count) ..< min((shard + 1) * size, keys.count)
                    matches[shard] = isGlob
                        ? KeyFilter.glob(keys, range, folded)
                        : KeyFilter.substring(keys, range, folded)
                }
            }
            return selecting(matches, from: keys)
        }
    }

    private func selecting(_ shards: [[UInt32]], from keys: UnsafeKeys) -> KeyIndex {
        let total = shards.reduce(0) { $0 + $1.count }
        if total == count { return self }
        var size = 0
        for shard in shards { for id in shard { size += keys[Int(id)].count } }
        var ends: [UInt32] = []
        let bytes = Bytes(unsafeUninitializedCapacity: size) { destination, initialized in
            var written = 0
            ends = [UInt32](unsafeUninitializedCapacity: total + 1) { offsets, offsetCount in
                offsets[0] = 0
                var next = 1
                for shard in shards {
                    for id in shard {
                        let key = keys[Int(id)]
                        if let source = key.baseAddress, !key.isEmpty {
                            (destination.baseAddress! + written).update(from: source, count: key.count)
                        }
                        written += key.count
                        offsets[next] = UInt32(written)
                        next += 1
                    }
                }
                offsetCount = next
            }
            initialized = written
        }
        return KeyIndex(bytes: bytes, offsets: ends)
    }
}

enum KeyFilter {
    @inline(__always)
    static func fold(_ byte: UInt8) -> UInt8 {
        byte &- UInt8(ascii: "A") < 26 ? byte | 0x20 : byte
    }

    /// Tests the first and last byte of the needle for 16 positions at a time, then verifies the candidates.
    static func substring(_ keys: UnsafeKeys, _ range: Range<Int>, _ needle: Bytes) -> [UInt32] {
        var result: [UInt32] = []
        guard !range.isEmpty else { return result }
        let base = keys.bytes.baseAddress!
        let end = Int(keys.offsets[range.upperBound])
        var position = Int(keys.offsets[range.lowerBound])
        var key = range.lowerBound
        let last = needle.count - 1
        let firstByte = needle[0]
        let lastByte = needle[last]
        let firstLower = SIMD16<UInt8>(repeating: firstByte)
        let lastLower = SIMD16<UInt8>(repeating: lastByte)
        let firstFold = SIMD16<UInt8>(repeating: isLetter(firstByte) ? 0x20 : 0)
        let lastFold = SIMD16<UInt8>(repeating: isLetter(lastByte) ? 0x20 : 0)
        let weights = SIMD16<UInt8>(1, 2, 4, 8, 16, 32, 64, 128, 1, 2, 4, 8, 16, 32, 64, 128)
        let zero = SIMD16<UInt8>()

        // Returns the end of the key when the candidate is a match, so the scan can skip to the next key.
        func verify(_ candidate: Int) -> Int? {
            for offset in 0 ... last where fold(base[candidate + offset]) != needle[offset] { return nil }
            // Gallop, because the next match is usually close to the last one.
            var step = 1
            var low = key
            while low + step < range.upperBound, Int(keys.offsets[low + step]) <= candidate {
                low += step
                step *= 2
            }
            var high = min(low + step, range.upperBound)
            while high - low > 1 {
                let middle = (low + high) / 2
                if Int(keys.offsets[middle]) <= candidate { low = middle } else { high = middle }
            }
            key = low
            let keyEnd = Int(keys.offsets[low + 1])
            guard candidate + needle.count <= keyEnd else { return nil }
            result.append(UInt32(low))
            return keyEnd
        }

        while position + last + 16 <= end {
            let head = UnsafeRawPointer(base + position).loadUnaligned(as: SIMD16<UInt8>.self) | firstFold
            let tail = UnsafeRawPointer(base + position + last).loadUnaligned(as: SIMD16<UInt8>.self) | lastFold
            let hits = (head .== firstLower) .& (tail .== lastLower)
            let selected = zero.replacing(with: weights, where: hits)
            var mask = UInt16(selected.lowHalf.wrappedSum()) | UInt16(selected.highHalf.wrappedSum()) << 8
            var next = position + 16
            while mask != 0 {
                let candidate = position + mask.trailingZeroBitCount
                if let keyEnd = verify(candidate) {
                    next = keyEnd
                    break
                }
                mask &= mask - 1
            }
            position = next
        }
        while position + last < end {
            if fold(base[position]) == firstByte, let keyEnd = verify(position) {
                position = keyEnd
            } else {
                position += 1
            }
        }
        return result
    }

    @inline(__always)
    private static func isLetter(_ byte: UInt8) -> Bool { byte &- UInt8(ascii: "a") < 26 }

    static func glob(_ keys: UnsafeKeys, _ range: Range<Int>, _ pattern: Bytes) -> [UInt32] {
        pattern.withUnsafeBufferPointer { pattern in
            range.compactMap { matches(pattern, keys[$0]) ? UInt32($0) : nil }
        }
    }

    /// Redis glob rules: `*`, `?`, `[a-z]`, `[^a]` and backslash escapes.
    static func matches(_ pattern: UnsafeBufferPointer<UInt8>, _ text: UnsafeBufferPointer<UInt8>) -> Bool {
        var p = 0
        var t = 0
        var star = -1
        var mark = 0
        while t < text.count {
            if p < pattern.count, pattern[p] == UInt8(ascii: "*") {
                star = p
                mark = t
                p += 1
                continue
            }
            if p < pattern.count, let next = step(pattern, p, fold(text[t])) {
                p = next
                t += 1
                continue
            }
            guard star >= 0 else { return false }
            mark += 1
            t = mark
            p = star + 1
        }
        while p < pattern.count, pattern[p] == UInt8(ascii: "*") { p += 1 }
        return p == pattern.count
    }

    private static func step(_ pattern: UnsafeBufferPointer<UInt8>, _ start: Int, _ byte: UInt8) -> Int? {
        switch pattern[start] {
        case UInt8(ascii: "?"):
            return start + 1
        case UInt8(ascii: "\\") where start + 1 < pattern.count:
            return pattern[start + 1] == byte ? start + 2 : nil
        case UInt8(ascii: "["):
            var index = start + 1
            let isNegated = index < pattern.count && pattern[index] == UInt8(ascii: "^")
            if isNegated { index += 1 }
            var isMatch = false
            while index < pattern.count, pattern[index] != UInt8(ascii: "]") {
                if index + 2 < pattern.count, pattern[index + 1] == UInt8(ascii: "-"), pattern[index + 2] != UInt8(ascii: "]") {
                    let low = min(pattern[index], pattern[index + 2])
                    let high = max(pattern[index], pattern[index + 2])
                    if byte >= low, byte <= high { isMatch = true }
                    index += 3
                } else {
                    if pattern[index] == byte { isMatch = true }
                    index += 1
                }
            }
            return isMatch != isNegated ? min(index + 1, pattern.count) : nil
        default:
            return pattern[start] == byte ? start + 1 : nil
        }
    }
}
