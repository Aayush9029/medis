import Dispatch
import Foundation

/// Multikey quicksort over byte strings with an eight-byte cached window.
///
/// Redis keys share long prefixes. Once a window is equal, the sort never reads those bytes again.
enum KeySort {
    struct Entry {
        var window: UInt64
        var id: UInt32
    }

    static func order(_ run: KeyRun) -> [UInt32] {
        run.withUnsafeKeys { keys in
            let count = keys.count
            var entries = [Entry](unsafeUninitializedCapacity: count) { buffer, initialized in
                for id in 0 ..< count { buffer[id] = Entry(window: window(keys[id], 0), id: UInt32(id)) }
                initialized = count
            }
            entries.withUnsafeMutableBufferPointer { buffer in
                if count < 20000 {
                    sort(buffer, keys, 0)
                } else {
                    parallelSort(buffer, keys)
                }
            }
            return [UInt32](unsafeUninitializedCapacity: count) { buffer, initialized in
                for index in 0 ..< count { buffer[index] = entries[index].id }
                initialized = count
            }
        }
    }

    private struct Job: @unchecked Sendable {
        let slice: UnsafeMutableBufferPointer<Entry>
        let depth: Int
    }

    /// Splits by the quicksort’s own partitions until the pieces are small, then sorts them on all cores.
    private static func parallelSort(_ buffer: UnsafeMutableBufferPointer<Entry>, _ keys: UnsafeKeys) {
        let target = max(buffer.count / (ProcessInfo.processInfo.activeProcessorCount * 6), 4096)
        var open = [Job(slice: buffer, depth: 0)]
        var ready: [Job] = []
        while let job = open.popLast() {
            if job.slice.count <= target {
                ready.append(job)
                continue
            }
            let (lower, upper) = partition(job.slice)
            open.append(Job(slice: slice(job.slice, 0, lower), depth: job.depth))
            open.append(Job(slice: slice(job.slice, upper, job.slice.count), depth: job.depth))
            let equal = slice(job.slice, lower, upper)
            if advance(equal, keys, job.depth) { open.append(Job(slice: equal, depth: job.depth + 8)) }
        }
        let jobs = ready
        DispatchQueue.concurrentPerform(iterations: jobs.count) { index in
            sort(jobs[index].slice, keys, jobs[index].depth)
        }
    }

    private static func sort(_ initial: UnsafeMutableBufferPointer<Entry>, _ keys: UnsafeKeys, _ initialDepth: Int) {
        var buffer = initial
        var depth = initialDepth
        while buffer.count > 1 {
            if buffer.count <= 16 {
                insertionSort(buffer, keys, depth)
                return
            }
            let (lower, upper) = partition(buffer)
            sort(slice(buffer, 0, lower), keys, depth)
            sort(slice(buffer, upper, buffer.count), keys, depth)
            buffer = slice(buffer, lower, upper)
            guard advance(buffer, keys, depth) else { return }
            depth += 8
        }
    }

    /// Loads the next window. Returns `false` when the slice is already in its final order.
    private static func advance(_ buffer: UnsafeMutableBufferPointer<Entry>, _ keys: UnsafeKeys, _ depth: Int) -> Bool {
        guard buffer.count > 1 else { return false }
        let next = depth + 8
        var hasShortKey = false
        for index in buffer.indices {
            let key = keys[Int(buffer[index].id)]
            if key.count < next { hasShortKey = true }
            buffer[index].window = window(key, next)
        }
        guard hasShortKey else { return true }
        // Zero padding makes "a" and "a\0" share a window, so only a full comparison can order them.
        var slice = buffer
        slice.sort { compare(keys[Int($0.id)], keys[Int($1.id)], from: depth) < 0 }
        return false
    }

    private static func insertionSort(_ buffer: UnsafeMutableBufferPointer<Entry>, _ keys: UnsafeKeys, _ depth: Int) {
        for index in 1 ..< buffer.count {
            let entry = buffer[index]
            var hole = index
            while hole > 0 {
                let previous = buffer[hole - 1]
                if previous.window < entry.window { break }
                if previous.window == entry.window,
                   compare(keys[Int(previous.id)], keys[Int(entry.id)], from: depth) <= 0 { break }
                buffer[hole] = previous
                hole -= 1
            }
            buffer[hole] = entry
        }
    }

    /// Three-way partition around a median. Returns the bounds of the equal range.
    @inline(__always)
    private static func partition(_ buffer: UnsafeMutableBufferPointer<Entry>) -> (Int, Int) {
        let count = buffer.count
        let pivot: UInt64
        if count > 512 {
            let step = count / 8
            pivot = median(
                median(buffer[0].window, buffer[step].window, buffer[step * 2].window),
                median(buffer[step * 3].window, buffer[step * 4].window, buffer[step * 5].window),
                median(buffer[step * 6].window, buffer[step * 7].window, buffer[count - 1].window)
            )
        } else {
            pivot = median(buffer[0].window, buffer[count / 2].window, buffer[count - 1].window)
        }
        var low = 0
        var index = 0
        var high = count
        while index < high {
            let entry = buffer[index]
            if entry.window < pivot {
                buffer[index] = buffer[low]
                buffer[low] = entry
                low += 1
                index += 1
            } else if entry.window > pivot {
                high -= 1
                buffer[index] = buffer[high]
                buffer[high] = entry
            } else {
                index += 1
            }
        }
        return (low, high)
    }

    @inline(__always)
    private static func median(_ a: UInt64, _ b: UInt64, _ c: UInt64) -> UInt64 {
        max(min(a, b), min(max(a, b), c))
    }

    @inline(__always)
    private static func slice(_ buffer: UnsafeMutableBufferPointer<Entry>, _ lower: Int, _ upper: Int) -> UnsafeMutableBufferPointer<Entry> {
        UnsafeMutableBufferPointer(start: buffer.baseAddress! + lower, count: upper - lower)
    }

    @inline(__always)
    private static func window(_ key: UnsafeBufferPointer<UInt8>, _ depth: Int) -> UInt64 {
        let remaining = key.count - depth
        guard remaining > 0 else { return 0 }
        let start = key.baseAddress! + depth
        if remaining >= 8 {
            return UInt64(bigEndian: UnsafeRawPointer(start).loadUnaligned(as: UInt64.self))
        }
        var value: UInt64 = 0
        for index in 0 ..< remaining { value |= UInt64(start[index]) << UInt64(56 - index * 8) }
        return value
    }

    @inline(__always)
    static func compare(_ a: UnsafeBufferPointer<UInt8>, _ b: UnsafeBufferPointer<UInt8>, from depth: Int = 0) -> Int {
        let common = min(a.count, b.count)
        if common > depth {
            let order = memcmp(a.baseAddress! + depth, b.baseAddress! + depth, common - depth)
            if order != 0 { return Int(order) }
        }
        return a.count - b.count
    }
}
