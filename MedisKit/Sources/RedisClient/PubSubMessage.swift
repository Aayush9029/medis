import RESP

public struct PubSubMessage: Sendable, Equatable {
    public var channel: String
    public var pattern: String?
    public var payload: Bytes

    public init(channel: String, pattern: String? = nil, payload: Bytes) {
        self.channel = channel
        self.pattern = pattern
        self.payload = payload
    }

    init?(_ push: Reply) {
        let parts = push.children
        switch parts.first?.string {
        case "message", "smessage":
            guard parts.count == 3 else { return nil }
            self.init(channel: parts[1].string ?? "", payload: parts[2].bytes ?? [])
        case "pmessage":
            guard parts.count == 4 else { return nil }
            self.init(channel: parts[2].string ?? "", pattern: parts[1].string, payload: parts[3].bytes ?? [])
        default:
            return nil
        }
    }
}
