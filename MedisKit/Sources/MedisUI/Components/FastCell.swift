import AppKit

/// Draws one line of text and a symbol in a single pass, without subviews or constraints.
final class FastCell: NSTableCellView {
    struct Content: Equatable {
        enum Disclosure { case none, closed, open }

        var text: String
        var symbol: String?
        var tint: NSColor?
        var trailing: String?
        var indentation: CGFloat = 0
        var disclosure = Disclosure.none
        var isMonospaced = false
        var isSecondary = false
        var isRightAligned = false
    }

    private static let font = NSFont.systemFont(ofSize: 13)
    private static let monospaced = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private static let detail = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private static var symbols: [SymbolKey: NSImage] = [:]

    private struct SymbolKey: Hashable {
        let name: String
        let color: NSColor
    }

    var content = Content(text: "") {
        didSet {
            guard content != oldValue else { return }
            needsDisplay = true
            setAccessibilityLabel(content.trailing.map { "\(content.text), \($0)" } ?? content.text)
        }
    }

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { if backgroundStyle != oldValue { needsDisplay = true } }
    }

    override func setFrameSize(_ size: NSSize) {
        if size != frame.size { needsDisplay = true }
        super.setFrameSize(size)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_: NSRect) {
        let isEmphasized = backgroundStyle == .emphasized
        let primary = isEmphasized ? NSColor.alternateSelectedControlTextColor : content.isSecondary ? .secondaryLabelColor : .labelColor
        let secondary = isEmphasized ? NSColor.alternateSelectedControlTextColor.withAlphaComponent(0.75) : .secondaryLabelColor
        var x = content.indentation
        var right = bounds.maxX

        if content.disclosure != .none {
            draw(symbol: content.disclosure == .open ? "chevron.down" : "chevron.right", size: 9, color: secondary, in: NSRect(x: x, y: 0, width: 12, height: bounds.height))
            x += 14
        }
        if let symbol = content.symbol {
            draw(symbol: symbol, size: 12, color: isEmphasized ? primary : content.tint ?? secondary, in: NSRect(x: x, y: 0, width: 18, height: bounds.height))
            x += 23
        }
        if let trailing = content.trailing {
            let text = NSAttributedString(string: trailing, attributes: [.font: Self.detail, .foregroundColor: secondary])
            let size = text.size()
            text.draw(at: NSPoint(x: right - size.width - 2, y: (bounds.height - size.height) / 2))
            right -= size.width + 8
        }
        guard right > x else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.alignment = content.isRightAligned ? .right : .left
        let font = content.isMonospaced ? Self.monospaced : Self.font
        let height = ceil(font.ascender - font.descender)
        (content.text as NSString).draw(
            with: NSRect(x: x, y: (bounds.height - height) / 2, width: right - x, height: height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: [.font: font, .foregroundColor: primary, .paragraphStyle: paragraph]
        )
    }

    private func draw(symbol name: String, size: CGFloat, color: NSColor, in rect: NSRect) {
        let key = SymbolKey(name: "\(name)-\(size)", color: color)
        let image: NSImage
        if let cached = Self.symbols[key] {
            image = cached
        } else {
            let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: .medium).applying(.init(paletteColors: [color]))
            guard let made = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
            Self.symbols[key] = made
            image = made
        }
        image.draw(
            in: NSRect(x: rect.midX - image.size.width / 2, y: rect.midY - image.size.height / 2, width: image.size.width, height: image.size.height),
            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
        )
    }
}
