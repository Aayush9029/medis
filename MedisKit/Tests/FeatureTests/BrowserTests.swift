import CustomDump
import Foundation
import MedisFeatures
import MedisModels
import RedisClient
import RESP
import Synchronization
import Testing

/// Runs against a real server. See `ScannerTests`. The tests flush database 8.
extension BaseSuite {
    @Suite(.timeLimit(.minutes(1)), .enabled(if: ProcessInfo.processInfo.environment["MEDIS_TEST_PORT"] != nil))
    struct BrowserTests {
        private func open(_ setup: [Command]) async throws -> (BrowserModel, RedisSession) {
            let port = Int(ProcessInfo.processInfo.environment["MEDIS_TEST_PORT"] ?? "") ?? 6399
            let client = RedisClient(configuration: RedisConfiguration(port: port, database: 8))
            let session = try await RedisSession(client: client, server: client.connect())
            for reply in try await session.send([Command("FLUSHDB")] + setup, .interactive) { try reply.checked() }
            let model = BrowserModel(profile: ServerProfile(id: ServerProfile.ID(UUID(1)), database: 8), session: session)
            await model.keys.runScan()
            return (model, session)
        }

        private func select(_ key: String, in model: BrowserModel) async throws -> KeyDetailModel {
            let row = try #require(model.keys.rows.indices.first { model.keys.key(at: $0) == Bytes(key.utf8) })
            model.keys.rowSelected(row)
            let detail = try #require(model.detail)
            await detail.task()
            return detail
        }

        @Test func `browses folders and filters`() async throws {
            let (model, session) = try await open([Command("MSET", "user:1", "a", "user:2", "b", "zeta", "c")])
            #expect(model.keys.rows.indices.map(model.keys.title(of:)) == ["user", "zeta"])
            model.keys.folderToggled(0)
            #expect(model.keys.rows.indices.map(model.keys.title(of:)) == ["user", "1", "2", "zeta"])
            model.keys.query = "ZET"
            await model.keys.queryChanged()
            #expect(model.keys.rows.indices.map(model.keys.title(of:)) == ["zeta"])
            await session.close()
        }

