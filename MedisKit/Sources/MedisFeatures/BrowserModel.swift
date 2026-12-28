import CasePaths
import Dependencies
import Foundation
import MedisModels
import Observation
import RedisClient
import RESP
import Sharing
import SwiftNavigation

@Observable
public final class BrowserModel {
    public enum Tab: String, CaseIterable, Identifiable {
        case values
        case console
        case monitor
        case channels
        case configuration

        public var id: Self { self }

        public var title: String {
            switch self {
            case .values: "Values"
            case .console: "Console"
            case .monitor: "Monitor"
            case .channels: "Pub/Sub"
            case .configuration: "Configuration"
            }
        }
    }

    @CasePathable
    public enum Destination: Equatable {
        case alert(AlertState<AlertAction>)
        case keyForm(KeyForm)
    }

    public enum AlertAction: Equatable {
        case deleteKeys([Bytes])
    }

    public private(set) var profile: ServerProfile
    public private(set) var database: Int
    public private(set) var databases: [Int: Int]
    public private(set) var databaseCount = 16
    public private(set) var detail: KeyDetailModel?
    public var tab = Tab.values
    public var destination: Destination?

    public let keys: KeyListModel
    public let console: ConsoleModel
    public let monitor: MonitorModel
    public let channels: ChannelsModel
    public let configuration: ConfigurationModel

    @ObservationIgnored public let session: RedisSession
    @ObservationIgnored @Shared(.profiles) private var profiles
    @ObservationIgnored @Dependency(\.uuid) private var uuid
    @ObservationIgnored @Dependency(\.pasteboard) private var pasteboard

    public init(profile: ServerProfile, session: RedisSession) {
        self.profile = profile
        self.session = session
        database = profile.database
        databases = session.server.keyspace
        keys = KeyListModel(session: session)
        console = ConsoleModel(session: session)
        monitor = MonitorModel(session: session)
        channels = ChannelsModel(session: session)
        configuration = ConfigurationModel(session: session)
        keys.onKeySelected = { [weak self] in self?.keySelected($0) }
    }

    public var isReadOnly: Bool { session.isReadOnly }

    /// Listens for server-side changes until the window closes.
    public func task() async {
        if let reply = try? await session.run(Command("CONFIG", "GET", "databases")), let count = reply.pairs.first?.value.int {
            databaseCount = max(count, 1)
        }
        for await changed in session.invalidations() {
            guard let detail, changed.isEmpty || changed.contains(detail.key) else { continue }
            await detail.remoteChangeReceived()
        }
    }

    public func databaseSelected(_ database: Int) async {
        guard database != self.database else { return }
        do {
            try await session.select(database)
            self.database = database
            detail = nil
            keys.databaseChanged()
            await databaseMenuOpened()
        } catch {
            destination = .alert(.failure(error))
        }
    }

    public func databaseMenuOpened() async {
        guard let info = try? await session.run(Command("INFO", "keyspace")).string else { return }
        databases = ServerInfo(info: info, usesRESP3: true).keyspace
    }

    private func keySelected(_ key: Bytes?) {
        guard let key else {
            detail = nil
            return
        }
        let detail = withDependencies(from: self) {
            KeyDetailModel(key: key, hint: keys.type(of: key), session: session)
        }
        self.detail = detail
        tab = .values
    }

    public func newKeyButtonTapped() {
        destination = .keyForm(KeyForm(purpose: .create))
    }

    public func renameButtonTapped(_ key: Bytes) {
        destination = .keyForm(KeyForm(purpose: .rename(key)))
    }

    public func duplicateButtonTapped(_ key: Bytes) {
        destination = .keyForm(KeyForm(purpose: .duplicate(key)))
    }

    public func copyButtonTapped(_ key: Bytes) {
        pasteboard.copy(String(decoding: key, as: UTF8.self))
    }

    public func deleteButtonTapped(_ keys: [Bytes], folder: Bytes? = nil) {
        guard !keys.isEmpty else { return }
        destination = .alert(.deleteKeys(keys, folder: folder))
    }

    public func keyFormSubmitted(_ form: KeyForm) async {
        destination = nil
        let name = Bytes(form.name.utf8)
        do {
            switch form.purpose {
            case .create:
                try await session.create(name, type: form.type)
                await keys.keyCreated(name, type: form.type)
            case let .rename(key):
                let type = keys.type(of: key)
                try await session.rename(key, to: name)
                await keys.keysDeleted([key])
                await keys.keyCreated(name, type: type)
            case let .duplicate(key):
                try await session.duplicate(key, to: name)
                await keys.keyCreated(name, type: keys.type(of: key))
            }
        } catch {
            destination = .alert(.failure(error))
        }
    }

    public func alertButtonTapped(_ action: AlertAction?) async {
        guard case let .deleteKeys(deleted) = action else { return }
        do {
            try await session.delete(deleted)
            if let detail, deleted.contains(detail.key) { self.detail = nil }
            await keys.keysDeleted(deleted)
        } catch {
            destination = .alert(.failure(error))
            keys.refreshButtonTapped()
        }
    }

    public func savePatternButtonTapped() {
        let query = keys.query
        guard !query.isEmpty, !profile.patterns.contains(where: { $0.query == query }) else { return }
        profile.patterns.append(SavedPattern(id: SavedPattern.ID(uuid()), query: query))
        savePatterns()
    }

    public func patternSelected(_ pattern: SavedPattern) {
        keys.query = pattern.query
    }

    public func deletePatternButtonTapped(_ pattern: SavedPattern) {
        profile.patterns.remove(id: pattern.id)
        savePatterns()
    }

    private func savePatterns() {
        $profiles.withLock { $0[id: profile.id]?.patterns = profile.patterns }
    }
}

extension AlertState where Action == BrowserModel.AlertAction {
    static func failure(_ error: any Error) -> Self {
        AlertState { TextState("Medis couldn’t do that") } message: { TextState(error.localizedDescription) }
    }

    static func deleteKeys(_ keys: [Bytes], folder: Bytes?) -> Self {
        AlertState {
            if keys.count == 1 {
                TextState("Delete “\(String(decoding: keys[0].prefix(80), as: UTF8.self))”?")
            } else {
                TextState("Delete \(keys.count.formatted()) keys?")
            }
        } actions: {
            ButtonState(role: .destructive, action: .deleteKeys(keys)) { TextState("Delete") }
            ButtonState(role: .cancel) { TextState("Cancel") }
        } message: {
            if let folder {
                TextState("This deletes every loaded key that starts with “\(String(decoding: folder, as: UTF8.self))”. You can’t undo this.")
            } else {
                TextState("You can’t undo this.")
            }
        }
    }
}
