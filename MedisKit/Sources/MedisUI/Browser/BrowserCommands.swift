import MedisFeatures
import SwiftUI

extension FocusedValues {
    @Entry var browser: BrowserModel?
}

public struct BrowserCommands: Commands {
    @FocusedValue(\.browser) private var browser

    public init() {}

    public var body: some Commands {
        CommandMenu("Database") {
            Button("New Key…", systemImage: "plus") { browser?.newKeyButtonTapped() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(browser?.isReadOnly != false)
            Button("Reload Keys", systemImage: "arrow.clockwise") { browser?.keys.refreshButtonTapped() }
                .keyboardShortcut("r")
                .disabled(browser == nil)
            Button("Save Value", systemImage: "square.and.arrow.down") { Task { await browser?.detail?.saveButtonTapped() } }
                .keyboardShortcut("s")
                .disabled(browser?.detail?.canSave != true)
            Divider()
            ForEach(Array(BrowserModel.Tab.allCases.enumerated()), id: \.element) { index, tab in
                Button(tab.title) { browser?.tab = tab }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                    .disabled(browser == nil)
            }
        }
    }
}
