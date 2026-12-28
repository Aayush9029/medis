import SwiftUI

public struct SettingsView: View {
    @State private var tab: SettingsTab? = .general

    public init() {}

    public var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(SettingsTab.allCases, selection: $tab) { tab in
                Label {
                    Text(tab.title)
                } icon: {
                    SettingsTabIcon(tab: tab, isSelected: tab == current)
                }
                .padding(.vertical, 4)
                .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(180)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            pane.navigationTitle(current.title)
        }
        .navigationSplitViewStyle(.balanced)
        .frame(width: 700, height: 460)
        .containerBackground(.thinMaterial, for: .window)
    }

    private var current: SettingsTab { tab ?? .general }

    @ViewBuilder
    private var pane: some View {
        switch current {
        case .general: GeneralPane()
        case .performance: PerformancePane()
        case .about: AboutPane()
        }
    }
}
