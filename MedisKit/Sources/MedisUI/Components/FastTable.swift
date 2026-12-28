import AppKit
import SwiftUI

/// An `NSTableView` that reads rows on demand, so its cost depends on the visible rows and not on the row count.
struct FastTable: NSViewRepresentable {
    struct Column: Equatable {
        var id: String
        var title = ""
        var width: CGFloat = 100
        var isFlexible = false
    }

    struct MenuItem {
        var title: String
        var symbol: String?
        var isDestructive = false
        var action: () -> Void
    }

    var label: String
    var columns: [Column]
    var rowCount: Int
    /// A new number reloads every row.
    var revision: Int
    /// A new number redraws the visible rows in place.
    var contentRevision = 0
    var selectedRow: Int?
    var rowHeight: CGFloat = 24
    var cell: (_ row: Int, _ column: String) -> FastCell.Content
    var onSelect: (Int?) -> Void
    var onClick: (Int) -> Void = { _ in }
    var onDoubleClick: (Int) -> Void = { _ in }
    var onExpand: ((_ row: Int, _ isExpanding: Bool) -> Void)?
    var onDelete: ((Int) -> Void)?
    var onVisibleRows: (Range<Int>) -> Void = { _ in }
    var menu: (Int) -> [MenuItem] = { _ in [] }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = KeyableTableView()
        table.coordinator = context.coordinator
        table.style = .inset
        table.backgroundColor = .clear
        table.rowHeight = rowHeight
        table.usesAutomaticRowHeights = false
        table.intercellSpacing = NSSize(width: 8, height: 0)
        table.allowsMultipleSelection = false
        table.allowsColumnReordering = false
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.setAccessibilityLabel(label)
        if !columns.contains(where: { !$0.title.isEmpty }) { table.headerView = nil }
        for column in columns {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.id))
            tableColumn.title = column.title
            tableColumn.width = column.width
            tableColumn.minWidth = 40
            tableColumn.resizingMask = column.isFlexible ? [.autoresizingMask, .userResizingMask] : .userResizingMask
            table.addTableColumn(tableColumn)
        }
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.action = #selector(Coordinator.clicked)
        table.doubleAction = #selector(Coordinator.doubleClicked)
        let menu = NSMenu()
        menu.delegate = context.coordinator
        table.menu = menu

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.contentView.postsBoundsChangedNotifications = true
        context.coordinator.attach(table, scroll)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.update(self)
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        private var parent: FastTable
        private weak var table: NSTableView?
        private var revision: Int?
        private var contentRevision: Int?
        private var isUpdating = false
        private var reportedRows: Range<Int>?
        private var reportTask: Task<Void, Never>?

        init(_ parent: FastTable) {
            self.parent = parent
        }

        func attach(_ table: NSTableView, _ scroll: NSScrollView) {
            self.table = table
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(scrolled),
                name: NSView.boundsDidChangeNotification,
                object: scroll.contentView
            )
        }

        func update(_ parent: FastTable) {
            self.parent = parent
            guard let table else { return }
            isUpdating = true
            defer { isUpdating = false }
            if revision != parent.revision {
                revision = parent.revision
                contentRevision = parent.contentRevision
                table.reloadData()
                reportedRows = nil
                scheduleReport()
            } else if contentRevision != parent.contentRevision {
                contentRevision = parent.contentRevision
                refreshVisibleCells()
            }
            if let row = parent.selectedRow, row < table.numberOfRows {
                if table.selectedRow != row {
                    table.selectRowIndexes([row], byExtendingSelection: false)
                    table.scrollRowToVisible(row)
                }
            } else if table.selectedRow >= 0 {
                table.deselectAll(nil)
            }
        }

        private func refreshVisibleCells() {
            guard let table else { return }
            table.enumerateAvailableRowViews { rowView, row in
                guard row >= 0, row < self.parent.rowCount else { return }
                for (index, column) in self.parent.columns.enumerated() {
                    (rowView.view(atColumn: index) as? FastCell)?.content = self.parent.cell(row, column.id)
                }
            }
        }

        @objc private func scrolled() { scheduleReport() }

        /// Waits for the scroll to slow down, so a fast fling asks the server for nothing in between.
        private func scheduleReport() {
            guard reportTask == nil else { return }
            reportTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(60))
                guard let self else { return }
                reportTask = nil
                reportVisibleRows()
            }
        }

        private func reportVisibleRows() {
            guard let table, parent.rowCount > 0 else { return }
            let visible = table.rows(in: table.visibleRect)
            let range = max(visible.location - 20, 0) ..< max(min(visible.location + visible.length + 20, parent.rowCount), max(visible.location - 20, 0))
            guard range != reportedRows else { return }
            reportedRows = range
            parent.onVisibleRows(range)
        }

        func numberOfRows(in _: NSTableView) -> Int { parent.rowCount }

        func tableView(_ table: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            guard let column, row < parent.rowCount else { return nil }
            let cell = table.makeView(withIdentifier: column.identifier, owner: nil) as? FastCell ?? FastCell(identifier: column.identifier)
            cell.content = parent.cell(row, column.identifier.rawValue)
            return cell
        }

        func tableViewSelectionDidChange(_: Notification) {
            guard !isUpdating, let table else { return }
            parent.onSelect(table.selectedRow >= 0 ? table.selectedRow : nil)
        }

        @objc func clicked() {
            guard let table, table.clickedRow >= 0 else { return }
            parent.onClick(table.clickedRow)
        }

        @objc func doubleClicked() {
            guard let table, table.clickedRow >= 0 else { return }
            parent.onDoubleClick(table.clickedRow)
        }

        func handleKey(_ event: NSEvent) -> Bool {
            guard let table, table.selectedRow >= 0 else { return false }
            switch event.specialKey {
            case .delete, .deleteForward, .backspace:
                guard let onDelete = parent.onDelete else { return false }
                onDelete(table.selectedRow)
            case .rightArrow:
                guard let onExpand = parent.onExpand else { return false }
                onExpand(table.selectedRow, true)
            case .leftArrow:
                guard let onExpand = parent.onExpand else { return false }
                onExpand(table.selectedRow, false)
            case .carriageReturn, .enter:
                parent.onDoubleClick(table.selectedRow)
            default:
                return false
            }
            return true
        }

        @objc private func menuItemChosen(_ item: NSMenuItem) {
            (item.representedObject as? () -> Void)?()
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let table, table.clickedRow >= 0 else { return }
            for item in parent.menu(table.clickedRow) {
                let menuItem = NSMenuItem(title: item.title, action: #selector(menuItemChosen), keyEquivalent: "")
                menuItem.target = self
                menuItem.representedObject = item.action
                if let symbol = item.symbol { menuItem.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
                if item.isDestructive {
                    menu.addItem(.separator())
                    menuItem.attributedTitle = NSAttributedString(string: item.title, attributes: [.foregroundColor: NSColor.systemRed])
                }
                menu.addItem(menuItem)
            }
        }
    }
}

private final class KeyableTableView: NSTableView {
    weak var coordinator: FastTable.Coordinator?

    override func resize(withOldSuperviewSize oldSize: NSSize) {
        super.resize(withOldSuperviewSize: oldSize)
        sizeLastColumnToFit()
    }

    override func keyDown(with event: NSEvent) {
        if coordinator?.handleKey(event) != true { super.keyDown(with: event) }
    }
}
