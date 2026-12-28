import MedisFeatures
import SwiftUI

struct ConfigurationEditView: View {
    @State private var edit: ConfigurationModel.Edit
    private let onSubmit: (ConfigurationModel.Edit) -> Void
    @Environment(\.dismiss) private var dismiss

    init(edit: ConfigurationModel.Edit, onSubmit: @escaping (ConfigurationModel.Edit) -> Void) {
        _edit = State(initialValue: edit)
        self.onSubmit = onSubmit
    }

    var body: some View {
        Form {
            Section(edit.id) { TextField("Value", text: $edit.value) }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .onSubmit { onSubmit(edit) }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("OK") { onSubmit(edit) } }
        }
    }
}
