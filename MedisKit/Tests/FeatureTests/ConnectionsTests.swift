import CustomDump
import Dependencies
import DependenciesTestSupport
import Foundation
import MedisFeatures
import MedisModels
import RedisClient
import Synchronization
import Testing

extension BaseSuite {
    @Suite struct ConnectionsTests {
        @Test func `adds a connection and saves the edit on connect`() async {
            let model = withDependencies {
                $0.redis.connect = { configuration in
                    #expect(configuration.host == "example.com")
                    #expect(configuration.password == "secret")
                    return .fake { _ in "+OK\r\n" }
                }
            } operation: { ConnectionsModel() }
            var connected: ServerProfile?
            model.onConnected = { profile, _ in connected = profile }

            model.addButtonTapped()
            model.draft.host = "example.com"
            model.secrets.password = "secret"
            await model.connectButtonTapped()

            #expect(connected?.host == "example.com")
            #expect(model.profiles.map(\.host) == ["example.com"])
            #expect(model.status == .idle)
        }

        @Test func `shows why a connection failed`() async {
            let model = withDependencies {
                $0.redis.connect = { _ in throw RedisClientError.timedOut }
            } operation: { ConnectionsModel() }
            model.addButtonTapped()
            await model.connectButtonTapped()
            #expect(model.status == .failed("The server didn’t answer in time."))
        }

        @Test func `creates a connection from an address on the clipboard`() {
            let saved = Mutex(ProfileSecrets())
            withDependencies {
                $0.pasteboard.string = { "redis-cli -u \"rediss://default:p%40ss@db.example.com:6380/2\"" }
                $0.secrets.save = { _, secrets in saved.withLock { $0 = secrets } }
            } operation: {
                let model = ConnectionsModel()
                model.pasteButtonTapped()
                #expect(model.draft.host == "db.example.com")
                #expect(model.draft.port == 6380)
                #expect(model.draft.database == 2)
                #expect(model.draft.tls != nil)
            }
            #expect(saved.withLock { $0.password } == "p@ss")
        }

        @Test(arguments: ["redis://:pw@db:7000", "db:7000"])
        func `accepts a typed address`(address: String) async {
            let model = withDependencies {
                $0.redis.connect = { _ in throw RedisClientError.timedOut }
            } operation: { ConnectionsModel() }
            model.addButtonTapped()
            for character in address {
                let old = model.draft.host
                model.draft.host.append(character)
                model.hostChanged(from: old)
            }
            #expect(model.draft.host == address)
            await model.connectButtonTapped()
            #expect(model.draft.host == "db")
            #expect(model.draft.port == 7000)
        }

        @Test func `asks before it deletes`() {
            let model = ConnectionsModel()
            model.addButtonTapped()
            let id = model.profiles[0].id
            model.deleteButtonTapped(id)
            #expect(model.destination != nil)
            #expect(model.profiles.count == 1)
            model.alertButtonTapped(.deleteConfirmed(id))
            #expect(model.profiles.isEmpty)
            #expect(model.selection == nil)
        }
    }
}
