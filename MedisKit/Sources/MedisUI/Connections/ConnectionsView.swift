import MedisFeatures
import MedisModels
import SwiftUI
import SwiftUINavigation

struct ConnectionsView: View {
    @Bindable var model: ConnectionsModel

    var body: some View {
        NavigationSplitView {
            List(selection: $model.selected) {
                ForEach(model.profiles) { profile in
                    ConnectionRow(profile: profile.id == model.selection ? model.draft : profile)
                        .tag(profile.id)
                        .contextMenu {
                            Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicateButtonTapped(profile.id) }
                            Button("Delete…", systemImage: "trash", role: .destructive) { model.deleteButtonTapped(profile.id) }
                        }
                }
                .onMove { model.profilesMoved(from: $0, to: $1) }
            }
            .onDeleteCommand { if let id = model.selection { model.deleteButtonTapped(id) } }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 340)
            .toolbar {
                ToolbarItemGroup {
                    Button("New from Clipboard", systemImage: "doc.on.clipboard") { model.pasteButtonTapped() }
                        .help("Create a connection from a redis:// address on the clipboard")
                    Button("New Connection", systemImage: "plus") { model.addButtonTapped() }
                        .help("Create a connection")
                }
            }
        } detail: {
            if model.selection == nil {
                emptyState
            } else {
                ConnectionForm(model: model)
            }
        }
        .task { model.task() }
        .alert($model.destination.alert) { model.alertButtonTapped($0) }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Connections", systemImage: "square.stack.3d.up")
        } description: {
            Text("Add a Redis or Valkey server to browse its keys.")
        } actions: {
            Button("New Connection") { model.addButtonTapped() }
                .buttonStyle(.glassProminent)
            Button("New from Clipboard") { model.pasteButtonTapped() }
            if case let .failed(message) = model.status {
                Text(message).foregroundStyle(.secondary)
            }
        }
    }
}

private extension ConnectionsModel {
    var selected: ServerProfile.ID? {
        get { selection }
        set { if newValue != nil { profileSelected(newValue) } }
    }
}
