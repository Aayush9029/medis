import Foundation
import RESP

public struct ServerInfo: Sendable, Equatable {
    public enum Product: String, Sendable {
        case redis = "Redis"
        case valkey = "Valkey"
        case other = "Redis-compatible"
    }

    public var product = Product.other
    public var version = ""
    public var mode = "standalone"
    public var usesRESP3 = false
    /// The raw INFO fields, across all sections.
    public var fields: [String: String] = [:]

    public init(
        product: Product = .other,
        version: String = "",
        mode: String = "standalone",
        usesRESP3: Bool = false,
        fields: [String: String] = [:]
    ) {
        self.product = product
        self.version = version
        self.mode = mode
        self.usesRESP3 = usesRESP3
        self.fields = fields
    }

    public init(info: String, usesRESP3: Bool) {
        fields = Self.parse(info)
        self.usesRESP3 = usesRESP3
        mode = fields["server_mode"] ?? fields["redis_mode"] ?? "standalone"
        if let valkey = fields["valkey_version"] {
            product = .valkey
            version = valkey
        } else if fields["dragonfly_version"] != nil || fields["garnet_version"] != nil || fields["kvrocks_version"] != nil {
            version = fields["redis_version"] ?? ""
        } else if let redis = fields["redis_version"] {
            product = .redis
            version = redis
        }
    }

    public static func parse(_ info: String) -> [String: String] {
        var fields: [String: String] = [:]
        for line in info.split(whereSeparator: \.isNewline) where !line.hasPrefix("#") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            fields[String(line[..<colon])] = String(line[line.index(after: colon)...])
        }
        return fields
    }

    public func isAtLeast(_ major: Int, _ minor: Int = 0) -> Bool {
        let parts = version.split(separator: ".").prefix(2).compactMap { Int($0) }
        guard let first = parts.first else { return false }
        return first > major || (first == major && (parts.count > 1 ? parts[1] : 0) >= minor)
    }

    /// Scan cursors walk a single table in reverse-binary order, so a client can start several scans at once.
    /// Cluster cursors also carry a slot, and other servers use their own cursor formats.
    public var supportsPartitionedScan: Bool {
        guard mode != "cluster" else { return false }
        return switch product {
        case .redis: isAtLeast(2, 8)
        case .valkey: true
        case .other: false
        }
    }

    public var supportsConditionalSet: Bool {
        switch product {
        case .redis: isAtLeast(8, 4)
        case .valkey: isAtLeast(8, 1)
        case .other: false
        }
    }

    public var supportsFieldExpiration: Bool {
        switch product {
        case .redis: isAtLeast(7, 4)
        case .valkey: isAtLeast(9)
        case .other: false
        }
    }

    public var supportsMemberExpiration: Bool { product == .redis && isAtLeast(8, 12) }

    /// The number of keys in each database that has keys.
    public var keyspace: [Int: Int] {
        var result: [Int: Int] = [:]
        for (name, value) in fields where name.hasPrefix("db") {
            guard let database = Int(name.dropFirst(2)) else { continue }
            let keys = value.split(separator: ",").first { $0.hasPrefix("keys=") }
            result[database] = keys.flatMap { Int($0.dropFirst(5)) }
        }
        return result
    }
}
