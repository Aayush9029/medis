import Charts
import MedisFeatures
import SwiftUI

struct MonitorView: View {
    let model: MonitorModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let failure = model.failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)], spacing: 14) {
                    MetricCard(title: "Commands per second", value: latest?.operations.formatted(.number.precision(.fractionLength(0))) ?? "–", samples: model.samples, metric: \.operations, tint: .red)
                    MetricCard(title: "Memory", value: latest.map { String(bytes: Int($0.memory)) } ?? "–", samples: model.samples, metric: \.memory, tint: .purple)
                    MetricCard(title: "Clients", value: latest?.clients.formatted() ?? "–", samples: model.samples, metric: \.clients, tint: .blue)
                    MetricCard(title: "Network out", value: latest.map { "\($0.output.formatted(.number.precision(.fractionLength(1)))) KB/s" } ?? "–", samples: model.samples, metric: \.output, tint: .teal)
                }
                facts
                slowCommands
                clients
            }
            .padding(20)
        }
        .task { await model.task() }
    }

    private var latest: MonitorModel.Sample? { model.samples.last }

    private var facts: some View {
        GroupBox("Server") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), alignment: .leading)], alignment: .leading, spacing: 10) {
                fact("Version", "\(model.info.product.rawValue) \(model.info.version)")
                fact("Uptime", model.info.fields["uptime_in_seconds"].flatMap { Int($0) }.map { String(milliseconds: $0 * 1000) })
                fact("Role", model.info.fields["role"])
                fact("Hit rate", model.hitRate?.formatted(.percent.precision(.fractionLength(1))))
                fact("Peak memory", model.info.fields["used_memory_peak"].flatMap { Int($0) }.map { String(bytes: $0) })
                fact("Memory limit", model.info.fields["maxmemory"].flatMap { Int($0) }.map { $0 == 0 ? "None" : String(bytes: $0) })
                fact("Eviction", model.info.fields["maxmemory_policy"])
                fact("Evicted keys", model.info.fields["evicted_keys"])
                fact("Expired keys", model.info.fields["expired_keys"])
                fact("Fragmentation", model.info.fields["mem_fragmentation_ratio"])
            }
            .padding(8)
        }
    }

    @ViewBuilder
    private func fact(_ title: String, _ value: String?) -> some View {
        if let value {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.callout.monospacedDigit()).textSelection(.enabled)
            }
        }
    }

    private var slowCommands: some View {
        GroupBox("Slow commands") {
            if model.slowCommands.isEmpty {
                Text("The slow log is empty.").foregroundStyle(.secondary).padding(8).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Table(model.slowCommands) {
                    TableColumn("Time") { Text($0.date.formatted(date: .abbreviated, time: .standard)) }.width(150)
                    TableColumn("Duration") { Text(Duration.microseconds($0.microseconds).formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow, fractionalPart: .show(length: 1)))) }.width(80)
                    TableColumn("Command") { Text($0.command).font(.callout.monospaced()).lineLimit(1).help($0.command) }
                }
                .frame(height: 220)
            }
        }
    }

    private var clients: some View {
        GroupBox("Clients") {
            Table(model.clients) {
                TableColumn("Address", value: \.address).width(150)
                TableColumn("Name", value: \.name)
                TableColumn("Library", value: \.library)
                TableColumn("Database", value: \.database).width(70)
                TableColumn("Idle") { Text(String(milliseconds: $0.idle * 1000)) }.width(80)
                TableColumn("Last command", value: \.command)
            }
            .frame(height: 220)
        }
    }
}
