import MedisFeatures
import SwiftUI

struct ConsoleEntryView: View {
    let entry: ConsoleModel.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tint)
                Text(entry.input).fontWeight(.semibold)
                Spacer()
                if let duration = entry.duration {
                    Text(duration.formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow, fractionalPart: .show(length: 1))))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            switch entry.result {
            case .running: ProgressView().controlSize(.mini)
            case let .success(text): Text(text).foregroundStyle(.secondary)
            case let .failure(text): Text(text).foregroundStyle(.red)
            }
        }
        .font(.callout.monospaced())
        .textSelection(.enabled)
    }
}
