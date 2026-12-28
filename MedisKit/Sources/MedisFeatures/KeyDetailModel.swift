import CasePaths
import Dependencies
import Foundation
import MedisModels
import Observation
import RESP
import Sharing
import SwiftNavigation

@Observable
public final class KeyDetailModel: Identifiable {
    @CasePathable
    @dynamicMemberLookup
    public enum Phase: Equatable {
        case loading
        case document
        case members
        case unavailable(String)
        case failed(String)
    }

    @CasePathable
    public enum Destination: Equatable {
        case alert(AlertState<AlertAction>)
        case memberForm(MemberForm)
        case expiration(ExpirationForm)
    }

    public enum AlertAction: Equatable {
        case deleteMember(Member)
        case overwrite
        case reload
    }

    public let key: Bytes
    public private(set) var phase = Phase.loading
    public private(set) var summary: KeySummary?
    public private(set) var summaryDate = Date.distantPast
    public private(set) var members: [Member] = []
    /// Counts changes to `members`, so the table can compare one number.
    public private(set) var membersRevision = 0
    public private(set) var nextPage: MemberPage.Cursor?
    public private(set) var selectedMember: Member?
    public private(set) var isTruncated = false
    public private(set) var hasRemoteChange = false
    public private(set) var isSaving = false
    /// The element whose neighbors fill the table, for vector sets.
    public private(set) var similarityOrigin: Bytes?
    public private(set) var isNewestFirst = true
    public var destination: Destination?
    public let editor = ValueEditorModel()

    @ObservationIgnored private var isLoadingPage = false
    @ObservationIgnored private var hint: KeyType?
    @ObservationIgnored let session: RedisSession
    @ObservationIgnored @Shared(.updatesLive) private var updatesLive
    @ObservationIgnored @Dependency(\.date.now) private var now

    @ObservationIgnored public var onMissing: () -> Void = {}

    public init(key: Bytes, hint: KeyType?, session: RedisSession) {
        self.key = key
        self.hint = hint
        self.session = session
    }

    public var name: String { String(decoding: key, as: UTF8.self) }
    public var isReadOnly: Bool { session.isReadOnly }
    public var canSave: Bool { editor.isDirty && editor.canEdit && !isSaving }

    public func task() async {
        await load()
    }

    public func reloadButtonTapped() async {
        await load(readsAll: !isTruncated && phase == .document)
    }

    public func loadAllButtonTapped() async {
        await load(readsAll: true)
    }

    public func orderButtonTapped() async {
        isNewestFirst.toggle()
        await load()
    }

    /// The server says that this key changed. Unsaved text stays until the person decides.
    func remoteChangeReceived() async {
        guard !isSaving else { return }
        if editor.isDirty {
            hasRemoteChange = true
        } else {
            await load(readsAll: !isTruncated && phase == .document)
        }
    }

