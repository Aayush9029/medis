import Foundation
import IdentifiedCollections
import RedisClient
import Tagged

public struct ServerProfile: Codable, Hashable, Identifiable, Sendable {
    public typealias ID = Tagged<Self, UUID>

    public var id: ID
    public var name = ""
    public var host = ""
    public var port: Int?
    public var username = ""
    public var database = 0
    public var isReadOnly = false
    public var tint = Tint.red
    public var tls: TLS?
    public var ssh: SSH?
    public var patterns: IdentifiedArrayOf<SavedPattern> = []

    public init(
        id: ID,
        name: String = "",
        host: String = "",
        port: Int? = nil,
        username: String = "",
        database: Int = 0,
        isReadOnly: Bool = false,
        tint: Tint = .red,
        tls: TLS? = nil,
        ssh: SSH? = nil,
        patterns: IdentifiedArrayOf<SavedPattern> = []
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.port = port
        self.username = username
        self.database = database
        self.isReadOnly = isReadOnly
        self.tint = tint
        self.tls = tls
        self.ssh = ssh
        self.patterns = patterns
    }

    public enum Tint: String, Codable, CaseIterable, Identifiable, Sendable {
        case red, orange, yellow, green, blue, purple, gray
        public var id: Self { self }
    }

    public struct TLS: Codable, Hashable, Sendable {
        public var allowsUntrustedCertificates = false
        public var authorityPath = ""
        public var certificatePath = ""
        public var privateKeyPath = ""

        public init() {}
    }

    public struct SSH: Codable, Hashable, Sendable {
        public var host = ""
        public var port: Int?
        public var user = ""
        public var keyPath = ""

        public init(host: String = "", port: Int? = nil, user: String = "", keyPath: String = "") {
            self.host = host
            self.port = port
            self.user = user
            self.keyPath = keyPath
        }
    }

    public var title: String {
        if !name.isEmpty { return name }
        return host.isEmpty ? "localhost" : host
    }

    public var address: String { "\(host.isEmpty ? "localhost" : host):\(port ?? 6379)" }

    public func configuration(secrets: ProfileSecrets) -> RedisConfiguration {
        RedisConfiguration(
            host: host.isEmpty ? "localhost" : host,
            port: port ?? 6379,
            username: username,
            password: secrets.password,
            database: database,
            tls: tls.map {
                .init(
                    allowsUntrustedCertificates: $0.allowsUntrustedCertificates,
                    authorityPath: $0.authorityPath.nonEmpty,
                    certificatePath: $0.certificatePath.nonEmpty,
                    privateKeyPath: $0.privateKeyPath.nonEmpty
                )
            },
            ssh: ssh.map {
                .init(host: $0.host, port: $0.port, user: $0.user, keyPath: $0.keyPath.nonEmpty, secret: secrets.sshSecret)
            },
            isReadOnly: isReadOnly
        )
    }

    /// Reads `redis://`, `rediss://` and the `redis-cli -u` form that hosting dashboards show.
    public mutating func apply(url text: String) -> ProfileSecrets? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = text.range(of: "redis", options: .caseInsensitive), text.contains("://"),
           let scheme = text.range(of: "rediss?://", options: [.regularExpression, .caseInsensitive]), start.lowerBound <= scheme.lowerBound {
            text = String(text[scheme.lowerBound...].prefix { !$0.isWhitespace && $0 != "\"" && $0 != "'" })
        }
        guard let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), ["redis", "rediss"].contains(scheme),
              let host = components.host, !host.isEmpty
        else { return nil }
        self.host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        port = components.port
        username = components.user ?? ""
        database = Int(components.path.dropFirst()) ?? 0
        tls = scheme == "rediss" ? tls ?? TLS() : nil
        return ProfileSecrets(password: components.password ?? "")
    }
}

public struct SavedPattern: Codable, Hashable, Identifiable, Sendable {
    public typealias ID = Tagged<Self, UUID>
    public var id: ID
    public var query: String

    public init(id: ID, query: String) {
        self.id = id
        self.query = query
    }
}

public struct ProfileSecrets: Codable, Hashable, Sendable {
    public var password: String
    public var sshSecret: String

    public init(password: String = "", sshSecret: String = "") {
        self.password = password
        self.sshSecret = sshSecret
    }

    public var isEmpty: Bool { password.isEmpty && sshSecret.isEmpty }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
