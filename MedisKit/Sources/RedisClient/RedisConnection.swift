import Dispatch
import Foundation
import Network
import RESP

/// One socket with automatic pipelining. Each `pipeline` call is a single write, and calls can overlap.
public actor RedisConnection {
    public nonisolated let queue: DispatchSerialQueue
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private struct Pending {
        let expected: Int
        let continuation: CheckedContinuation<ReplyBatch, any Error>
    }

    private enum Phase {
        case idle
        case opening(CheckedContinuation<Void, any Error>)
        case open
        case closed(any Error)
    }

    private let connection: NWConnection
    private let onPush: (@Sendable (Reply) -> Void)?
    private let treatsRepliesAsPushes: Bool
    private var phase = Phase.idle
    private var pending: [Pending] = []
    private var pendingHead = 0
    private var parser = RESPParser()
    private var roots: [Int32] = []
    private var currentRoot = 0
    private var buffer: Bytes = []
    private var batchStart = 0

    init(
        endpoint: NWEndpoint,
        parameters: NWParameters,
        treatsRepliesAsPushes: Bool = false,
        onPush: (@Sendable (Reply) -> Void)? = nil
    ) {
        queue = DispatchSerialQueue(label: "art.aayush.medis.connection", qos: .userInitiated)
        connection = NWConnection(to: endpoint, using: parameters)
        self.treatsRepliesAsPushes = treatsRepliesAsPushes
        self.onPush = onPush
    }

    deinit {
        connection.cancel()
    }

    public var isOpen: Bool {
        if case .open = phase { true } else { false }
    }

    func open(timeout: Duration = .seconds(12)) async throws {
        connection.stateUpdateHandler = { [weak self] state in
            self?.assumeIsolated { $0.stateChanged(state) }
        }
        let deadline = Task { [weak self] in
            try await Task.sleep(for: timeout)
            await self?.fail(RedisClientError.timedOut)
        }
        defer { deadline.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                phase = .opening(continuation)
                connection.start(queue: queue)
            }
        } onCancel: {
            Task { await self.close() }
        }
    }

    public func pipeline(_ commands: [Command]) async throws -> ReplyBatch {
        guard !commands.isEmpty else { return ReplyBatch(bytes: [], nodes: [], roots: []) }
        var payload: Bytes = []
        payload.reserveCapacity(commands.count * 48)
        for command in commands { command.encode(into: &payload) }
        return try await pipeline(encoded: payload, count: commands.count)
    }

    public func pipeline(encoded payload: Bytes, count: Int) async throws -> ReplyBatch {
        if case let .closed(error) = phase { throw error }
        return try await withCheckedThrowingContinuation { continuation in
            pending.append(Pending(expected: count, continuation: continuation))
            write(payload)
        }
    }

    /// Sends a command whose answer arrives as a push, such as SUBSCRIBE.
    func post(_ command: Command) throws {
        if case let .closed(error) = phase { throw error }
        var payload: Bytes = []
        command.encode(into: &payload)
        write(payload)
    }

    public func close() {
        fail(RedisClientError.closed)
    }

    private func write(_ payload: Bytes) {
        connection.send(content: Data(payload), completion: .contentProcessed { [weak self] error in
            guard let error else { return }
            self?.assumeIsolated { $0.fail(RedisConnection.translate(error)) }
        })
    }

    private func stateChanged(_ state: NWConnection.State) {
        switch state {
        case .ready:
            guard case let .opening(continuation) = phase else { return }
            phase = .open
            continuation.resume()
            receive()
        case let .waiting(error), let .failed(error):
            fail(Self.translate(error))
        case .cancelled:
            fail(RedisClientError.closed)
        default:
            break
        }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            self?.assumeIsolated { connection in
                if let data, !data.isEmpty { connection.received(data) }
                if let error {
                    connection.fail(Self.translate(error))
                } else if isComplete {
                    connection.fail(RedisClientError.closed)
                } else if connection.isOpen {
                    connection.receive()
                }
            }
        }
    }

    private func received(_ data: Data) {
        if parser.needed > buffer.capacity { buffer.reserveCapacity(parser.needed) }
        buffer.append(contentsOf: data)
        do {
            try drain()
        } catch {
            fail(error)
        }
    }

    private func drain() throws(RESPError) {
        while parser.position < buffer.count {
            if !parser.isMidValue { currentRoot = parser.nodes.count }
            let isComplete = try buffer.withUnsafeBufferPointer { bytes throws(RESPError) in
                try parser.parseValue(bytes.baseAddress!, count: bytes.count)
            }
            guard isComplete else { return }

            if treatsRepliesAsPushes || parser.nodes[currentRoot].kind == .push {
                deliverPush()
                continue
            }
            guard pendingHead < pending.count else { throw .malformed("reply without a command") }
            roots.append(Int32(currentRoot))
            if roots.count == pending[pendingHead].expected { finishBatch() }
        }
    }

    private func deliverPush() {
        let nodes = Array(parser.nodes[currentRoot...])
        parser.truncateNodes(to: currentRoot)
        if let onPush {
            let shifted = nodes.map { node in
                var node = node
                node.end -= Int32(currentRoot)
                return node
            }
            onPush(ReplyBatch(bytes: buffer, nodes: shifted, roots: [0])[0])
        }
        if roots.isEmpty, parser.nodes.isEmpty { discardConsumedBytes() }
    }

    private func finishBatch() {
        let continuation = pending[pendingHead].continuation
        pendingHead += 1
        if pendingHead == pending.count {
            pending.removeAll(keepingCapacity: true)
            pendingHead = 0
        }

        let end = parser.position
        let leftover = buffer.count - end
        let batch: ReplyBatch
        if leftover < end - batchStart {
            let tail = Bytes(buffer[end...])
            buffer.removeSubrange(end...)
            batch = ReplyBatch(bytes: buffer, nodes: parser.takeNodes(), roots: roots)
            buffer = tail
            parser.position = 0
            batchStart = 0
        } else {
            batch = ReplyBatch(bytes: Bytes(buffer[batchStart ..< end]), origin: batchStart, nodes: parser.takeNodes(), roots: roots)
            batchStart = end
        }
        roots.removeAll(keepingCapacity: true)
        continuation.resume(returning: batch)
    }

    private func discardConsumedBytes() {
        buffer.removeSubrange(..<parser.position)
        parser.position = 0
        batchStart = 0
    }

    private func fail(_ error: any Error) {
        let previous = phase
        if case .closed = previous { return }
        phase = .closed(error)
        connection.cancel()
        if case let .opening(continuation) = previous { continuation.resume(throwing: error) }
        let waiting = pending[pendingHead...]
        pending = []
        pendingHead = 0
        for item in waiting { item.continuation.resume(throwing: error) }
    }

    private static func translate(_ error: NWError) -> RedisClientError {
        switch error {
        case let .tls(status):
            .tls((SecCopyErrorMessageString(status, nil) as String?) ?? "Error \(status).")
        case .posix(.ECONNREFUSED):
            .unreachable("The connection was refused.")
        case .posix(.ETIMEDOUT):
            .timedOut
        case .posix(.ECONNRESET), .posix(.EPIPE), .posix(.ENOTCONN), .posix(.ECANCELED):
            .closed
        case .dns:
            .unreachable("The host name wasn’t found.")
        default:
            .unreachable(error.localizedDescription)
        }
    }
}
