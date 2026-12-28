import CustomDump
import MedisFeatures
import MedisModels
import RESP
import Testing

extension BaseSuite {
    @Suite struct ConsoleTests {
        @Test func `runs a command and formats the reply`() async {
            let model = ConsoleModel(session: .fake { _ in "%1\r\n+name\r\n*2\r\n$1\r\na\r\n:2\r\n" })
            model.input = "  GET x "
            await model.submitted()
            #expect(model.input == "")
            expectNoDifference(model.entries.map(\.result), [.success("name => 1) \"a\"\n    2) (integer) 2")])
        }

        @Test func `asks before it runs a dangerous command`() async {
            let model = ConsoleModel(session: .fake { _ in "+OK\r\n" })
            model.input = "flushall"
            await model.submitted()
            #expect(model.destination != nil)
            #expect(model.entries.isEmpty)
            await model.alertButtonTapped(.run("flushall"))
            #expect(model.entries.count == 1)
        }

        @Test func `refuses commands that would break the connection`() async {
            let model = ConsoleModel(session: .fake { _ in
                Issue.record("The command was sent.")
                return "+OK\r\n"
            })
            for line in ["SUBSCRIBE a", "BLPOP a 0", "MULTI", "CLIENT REPLY OFF", "XREAD BLOCK 0 STREAMS a $"] {
                model.input = line
                await model.submitted()
            }
            #expect(model.entries.allSatisfy { if case .failure = $0.result { true } else { false } })
        }

        @Test func `walks through history`() async {
            let model = ConsoleModel(session: .fake { _ in "+OK\r\n" })
            for line in ["GET a", "GET b"] {
                model.input = line
                await model.submitted()
            }
            model.upPressed()
            #expect(model.input == "GET b")
            model.upPressed()
            #expect(model.input == "GET a")
            model.downPressed()
            model.downPressed()
            #expect(model.input == "")
        }

        @Test func `splits quoted arguments`() throws {
            let command = try CommandLineParser.parse(#"SET "a b" 'c\'d' "\x41\n""#)
            #expect(command?.arguments.map(\.string) == ["SET", "a b", "c'd", "A\n"])
            #expect(throws: CommandLineParser.Failure.self) { try CommandLineParser.parse("GET \"a") }
        }
    }
}
