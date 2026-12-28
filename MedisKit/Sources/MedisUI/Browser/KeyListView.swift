import MedisFeatures
import MedisModels
import RESP
import Sharing
import SwiftUI

struct KeyListView: View {
    let browser: BrowserModel
    @Bindable var model: KeyListModel
    @FocusState private var isSearching: Bool
    @SharedReader(.groupsKeys) private var groupsKeys
    @SharedReader(.keySeparator) private var keySeparator

    var body: some View {
        FastTable(
            label: "Keys",
            columns: [.init(id: "key", width: 300, isFlexible: true)],
            rowCount: model.rows.count,
            revision: model.revision,
            contentRevision: model.typeRevision,
            selectedRow: model.selectedRow,
            rowHeight: 26,
            cell: { row, _ in cell(row) },
            onSelect: { model.rowSelected($0) },
            onClick: { model.rowActivated($0) },
            onExpand: { row, isExpanding in
                if model.rows[row].isFolder, model.rows[row].isExpanded != isExpanding { model.folderToggled(row) }
            },
            onDelete: browser.isReadOnly ? nil : { delete($0) },
            onVisibleRows: { rows in Task { await model.rowsAppeared(rows) } },
            menu: menu
        )
        .overlay { placeholder }
        .safeAreaBar(edge: .top) { header.padding(.horizontal, 10).padding(.bottom, 6) }
        .safeAreaBar(edge: .bottom) { footer.padding(.horizontal, 14).padding(.vertical, 8) }
        .toolbar {
            ToolbarItemGroup {
                Button("Reload", systemImage: "arrow.clockwise") { model.refreshButtonTapped() }
                    .help("Load the keys again")
                if !browser.isReadOnly {
                    Button("New Key", systemImage: "plus") { browser.newKeyButtonTapped() }
                        .help("Create a key")
                }
            }
        }
        .task(id: model.request) { await model.runScan() }
        .task(id: model.query) { await model.queryChanged() }
        .onChange(of: groupsKeys) { Task { await model.groupingChanged() } }
        .onChange(of: keySeparator) { Task { await model.groupingChanged() } }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Filter keys", text: $model.query, prompt: Text("Filter, or user:*:name"))
                .textFieldStyle(.plain)
                .focused($isSearching)
                .onSubmit { model.querySubmitted() }
                .onExitCommand { model.query = "" }
            if !model.query.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { model.query = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            patternMenu
            typeMenu
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.6), in: .capsule)
        .background {
            Button("Find") { isSearching = true }
                .keyboardShortcut("f")
                .hidden()
        }
    }

    private var patternMenu: some View {
        Menu("Saved Filters", systemImage: "bookmark") {
            ForEach(browser.profile.patterns) { pattern in
                Button(pattern.query) { browser.patternSelected(pattern) }
            }
            if !browser.profile.patterns.isEmpty {
                Divider()
                Menu("Remove") {
                    ForEach(browser.profile.patterns) { pattern in
                        Button(pattern.query) { browser.deletePatternButtonTapped(pattern) }
                    }
                }
            }
            Button("Save This Filter") { browser.savePatternButtonTapped() }
                .disabled(model.query.isEmpty)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .labelStyle(.iconOnly)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Saved filters")
    }

    private var typeMenu: some View {
        Menu {
            Picker("Type", selection: $model.typeFilter) {
                Text("All Types").tag(KeyType?.none)
                ForEach(KeyType.filterable, id: \.self) { type in
                    Label(type.title, systemImage: type.symbol).tag(KeyType?.some(type))
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: model.typeFilter?.symbol ?? "line.3.horizontal.decrease")
                .foregroundStyle(model.typeFilter?.color ?? .primary)
                .accessibilityLabel("Type")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Show one type")
    }

    @ViewBuilder
    private var placeholder: some View {
        if model.rows.isEmpty {
            switch model.scan {
            case .finished where !model.query.isEmpty: ContentUnavailableView.search(text: model.query)
            case .finished: ContentUnavailableView("No Keys", systemImage: "key.slash", description: Text("This database is empty."))
            case let .failed(message): ContentUnavailableView("Keys Didn’t Load", systemImage: "exclamationmark.triangle", description: Text(message))
            case .idle, .running: ProgressView()
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            switch model.scan {
            case let .running(loaded, total):
                ProgressView(value: Double(min(loaded, total)), total: Double(max(total, 1)))
                    .frame(width: 70)
                Text("\(loaded.formatted()) of \(total.formatted())")
            case let .finished(isPartial):
                Text(model.query.isEmpty ? "\(model.loadedCount.formatted()) keys" : "\(model.visible.count.formatted()) of \(model.loadedCount.formatted()) keys")
                if isPartial {
                    Label("Limit reached", systemImage: "exclamationmark.circle")
                        .help("The server has more keys. Press Return in the filter to search all of them, or raise the limit in Settings.")
                }
            case let .failed(message):
                Label(message, systemImage: "exclamationmark.triangle.fill").lineLimit(1).help(message)
            case .idle:
                Text(" ")
            }
            Spacer()
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private func cell(_ row: Int) -> FastCell.Content {
        let item = model.rows[row]
        let indentation = CGFloat(item.level) * 14
        if item.isFolder {
            return .init(
                text: model.title(of: row),
                symbol: "folder",
                trailing: item.count.formatted(),
                indentation: indentation,
                disclosure: item.isExpanded ? .open : .closed
            )
        }
        let type = model.type(at: row)
        return .init(
            text: model.title(of: row),
            symbol: type?.symbol ?? "circle.dotted",
            tint: type?.nsColor ?? .tertiaryLabelColor,
            indentation: indentation + 14
        )
    }

    private func delete(_ row: Int) {
        if let folder = model.folder(at: row) {
            browser.deleteButtonTapped(folder.keys, folder: folder.prefix)
        } else if let key = model.key(at: row) {
            browser.deleteButtonTapped([key])
        }
    }

    private func menu(_ row: Int) -> [FastTable.MenuItem] {
        guard let key = model.key(at: row) else {
            guard let folder = model.folder(at: row) else { return [] }
            var items = [FastTable.MenuItem(title: "Copy Prefix", symbol: "doc.on.doc") { browser.copyButtonTapped(folder.prefix) }]
            if !browser.isReadOnly {
                items.append(.init(title: "Delete \(folder.keys.count.formatted()) Keys…", symbol: "trash", isDestructive: true) { delete(row) })
            }
            return items
        }
        var items = [FastTable.MenuItem(title: "Copy Name", symbol: "doc.on.doc") { browser.copyButtonTapped(key) }]
        if !browser.isReadOnly {
            items += [
                .init(title: "Rename…", symbol: "pencil") { browser.renameButtonTapped(key) },
                .init(title: "Duplicate…", symbol: "plus.square.on.square") { browser.duplicateButtonTapped(key) },
                .init(title: "Delete…", symbol: "trash", isDestructive: true) { delete(row) },
            ]
        }
        return items
    }
}
