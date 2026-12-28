import SwiftUI

public struct AboutView: View {
    private let info = AppInfo()

    public init() {}

    public var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 2) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 110)
                    .padding(.bottom, 8)
                    .accessibilityHidden(true)
                Text("Medis").font(.title.bold())
                Text("Version \(info.version), \(info.year)").font(.caption).foregroundStyle(.tertiary)
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 5) {
                row("Build") { Text(info.build) }
                row("GitHub") { Link("Aayush9029", destination: AppInfo.profile) }
                row("Source") { Link("medis", destination: AppInfo.repository) }
                row("Designed by") { Link("Aayush", destination: AppInfo.website) }
                row("Original by") { Link("luin", destination: AppInfo.original) }
                row("Made in") { Text("Toronto, CA") }
            }
            .font(.subheadline)
            VStack(spacing: 2) {
                Link("aayush.art", destination: AppInfo.website).font(.subheadline)
                Text("Copyright © Aayush Pokharel, \(info.year)\nCopyright © Zihua Li, 2016–2022")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .foregroundStyle(.primary)
        .tint(.secondary)
        .frame(width: 280, height: 420)
        .containerBackground(.ultraThinMaterial, for: .window)
    }

    private func row(_ label: String, @ViewBuilder value: () -> some View) -> some View {
        GridRow {
            Text(label).gridColumnAlignment(.trailing)
            value().foregroundStyle(.secondary)
        }
    }
}
