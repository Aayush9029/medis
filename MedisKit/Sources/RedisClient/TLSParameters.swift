import Foundation
import Network
import Security

enum TLSParameters {
    static func make(_ configuration: RedisConfiguration.TLS?, serverName: String) throws -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 30
        guard let configuration else { return NWParameters(tls: nil, tcp: tcp) }

        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_tls_server_name(options, serverName)

        if configuration.allowsUntrustedCertificates {
            sec_protocol_options_set_verify_block(options, { _, _, complete in complete(true) }, .global())
        } else {
            let anchors = try configuration.authorityPath.map(certificates(at:))
            sec_protocol_options_set_verify_block(options, { _, trust, complete in
                let trust = sec_trust_copy_ref(trust).takeRetainedValue()
                SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, serverName as CFString))
                if let anchors {
                    SecTrustSetAnchorCertificates(trust, anchors as CFArray)
                    SecTrustSetAnchorCertificatesOnly(trust, true)
                }
                complete(SecTrustEvaluateWithError(trust, nil))
            }, .global())
        }

        if let certificatePath = configuration.certificatePath, let keyPath = configuration.privateKeyPath {
            let chain = try certificates(at: certificatePath)
            let key = try privateKey(at: keyPath)
            guard let leaf = chain.first,
                  let identity = SecIdentityCreate(nil, leaf, key),
                  let local = sec_identity_create(identity)
            else { throw RedisClientError.tls("The client certificate and the private key don’t match.") }
            sec_protocol_options_set_local_identity(options, local)
        }
        return NWParameters(tls: tls, tcp: tcp)
    }

    private static func certificates(at path: String) throws -> [SecCertificate] {
        let items = try importItems(at: path, type: .formatPEMSequence)
        let certificates = items.compactMap { item in
            CFGetTypeID(item) == SecCertificateGetTypeID() ? (item as! SecCertificate) : nil
        }
        guard !certificates.isEmpty else {
            throw RedisClientError.tls("No certificate was found in \(URL(filePath: path).lastPathComponent).")
        }
        return certificates
    }

    private static func privateKey(at path: String) throws -> SecKey {
        let items = try importItems(at: path, type: .formatUnknown)
        guard let key = items.first(where: { CFGetTypeID($0) == SecKeyGetTypeID() }) else {
            throw RedisClientError.tls("No private key was found in \(URL(filePath: path).lastPathComponent).")
        }
        return key as! SecKey
    }

    private static func importItems(at path: String, type: SecExternalFormat) throws -> [CFTypeRef] {
        let data = try Data(contentsOf: URL(filePath: path))
        var format = type
        var itemType = SecExternalItemType.itemTypeUnknown
        var items: CFArray?
        let status = SecItemImport(data as CFData, nil, &format, &itemType, [], nil, nil, &items)
        guard status == errSecSuccess, let items = items as? [CFTypeRef] else {
            throw RedisClientError.tls("\(URL(filePath: path).lastPathComponent) isn’t a readable PEM file.")
        }
        return items
    }
}
