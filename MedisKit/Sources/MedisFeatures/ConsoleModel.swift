import CasePaths
import Foundation
import IdentifiedCollections
import MedisModels
import Observation
import RedisClient
import RESP
import Sharing
import SwiftNavigation

@Observable
public final class ConsoleModel {
    public struct Entry: Equatable, Identifiable {
        public enum Result: Equatable {
            case running
            case success(String)
            case failure(String)
        }

        public let id: Int
        public let input: String
        public var result: Result
        public var duration: Duration?
    }

    public struct Completion: Equatable, Identifiable, Sendable {
        public let name: String
        public let summary: String
        public var id: String { name }
    }

    @CasePathable
    public enum Destination: Equatable {
        case alert(AlertState<AlertAction>)
    }

    public enum AlertAction: Equatable {
        case run(String)
    }

    public private(set) var entries: IdentifiedArrayOf<Entry> = []
    public private(set) var completions: [Completion] = []
    public var input = ""
    public var destination: Destination?

    @ObservationIgnored private var commands: [Completion] = []
    @ObservationIgnored private var history: [String] = []
    @ObservationIgnored private var historyPosition: Int?
    @ObservationIgnored private var nextID = 0
    @ObservationIgnored let session: RedisSession
    @ObservationIgnored @Shared(.confirmsDangerousCommands) private var confirmsDangerousCommands

    public init(session: RedisSession) {
        self.session = session
    }

    public func task() async {
        guard commands.isEmpty, let reply = try? await session.run(Command("COMMAND", "DOCS")) else { return }
        commands = await Self.completions(from: reply)
    }

    public func inputChanged() {
        let word = input.uppercased()
        guard !word.isEmpty, !word.hasSuffix(" ") else {
            completions = []
            return
        }
        completions = Array(commands.lazy.filter { $0.name.hasPrefix(word) && $0.name != word }.prefix(6))
    }

    public func completionSelected(_ completion: Completion) {
        input = completion.name + " "
        completions = []
    }

    public func tabPressed() {
        if let first = completions.first { completionSelected(first) }
    }

    public func upPressed() {
        guard !history.isEmpty else { return }
        historyPosition = max((historyPosition ?? history.count) - 1, 0)
        input = history[historyPosition!]
        completions = []
    }

    public func downPressed() {
        guard let position = historyPosition else { return }
        if position + 1 < history.count {
            historyPosition = position + 1
            input = history[position + 1]
        } else {
            historyPosition = nil
            input = ""
        }
        completions = []
    }

    public func clearButtonTapped() {
        entries.removeAll()
    }

    public func submitted() async {
        let line = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        input = ""
        completions = []
        historyPosition = nil
        if history.last != line { history.append(line) }
        if line.lowercased() == "clear" {
            entries.removeAll()
            return
        }
        if confirmsDangerousCommands, let command = try? CommandLineParser.parse(line), CommandPolicy.isDangerous(command),
           !session.isReadOnly || CommandPolicy.isReadOnly(command) {
            destination = .alert(.dangerous(command, line: line))
            return
        }
        await run(line)
    }

    public func alertButtonTapped(_ action: AlertAction?) async {
        guard case let .run(line) = action else { return }
        await run(line)
    }

    private func run(_ line: String) async {
        let id = nextID
        nextID += 1
        entries.append(Entry(id: id, input: line, result: .running))
        if entries.count > 500 { entries.removeFirst(entries.count - 500) }
        do {
            guard let command = try CommandLineParser.parse(line) else { return }
            guard !CommandPolicy.isUnsupported(command) else {
                entries[id: id]?.result = .failure("The console can’t run \(command.name), because it would block or change the shared connection.")
                return
            }
            let (reply, duration) = try await timedReply(to: command)
            entries[id: id]?.duration = duration
            let text = await Self.format(reply)
            entries[id: id]?.result = reply.error == nil ? .success(text) : .failure(text)
        } catch {
            entries[id: id]?.result = .failure(error.localizedDescription)
        }
    }

    private func timedReply(to command: Command) async throws -> (Reply, Duration) {
        let clock = ContinuousClock()
        let start = clock.now
        let reply = try await session.send([command], .interactive)[0]
        return (reply, start.duration(to: clock.now))
    }

    @concurrent
    private nonisolated static func format(_ reply: Reply) async -> String { ReplyText.format(reply) }

    @concurrent
    private nonisolated static func completions(from reply: Reply) async -> [Completion] {
        reply.pairs.map { Completion(name: ($0.key.string ?? "").uppercased(), summary: $0.value["summary"]?.string ?? "") }
            .filter { !$0.name.hasPrefix("_") }
            .sorted { $0.name < $1.name }
    }
}

extension AlertState where Action == ConsoleModel.AlertAction {
    static func dangerous(_ command: Command, line: String) -> Self {
        AlertState {
            TextState("Run \(command.name)?")
        } actions: {
            ButtonState(role: .destructive, action: .run(line)) { TextState("Run") }
            ButtonState(role: .cancel) { TextState("Cancel") }
        } message: {
            TextState("This command can block the server, delete data or change how it runs.")
        }
    }
}