    private func load(readsAll: Bool = false) async {
        do {
            let opened = try await session.open(
                key,
                hint: summary?.type ?? hint,
                isNewestFirst: isNewestFirst,
                readsAll: readsAll,
                isWatched: updatesLive
            )
            guard !Task.isCancelled else { return }
            summary = opened.summary
            summaryDate = now
            hasRemoteChange = false
            similarityOrigin = nil
            switch opened.content {
            case let .document(bytes, isTruncated):
                self.isTruncated = isTruncated
                if phase != .document || bytes != editor.original {
                    await editor.show(bytes, isReadOnly: isReadOnly || isTruncated)
                }
                phase = .document
            case let .members(page):
                let previous = selectedMember
                members = page.members
                nextPage = page.next
                membersRevision += 1
                phase = .members
                await memberSelected(members.first { $0.name == previous?.name } ?? members.first)
            case let .unavailable(reason):
                phase = .unavailable(reason)
                if opened.summary.type == .missing { onMissing() }
            }
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    public func rowsAppeared(_ range: Range<Int>) async {
        guard range.upperBound + 200 >= members.count else { return }
        await loadNextPage()
    }

    private func loadNextPage() async {
        guard let nextPage, !isLoadingPage, similarityOrigin == nil, let type = summary?.type else { return }
        isLoadingPage = true
        defer { isLoadingPage = false }
        let revision = membersRevision
        do {
            let page = try await session.members(of: key, type, after: nextPage, firstRow: members.count, isNewestFirst: isNewestFirst)
            guard revision == membersRevision else { return }
            members.append(contentsOf: page.members)
            self.nextPage = page.next
            membersRevision += 1
        } catch {
            self.nextPage = nil
            destination = .alert(.failure(error))
        }
    }

    public func memberSelected(_ member: Member?) async {
        guard member != selectedMember || member == nil else { return }
        selectedMember = member
        let isEditable = summary?.type.canEditMembers == true && !isReadOnly
        await editor.show(member?.content ?? [], isReadOnly: member == nil || !isEditable)
    }

    public func findSimilarButtonTapped(_ member: Member) async {
        do {
            members = try await session.similar(to: member.name, in: key)
            similarityOrigin = member.name
            nextPage = nil
            membersRevision += 1
        } catch {
            destination = .alert(.failure(error))
        }
    }

    public func saveButtonTapped() async {
        await save(ignoresConflict: false)
    }

    private func save(ignoresConflict: Bool) async {
        guard canSave, let type = summary?.type else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let bytes = try editor.encoded()
            if type.isDocument {
                try await session.save(bytes, to: key, type: type, expected: ignoresConflict ? nil : editor.original)
                editor.saved(bytes)
                await load(readsAll: true)
            } else if let member = selectedMember {
                try await session.save(bytes, to: member, of: key, type: type)
                editor.saved(bytes)
                if member.value == nil { selectedMember?.name = bytes } else { selectedMember?.value = bytes }
                await load()
            }
        } catch EditError.conflict {
            destination = .alert(.conflict(canOverwrite: type.isDocument))
        } catch {
            destination = .alert(.failure(error))
        }
    }

    public func addButtonTapped() {
        guard let type = summary?.type else { return }
        destination = .memberForm(MemberForm(type: type, purpose: .add))
    }

    public func renameButtonTapped(_ member: Member) {
        guard let type = summary?.type else { return }
        destination = .memberForm(MemberForm(type: type, purpose: .rename(member), name: String(decoding: member.name, as: UTF8.self)))
    }

    public func scoreButtonTapped(_ member: Member) {
        guard let type = summary?.type else { return }
        destination = .memberForm(MemberForm(type: type, purpose: .score(member), value: Reply.format(member.score ?? 0)))
    }

    public func memberFormSubmitted(_ form: MemberForm) async {
        destination = nil
        await perform {
            let name = Bytes(form.name.utf8)
            switch form.purpose {
            case .add: try await session.add(name: name, value: Bytes(form.value.utf8), to: key, type: form.type)
            case let .rename(member): try await session.rename(member, to: name, of: key, type: form.type)
            case let .score(member): try await session.setScore(Double(form.value) ?? 0, of: member, in: key)
            }
        }
    }

    public func deleteMemberButtonTapped(_ member: Member) {
        destination = .alert(.deleteMember(member))
    }

    public func expirationButtonTapped() {
        guard let summary else { return }
        destination = .expiration(ExpirationForm(milliseconds: summary.expiration))
    }

    public func expirationFormSubmitted(_ form: ExpirationForm) async {
        destination = nil
        await perform { try await session.expire(key, after: form.milliseconds) }
    }

    public func alertButtonTapped(_ action: AlertAction?) async {
        switch action {
        case let .deleteMember(member):
            guard let type = summary?.type else { return }
            await perform { try await session.delete(member, from: key, type: type) }
        case .overwrite:
            await save(ignoresConflict: true)
        case .reload:
            editor.revertButtonTapped()
            await load()
        case nil:
            break
        }
    }

    private func perform(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            await load(readsAll: !isTruncated && phase == .document)
        } catch {
            destination = .alert(.failure(error))
        }
    }
}

extension AlertState where Action == KeyDetailModel.AlertAction {
    static func failure(_ error: any Error) -> Self {
        AlertState { TextState("The change wasn’t made") } message: { TextState(error.localizedDescription) }
    }

    static func conflict(canOverwrite: Bool) -> Self {
        AlertState {
            TextState("This value changed on the server")
        } actions: {
            if canOverwrite { ButtonState(role: .destructive, action: .overwrite) { TextState("Overwrite") } }
            ButtonState(action: .reload) { TextState("Reload") }
            ButtonState(role: .cancel) { TextState("Keep Editing") }
        } message: {
            TextState("Reloading discards your edits.")
        }
    }

    static func deleteMember(_ member: Member) -> Self {
        AlertState {
            TextState("Delete “\(String(decoding: member.name.prefix(80), as: UTF8.self))”?")
        } actions: {
            ButtonState(role: .destructive, action: .deleteMember(member)) { TextState("Delete") }
            ButtonState(role: .cancel) { TextState("Cancel") }
        } message: {
            TextState("You can’t undo this.")
        }
    }
}
