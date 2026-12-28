import RESP
import Testing

@Suite struct RESPTests {
    let sample = "*3\r\n$3\r\nfoo\r\n:-42\r\n%1\r\n+ok\r\n,1.5\r\n_\r\n#t\r\n-ERR no\r\n$0\r\n\r\n*0\r\n=7\r\ntxt:abc\r\n"

    @Test func `parses every kind of value`() throws {
        let batch = try ReplyBatch(parsing: Bytes(sample.utf8))
        #expect(batch.count == 7)
        let items = batch[0].children
        #expect(items[0].string == "foo")
        #expect(items[1].int == -42)
        #expect(items[2]["ok"]?.double == 1.5)
        #expect(batch[1].isNull)
        #expect(batch[2].int == 1)
        #expect(batch[3].error == .server("ERR no"))
        #expect(batch[4].bytes == [])
        #expect(batch[5].children.isEmpty)
        #expect(batch[6].string == "abc")
    }

    @Test func `gives the same tape for every split of the input`() throws {
        let bytes = Bytes(sample.utf8)
        for split in 1 ..< bytes.count {
            var parser = RESPParser()
            var count = 0
            for length in [split, bytes.count] {
                try bytes.withUnsafeBufferPointer { buffer in
                    while parser.position < length, try parser.parseValue(buffer.baseAddress!, count: length) { count += 1 }
                }
            }
            #expect(count == 7)
            #expect(parser.nodes.count == 12)
        }
    }

    @Test func `skips attributes`() throws {
        let batch = try ReplyBatch(parsing: Bytes("|1\r\n+ttl\r\n:3600\r\n*1\r\n|1\r\n+a\r\n+b\r\n:7\r\n".utf8))
        #expect(batch.count == 1)
        #expect(batch[0].children.map(\.int) == [7])
    }

    @Test(arguments: ["?1\r\n", "$x\r\n", ",abc\r\n"])
    func `refuses malformed input`(_ text: String) {
        #expect(throws: RESPError.self) { try ReplyBatch(parsing: Bytes(text.utf8)) }
    }

    @Test func `encodes binary arguments`() {
        var buffer = Bytes()
        Command("SET", "k", .bytes([0, 13, 10, 255]), 1234567890).encode(into: &buffer)
        #expect(buffer == Bytes("*4\r\n$3\r\nSET\r\n$1\r\nk\r\n$4\r\n".utf8) + [0, 13, 10, 255] + Bytes("\r\n$10\r\n1234567890\r\n".utf8))
    }

    @Test func `reads pairs in each shape`() throws {
        let batch = try ReplyBatch(parsing: Bytes("%1\r\n+a\r\n:1\r\n*2\r\n+a\r\n:1\r\n*1\r\n*2\r\n+a\r\n:1\r\n".utf8))
        for reply in batch {
            #expect(reply.pairs.map(\.key.string) == ["a"])
            #expect(reply.pairs.map(\.value.int) == [1])
        }
    }
}
