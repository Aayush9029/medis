import MedisFeatures
import MedisModels
import SwiftUI

struct KeyHeader: View {
    let model: KeyDetailModel

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.name)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(model.name)
                facts
            }
            Spacer(minLength: 0)
            if model.hasRemoteChange {
                Button("Changed on Server", systemImage: "arrow.triangle.2.circlepath") { Task { await model.reloadButtonTapped() } }
                    .foregroundStyle(.orange)
                    .help("Load the new value. Your edits are lost.")
            }
            if !model.isReadOnly, model.summary?.type.canAddMembers == true {
                Button("Add", systemImage: "plus") { model.addButtonTapped() }
                    .labelStyle(.iconOnly)
                    .help("Add a member")
            }
            Button("Reload", systemImage: "arrow.clockwise") { Task { await model.reloadButtonTapped() } }
                .labelStyle(.iconOnly)
                .help("Load this value again")
        }
    }

    private var facts: some View {
        HStack(spacing: 10) {
            if let summary = model.summary {
                Label(summary.type.title, systemImage: summary.type.symbol)
                    .foregroundStyle(summary.type.color)
                if let length = summary.length {
                    Text(summary.type.isDocument ? length.formatted(.byteCount(style: .file)) : "\(length.formatted()) items")
                }
                if let memory = summary.memory { Text("\(String(bytes: memory)) in memory") }
                if let encoding = summary.encoding { Text(encoding) }
                expiration(summary)
            } else {
                Text(" ")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private func expiration(_ summary: KeySummary) -> some View {
        Button {
            model.expirationButtonTapped()
        } label: {
            if let expiration = summary.expiration {
                TimelineView(.periodic(from: model.summaryDate, by: 1)) { context in
                    let left = expiration - Int(context.date.timeIntervalSince(model.summaryDate) * 1000)
                    Label(left > 0 ? "Expires in \(String(milliseconds: left))" : "Expired", systemImage: "timer")
                        .monospacedDigit()
                }
            } else {
                Label("No expiration", systemImage: "timer")
            }
        }
        .buttonStyle(.plain)
        .disabled(model.isReadOnly)
        .help(model.isReadOnly ? "" : "Change the expiration")
    }
}
