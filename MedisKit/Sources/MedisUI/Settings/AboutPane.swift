import SwiftUI

struct AboutPane: View {
    private let info = AppInfo()

    var body: some View {
        SettingsForm {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Medis").font(.title3.weight(.semibold))
                        Text("Version \(info.version) (\(info.build))").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                Link("Source code", destination: AppInfo.repository)
                Link("Aayush9029 on GitHub", destination: AppInfo.profile)
                Link("aayush.art", destination: AppInfo.website)
                Link("Original Medis by luin", destination: AppInfo.original)
            }
            .foregroundStyle(.tint)
        }
    }
}
