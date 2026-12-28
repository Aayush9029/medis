import MedisModels

public struct MemberForm: Equatable, Identifiable {
    public enum Purpose: Equatable {
        case add
        case rename(Member)
        case score(Member)
    }

    public let type: KeyType
    public let purpose: Purpose
    public var name: String
    public var value: String

    public init(type: KeyType, purpose: Purpose, name: String = "", value: String = "") {
        self.type = type
        self.purpose = purpose
        self.name = name
        self.value = value
    }

    public var id: String { type.serverName }

    public var title: String {
        switch purpose {
        case .add: type == .list ? "Add Item" : type == .hash ? "Add Field" : type == .stream ? "Add Entry" : type == .timeSeries ? "Add Sample" : "Add Member"
        case .rename: type == .hash ? "Rename Field" : "Edit Member"
        case .score: "Edit Score"
        }
    }

    public var nameLabel: String? {
        switch (purpose, type) {
        case (.score, _), (.add, .list): nil
        case (_, .hash), (_, .stream): "Field"
        case (_, .array): "Index"
        case (_, .timeSeries): "Timestamp"
        default: "Member"
        }
    }

    public var valueLabel: String? {
        switch (purpose, type) {
        case (.rename, _), (.add, .set): nil
        case (.score, _), (.add, .sortedSet): "Score"
        default: "Value"
        }
    }

    public var canSubmit: Bool {
        switch (purpose, type) {
        case (.score, _): Double(value) != nil
        case (.rename, _): !name.isEmpty
        case (.add, .sortedSet): !name.isEmpty && Double(value) != nil
        case (.add, .timeSeries): Double(value) != nil
        case (.add, .list), (.add, .array): true
        case (.add, _): !name.isEmpty
        }
    }
}
