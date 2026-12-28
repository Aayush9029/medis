import MedisFeatures
import SwiftUI

public struct AppWindowView: View {
    @State private var model = AppWindowModel()

    public init() {}

    public var body: some View {
        Group {
            switch model.phase {
            case let .connections(connections):
                ConnectionsView(model: connections)
            case let .browser(browser):
                BrowserView(model: browser, onDisconnect: { Task { await model.disconnectButtonTapped() } })
                    .id(ObjectIdentifier(browser))
            }
        }
        .navigationTitle(model.title)
        .frame(minWidth: 860, minHeight: 520)
        .onDisappear { Task { await model.windowClosed() } }
    }
}
