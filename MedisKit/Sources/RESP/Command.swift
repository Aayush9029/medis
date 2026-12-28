public typealias Bytes = [UInt8]

public struct Command: Sendable, Hashable {
    public enum Argument: Sendable, Hashable {
        case text(String)
        case bytes(Bytes)
    }

    public var arguments: [Argument]

    public init(_ arguments: [Argument]) {
        self.arguments = arguments
    }

    public init(_ name: String, _ arguments: Argument...) {
        self.arguments = [.text(name)] + arguments
    }

    public init(_ name: String, arguments: [Argument]) {
        self.arguments = [.text(name)] + arguments
    }

    /// The uppercase command name.
    public var name: String { arguments.first?.string.uppercased() ?? "" }

    /// The uppercase second argument, which is the subcommand of a container command.
    public var subcommand: String? { arguments.dropFirst().first?.string.uppercased() }

    public func encode(into buffer: inout Bytes) {
        Self.appendHeader(UInt8(ascii: "*"), arguments.count, to: &buffer)
        for argument in arguments {
            switch argument {
            case let .text(text):
                var text = text
                text.withUTF8 { utf8 in
                    Self.appendHeader(UInt8(ascii: "$"), utf8.count, to: &buffer)
                    buffer.append(contentsOf: utf8)
                }
            case let .bytes(bytes):
                Self.appendHeader(UInt8(ascii: "$"), bytes.count, to: &buffer)
                buffer.append(contentsOf: bytes)
            }
            buffer.append(UInt8(ascii: "\r"))
            buffer.append(UInt8(ascii: "\n"))
        }
    }

    @inline(__always)
    private static func appendHeader(_ marker: UInt8, _ value: Int, to buffer: inout Bytes) {
        buffer.append(marker)
        if value < 10 {
            buffer.append(UInt8(ascii: "0") + UInt8(value))
        } else {
            var divisor = 10
            while value / divisor >= 10 { divisor *= 10 }
            while divisor > 0 {
                buffer.append(UInt8(ascii: "0") + UInt8(value / divisor % 10))
                divisor /= 10
            }
        }
        buffer.append(UInt8(ascii: "\r"))
        buffer.append(UInt8(ascii: "\n"))
    }
}

public extension Command.Argument {
    var string: String {
        switch self {
        case let .text(text): text
        case let .bytes(bytes): String(decoding: bytes, as: UTF8.self)
        }
    }

    static func int(_ value: Int) -> Self { .text(String(value)) }
}

extension Command.Argument: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = .text(value) }
}

extension Command.Argument: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: Int) { self = .text(String(value)) }
}
