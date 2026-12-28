import CasePaths
import Dependencies
import Foundation
import Keyspace
import MedisModels
import Observation
import RedisClient
import RESP
import Sharing

@Observable
public final class KeyListModel {
    @CasePathable
    @dynamicMemberLookup
    public enum Scan: Equatable {
        case idle
        case running(loaded: Int, total: Int)
        case finished(isPartial: Bool)
        case failed(String)
    }

    /// A change to this value starts a new scan.
    public struct Request: Hashable {
        var generation = 0
        var type: KeyType?
        var pattern: String?
    }

    public private(set) var request = Request()
    public private(set) var scan = Scan.idle
    public private(set) var visible = KeyIndex.empty
    public private(set) var rows: [KeyRow] = []
    /// Counts changes to `rows`, so the table can compare one number.
    public private(set) var revision = 0
    /// Counts changes to the known types.
    public private(set) var typeRevision = 0
    public private(set) var selectedRow: Int?
    public var query = ""

    @ObservationIgnored private var index = KeyIndex.empty
    @ObservationIgnored private var expanded: Set<Bytes> = []
    @ObservationIgnored private var types: [Bytes: KeyType] = [:]
    @ObservationIgnored private var requestedTypes: Set<Bytes> = []
    @ObservationIgnored private var selectedKey: Bytes?
    @ObservationIgnored private var layoutID = 0

    @ObservationIgnored let session: RedisSession
    @ObservationIgnored @Shared(.groupsKeys) var groupsKeys
    @ObservationIgnored @Shared(.keySeparator) var keySeparator
    @ObservationIgnored @Shared(.keyLimit) var keyLimit
    @ObservationIgnored @Shared(.scanCount) var scanCount

    @ObservationIgnored public var onKeySelected: (Bytes?) -> Void = { _ in }

    public init(session: RedisSession) {
        self.session = session
    }

    public var typeFilter: KeyType? {
        get { request.type }
        set {
            guard newValue != request.type else { return }
            request.type = newValue
        }
    }

    public var loadedCount: Int { index.count }
    public var selection: Bytes? { selectedKey }

    public func runScan() async {
        scan = .running(loaded: 0, total: 0)
        types.removeAll()
        requestedTypes.removeAll()
        let scanner = KeyScanner(
            options: KeyScanner.Options(
                pattern: request.pattern,
                type: request.type?.serverName,
                limit: max(keyLimit, 1000),
                count: min(max(scanCount, 10), 10000)
            ),
            supportsPartitions: session.server.supportsPartitionedScan,
            send: { [send = session.send] in try await send($0, .bulk) }
        )
        do {
            for try await progress in scanner.progress() {
                index = progress.index
                await layOut()
                guard !Task.isCancelled else { return }
                scan = progress.isFinished
                    ? .finished(isPartial: progress.isPartial)
                    : .running(loaded: progress.index.count, total: progress.total)
            }
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            scan = .failed(error.localizedDescription)
        }
    }

    public func refreshButtonTapped() {
        request.generation += 1
    }

    public func databaseChanged() {
        index = .empty
        expanded.removeAll()
        selectedKey = nil
        selectedRow = nil
        query = ""
        request = Request(generation: request.generation + 1)
    }

    public func queryChanged() async {
        await layOut()
    }

    /// Asks the server for matches. This finds keys that were not loaded because of the limit.
    public func querySubmitted() {
        let pattern: String?
        if query.isEmpty {
            pattern = nil
        } else if query.contains(where: { "*?[".contains($0) }) {
            pattern = query
        } else {
            pattern = "*\(query)*"
        }
        let isPartial = scan == .finished(isPartial: true)
        guard isPartial || request.pattern != nil, pattern != request.pattern else { return }
        request.pattern = pattern
    }

    public func groupingChanged() async {
        await layOut()
    }

    public func rowActivated(_ row: Int) {
        guard rows.indices.contains(row), rows[row].isFolder else { return }
        folderToggled(row)
    }

    public func folderToggled(_ position: Int) {
        guard rows.indices.contains(position), rows[position].isFolder, let separator else { return }
        let row = rows[position]
        let prefix = visible.prefix(of: row)
        layoutID += 1
        if row.isExpanded {
            expanded.remove(prefix)
            var end = position + 1
            while end < rows.count, rows[end].level > row.level { end += 1 }
            rows.removeSubrange(position + 1 ..< end)
            rows[position].isExpanded = false
        } else {
            expanded.insert(prefix)
            rows[position].isExpanded = true
            rows.insert(contentsOf: visible.children(of: row, separator: separator, expanded: expanded), at: position + 1)
        }
        updateSelectedRow()
        revision += 1
    }

