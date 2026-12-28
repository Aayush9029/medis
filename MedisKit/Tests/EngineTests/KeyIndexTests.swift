import Keyspace
import RESP
import Testing

@Suite struct KeyIndexTests {
    private func strings(_ index: KeyIndex) -> [String] { (0 ..< index.count).map { index.string(at: $0) } }
    private func index(_ keys: [String]) -> KeyIndex { KeyIndex(keys.map { Bytes($0.utf8) }) }

    @Test(arguments: [10, 1000, 60000])
    func `sorts like a byte comparison`(count: Int) {
        var generator = SplitMix(state: UInt64(count))
        let alphabet = Bytes("ab:\0".utf8)
        let keys = (0 ..< count).map { _ in
            Bytes("shared:prefix:".utf8.prefix(Int.random(in: 0 ... 14, using: &generator)))
                + (0 ..< Int.random(in: 0 ... 20, using: &generator)).map { _ in alphabet.randomElement(using: &generator)! }
        }
        let expected = Set(keys).sorted { $0.lexicographicallyPrecedes($1) }
        let index = KeyIndex(keys)
        #expect(index.count == expected.count)
        #expect((0 ..< index.count).map { index[$0] } == expected)
    }

    @Test func `merges runs and drops duplicates`() {
        var run = KeyRun()
        for key in ["b", "a", "c", "a"] { run.append(Bytes(key.utf8)) }
        #expect(strings(index(["b", "d"]).merging(run)) == ["a", "b", "c", "d"])
    }

    @Test func `inserts, finds and removes`() {
        let index = index(["a", "b", "c", "d"])
        #expect(strings(index.removing(Bytes("b".utf8))) == ["a", "c", "d"])
        #expect(strings(index.removing(1 ..< 3)) == ["a", "d"])
        #expect(strings(index.inserting(Bytes("bb".utf8))) == ["a", "b", "bb", "c", "d"])
        #expect(index.contains(Bytes("c".utf8)))
        #expect(!index.contains(Bytes("cc".utf8)))
    }

    @Test(arguments: ["user", "USER", "1", "r:1", "zz", "9:name", "e"])
    func `filters like a plain search`(query: String) {
        let keys = (0 ..< 30000).map { "User:\($0):name" } + (0 ..< 100).map { "x\($0)" }
        let expected = Set(keys.filter { $0.lowercased().contains(query.lowercased()) })
        #expect(Set(strings(index(keys).filtered(by: query))) == expected)
    }

    @Test func `never matches across two keys`() {
        #expect(index(["ab", "cd"]).filtered(by: "bc").isEmpty)
    }

    @Test(arguments: [("user:*", 2), ("user:?", 1), ("*:1[0-9]", 1), ("[^u]*", 1), ("*", 3), ("user", 0)])
    func `filters by glob`(pattern: String, count: Int) {
        let index = index(["user:1", "user:12", "cart:1"])
        #expect(index.filtered(by: pattern).count == (pattern == "user" ? 2 : count))
    }

    @Test func `groups keys into folders`() {
        let index = index(["app:prod:a", "app:prod:b", "solo:key", "user", "user:1:name", "user:2:name", "user:2:age"])
        let rows = index.rows(separator: UInt8(ascii: ":"))
        #expect(rows.map(index.title(of:)) == ["app:prod", "solo:key", "user", "user"])
        #expect(rows.map(\.isFolder) == [true, false, false, true])
        #expect(rows.map(\.count) == [2, 1, 1, 3])

        let users = index.children(of: rows[3], separator: UInt8(ascii: ":"))
        #expect(users.map(index.title(of:)) == ["1:name", "2"])
        #expect(users[1].count == 2)

        let expanded = index.rows(separator: UInt8(ascii: ":"), expanded: [Bytes("user:".utf8), Bytes("user:2:".utf8)])
        #expect(expanded.map(\.level) == [0, 0, 0, 0, 1, 1, 2, 2])
    }

    @Test func `keeps keys with odd separators`() {
        let index = index([":", "::", ":a", ":a:b", "a:", "a::b"])
        func leaves(_ rows: [KeyRow]) -> Int {
            rows.reduce(0) { $0 + ($1.isFolder ? leaves(index.children(of: $1, separator: UInt8(ascii: ":"))) : 1) }
        }
        #expect(leaves(index.rows(separator: UInt8(ascii: ":"))) == index.count)
    }
}

struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
