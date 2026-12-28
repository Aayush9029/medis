import CasePaths
import Foundation
import IdentifiedCollections
import MedisModels
import Observation
import RESP
import SwiftNavigation

@Observable
public final class ConfigurationModel {
    public struct Parameter: Equatable, Identifiable, Sendable {
        public let id: String
        public var value: String
    }

    public struct Edit: Equatable, Identifiable {
        public let id: String
        public var value: String
    }

    @CasePathable
    @dynamicMemberLookup
    public enum Phase: Equatable {
        case loading
        case loaded
        case unavailable(String)
    }

    @CasePathable
    public enum Destination: Equatable {
        case edit(Edit)
        case alert(AlertState<Never>)
    }

    public private(set) var phase = Phase.loading
    public private(set) var parameters: IdentifiedArrayOf<Parameter> = []
    public var query = ""
    public var destination: Destination?

    @ObservationIgnored let session: RedisSession

    public init(session: RedisSession) {
        self.session = session
    }

    public var isReadOnly: Bool { session.isReadOnly }

    public var visibleParameters: [Parameter] {
        query.isEmpty ? parameters.elements : parameters.filter { $0.id.localizedCaseInsensitiveContains(query) }
    }

    public func task() async {
        do {
            let reply = try await session.run(Command("CONFIG", "GET", "*"))
            parameters = IdentifiedArray(
                reply.pairs.map { Parameter(id: $0.key.string ?? "", value: $0.value.string ?? "") }.sorted { $0.id < $1.id },
                uniquingIDsWith: { $1 }
            )
            phase = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            phase = .unavailable(error.localizedDescription)
        }
    }

    public func editButtonTapped(_ parameter: Parameter) {
        guard !isReadOnly else { return }
        destination = .edit(Edit(id: parameter.id, value: parameter.value))
    }

    public func editSubmitted(_ edit: Edit) async {
        destination = nil
        await perform {
            _ = try await session.run(Command("CONFIG", "SET", .text(edit.id), .text(edit.value)))
            parameters[id: edit.id]?.value = edit.value
        }
    }

    /// Writes the running values to the file that the server starts from.
    public func rewriteButtonTapped() async {
        await perform { _ = try await session.run(Command("CONFIG", "REWRITE")) }
    }

    private func perform(_ operation: () async throws -> Void) async {
        do {
            try await operation()
        } catch {
            destination = .alert(AlertState { TextState("The setting wasn’t changed") } message: { TextState(error.localizedDescription) })
        }
    }
}
