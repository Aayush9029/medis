import MedisFeatures
import SwiftUI
import SwiftUINavigation

struct ConsoleView: View {
    @Bindable var model: ConsoleModel
    @FocusState private var isFocused: Bool

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(model.entries) { ConsoleEntryView(entry: $0) }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom)
        .overlay {
            if model.entries.isEmpty {
                ContentUnavailableView("Console", systemImage: "terminal", description: Text("Type a command. Use Tab to complete it and the arrow keys for earlier commands."))
            }
        }
        .safeAreaBar(edge: .bottom) { prompt.padding(12) }
        .task { await model.task() }
        .onAppear { isFocused = true }
        .alert($model.destination.alert) { action in Task { await model.alertButtonTapped(action) } }
        .toolbar {
            ToolbarItem(placement: .secondaryAction) {
                Button("Clear", systemImage: "trash") { model.clearButtonTapped() }.disabled(model.entries.isEmpty)
            }
        }
    }

    private var prompt: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.completions) { completion in
                Button { model.completionSelected(completion) } label: {
                    HStack {
                        Text(completion.name).font(.callout.monospaced())
                        Text(completion.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            HStack {
                Image(systemName: "chevron.right").foregroundStyle(.tint)
                TextField("Command", text: $model.input, prompt: Text("GET user:1"))
                    .textFieldStyle(.plain)
                    .font(.body.monospaced())
                    .autocorrectionDisabled()
                    .focused($isFocused)
                    .onChange(of: model.input) { model.inputChanged() }
                    .onSubmit(submit)
                    .onKeyPress(.tab) { handled { model.tabPressed() } }
                    .onKeyPress(.upArrow) { handled { model.upPressed() } }
                    .onKeyPress(.downArrow) { handled { model.downPressed() } }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(in: .rect(cornerRadius: 18))
    }

    private func submit() {
        isFocused = true
        Task { await model.submitted() }
    }

    private func handled(_ action: () -> Void) -> KeyPress.Result {
        action()
        return .handled
    }
}
