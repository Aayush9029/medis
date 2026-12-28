import Foundation
import Testing
import ValueFormats

@Suite struct ValueFormatTests {
    @Test func `formats JSON without changing numbers or escapes`() throws {
        let input = Array(#"{"b":1.0e+10,"a":[1,{}, []],"s":"\u00e9\"\/"}"#.utf8)
        let pretty = try JSONText.pretty(input)
        #expect(String(decoding: pretty, as: UTF8.self) == """
        {
          "b": 1.0e+10,
          "a": [
            1,
            {},
            []
          ],
          "s": "\\u00e9\\"\\/"
        }
        """)
        #expect(try JSONText.minified(pretty) == Array(#"{"b":1.0e+10,"a":[1,{},[]],"s":"\u00e9\"\/"}"#.utf8))
    }

    @Test(arguments: ["{", "[1,]", "{\"a\" 1}", "01", "[1] x", "\"\n\"", "{\"a\":tru}", "\"\\x\"", "-", ""])
    func `refuses invalid JSON`(_ text: String) {
        #expect(throws: JSONText.Failure.self) { try JSONText.minified(Array(text.utf8)) }
    }

    @Test func `stops at extreme nesting`() {
        #expect(throws: JSONText.Failure.self) { try JSONText.minified(Array(repeating: UInt8(ascii: "["), count: 100_000)) }
        #expect(throws: MessagePack.Failure.self) { try MessagePack.decode(Array(repeating: 0x91, count: 100_000)) }
    }

    @Test func `round-trips MessagePack`() throws {
        let long = String(repeating: "é", count: 200)
        let json = Array(#"{"a":[0,127,128,-1,-33,65536,-2147483649,18446744073709551615],"b":1.5,"c":null,"d":true,"e":"\#(long)"}"#.utf8)
        let packed = try MessagePack.encode(json: json)
        let decoded = try MessagePack.decode(packed)
        #expect(decoded.json == json)
        #expect(decoded.isLossless)
        #expect(ValueFormat.detect(packed) == .messagePack)
    }

    @Test(arguments: [[0x91], [0xDD, 0xFF, 0xFF, 0xFF, 0xFF], [0xDB, 0xFF, 0xFF, 0xFF, 0xFF, 0x00], [0xC1]] as [[UInt8]])
    func `refuses broken MessagePack`(_ bytes: [UInt8]) {
        #expect(throws: MessagePack.Failure.self) { try MessagePack.decode(bytes) }
    }

    @Test func `marks binary MessagePack as read-only`() throws {
        #expect(try !MessagePack.decode([0x81, 0xA1, 0x61, 0xC4, 0x01, 0xFF]).isLossless)
    }

    @Test func `inflates zlib data`() throws {
        let text = Array(String(repeating: "{\"a\":1} ", count: 50).utf8)
        let raw = try (Data(text) as NSData).compressed(using: .zlib) as Data
        let wrapped = [0x78, 0x9C] + Array(raw) + [0, 0, 0, 0]
        #expect(Inflater.inflate(wrapped) == text)
        #expect(ValueFormat.detect(wrapped) == .compressed)
        #expect(Inflater.inflate([0x1F, 0x8B, 8, 0, 0, 0, 0, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9]) == nil)
    }

    @Test func `detects formats`() {
        #expect(ValueFormat.detect(Array("hello".utf8)) == .text)
        #expect(ValueFormat.detect(Array("{\"a\":1}".utf8)) == .json)
        #expect(ValueFormat.detect(Array("{not json}".utf8)) == .text)
        #expect(ValueFormat.detect([0xFF, 0xFE]) == .hex)
    }

    @Test func `tokenizes one line`() {
        let line = #"  "a\"b": [1.5, "x", true]"#
        let tokens = JSONToken.tokens(in: line.utf16)
        #expect(tokens.map(\.kind) == [.key, .number, .string, .literal])
        #expect(tokens[0].range == 2 ..< 8)
    }
}
