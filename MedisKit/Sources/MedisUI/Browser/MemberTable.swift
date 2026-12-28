import Foundation
import MedisFeatures
import MedisModels
import RESP
import SwiftUI

struct MemberTable: View {
    let model: KeyDetailModel

    var body: some View {
        FastTable(
            label: "Members",
            columns: columns,
            rowCount: model.members.count,
            revision: model.membersRevision,
            selectedRow: model.selectedMember?.id,
            cell: cell,
            onSelect: { row in Task { await model.memberSelected(row.map { model.members[$0] }) } },
            onDelete: canDelete ? { model.deleteMemberButtonTapped(model.members[$0]) } : nil,
            onVisibleRows: { rows in Task { await model.rowsAppeared(rows) } },
            menu: menu
        )
        .id(type)
        .safeAreaBar(edge: .bottom) { footer.padding(.horizontal, 14).padding(.vertical, 8) }
    }

    private var type: KeyType { model.summary?.type ?? .missing }
    private var canDelete: Bool { type.canDeleteMembers && !model.isReadOnly }

    private var columns: [FastTable.Column] {
        switch type {
        case .hash: [.init(id: "name", title: "Field", width: 160), .init(id: "expiration", title: "Expires", width: 70), .init(id: "value", title: "Value", width: 220, isFlexible: true)]
        case .list, .array: [.init(id: "name", title: "Index", width: 60), .init(id: "value", title: "Value", width: 300, isFlexible: true)]
        case .set: [.init(id: "expiration", title: "Expires", width: 70), .init(id: "name", title: "Member", width: 300, isFlexible: true)]
        case .sortedSet, .vectorSet: [.init(id: "score", title: type == .vectorSet ? "Similarity" : "Score", width: 90), .init(id: "name", title: "Member", width: 300, isFlexible: true)]
        case .stream: [.init(id: "name", title: "ID", width: 150), .init(id: "value", title: "Entry", width: 300, isFlexible: true)]
        case .timeSeries: [.init(id: "date", title: "Time", width: 180), .init(id: "value", title: "Value", width: 160, isFlexible: true)]
        default: [.init(id: "name", title: "Property", width: 180), .init(id: "value", title: "Value", width: 220, isFlexible: true)]
        }
    }

    private func cell(_ row: Int, _ column: String) -> FastCell.Content {
        let member = model.members[row]
        switch column {
        case "name": return .init(text: String(cell: member.name), isMonospaced: true, isSecondary: type == .list || type == .array)
        case "value": return .init(text: String(cell: member.value ?? []), isMonospaced: true)
        case "score": return .init(text: member.score.map(Reply.format) ?? "–", isMonospaced: true, isSecondary: true, isRightAligned: true)
        case "expiration": return .init(text: member.expiration.map { String(milliseconds: $0) } ?? "–", isSecondary: true)
        case "date":
            let milliseconds = Double(String(decoding: member.name, as: UTF8.self)) ?? 0
            return .init(text: Date(timeIntervalSince1970: milliseconds / 1000).formatted(date: .abbreviated, time: .standard), isSecondary: true)
        default: return .init(text: "")
        }
    }

    private func menu(_ row: Int) -> [FastTable.MenuItem] {
        let member = model.members[row]
        var items: [FastTable.MenuItem] = []
        if type == .vectorSet {
            items.append(.init(title: "Find Similar", symbol: "sparkle.magnifyingglass") { Task { await model.findSimilarButtonTapped(member) } })
        }
        guard !model.isReadOnly else { return items }
        if [.hash, .set, .sortedSet].contains(type) {
            items.append(.init(title: type == .hash ? "Rename Field…" : "Edit Member…", symbol: "pencil") { model.renameButtonTapped(member) })
        }
        if type == .sortedSet {
            items.append(.init(title: "Edit Score…", symbol: "number") { model.scoreButtonTapped(member) })
        }
        if canDelete {
            items.append(.init(title: "Delete…", symbol: "trash", isDestructive: true) { model.deleteMemberButtonTapped(member) })
        }
        return items
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let origin = model.similarityOrigin {
                Text("Similar to \(String(cell: origin, limit: 60))").lineLimit(1)
                Button("Show All") { Task { await model.reloadButtonTapped() } }
            } else if let length = model.summary?.length, length > model.members.count {
                Text("\(model.members.count.formatted()) of \(length.formatted()) loaded")
            } else {
                Text("\(model.members.count.formatted()) loaded")
            }
            Spacer()
            if type == .sortedSet {
                Button(model.isNewestFirst ? "Highest First" : "Lowest First", systemImage: "arrow.up.arrow.down") {
                    Task { await model.orderButtonTapped() }
                }
            }
        }
        .controlSize(.small)
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .frame(minHeight: 22)
    }
}
