import Dependencies
import DependenciesMacros
import Foundation
import Security

/// Passwords live in the login keychain, never in the connections file.
@DependencyClient
public struct SecretsClient: Sendable {
    public var load: @Sendable (ServerProfile.ID) throws -> ProfileSecrets
    public var save: @Sendable (ServerProfile.ID, ProfileSecrets) throws -> Void
    public var delete: @Sendable (ServerProfile.ID) throws -> Void
}

extension SecretsClient: DependencyKey {
    public static var liveValue: SecretsClient {
        @Sendable func query(_ id: ServerProfile.ID) -> [CFString: Any] {
            [
                kSecClass: kSecClassGenericPassword,
                kSecAttrService: "art.aayush.medis",
                kSecAttrAccount: id.rawValue.uuidString,
            ]
        }
        @Sendable func check(_ status: OSStatus) throws {
            guard status != errSecSuccess else { return }
            throw KeychainFailure(status: status)
        }
        return SecretsClient(
            load: { id in
                var item: CFTypeRef?
                let status = SecItemCopyMatching(query(id).merging([kSecReturnData: true]) { $1 } as CFDictionary, &item)
                if status == errSecItemNotFound { return ProfileSecrets() }
                try check(status)
                guard let data = item as? Data else { return ProfileSecrets() }
                return try JSONDecoder().decode(ProfileSecrets.self, from: data)
            },
            save: { id, secrets in
                let data = try JSONEncoder().encode(secrets)
                let status = SecItemUpdate(query(id) as CFDictionary, [kSecValueData: data] as CFDictionary)
                if status == errSecItemNotFound {
                    try check(SecItemAdd(query(id).merging([kSecValueData: data, kSecAttrLabel: "Medis"]) { $1 } as CFDictionary, nil))
                } else {
                    try check(status)
                }
            },
            delete: { id in
                let status = SecItemDelete(query(id) as CFDictionary)
                if status != errSecItemNotFound { try check(status) }
            }
        )
    }

    public static var testValue: SecretsClient { SecretsClient() }

    public static var previewValue: SecretsClient {
        SecretsClient(load: { _ in ProfileSecrets() }, save: { _, _ in }, delete: { _ in })
    }
}

public struct KeychainFailure: LocalizedError {
    let status: OSStatus

    public var errorDescription: String? {
        let detail = SecCopyErrorMessageString(status, nil) as String? ?? "Error \(status)."
        return "The keychain didn’t save or read the password. \(detail)"
    }
}

public extension DependencyValues {
    var secrets: SecretsClient {
        get { self[SecretsClient.self] }
        set { self[SecretsClient.self] = newValue }
    }
}
