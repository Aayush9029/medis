import Foundation

public enum MessagePack {
    public struct Decoded: Equatable, Sendable {
        public var json: [UInt8]
        /// False when the value has binary data, extensions or keys that JSON can’t hold.
        public var isLossless: Bool
    }

    public enum Failure: Error, Equatable, LocalizedError {
        case truncated
        case invalid
        case unsupportedNumber(String)

        public var errorDescription: String? {
            switch self {
            case .truncated, .invalid: "This isn’t valid MessagePack."
            case let .unsupportedNumber(text): "MessagePack can’t store the number \(text)."
            }
        }
    }

    public static func decode(_ input: [UInt8]) throws(Failure) -> Decoded {
        var reader = Reader(bytes: input)
        try reader.value(level: 0)
        guard reader.position == input.count else { throw .invalid }
        return Decoded(json: reader.output, isLossless: reader.isLossless)
    }

    /// Encodes with the smallest format for each value.
    public static func encode(json: [UInt8]) throws -> [UInt8] {
        _ = try JSONText.minified(json)
        var writer = Writer(bytes: json)
        try writer.value()
        return writer.output
    }

    private struct Reader {
        let bytes: [UInt8]
        var position = 0
        var output: [UInt8] = []
        var isLossless = true

        init(bytes: [UInt8]) { self.bytes = bytes }

        mutating func value(level: Int, isKey: Bool = false) throws(Failure) {
            guard level < 128 else { throw .invalid }
            let marker = try byte()
            if isKey, !isString(marker) {
                isLossless = false
                var nested = Reader(bytes: bytes)
                nested.position = position - 1
                try nested.value(level: level + 1)
                position = nested.position
                text(nested.output)
                return
            }
            switch marker {
            case 0x00 ... 0x7F: append(String(marker))
            case 0x80 ... 0x8F: try map(Int(marker & 0x0F), level)
            case 0x90 ... 0x9F: try array(Int(marker & 0x0F), level)
            case 0xA0 ... 0xBF: try string(Int(marker & 0x1F))
            case 0xC0: append("null")
            case 0xC2: append("false")
            case 0xC3: append("true")
            case 0xC4: try binary(Int(integer(1)))
            case 0xC5: try binary(Int(integer(2)))
            case 0xC6: try binary(Int(integer(4)))
            case 0xC7: try ext(Int(integer(1)))
            case 0xC8: try ext(Int(integer(2)))
            case 0xC9: try ext(Int(integer(4)))
            case 0xCA:
                isLossless = false
                try double(Double(Float(bitPattern: UInt32(integer(4)))))
            case 0xCB: try double(Double(bitPattern: integer(8)))
            case 0xCC: try append(String(integer(1)))
            case 0xCD: try append(String(integer(2)))
            case 0xCE: try append(String(integer(4)))
            case 0xCF: try append(String(integer(8)))
            case 0xD0: try append(String(Int8(truncatingIfNeeded: integer(1))))
            case 0xD1: try append(String(Int16(truncatingIfNeeded: integer(2))))
            case 0xD2: try append(String(Int32(truncatingIfNeeded: integer(4))))
            case 0xD3: try append(String(Int64(truncatingIfNeeded: integer(8))))
            case 0xD4: try ext(1)
            case 0xD5: try ext(2)
            case 0xD6: try ext(4)
            case 0xD7: try ext(8)
            case 0xD8: try ext(16)
            case 0xD9: try string(Int(integer(1)))
            case 0xDA: try string(Int(integer(2)))
            case 0xDB: try string(Int(integer(4)))
            case 0xDC: try array(Int(integer(2)), level)
            case 0xDD: try array(Int(integer(4)), level)
            case 0xDE: try map(Int(integer(2)), level)
            case 0xDF: try map(Int(integer(4)), level)
            case 0xE0 ... 0xFF: append(String(Int8(bitPattern: marker)))
            default: throw .invalid
            }
        }

        private func isString(_ marker: UInt8) -> Bool { 0xA0 ... 0xBF ~= marker || 0xD9 ... 0xDB ~= marker }

        private mutating func byte() throws(Failure) -> UInt8 {
            guard position < bytes.count else { throw .truncated }
            defer { position += 1 }
            return bytes[position]
        }

        private mutating func integer(_ size: Int) throws(Failure) -> UInt64 {
            guard position + size <= bytes.count else { throw .truncated }
            var value: UInt64 = 0
            for _ in 0 ..< size {
                value = value << 8 | UInt64(bytes[position])
                position += 1
            }
            return value
        }

        private mutating func take(_ count: Int) throws(Failure) -> ArraySlice<UInt8> {
            guard position + count <= bytes.count else { throw .truncated }
            defer { position += count }
            return bytes[position ..< position + count]
        }

        private mutating func append(_ text: String) { output.append(contentsOf: text.utf8) }

        private mutating func double(_ value: Double) throws(Failure) {
            guard value.isFinite else {
                isLossless = false
                append("null")
                return
            }
            append("\(value)")
        }

        private mutating func string(_ count: Int) throws(Failure) {
            let slice = try take(count)
            if String(validating: slice, as: UTF8.self) == nil { isLossless = false }
            text(slice)
        }

        private mutating func text(_ slice: some Collection<UInt8>) {
            output.append(UInt8(ascii: "\""))
            for byte in String(decoding: slice, as: UTF8.self).utf8 {
                switch byte {
                case UInt8(ascii: "\""): append("\\\"")
                case UInt8(ascii: "\\"): append("\\\\")
                case 0x0A: append("\\n")
                case 0x0D: append("\\r")
                case 0x09: append("\\t")
                case 0x00 ..< 0x20: append("\\u" + String(format: "%04x", byte))
                default: output.append(byte)
                }
            }
            output.append(UInt8(ascii: "\""))
        }

