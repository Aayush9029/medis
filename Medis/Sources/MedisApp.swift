import MedisUI
import SwiftUI

@main
struct MedisApp: App {
    @Environment(\.openWindow) private var openWindow

    init() {
        LaunchEnvironment.prepare()
    }

    var body: some Scene {
        WindowGroup {
            AppWindowView()
        }
        .defaultSize(width: 1180, height: 740)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Medis") { openWindow(id: "about") }
            }
            BrowserCommands()
        }

        Window("About Medis", id: "about") {
            AboutView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowBackgroundDragBehavior(.enabled)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        Settings {
            SettingsView()
        }
    }
}
