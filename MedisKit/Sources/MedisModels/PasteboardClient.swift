import AppKit
import Dependencies
import DependenciesMacros

@DependencyClient
public struct PasteboardClient: Sendable {
    public var copy: @Sendable (String) -> Void
    public var string: @Sendable () -> String?
}

extension PasteboardClient: DependencyKey {
    public static var liveValue: PasteboardClient {
        PasteboardClient(
            copy: {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString($0, forType: .string)
            },
            string: { NSPasteboard.general.string(forType: .string) }
        )
    }

    public static var testValue: PasteboardClient { PasteboardClient() }
}

public extension DependencyValues {
    var pasteboard: PasteboardClient {
        get { self[PasteboardClient.self] }
        set { self[PasteboardClient.self] = newValue }
    }
}
