import Dependencies
import Foundation
import MedisModels
import Observation
import RedisClient
import RESP

@Observable
public final class ChannelsModel {
    public struct Message: Equatable, Identifiable, Sendable {
        public let id: Int
        public let date: Date
        public let channel: String
        public let text: String
    }

    public struct Subscription: Hashable, Sendable {
        public var channels: [String]
        public var patterns: [String]
    }

    public var channelText = "*"
    public var publishChannel = ""
    public var publishText = ""
    /// The view keeps a task alive for this value, so a change replaces the subscription.
    public private(set) var subscription: Subscription?
    public private(set) var messages: [Message] = []
    public private(set) var failure: String?
    public private(set) var receivers: Int?

    @ObservationIgnored private var nextID = 0
    @ObservationIgnored let session: RedisSession
    @ObservationIgnored @Dependency(\.date.now) private var now

    public init(session: RedisSession) {
        self.session = session
    }

    public var canPublish: Bool { !session.isReadOnly && !publishChannel.isEmpty }
    public var isReadOnly: Bool { session.isReadOnly }

    public func subscribeButtonTapped() {
        guard subscription == nil else {
            subscription = nil
            return
        }
        let names = channelText.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        guard !names.isEmpty else { return }
        failure = nil
        let isPattern: (String) -> Bool = { $0.contains(where: { "*?[".contains($0) }) }
        subscription = Subscription(channels: names.filter { !isPattern($0) }, patterns: names.filter(isPattern))
    }

    public func listen() async {
        guard let subscription else { return }
        do {
            for try await message in session.subscribe(subscription.channels, subscription.patterns) {
                messages.append(Message(id: nextID, date: now, channel: message.channel, text: String(decoding: message.payload.prefix(4096), as: UTF8.self)))
                nextID += 1
                if messages.count > 5000 { messages.removeFirst(messages.count - 4000) }
            }
        } catch {
            guard !Task.isCancelled else { return }
            failure = error.localizedDescription
            self.subscription = nil
        }
    }

    public func clearButtonTapped() {
        messages.removeAll()
    }

    public func publishButtonTapped() async {
        guard canPublish else { return }
        do {
            receivers = try await session.run(Command("PUBLISH", .text(publishChannel), .text(publishText))).int
            publishText = ""
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }
}
