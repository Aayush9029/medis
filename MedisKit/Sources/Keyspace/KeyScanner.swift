import Foundation
import RedisClient
import RESP

/// Loads key names with many SCAN cursors at once.
///
/// SCAN cursors count in reverse-binary order, so the low bits of a cursor name a contiguous part of the hash table.
/// Starting one scan at each value of the low bits covers the table exactly once, and the round trips overlap.
public struct KeyScanner: Sendable {
    public struct Options: Sendable, Equatable {
        public var pattern: String?
        public var type: String?
        public var limit: Int
        /// Keys to examine in each call. Redis is single-threaded, so this bounds how long one call can hold it.
        public var count: Int
        public var maximumInFlight: Int
        public var usesPartitions: Bool

        public init(
            pattern: String? = nil,
            type: String? = nil,
            limit: Int = 2_000_000,
            count: Int = 1000,
            maximumInFlight: Int = 64,
            usesPartitions: Bool = true
        ) {
            self.pattern = pattern
            self.type = type
            self.limit = limit
            self.count = count
            self.maximumInFlight = maximumInFlight
            self.usesPartitions = usesPartitions
        }
    }

    public struct Progress: Sendable {
        public var index: KeyIndex
        public var total: Int
        public var isFinished: Bool
        /// The scan stopped at the limit, so the server has more keys.
        public var isPartial: Bool
        public var calls: Int
        public var peakInFlight: Int
    }

    public typealias Send = @Sendable ([Command]) async throws -> ReplyBatch

    public let options: Options
    public let supportsPartitions: Bool
    private let send: Send

    public init(options: Options = Options(), supportsPartitions: Bool, send: @escaping Send) {
        self.options = options
        self.supportsPartitions = supportsPartitions
        self.send = send
    }

    public func progress(every interval: Duration = .milliseconds(200)) -> AsyncThrowingStream<Progress, any Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task(priority: .userInitiated) {
                do {
                    try await run(every: interval) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    @concurrent
    public func run(every interval: Duration, publish: @Sendable (Progress) -> Void) async throws {
        let clock = ContinuousClock()
        // The first page travels with DBSIZE, so a small database needs one round trip.
        let opening = try await send([Command("DBSIZE"), scanCommand(cursor: 0)])
        let total = try opening[0].checked().int ?? 0
        var pending = KeyRun()
        let next = try pending.append(scanReply: opening, at: 1)

        let mask = UInt64(1) << UInt64(partitionBits(total: total)) - 1
        var waiting = next == 0 ? [] : (1 ..< mask + 1).reversed().map { $0 }
        if next != 0, next & mask == 0 { waiting.append(next) }
        var window = Window(maximum: options.maximumInFlight)
        var index = KeyIndex.empty.merging(pending)
        pending.removeAll()
        var calls = 1
        var isPartial = false
        if !waiting.isEmpty {
            publish(Progress(index: index, total: total, isFinished: false, isPartial: false, calls: calls, peakInFlight: 1))
        }
        var lastPublish = clock.now
        var publishCost = Duration.zero

        try await withThrowingTaskGroup(of: Page.self) { group in
            var inFlight = 0

            func launch() {
                while inFlight < window.size, let cursor = waiting.popLast() {
                    inFlight += 1
                    group.addTask { try await page(cursor: cursor, partition: cursor & mask) }
                }
            }

            launch()
            while let page = try await group.next() {
                inFlight -= 1
                calls += 1
                window.record(page.latency)
                pending.append(page.keys)
                if page.next != 0, page.next & mask == page.partition { waiting.append(page.next) }

                if index.count + pending.count >= options.limit, !(waiting.isEmpty && inFlight == 0) {
                    isPartial = true
                    group.cancelAll()
                    break
                }
                launch()

                // Sorting must stay a small part of the time, however large the index becomes.
                let elapsed = clock.now - lastPublish
                if elapsed > max(interval, publishCost * 6), !pending.isEmpty {
                    let start = clock.now
                    index = index.merging(pending)
                    pending.removeAll()
                    publish(Progress(index: index, total: total, isFinished: false, isPartial: false, calls: calls, peakInFlight: window.peak))
                    lastPublish = clock.now
                    publishCost = lastPublish - start
                }
            }
        }
        try Task.checkCancellation()
        index = index.merging(pending)
        publish(Progress(index: index, total: total, isFinished: true, isPartial: isPartial, calls: calls, peakInFlight: window.peak))
    }

    private struct Page: Sendable {
        let keys: KeyRun
        let next: UInt64
        let partition: UInt64
        let latency: Duration
    }

    private func page(cursor: UInt64, partition: UInt64) async throws -> Page {
        let clock = ContinuousClock()
        let start = clock.now
        let batch = try await send([scanCommand(cursor: cursor)])
        let latency = clock.now - start
        var keys = KeyRun()
        let next = try keys.append(scanReply: batch)
        return Page(keys: keys, next: next, partition: partition, latency: latency)
    }

    private func scanCommand(cursor: UInt64) -> Command {
        var arguments: [Command.Argument] = [.text(String(cursor))]
        if let pattern = options.pattern { arguments += ["MATCH", .text(pattern)] }
        arguments += ["COUNT", .int(options.count)]
        if let type = options.type { arguments += ["TYPE", .text(type)] }
        return Command("SCAN", arguments: arguments)
    }

    /// Aims at partitions that one call can finish, with room for an uneven hash table.
    private func partitionBits(total: Int) -> Int {
        guard supportsPartitions, options.usesPartitions else { return 0 }
        var bits = 0
        while bits < 8, total >> bits > options.count * 4 / 5 { bits += 1 }
        return bits
    }

    /// Grows while answers stay as quick as the first ones, and shrinks when the server starts to queue.
    struct Window {
        let maximum: Int
        private(set) var size: Int
        private(set) var peak: Int
        private var fastest = Duration.seconds(3600)
        private var smoothed: Duration?
        private var sinceChange = 0

        init(maximum: Int) {
            self.maximum = max(maximum, 1)
            size = min(16, self.maximum)
            peak = size
        }

        mutating func record(_ latency: Duration) {
            fastest = min(fastest, latency)
            smoothed = smoothed.map { $0 * 0.75 + latency * 0.25 } ?? latency
            sinceChange += 1
            guard sinceChange >= size, let smoothed else { return }
            sinceChange = 0
            let queueing = smoothed - fastest
            // Remote links jitter by a part of their round trip, which says nothing about the server.
            if queueing < max(.milliseconds(8), fastest * 0.5) {
                size = min(size * 2, maximum)
            } else if queueing > max(.milliseconds(25), fastest * 1.5) {
                size = max(size * 3 / 4, 2)
            }
            peak = max(peak, size)
        }
    }
}
