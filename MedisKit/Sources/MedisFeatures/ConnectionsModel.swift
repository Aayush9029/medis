import CasePaths
import Dependencies
import Foundation
import IdentifiedCollections
import IssueReporting
import MedisModels
import Observation
import Sharing
import SwiftNavigation
import Tagged

@Observable
public final class ConnectionsModel {
    @CasePathable
    @dynamicMemberLookup
    public enum Status: Equatable {
        case idle
        case connecting
        case failed(String)
    }

    @CasePathable
    public enum Destination: Equatable {
        case alert(AlertState<AlertAction>)
    }

    public enum AlertAction: Equatable {
        case deleteConfirmed(ServerProfile.ID)
    }

    public var destination: Destination?
    public private(set) var status = Status.idle
    public private(set) var selection: ServerProfile.ID?
    /// The form edits this copy. It is saved on connect, or when another connection is chosen.
    public var draft: ServerProfile
    public var secrets = ProfileSecrets()
    private var savedSecrets = ProfileSecrets()

    @ObservationIgnored @Shared(.profiles) public var profiles
    @ObservationIgnored @Shared(.startsReadOnly) private var startsReadOnly
    @ObservationIgnored @Dependency(\.redis) private var redis
    @ObservationIgnored @Dependency(\.secrets) private var keychain
    @ObservationIgnored @Dependency(\.uuid) private var uuid
    @ObservationIgnored @Dependency(\.pasteboard) private var pasteboard

    @ObservationIgnored public var onConnected: (ServerProfile, RedisSession) -> Void = unimplemented("ConnectionsModel.onConnected")

    public init(selection: ServerProfile.ID? = nil) {
        self.selection = selection
        draft = ServerProfile(id: ServerProfile.ID(UUID(0)))
    }

    public func task() {
        select(selection ?? profiles.first?.id)
    }

    public var isConnecting: Bool { status == .connecting }

    public func profileSelected(_ id: ServerProfile.ID?) {
        guard id != selection else { return }
        saveDraft()
        select(id)
    }

    public func addButtonTapped() {
        saveDraft()
        let profile = ServerProfile(id: ServerProfile.ID(uuid()), isReadOnly: startsReadOnly)
        $profiles.withLock { _ = $0.append(profile) }
        select(profile.id)
    }

    /// Creates a connection from a `redis://` address on the clipboard.
    public func pasteButtonTapped() {
        guard let text = pasteboard.string() else { return }
        var profile = ServerProfile(id: ServerProfile.ID(uuid()), isReadOnly: startsReadOnly)
        guard let secrets = profile.apply(url: text) else {
            status = .failed("The clipboard doesn’t have a redis:// or rediss:// address.")
            return
        }
        saveDraft()
        $profiles.withLock { _ = $0.append(profile) }
        withFailureStatus { try keychain.save(profile.id, secrets) }
        select(profile.id)
    }

    /// Splits a pasted address at once. A typed address waits for `connectButtonTapped`, because each prefix of it is also valid.
    public func hostChanged(from oldHost: String) {
        if draft.host.count > oldHost.count + 3 { splitAddress() }
    }

    private func splitAddress() {
        if draft.host.contains("://") {
            guard let secrets = draft.apply(url: draft.host) else { return }
            if !secrets.password.isEmpty { self.secrets.password = secrets.password }
        } else {
            let parts = draft.host.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty, let port = UInt16(parts[1]) else { return }
            draft.host = String(parts[0])
            draft.port = Int(port)
        }
    }

    public func duplicateButtonTapped(_ id: ServerProfile.ID) {
        saveDraft()
        guard var copy = profiles[id: id], let index = profiles.index(id: id) else { return }
        copy.id = ServerProfile.ID(uuid())
        copy.name = "\(copy.title) copy"
        let secrets = (try? keychain.load(id)) ?? ProfileSecrets()
        $profiles.withLock { _ = $0.insert(copy, at: index + 1) }
        withFailureStatus { try keychain.save(copy.id, secrets) }
        select(copy.id)
    }

    public func deleteButtonTapped(_ id: ServerProfile.ID) {
        guard let profile = profiles[id: id] else { return }
        destination = .alert(.deleteProfile(profile))
    }

    public func alertButtonTapped(_ action: AlertAction?) {
        guard case let .deleteConfirmed(id) = action else { return }
        $profiles.withLock { _ = $0.remove(id: id) }
        withFailureStatus { try keychain.delete(id) }
        if selection == id { select(profiles.first?.id) }
    }

    public func profilesMoved(from source: IndexSet, to destination: Int) {
        $profiles.withLock { $0.move(fromOffsets: source, toOffset: destination) }
    }

    public func saveButtonTapped() {
        saveDraft()
    }

    public func connectButtonTapped() async {
        splitAddress()
        guard !isConnecting else { return }
        saveDraft()
        status = .connecting
        let profile = draft
        do {
            let session = try await redis.connect(profile.configuration(secrets: secrets))
            guard selection == profile.id || selection == nil else {
                status = .idle
                await session.close()
                return
            }
            status = .idle
            onConnected(profile, session)
        } catch is CancellationError {
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private func select(_ id: ServerProfile.ID?) {
        selection = id
        if !isConnecting { status = .idle }
        draft = id.flatMap { profiles[id: $0] } ?? ServerProfile(id: ServerProfile.ID(UUID(0)))
        secrets = ProfileSecrets()
        if let id, profiles[id: id] != nil { withFailureStatus { secrets = try keychain.load(id) } }
        savedSecrets = secrets
    }

    private func saveDraft() {
        guard let selection, let saved = profiles[id: selection] else { return }
        if saved != draft { $profiles.withLock { $0[id: selection] = draft } }
        if secrets != savedSecrets {
            withFailureStatus {
                try keychain.save(selection, secrets)
                savedSecrets = secrets
            }
        }
    }

    private func withFailureStatus(_ operation: () throws -> Void) {
        do {
            try operation()
        } catch {
            status = .failed(error.localizedDescription)
        }
    }
}

extension AlertState where Action == ConnectionsModel.AlertAction {
    static func deleteProfile(_ profile: ServerProfile) -> Self {
        AlertState {
            TextState("Delete “\(profile.title)”?")
        } actions: {
            ButtonState(role: .destructive, action: .deleteConfirmed(profile.id)) { TextState("Delete") }
            ButtonState(role: .cancel) { TextState("Cancel") }
        } message: {
            TextState("This removes the saved connection and its password from this Mac. The server doesn’t change.")
        }
    }
}
