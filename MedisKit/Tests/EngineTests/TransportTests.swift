import Foundation
import RedisClient
import RESP
import Testing

/// Each test needs its own server, so each one has its own variable. See AGENTS.md.
@Suite(.timeLimit(.minutes(1)))
struct TransportTests {
    private static func value(_ name: String) -> String? { ProcessInfo.processInfo.environment[name] }

    private func ping(_ configuration: RedisConfiguration) async throws -> ServerInfo {
        let client = RedisClient(configuration: configuration)
        do {
            let server = try await client.connect()
            #expect(try await client.send(Command("PING")).string == "PONG")
            await client.close()
            return server
        } catch {
            await client.close()
            throw error
        }
    }

    /// MEDIS_TEST_TLS is `port:/path/to/ca.crt`, for a server with a certificate for `localhost`.
    @Test(.enabled(if: value("MEDIS_TEST_TLS") != nil))
    func `verifies the certificate`() async throws {
        let parts = Self.value("MEDIS_TEST_TLS")!.split(separator: ":").map(String.init)
        let port = Int(parts[0])!
        _ = try await ping(RedisConfiguration(port: port, tls: .init(authorityPath: parts[1])))
        _ = try await ping(RedisConfiguration(host: "127.0.0.1", port: port, tls: .init(allowsUntrustedCertificates: true)))
        await #expect(throws: (any Error).self) { try await ping(RedisConfiguration(port: port, tls: .init())) }
        await #expect(throws: (any Error).self) {
            try await ping(RedisConfiguration(host: "127.0.0.1", port: port, tls: .init(authorityPath: parts[1])))
        }
    }

    /// MEDIS_TEST_RESP2 is `port:password`, for a server without HELLO.
    @Test(.enabled(if: value("MEDIS_TEST_RESP2") != nil))
    func `falls back to RESP2`() async throws {
        let parts = Self.value("MEDIS_TEST_RESP2")!.split(separator: ":", maxSplits: 1).map(String.init)
        let server = try await ping(RedisConfiguration(port: Int(parts[0])!, password: parts[1], database: 1))
        #expect(!server.usesRESP3)
        await #expect(throws: (any Error).self) { try await ping(RedisConfiguration(port: Int(parts[0])!, password: "wrong")) }
    }

    /// MEDIS_TEST_SSH is `ssh host:redis host:redis port`.
    @Test(.enabled(if: value("MEDIS_TEST_SSH") != nil))
    func `connects through SSH`() async throws {
        let parts = Self.value("MEDIS_TEST_SSH")!.split(separator: ":").map(String.init)
        _ = try await ping(RedisConfiguration(host: parts[1], port: Int(parts[2])!, ssh: .init(host: parts[0]), isReadOnly: true))
        await #expect(throws: (any Error).self) {
            try await ping(RedisConfiguration(host: parts[1], port: 1, ssh: .init(host: parts[0])))
        }
        await #expect(throws: (any Error).self) {
            try await ping(RedisConfiguration(host: parts[1], port: Int(parts[2])!, ssh: .init(host: "medis-no-such-host.invalid")))
        }
    }
}