        private mutating func binary(_ count: Int) throws(Failure) {
            isLossless = false
            let data = try Data(take(count))
            append("\"\(data.base64EncodedString())\"")
        }

        private mutating func ext(_ count: Int) throws(Failure) {
            _ = try byte()
            try binary(count)
        }

        private mutating func array(_ count: Int, _ level: Int) throws(Failure) {
            guard count <= bytes.count - position else { throw .truncated }
            output.append(UInt8(ascii: "["))
            for index in 0 ..< count {
                if index > 0 { output.append(UInt8(ascii: ",")) }
                try value(level: level + 1)
            }
            output.append(UInt8(ascii: "]"))
        }

        private mutating func map(_ count: Int, _ level: Int) throws(Failure) {
            guard count <= bytes.count - position else { throw .truncated }
            output.append(UInt8(ascii: "{"))
            for index in 0 ..< count {
                if index > 0 { output.append(UInt8(ascii: ",")) }
                try value(level: level + 1, isKey: true)
                output.append(UInt8(ascii: ":"))
                try value(level: level + 1)
            }
            output.append(UInt8(ascii: "}"))
        }
    }

    /// Reads JSON that `JSONText` already validated.
    private struct Writer {
        let bytes: [UInt8]
        var position = 0
        var output: [UInt8] = []

        init(bytes: [UInt8]) { self.bytes = bytes }

        private mutating func skipSpace() {
            while position < bytes.count, JSONText.isSpace(bytes[position]) { position += 1 }
        }

        mutating func value() throws {
            skipSpace()
            switch bytes[position] {
            case UInt8(ascii: "{"): try container(close: UInt8(ascii: "}"), fix: 0x80, wide: 0xDE)
            case UInt8(ascii: "["): try container(close: UInt8(ascii: "]"), fix: 0x90, wide: 0xDC)
            case UInt8(ascii: "\""): try string()
            case UInt8(ascii: "t"):
                output.append(0xC3)
                position += 4
            case UInt8(ascii: "f"):
                output.append(0xC2)
                position += 5
            case UInt8(ascii: "n"):
                output.append(0xC0)
                position += 4
            default: try number()
            }
        }

        private mutating func container(close: UInt8, fix: UInt8, wide: UInt8) throws {
            var body = Writer(bytes: bytes)
            body.position = position + 1
            var count = 0
            body.skipSpace()
            while bytes[body.position] != close {
                if fix == 0x80 {
                    body.skipSpace()
                    try body.string()
                    body.skipSpace()
                    body.position += 1
                }
                try body.value()
                count += 1
                body.skipSpace()
                if bytes[body.position] == UInt8(ascii: ",") { body.position += 1 }
                body.skipSpace()
            }
            position = body.position + 1
            if count < 16 {
                output.append(fix | UInt8(count))
            } else if count <= UInt16.max {
                output.append(wide)
                append(UInt64(count), size: 2)
            } else {
                output.append(wide + 1)
                append(UInt64(count), size: 4)
            }
            output.append(contentsOf: body.output)
        }

        private mutating func string() throws {
            let start = position
            position += 1
            while bytes[position] != UInt8(ascii: "\"") { position += bytes[position] == UInt8(ascii: "\\") ? 2 : 1 }
            position += 1
            let text = try JSONDecoder().decode(String.self, from: Data(bytes[start ..< position]))
            let utf8 = Array(text.utf8)
            switch utf8.count {
            case 0 ..< 32: output.append(0xA0 | UInt8(utf8.count))
            case 32 ..< 256:
                output.append(0xD9)
                append(UInt64(utf8.count), size: 1)
            case 256 ..< 65536:
                output.append(0xDA)
                append(UInt64(utf8.count), size: 2)
            default:
                output.append(0xDB)
                append(UInt64(utf8.count), size: 4)
            }
            output.append(contentsOf: utf8)
        }

        private mutating func number() throws {
            let start = position
            while position < bytes.count, "+-.eE0123456789".utf8.contains(bytes[position]) { position += 1 }
            let text = String(decoding: bytes[start ..< position], as: UTF8.self)
            if let value = Int64(text) {
                switch value {
                case 0 ... 127: output.append(UInt8(value))
                case -32 ..< 0: output.append(UInt8(bitPattern: Int8(value)))
                case 0 ... Int64(UInt8.max): wide(0xCC, UInt64(value), 1)
                case 0 ... Int64(UInt16.max): wide(0xCD, UInt64(value), 2)
                case 0 ... Int64(UInt32.max): wide(0xCE, UInt64(value), 4)
                case 0...: wide(0xCF, UInt64(value), 8)
                case Int64(Int8.min)...: wide(0xD0, UInt64(bitPattern: value), 1)
                case Int64(Int16.min)...: wide(0xD1, UInt64(bitPattern: value), 2)
                case Int64(Int32.min)...: wide(0xD2, UInt64(bitPattern: value), 4)
                default: wide(0xD3, UInt64(bitPattern: value), 8)
                }
            } else if let value = UInt64(text) {
                wide(0xCF, value, 8)
            } else if let value = Double(text), value.isFinite {
                wide(0xCB, value.bitPattern, 8)
            } else {
                throw Failure.unsupportedNumber(text)
            }
        }

        private mutating func wide(_ marker: UInt8, _ value: UInt64, _ size: Int) {
            output.append(marker)
            append(value, size: size)
        }

        private mutating func append(_ value: UInt64, size: Int) {
            for index in (0 ..< size).reversed() { output.append(UInt8(truncatingIfNeeded: value >> UInt64(index * 8))) }
        }
    }
}
