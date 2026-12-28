import MedisFeatures
import SwiftUI

struct MemberFormView: View {
    @State private var form: MemberForm
    private let onSubmit: (MemberForm) -> Void
    @Environment(\.dismiss) private var dismiss

    init(form: MemberForm, onSubmit: @escaping (MemberForm) -> Void) {
        _form = State(initialValue: form)
        self.onSubmit = onSubmit
    }

    var body: some View {
        Form {
            Section(form.title) {
                if let label = form.nameLabel {
                    TextField(label, text: $form.name, prompt: form.type == .timeSeries ? Text("Now") : form.type == .array ? Text("Next") : nil)
                }
                if let label = form.valueLabel { TextField(label, text: $form.value, axis: .vertical).lineLimit(1 ... 8) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .onSubmit(submit)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("OK", action: submit).disabled(!form.canSubmit) }
        }
    }

    private func submit() {
        if form.canSubmit { onSubmit(form) }
    }
}
