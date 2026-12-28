import MedisFeatures
import MedisModels
import SwiftUI
import SwiftUINavigation

struct KeyDetailView: View {
    @Bindable var model: KeyDetailModel

    var body: some View {
        VStack(spacing: 0) {
            KeyHeader(model: model).padding(.horizontal, 16).padding(.vertical, 10)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
            .task { await model.task() }
            .sheet(item: $model.destination.memberForm) { form in
                MemberFormView(form: form) { form in Task { await model.memberFormSubmitted(form) } }
            }
            .sheet(item: $model.destination.expiration) { form in
                ExpirationFormView(form: form) { form in Task { await model.expirationFormSubmitted(form) } }
            }
            .alert($model.destination.alert) { action in Task { await model.alertButtonTapped(action) } }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            Color.clear
        case .document:
            ValueEditorView(model: model)
        case .members:
            HSplitView {
                MemberTable(model: model)
                    .frame(minWidth: 240, idealWidth: 420, maxHeight: .infinity)
                ValueEditorView(model: model)
                    .frame(minWidth: 220, maxWidth: .infinity, maxHeight: .infinity)
            }
        case let .unavailable(message):
            ContentUnavailableView("Nothing to Show", systemImage: "eye.slash", description: Text(message))
        case let .failed(message):
            ContentUnavailableView {
                Label("The Value Didn’t Load", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await model.reloadButtonTapped() } }
            }
        }
    }
}
