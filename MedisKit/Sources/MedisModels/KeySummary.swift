import RESP

public struct KeySummary: Equatable, Sendable {
    public var type: KeyType
    /// Milliseconds until the key expires.
    public var expiration: Int?
    public var encoding: String?
    public var memory: Int?
    public var length: Int?

    public init(type: KeyType, expiration: Int? = nil, encoding: String? = nil, memory: Int? = nil, length: Int? = nil) {
        self.type = type
        self.expiration = expiration
        self.encoding = encoding
        self.memory = memory
        self.length = length
    }
}
