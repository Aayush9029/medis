import MedisFeatures
import SwiftUI
import ValueFormats

struct ValueEditorView: View {
    let model: KeyDetailModel

    private var editor: ValueEditorModel { model.editor }

    var body: some View {
        ValueTextView(
            text: editor.text,
            revision: editor.revision,
            isJSON: editor.rendered.isJSON,
            isEditable: editor.canEdit,
            onChange: { editor.textChanged($0) }
        )
        .safeAreaBar(edge: .bottom) { footer.padding(.horizontal, 14).padding(.vertical, 8) }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Menu(editor.format.title) {
                ForEach(ValueFormat.allCases) { format in
                    Button(format.title) { Task { await editor.formatSelected(format) } }
                }
            }
            .fixedSize()
            .disabled(editor.isDirty)
            .help("Show the value in another format")

            if model.isTruncated {
                Text("First \(editor.original.count.formatted(.byteCount(style: .file)))").foregroundStyle(.secondary)
                Button("Load All") { Task { await model.loadAllButtonTapped() } }
            }
            Spacer()
            if editor.isDirty {
                Button("Revert") { editor.revertButtonTapped() }
                Button("Save") { Task { await model.saveButtonTapped() } }
                    .buttonStyle(.glassProminent)
                    .disabled(!model.canSave)
            }
        }
        .controlSize(.small)
        .font(.caption)
        .frame(minHeight: 22)
    }
}
