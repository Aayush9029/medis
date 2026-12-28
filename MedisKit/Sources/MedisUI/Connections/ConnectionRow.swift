import MedisModels
import SwiftUI

struct ConnectionRow: View {
    let profile: ServerProfile

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.stack.3d.up.fill")
                .foregroundStyle(profile.tint.color.gradient)
            VStack(alignment: .leading, spacing: 1) {
                Text(profile.title)
                    .lineLimit(1)
                Text(profile.address)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if profile.isReadOnly {
                Image(systemName: "lock.fill")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .help("Read-only")
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
