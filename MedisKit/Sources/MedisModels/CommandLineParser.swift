import Foundation
import RESP

/// Splits console input with the quoting rules of `redis-cli`.
public enum CommandLineParser {
    public enum Failure: Error, Equatable, LocalizedError {
        case unbalancedQuotes
        public var errorDescription: String? { "A quote isn’t closed." }
    }

    public static func parse(_ line: String) throws(Failure) -> Command? {
        let input = Array(line.utf8)
        var arguments: [Command.Argument] = []
        var index = 0
        while true {
            while index < input.count, input[index] <= 0x20 { index += 1 }
            guard index < input.count else { break }
            var token = Bytes()
            var quote: UInt8?
            while index < input.count {
                let byte = input[index]
                if let active = quote {
                    if byte == active {
                        quote = nil
                        guard index + 1 == input.count || input[index + 1] <= 0x20 else { throw .unbalancedQuotes }
                    } else if byte == UInt8(ascii: "\\"), index + 1 < input.count {
                        index = escape(input, index, isDouble: active == UInt8(ascii: "\""), into: &token)
                        continue
                    } else {
                        token.append(byte)
                    }
                } else if byte <= 0x20 {
                    break
                } else if byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") {
                    quote = byte
                } else {
                    token.append(byte)
                }
                index += 1
            }
            guard quote == nil else { throw .unbalancedQuotes }
            arguments.append(.bytes(token))
        }
        return arguments.isEmpty ? nil : Command(arguments)
    }

    private static func escape(_ input: Bytes, _ index: Int, isDouble: Bool, into token: inout Bytes) -> Int {
        let next = input[index + 1]
        guard isDouble else {
            if next == UInt8(ascii: "'") {
                token.append(next)
                return index + 2
            }
            token.append(UInt8(ascii: "\\"))
            return index + 1
        }
        if next == UInt8(ascii: "x"), index + 3 < input.count,
           let value = UInt8(String(decoding: input[index + 2 ... index + 3], as: UTF8.self), radix: 16) {
            token.append(value)
            return index + 4
        }
        let escaped: UInt8 = switch next {
        case UInt8(ascii: "n"): 0x0A
        case UInt8(ascii: "r"): 0x0D
        case UInt8(ascii: "t"): 0x09
        case UInt8(ascii: "b"): 0x08
        case UInt8(ascii: "a"): 0x07
        default: next
        }
        token.append(escaped)
        return index + 2
    }
}
