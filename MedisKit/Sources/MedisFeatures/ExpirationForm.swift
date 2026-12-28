public struct ExpirationForm: Equatable, Identifiable {
    public enum Unit: Int, CaseIterable, Identifiable {
        case seconds = 1000
        case minutes = 60000
        case hours = 3_600_000
        case days = 86_400_000

        public var id: Self { self }

        public var title: String {
            switch self {
            case .seconds: "Seconds"
            case .minutes: "Minutes"
            case .hours: "Hours"
            case .days: "Days"
            }
        }
    }

    public let id = 0
    public var expires: Bool
    public var amount: Double
    public var unit: Unit

    public init(milliseconds: Int?) {
        expires = milliseconds != nil
        let value = milliseconds ?? 3_600_000
        unit = Unit.allCases.last { value >= $0.rawValue } ?? .seconds
        amount = (Double(value) / Double(unit.rawValue) * 100).rounded() / 100
    }

    public var milliseconds: Int? { expires ? Int(amount * Double(unit.rawValue)) : nil }
    public var canSubmit: Bool { !expires || (amount > 0 && amount * Double(unit.rawValue) < 9e15) }
}
