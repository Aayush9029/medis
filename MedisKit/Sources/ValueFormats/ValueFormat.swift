import Foundation

public enum ValueFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case text
    case json
    case messagePack
    case compressed
    case hex

    public var id: Self { self }

    public var title: String {
        switch self {
        case .text: "Text"
        case .json: "JSON"
        case .messagePack: "MessagePack"
        case .compressed: "Compressed"
        case .hex: "Hex"
        }
    }

    public static func detect(_ bytes: [UInt8]) -> ValueFormat {
        guard let first = bytes.first else { return .text }
        if JSONText.looksLikeContainer(bytes), (try? JSONText.minified(bytes)) != nil { return .json }
        if Inflater.isCompressed(bytes), Inflater.inflate(bytes) != nil { return .compressed }
        // Only containers count, because any single byte below 0x80 is also valid MessagePack.
        if 0x80 ... 0x9F ~= first || 0xDC ... 0xDF ~= first, (try? MessagePack.decode(bytes)) != nil { return .messagePack }
        return String(validating: bytes, as: UTF8.self) == nil ? .hex : .text
    }
}

public struct RenderedValue: Equatable, Sendable {
    public var text: String
    public var format: ValueFormat
    public var isJSON: Bool
    /// False when the text can’t be converted back to the same bytes.
    public var isEditable: Bool

    public init(text: String, format: ValueFormat, isJSON: Bool = false, isEditable: Bool = true) {
        self.text = text
        self.format = format
        self.isJSON = isJSON
        self.isEditable = isEditable
    }

    public init(_ bytes: [UInt8], as format: ValueFormat) {
        switch format {
        case .text:
            let text = String(validating: bytes, as: UTF8.self)
            self.init(text: text ?? String(decoding: bytes, as: UTF8.self), format: .text, isEditable: text != nil)
        case .json:
            if let pretty = try? JSONText.pretty(bytes) {
                self.init(text: String(decoding: pretty, as: UTF8.self), format: .json, isJSON: true)
            } else {
                self.init(bytes, as: .text)
                self.format = .json
            }
        case .messagePack:
            if let decoded = try? MessagePack.decode(bytes), let pretty = try? JSONText.pretty(decoded.json) {
                self.init(text: String(decoding: pretty, as: UTF8.self), format: .messagePack, isJSON: true, isEditable: decoded.isLossless)
            } else {
                self.init(text: "This value isn’t MessagePack.", format: .messagePack, isEditable: false)
            }
        case .compressed:
            if let inflated = Inflater.inflate(bytes) {
                let inner = RenderedValue(inflated, as: ValueFormat.detect(inflated))
                self.init(text: inner.text, format: .compressed, isJSON: inner.isJSON, isEditable: false)
            } else {
                self.init(text: "This value isn’t gzip or zlib data.", format: .compressed, isEditable: false)
            }
        case .hex:
            self.init(text: HexDump.text(bytes), format: .hex, isEditable: false)
        }
    }

    /// Converts edited text back to the bytes to store.
    public static func encode(_ text: String, as format: ValueFormat, minifiesJSON: Bool) throws -> [UInt8] {
        let bytes = Array(text.utf8)
        switch format {
        case .text: return bytes
        case .json: return try minifiesJSON ? JSONText.minified(bytes) : { _ = try JSONText.minified(bytes); return bytes }()
        case .messagePack: return try MessagePack.encode(json: bytes)
        case .compressed, .hex: throw CocoaError(.fileWriteNoPermission)
        }
    }
}
