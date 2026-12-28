import MedisFeatures
import SwiftUI

struct ExpirationFormView: View {
    @State private var form: ExpirationForm
    private let onSubmit: (ExpirationForm) -> Void
    @Environment(\.dismiss) private var dismiss

    init(form: ExpirationForm, onSubmit: @escaping (ExpirationForm) -> Void) {
        _form = State(initialValue: form)
        self.onSubmit = onSubmit
    }

    var body: some View {
        Form {
            Section("Expiration") {
                Toggle("Delete this key automatically", isOn: $form.expires)
                if form.expires {
                    TextField("After", value: $form.amount, format: .number)
                    Picker("Unit", selection: $form.unit) {
                        ForEach(ExpirationForm.Unit.allCases) { Text($0.title).tag($0) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 380)
        .fixedSize(horizontal: false, vertical: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("OK") { onSubmit(form) }.disabled(!form.canSubmit) }
        }
    }
}
