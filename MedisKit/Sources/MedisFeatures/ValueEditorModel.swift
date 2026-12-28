import Foundation
import MedisModels
import Observation
import RESP
import ValueFormats

/// Shows bytes as text in a format, and turns edited text back into bytes.
@Observable
public final class ValueEditorModel {
    public private(set) var original: Bytes = []
    public private(set) var rendered = RenderedValue(text: "", format: .text)
    /// Changes when the text view must load new text.
    public private(set) var revision = 0
    public private(set) var isDirty = false
    public private(set) var isReadOnly = false
    @ObservationIgnored public private(set) var text = ""

    public init() {}

    public var format: ValueFormat { rendered.format }
    public var canEdit: Bool { rendered.isEditable && !isReadOnly }

    func show(_ bytes: Bytes, isReadOnly: Bool, format: ValueFormat? = nil) async {
        revision += 1
        let request = revision
        let result = await Self.render(bytes, format)
        guard request == revision else { return }
        original = bytes
        self.isReadOnly = isReadOnly
        rendered = result
        text = result.text
        isDirty = false
        revision += 1
    }

    public func formatSelected(_ format: ValueFormat) async {
        await show(original, isReadOnly: isReadOnly, format: format)
    }

    public func textChanged(_ text: String) {
        self.text = text
        let isDirty = text != rendered.text
        if self.isDirty != isDirty { self.isDirty = isDirty }
    }

    public func revertButtonTapped() {
        text = rendered.text
        isDirty = false
        revision += 1
    }

    func encoded() throws -> Bytes {
        guard isDirty else { return original }
        let wasMinified = format == .json && (try? JSONText.minified(original)) == original
        return try RenderedValue.encode(text, as: format, minifiesJSON: wasMinified)
    }

    func saved(_ bytes: Bytes) {
        original = bytes
        rendered.text = text
        isDirty = false
    }

    @concurrent
    private nonisolated static func render(_ bytes: Bytes, _ format: ValueFormat?) async -> RenderedValue {
        RenderedValue(bytes, as: format ?? .detect(bytes))
    }
}
