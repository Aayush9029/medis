import RESP

public struct OpenedKey: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        /// `isTruncated` is true when only the first part of a large string was read.
        case document(Bytes, isTruncated: Bool)
        case members(MemberPage)
        case unavailable(String)
    }

    public var summary: KeySummary
    public var content: Content

    public init(summary: KeySummary, content: Content) {
        self.summary = summary
        self.content = content
    }
}