        @Test func `saves a string, keeps its expiration and its JSON style`() async throws {
            let (model, session) = try await open([Command("SET", "doc", #"{"a":1}"#, "EX", 1000)])
            let detail = try await select("doc", in: model)
            #expect(detail.editor.format == .json)
            detail.editor.textChanged("{\n  \"a\": 2\n}")
            #expect(detail.canSave)
            await detail.saveButtonTapped()
            #expect(detail.destination == nil)
            #expect(try await session.run(Command("GET", "doc")).string == #"{"a":2}"#)
            #expect(try #require(await session.run(Command("TTL", "doc")).int) > 900)
            await session.close()
        }

        @Test func `never overwrites someone else’s change without asking`() async throws {
            let (model, session) = try await open([Command("SET", "k", "one")])
            let detail = try await select("k", in: model)
            detail.editor.textChanged("mine")
            _ = try await session.run(Command("SET", "k", "theirs"))
            await detail.saveButtonTapped()
            #expect(detail.destination != nil)
            #expect(try await session.run(Command("GET", "k")).string == "theirs")
            await detail.alertButtonTapped(.overwrite)
            #expect(try await session.run(Command("GET", "k")).string == "mine")
            await session.close()
        }

        @Test func `edits each collection type`() async throws {
            let (model, session) = try await open([
                Command("HSET", "hash", "f", "1"),
                Command("RPUSH", "list", "a", "b", "b"),
                Command("SADD", "set", "m"),
                Command("ZADD", "zset", 1, "low", 2, "high"),
            ])
            let hash = try await select("hash", in: model)
            await hash.memberFormSubmitted(MemberForm(type: .hash, purpose: .rename(hash.members[0]), name: "g"))
            #expect(try await session.run(Command("HGET", "hash", "g")).string == "1")
            hash.editor.textChanged("2")
            await hash.saveButtonTapped()
            #expect(try await session.run(Command("HGETALL", "hash")).pairs.map(\.value.string) == ["2"])

            let list = try await select("list", in: model)
            await list.alertButtonTapped(.deleteMember(list.members[1]))
            #expect(list.members.map(\.value) == [Bytes("a".utf8), Bytes("b".utf8)])

            let set = try await select("set", in: model)
            await set.memberFormSubmitted(MemberForm(type: .set, purpose: .add, name: "n"))
            #expect(set.members.count == 2)
            await set.memberFormSubmitted(MemberForm(type: .set, purpose: .add, name: "n"))
            #expect(set.destination != nil)

            let zset = try await select("zset", in: model)
            #expect(zset.members.map(\.score) == [2, 1])
            await zset.memberFormSubmitted(MemberForm(type: .sortedSet, purpose: .score(zset.members[1]), value: "7.5"))
            #expect(zset.members.first?.score == 7.5)
            await session.close()
        }

        @Test func `pages through a large collection`() async throws {
            let (model, session) = try await open([Command("RPUSH", arguments: ["list"] + (0 ..< 1200).map { .int($0) })])
            let detail = try await select("list", in: model)
            #expect(detail.members.count == 500)
            while detail.nextPage != nil { await detail.rowsAppeared(detail.members.count - 10 ..< detail.members.count) }
            #expect(detail.members.count == 1200)
            #expect(detail.members.last?.value == Bytes("1199".utf8))
            #expect(detail.members.map(\.id) == Array(0 ..< 1200))
            await session.close()
        }

        @Test func `opens every newer type`() async throws {
            let (model, session) = try await open([
                Command("XADD", "stream", "1-1", "name", "it's \"quoted\""),
                Command("VADD", "vectors", "VALUES", 3, 1, 0, 0, "x"),
                Command("VADD", "vectors", "VALUES", 3, "0.9", "0.1", 0, "y"),
                Command("ARSET", "array", 5, "five"),
                Command("PFADD", "hll", "a"),
            ])
            let stream = try await select("stream", in: model)
            #expect(stream.members.first?.value == Bytes(#"{"name": "it's \"quoted\""}"#.utf8))
            let vectors = try await select("vectors", in: model)
            #expect(vectors.members.count == 2)
            await vectors.findSimilarButtonTapped(vectors.members[0])
            #expect(vectors.members.first?.score == 1)
            let array = try await select("array", in: model)
            #expect(array.members.map(\.name) == [Bytes("5".utf8)])
            #expect(array.members.map(\.value) == [Bytes("five".utf8)])
            let hll = try await select("hll", in: model)
            #expect(hll.phase == .document)
            await session.close()
        }

        @Test func `creates, renames, duplicates and deletes keys`() async throws {
            let (model, session) = try await open([])
            var form = KeyForm(purpose: .create)
            form.name = "a:b"
            form.type = .hash
            await model.keyFormSubmitted(form)
            #expect(model.keys.selection == Bytes("a:b".utf8))
            form = KeyForm(purpose: .rename(Bytes("a:b".utf8)))
            form.name = "c"
            await model.keyFormSubmitted(form)
            await model.keyFormSubmitted(KeyForm(purpose: .duplicate(Bytes("c".utf8))))
            #expect(try await session.run(Command("DBSIZE")).int == 2)
            await model.keyFormSubmitted(KeyForm(purpose: .duplicate(Bytes("c".utf8))))
            #expect(model.destination != nil)
            await model.alertButtonTapped(.deleteKeys([Bytes("c".utf8), Bytes("c:copy".utf8)]))
            #expect(try await session.run(Command("DBSIZE")).int == 0)
            #expect(model.keys.rows.isEmpty)
            #expect(model.detail == nil)
            await session.close()
        }
    }
}
