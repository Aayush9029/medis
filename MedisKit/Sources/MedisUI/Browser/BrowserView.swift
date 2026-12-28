import MedisFeatures
import SwiftUI
import SwiftUINavigation

struct BrowserView: View {
    @Bindable var model: BrowserModel
    let onDisconnect: () -> Void

    var body: some View {
        NavigationSplitView {
            KeyListView(browser: model, model: model.keys)
                .navigationSplitViewColumnWidth(min: 240, ideal: 320, max: 600)
        } detail: {
            content
                .toolbar { toolbar }
        }
        .navigationSubtitle(subtitle)
        .task { await model.task() }
        .sheet(item: $model.destination.keyForm) { form in
            KeyFormView(form: form, isSpecialTypeAvailable: model.session.server.product == .redis) { form in
                Task { await model.keyFormSubmitted(form) }
            }
        }
        .alert($model.destination.alert) { action in Task { await model.alertButtonTapped(action) } }
        .focusedSceneValue(\.browser, model)
    }

    @ViewBuilder
    private var content: some View {
        switch model.tab {
        case .values:
            if let detail = model.detail {
                KeyDetailView(model: detail).id(detail.id)
            } else {
                ContentUnavailableView("No Key Selected", systemImage: "key", description: Text("Choose a key to see its value."))
            }
        case .console: ConsoleView(model: model.console)
        case .monitor: MonitorView(model: model.monitor)
        case .channels: ChannelsView(model: model.channels)
        case .configuration: ConfigurationView(model: model.configuration)
        }
    }

    private var subtitle: String {
        let server = model.session.server
        return "\(server.product.rawValue) \(server.version)\(model.isReadOnly ? " · Read-only" : "")"
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker("View", selection: $model.tab) {
                ForEach(BrowserModel.Tab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        ToolbarItem(placement: .primaryAction) {
            DatabaseMenu(model: model)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button("Disconnect", systemImage: "eject", action: onDisconnect)
                .help("Close this connection")
        }
    }
}
