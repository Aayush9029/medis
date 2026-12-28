import MedisFeatures
import MedisModels
import SwiftUI

struct KeyFormView: View {
    @State private var form: KeyForm
    private let isSpecialTypeAvailable: Bool
    private let onSubmit: (KeyForm) -> Void
    @Environment(\.dismiss) private var dismiss

    init(form: KeyForm, isSpecialTypeAvailable: Bool, onSubmit: @escaping (KeyForm) -> Void) {
        _form = State(initialValue: form)
        self.isSpecialTypeAvailable = isSpecialTypeAvailable
        self.onSubmit = onSubmit
    }

    var body: some View {
        Form {
            Section(form.title) {
                TextField("Name", text: $form.name)
                if form.purpose == .create {
                    Picker("Type", selection: $form.type) {
                        ForEach(types, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .onSubmit(submit)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("OK", action: submit).disabled(form.name.isEmpty) }
        }
    }

    private var types: [KeyType] {
        KeyType.filterable.filter { type in
            switch type {
            case .vectorSet: false
            case .json, .timeSeries, .array: isSpecialTypeAvailable
            default: true
            }
        }
    }

    private func submit() {
        if !form.name.isEmpty { onSubmit(form) }
    }
}
