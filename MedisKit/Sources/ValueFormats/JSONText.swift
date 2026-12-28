import Foundation

/// Formats JSON by copying bytes, so numbers, key order and escapes stay exactly as they were.
public enum JSONText {
    public struct Failure: Error, Equatable, LocalizedError {
        public let offset: Int
        public let reason: String

        public var errorDescription: String? { "This isn’t valid JSON: \(reason) at byte \(offset)." }
    }

    public static func pretty(_ input: [UInt8], indent: Int = 2) throws(Failure) -> [UInt8] {
        try write(input, indent: indent)
    }

    public static func minified(_ input: [UInt8]) throws(Failure) -> [UInt8] {
        try write(input, indent: nil)
    }

    /// True for objects and arrays only, because a bare number or word is better shown as text.
    public static func looksLikeContainer(_ input: [UInt8]) -> Bool {
        guard let first = input.first(where: { !isSpace($0) }), let last = input.last(where: { !isSpace($0) }) else { return false }
        return (first == UInt8(ascii: "{") && last == UInt8(ascii: "}")) || (first == UInt8(ascii: "[") && last == UInt8(ascii: "]"))
    }

    private static func write(_ input: [UInt8], indent: Int?) throws(Failure) -> [UInt8] {
        var writer = Writer(indent: indent)
        writer.output.reserveCapacity(indent == nil ? input.count : input.count * 2)
        let failure: Failure? = input.withUnsafeBufferPointer { buffer in
            var reader = Reader(bytes: buffer)
            do throws(Failure) {
                try reader.value(&writer, level: 0)
                reader.skipSpace()
                if reader.position < buffer.count { return reader.failure("unexpected text after the value") }
                return nil
            } catch {
                return error
            }
        }
        if let failure { throw failure }
        return writer.output
    }

    @inline(__always)
    static func isSpace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09
    }

    private struct Writer {
        let indent: Int?
        var output: [UInt8] = []

        mutating func newline(_ level: Int) {
            guard let indent else { return }
            output.append(0x0A)
            for _ in 0 ..< level * indent { output.append(0x20) }
        }
    }

    private struct Reader {
        let bytes: UnsafeBufferPointer<UInt8>
        var position = 0

        init(bytes: UnsafeBufferPointer<UInt8>) { self.bytes = bytes }

        func failure(_ reason: String) -> Failure { Failure(offset: position, reason: reason) }

        mutating func skipSpace() {
            while position < bytes.count, JSONText.isSpace(bytes[position]) { position += 1 }
        }

        mutating func value(_ writer: inout Writer, level: Int) throws(Failure) {
            skipSpace()
            guard position < bytes.count else { throw failure("the value is missing") }
            guard level < 128 else { throw failure("too many nested levels") }
            switch bytes[position] {
            case UInt8(ascii: "{"):
                try container(&writer, level: level, close: UInt8(ascii: "}"), hasKeys: true)
            case UInt8(ascii: "["):
                try container(&writer, level: level, close: UInt8(ascii: "]"), hasKeys: false)
            case UInt8(ascii: "\""):
                try string(&writer)
            case UInt8(ascii: "t"):
                try literal("true", &writer)
            case UInt8(ascii: "f"):
                try literal("false", &writer)
            case UInt8(ascii: "n"):
                try literal("null", &writer)
            default:
                try number(&writer)
            }
        }

        private mutating func container(_ writer: inout Writer, level: Int, close: UInt8, hasKeys: Bool) throws(Failure) {
            writer.output.append(bytes[position])
            position += 1
            skipSpace()
            if position < bytes.count, bytes[position] == close {
                writer.output.append(close)
                position += 1
                return
            }
            while true {
                writer.newline(level + 1)
                if hasKeys {
                    skipSpace()
                    guard position < bytes.count, bytes[position] == UInt8(ascii: "\"") else { throw failure("a key must be a string") }
                    try string(&writer)
                    skipSpace()
                    guard position < bytes.count, bytes[position] == UInt8(ascii: ":") else { throw failure("a colon is missing") }
                    position += 1
                    writer.output.append(UInt8(ascii: ":"))
                    if writer.indent != nil { writer.output.append(0x20) }
                }
                try value(&writer, level: level + 1)
                skipSpace()
                guard position < bytes.count else { throw failure("a bracket isn’t closed") }
                if bytes[position] == UInt8(ascii: ",") {
                    writer.output.append(UInt8(ascii: ","))
                    position += 1
                } else if bytes[position] == close {
                    position += 1
                    writer.newline(level)
                    writer.output.append(close)
                    return
                } else {
                    throw failure("a comma or bracket is missing")
                }
            }
        }

        private mutating func string(_ writer: inout Writer) throws(Failure) {
            let start = position
            position += 1
            while position < bytes.count {
                let byte = bytes[position]
                if byte == UInt8(ascii: "\"") {
                    position += 1
                    writer.output.append(contentsOf: bytes[start ..< position])
                    return
                }
                if byte < 0x20 { throw failure("a control character isn’t escaped") }
                if byte == UInt8(ascii: "\\") {
                    guard position + 1 < bytes.count else { break }
                    switch bytes[position + 1] {
                    case UInt8(ascii: "u"):
                        guard position + 5 < bytes.count, (2 ... 5).allSatisfy({ isHex(bytes[position + $0]) }) else {
                            throw failure("invalid unicode escape")
                        }
                        position += 6
                    case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"), UInt8(ascii: "b"), UInt8(ascii: "f"),
                         UInt8(ascii: "n"), UInt8(ascii: "r"), UInt8(ascii: "t"):
                        position += 2
                    default:
                        throw failure("invalid escape")
                    }
                } else {
                    position += 1
                }
            }
            throw failure("a string isn’t closed")
        }

        private func isHex(_ byte: UInt8) -> Bool {
            byte &- 0x30 < 10 || (byte | 0x20) &- 0x61 < 6
        }

        private mutating func literal(_ text: StaticString, _ writer: inout Writer) throws(Failure) {
            let expected = UnsafeBufferPointer(start: text.utf8Start, count: text.utf8CodeUnitCount)
            guard bytes.count - position >= expected.count, bytes[position ..< position + expected.count].elementsEqual(expected) else {
                throw failure("unknown word")
            }
            writer.output.append(contentsOf: expected)
            position += expected.count
        }

        private mutating func number(_ writer: inout Writer) throws(Failure) {
            let start = position
            func digit(_ index: Int) -> Bool { index < bytes.count && bytes[index] &- 0x30 < 10 }
            if bytes[position] == UInt8(ascii: "-") { position += 1 }
            guard digit(position) else { throw failure("unexpected character") }
            if bytes[position] == UInt8(ascii: "0") {
                position += 1
            } else {
                while digit(position) { position += 1 }
            }
            if position < bytes.count, bytes[position] == UInt8(ascii: ".") {
                position += 1
                guard digit(position) else { throw failure("invalid number") }
                while digit(position) { position += 1 }
            }
            if position < bytes.count, bytes[position] | 0x20 == UInt8(ascii: "e") {
                position += 1
                if position < bytes.count, bytes[position] == UInt8(ascii: "+") || bytes[position] == UInt8(ascii: "-") { position += 1 }
                guard digit(position) else { throw failure("invalid number") }
                while digit(position) { position += 1 }
            }
            writer.output.append(contentsOf: bytes[start ..< position])
        }
    }
}
