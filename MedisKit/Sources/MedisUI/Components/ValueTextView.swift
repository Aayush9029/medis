import AppKit
import SwiftUI
import ValueFormats

/// A TextKit 2 editor that colors JSON only where the text is on the screen.
struct ValueTextView: NSViewRepresentable {
    var text: String
    /// A new number replaces the text in the view.
    var revision: Int
    var isJSON: Bool
    var isEditable: Bool
    var onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onChange: onChange) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = NSTextView(usingTextLayoutManager: true)
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.usesFindBar = true
        view.isIncrementalSearchingEnabled = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.textContainerInset = NSSize(width: 10, height: 12)
        view.isVerticallyResizable = true
        view.autoresizingMask = .width
        view.textContainer?.widthTracksTextView = true
        view.delegate = context.coordinator
        view.setAccessibilityLabel("Value")
        context.coordinator.install(on: view)

        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        let coordinator = context.coordinator
        coordinator.onChange = onChange
        view.isEditable = isEditable
        guard coordinator.revision != revision || coordinator.isJSON != isJSON else { return }
        coordinator.revision = revision
        coordinator.isJSON = isJSON
        if view.string != text {
            view.string = text
            view.undoManager?.removeAllActions(withTarget: view)
            view.scroll(.zero)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onChange: (String) -> Void
        var revision: Int?
        var isJSON = false

        init(onChange: @escaping (String) -> Void) {
            self.onChange = onChange
        }

        func install(on view: NSTextView) {
            view.textLayoutManager?.renderingAttributesValidator = { [weak self] manager, fragment in
                MainActor.assumeIsolated {
                    guard self?.isJSON == true else { return }
                    Self.color(fragment, in: manager)
                }
            }
        }

        private static func color(_ fragment: NSTextLayoutFragment, in manager: NSTextLayoutManager) {
            guard let paragraph = fragment.textElement as? NSTextParagraph, let start = paragraph.elementRange?.location else { return }
            for token in JSONToken.tokens(in: paragraph.attributedString.string.utf16) {
                guard let from = manager.location(start, offsetBy: token.range.lowerBound),
                      let to = manager.location(start, offsetBy: token.range.upperBound),
                      let range = NSTextRange(location: from, end: to)
                else { continue }
                let color: NSColor = switch token.kind {
                case .key: .systemBlue
                case .string: .systemRed
                case .number: .systemPurple
                case .literal: .systemOrange
                }
                manager.addRenderingAttribute(.foregroundColor, value: color, for: range)
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            onChange(view.string)
        }
    }
}
