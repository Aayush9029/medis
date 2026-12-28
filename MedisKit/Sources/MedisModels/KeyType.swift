import CasePaths

@CasePathable
public enum KeyType: Hashable, Sendable {
    case string, list, set, sortedSet, hash, stream, json, vectorSet, timeSeries, array
    case bloom, cuckoo, countMinSketch, topK, tDigest
    case missing
    case other(String)

    public init(name: String) {
        self = switch name {
        case "string": .string
        case "list": .list
        case "set": .set
        case "zset": .sortedSet
        case "hash": .hash
        case "stream": .stream
        case "ReJSON-RL": .json
        case "vectorset": .vectorSet
        case "TSDB-TYPE": .timeSeries
        case "array": .array
        case "MBbloom--", "bloomfltr": .bloom
        case "MBbloomCF": .cuckoo
        case "CMSk-TYPE": .countMinSketch
        case "TopK-TYPE": .topK
        case "TDIS-TYPE": .tDigest
        case "none": .missing
        default: .other(name)
        }
    }

    /// The types that the key list can filter by.
    public static let filterable: [KeyType] = [.string, .hash, .list, .set, .sortedSet, .stream, .json, .vectorSet, .timeSeries, .array]

    /// The name that `TYPE` returns and `SCAN … TYPE` accepts.
    public var serverName: String {
        switch self {
        case .string: "string"
        case .list: "list"
        case .set: "set"
        case .sortedSet: "zset"
        case .hash: "hash"
        case .stream: "stream"
        case .json: "ReJSON-RL"
        case .vectorSet: "vectorset"
        case .timeSeries: "TSDB-TYPE"
        case .array: "array"
        case .bloom: "MBbloom--"
        case .cuckoo: "MBbloomCF"
        case .countMinSketch: "CMSk-TYPE"
        case .topK: "TopK-TYPE"
        case .tDigest: "TDIS-TYPE"
        case .missing: "none"
        case let .other(name): name
        }
    }

    public var title: String {
        switch self {
        case .string: "String"
        case .list: "List"
        case .set: "Set"
        case .sortedSet: "Sorted Set"
        case .hash: "Hash"
        case .stream: "Stream"
        case .json: "JSON"
        case .vectorSet: "Vector Set"
        case .timeSeries: "Time Series"
        case .array: "Array"
        case .bloom: "Bloom Filter"
        case .cuckoo: "Cuckoo Filter"
        case .countMinSketch: "Count-Min Sketch"
        case .topK: "Top-K"
        case .tDigest: "t-digest"
        case .missing: "Missing"
        case let .other(name): name
        }
    }

    /// One value that fills the editor, instead of a table of members.
    public var isDocument: Bool { self == .string || self == .json }

    public var canEditMembers: Bool {
        switch self {
        case .hash, .list, .set, .sortedSet, .array: true
        default: false
        }
    }

    public var canAddMembers: Bool { canEditMembers || self == .stream || self == .timeSeries }
    public var canDeleteMembers: Bool { canAddMembers || self == .vectorSet }

    var lengthCommand: String? {
        switch self {
        case .string: "STRLEN"
        case .list: "LLEN"
        case .set: "SCARD"
        case .sortedSet: "ZCARD"
        case .hash: "HLEN"
        case .stream: "XLEN"
        case .vectorSet: "VCARD"
        case .array: "ARCOUNT"
        case .bloom: "BF.CARD"
        default: nil
        }
    }

    var infoCommand: String? {
        switch self {
        case .bloom: "BF.INFO"
        case .cuckoo: "CF.INFO"
        case .countMinSketch: "CMS.INFO"
        case .topK: "TOPK.INFO"
        case .tDigest: "TDIGEST.INFO"
        default: nil
        }
    }
}
