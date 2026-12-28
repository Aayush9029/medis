import Foundation

public struct RedisConfiguration: Sendable, Hashable {
    public var host: String
    public var port: Int
    public var username: String
    public var password: String
    public var database: Int
    public var tls: TLS?
    public var ssh: SSH?
    public var isReadOnly: Bool

    public init(
        host: String = "localhost",
        port: Int = 6379,
        username: String = "",
        password: String = "",
        database: Int = 0,
        tls: TLS? = nil,
        ssh: SSH? = nil,
        isReadOnly: Bool = false
    ) {
        self.host = host
        self.port = port
        self.username = username
        self.password = password
        self.database = database
        self.tls = tls
        self.ssh = ssh
        self.isReadOnly = isReadOnly
    }

    public struct TLS: Sendable, Hashable {
        public var allowsUntrustedCertificates: Bool
        public var authorityPath: String?
        public var certificatePath: String?
        public var privateKeyPath: String?

        public init(
            allowsUntrustedCertificates: Bool = false,
            authorityPath: String? = nil,
            certificatePath: String? = nil,
            privateKeyPath: String? = nil
        ) {
            self.allowsUntrustedCertificates = allowsUntrustedCertificates
            self.authorityPath = authorityPath
            self.certificatePath = certificatePath
            self.privateKeyPath = privateKeyPath
        }
    }

    public struct SSH: Sendable, Hashable {
        public var host: String
        public var port: Int?
        public var user: String
        public var keyPath: String?
        /// The password, or the passphrase of the key.
        public var secret: String

        public init(host: String, port: Int? = nil, user: String = "", keyPath: String? = nil, secret: String = "") {
            self.host = host
            self.port = port
            self.user = user
            self.keyPath = keyPath
            self.secret = secret
        }
    }
}
