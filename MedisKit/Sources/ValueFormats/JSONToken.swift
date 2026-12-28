/// A colored part of one line of JSON.
public struct JSONToken: Equatable, Sendable {
    public enum Kind: Sendable {
        case key
        case string
        case number
        case literal
    }

    public let kind: Kind
    public let range: Range<Int>

    /// Tokenizes one line of UTF-16 text. JSON strings can’t contain line breaks, so each line stands alone.
    public static func tokens(in line: some BidirectionalCollection<UInt16>, limit: Int = 20000) -> [JSONToken] {
        let text = Array(line.prefix(limit))
        var tokens: [JSONToken] = []
        var index = 0
        while index < text.count {
            let unit = text[index]
            switch unit {
            case 0x22:
                let start = index
                index += 1
                while index < text.count, text[index] != 0x22 { index += text[index] == 0x5C ? 2 : 1 }
                index = min(index + 1, text.count)
                var next = index
                while next < text.count, text[next] == 0x20 { next += 1 }
                let isKey = next < text.count && text[next] == 0x3A
                tokens.append(JSONToken(kind: isKey ? .key : .string, range: start ..< index))
            case 0x2D, 0x30 ... 0x39:
                let start = index
                while index < text.count, isNumberPart(text[index]) { index += 1 }
                tokens.append(JSONToken(kind: .number, range: start ..< index))
            case 0x61 ... 0x7A:
                let start = index
                while index < text.count, 0x61 ... 0x7A ~= text[index] { index += 1 }
                tokens.append(JSONToken(kind: .literal, range: start ..< index))
            default:
                index += 1
            }
        }
        return tokens
    }

    private static func isNumberPart(_ unit: UInt16) -> Bool {
        0x30 ... 0x39 ~= unit || unit == 0x2D || unit == 0x2B || unit == 0x2E || unit == 0x45 || unit == 0x65
    }
}
