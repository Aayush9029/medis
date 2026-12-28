import MedisFeatures
import SwiftUI
import SwiftUINavigation

struct ConfigurationView: View {
    @Bindable var model: ConfigurationModel

    var body: some View {
        Group {
            switch model.phase {
            case .loading: ProgressView()
            case .loaded: table
            case let .unavailable(message):
                ContentUnavailableView("Configuration Isn’t Available", systemImage: "lock", description: Text("Many hosted servers block it. \(message)"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await model.task() }
        .sheet(item: $model.destination.edit) { edit in
            ConfigurationEditView(edit: edit) { edit in Task { await model.editSubmitted(edit) } }
        }
        .alert($model.destination.alert)
    }

    private var table: some View {
        Table(model.visibleParameters) {
            TableColumn("Parameter") { Text($0.id).font(.callout.monospaced()) }.width(min: 160, ideal: 260)
            TableColumn("Value") { Text($0.value).font(.callout.monospaced()).lineLimit(1).help($0.value) }
        }
        .contextMenu(forSelectionType: String.self) { _ in } primaryAction: { ids in
            if let id = ids.first, let parameter = model.parameters[id: id] { model.editButtonTapped(parameter) }
        }
        .safeAreaBar(edge: .top) {
            HStack {
                TextField("Filter parameters", text: $model.query).textFieldStyle(.roundedBorder)
                if !model.isReadOnly {
                    Button("Save to Server File") { Task { await model.rewriteButtonTapped() } }
                        .help("Runs CONFIG REWRITE, so the values stay after a restart")
                }
            }
            .padding(12)
        }
    }
}