    public func rowSelected(_ position: Int?) {
        guard position != selectedRow else { return }
        selectedRow = position
        guard let position, rows.indices.contains(position), !rows[position].isFolder else { return }
        let key = visible[Int(rows[position].lower)]
        guard key != selectedKey else { return }
        selectedKey = key
        onKeySelected(key)
    }

    public func title(of position: Int) -> String {
        visible.title(of: rows[position])
    }

    public func key(at position: Int) -> Bytes? {
        guard rows.indices.contains(position), !rows[position].isFolder else { return nil }
        return visible[Int(rows[position].lower)]
    }

    public func folder(at position: Int) -> (prefix: Bytes, keys: [Bytes])? {
        guard rows.indices.contains(position), rows[position].isFolder else { return nil }
        return (visible.prefix(of: rows[position]), rows[position].range.map { visible[$0] })
    }

    public func type(at position: Int) -> KeyType? {
        guard let key = key(at: position) else { return nil }
        return request.type ?? types[key]
    }

    public func type(of key: Bytes) -> KeyType? { request.type ?? types[key] }

    /// Reads types for the rows on the screen only.
    public func rowsAppeared(_ range: Range<Int>) async {
        guard request.type == nil else { return }
        let keys = range.clamped(to: rows.indices).compactMap(key(at:)).filter { !requestedTypes.contains($0) }
        guard !keys.isEmpty else { return }
        requestedTypes.formUnion(keys)
        do {
            let found = try await session.types(of: keys)
            for (key, type) in zip(keys, found) { types[key] = type }
            typeRevision += 1
        } catch {
            requestedTypes.subtract(keys)
        }
    }

    func keyCreated(_ key: Bytes, type: KeyType?) async {
        types[key] = type
        index = index.inserting(key)
        await reveal(key)
    }

    func keysDeleted(_ keys: [Bytes]) async {
        for key in keys { types[key] = nil }
        if keys.count == 1 {
            index = index.removing(keys[0])
        } else {
            index = await Self.removing(Set(keys), from: index)
        }
        if let selectedKey, keys.contains(selectedKey) { self.selectedKey = nil }
        await layOut()
    }

    func reveal(_ key: Bytes) async {
        if let separator {
            for position in key.indices where key[position] == separator { expanded.insert(Bytes(key[...position])) }
        }
        selectedKey = key
        await layOut()
        onKeySelected(key)
    }

    private var separator: UInt8? {
        groupsKeys ? keySeparator.utf8.first : nil
    }

    private func layOut() async {
        layoutID += 1
        let id = layoutID
        let result = await Self.layout(index, query: query, separator: separator, expanded: expanded)
        guard id == layoutID else { return }
        visible = result.visible
        rows = result.rows
        updateSelectedRow()
        revision += 1
    }

    private func updateSelectedRow() {
        guard let selectedKey else {
            selectedRow = nil
            return
        }
        let match = visible.position(of: selectedKey)
        guard match.isFound else {
            selectedRow = nil
            return
        }
        // Rows are in key order, so the last row that starts at or before the key is the key or a closed folder.
        var low = 0
        var high = rows.count
        while low < high {
            let middle = (low + high) / 2
            if Int(rows[middle].lower) <= match.index { low = middle + 1 } else { high = middle }
        }
        selectedRow = low > 0 && !rows[low - 1].isFolder ? low - 1 : nil
    }

    private struct Layout: Sendable {
        let visible: KeyIndex
        let rows: [KeyRow]
    }

    @concurrent
    private nonisolated static func layout(_ index: KeyIndex, query: String, separator: UInt8?, expanded: Set<Bytes>) async -> Layout {
        let visible = index.filtered(by: query)
        return Layout(visible: visible, rows: visible.rows(separator: separator, expanded: expanded))
    }

    @concurrent
    private nonisolated static func removing(_ keys: Set<Bytes>, from index: KeyIndex) async -> KeyIndex {
        KeyIndex((0 ..< index.count).lazy.map { index[$0] }.filter { !keys.contains($0) })
    }
}
