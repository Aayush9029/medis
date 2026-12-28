import Foundation
import Network
import Synchronization

/// Forwards a private Unix socket through the system `ssh`, so host aliases, agents and jump hosts keep working.
final class SSHTunnel: Sendable {
    let endpoint: NWEndpoint
    private let directory: URL
    private let process: Mutex<Process>
    private let errors: Mutex<Data>

    private init(directory: URL, socket: String, process: Process) {
        self.directory = directory
        endpoint = .unix(path: socket)
        self.process = Mutex(process)
        errors = Mutex(Data())
    }

    deinit {
        stop()
    }

    static func open(_ ssh: RedisConfiguration.SSH, host: String, port: Int) async throws -> SSHTunnel {
        guard !ssh.host.hasPrefix("-"), !ssh.user.hasPrefix("-") else {
            throw RedisClientError.ssh("The SSH host or user isn’t valid.")
        }
        // Unix socket paths can’t exceed 104 bytes, and the per-user temporary folder is already long.
        let directory = URL(filePath: "/tmp").appending(component: "medis-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        let socket = directory.appending(component: "redis.sock").path()

        var arguments = [
            "-N", "-T",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "ServerAliveInterval=15",
            "-o", "ConnectTimeout=10",
            "-o", "ControlPath=none",
            "-L", "\(socket):\(host.contains(":") ? "[\(host)]" : host):\(port)",
        ]
        if let port = ssh.port { arguments += ["-p", String(port)] }
        if let keyPath = ssh.keyPath { arguments += ["-i", keyPath, "-o", "IdentitiesOnly=yes"] }
        if !ssh.user.isEmpty { arguments += ["-l", ssh.user] }

        var environment = ProcessInfo.processInfo.environment
        if ssh.secret.isEmpty {
            arguments += ["-o", "BatchMode=yes"]
        } else {
            let askpass = directory.appending(component: "askpass")
            try Data("#!/bin/sh\nprintf '%s\\n' \"$MEDIS_SSH_SECRET\"\n".utf8).write(to: askpass)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: askpass.path())
            arguments += ["-o", "NumberOfPasswordPrompts=1"]
            environment["SSH_ASKPASS"] = askpass.path()
            environment["SSH_ASKPASS_REQUIRE"] = "force"
            environment["MEDIS_SSH_SECRET"] = ssh.secret
        }
        arguments += ["--", ssh.host]

        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ssh")
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardError = pipe

        let tunnel = SSHTunnel(directory: directory, socket: socket, process: process)
        pipe.fileHandleForReading.readabilityHandler = { [weak tunnel] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            tunnel?.errors.withLock { $0.append(data) }
        }
        try process.run()

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(15)
        while !FileManager.default.fileExists(atPath: socket) {
            guard tunnel.isRunning else {
                try? await Task.sleep(for: .milliseconds(50))
                throw RedisClientError.ssh(tunnel.failure)
            }
            guard clock.now < deadline else { throw RedisClientError.timedOut }
            try await Task.sleep(for: .milliseconds(15))
        }
        return tunnel
    }

    var isRunning: Bool { process.withLock { $0.isRunning } }

    func stop() {
        process.withLock { if $0.isRunning { $0.terminate() } }
        try? FileManager.default.removeItem(at: directory)
    }

    private var failure: String {
        let text = errors.withLock { String(decoding: $0, as: UTF8.self) }
        let line = text.split(separator: "\n").last { !$0.hasPrefix("Warning:") }
        return line.map(String.init) ?? "ssh exited early."
    }
}
