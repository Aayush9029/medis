import MedisModels
import Sharing
import SwiftUI

struct PerformancePane: View {
    @Shared(.keyLimit) private var keyLimit
    @Shared(.scanCount) private var scanCount
    @Shared(.updatesLive) private var updatesLive

    var body: some View {
        SettingsForm {
            Section("Loading") {
                Picker(selection: Binding($keyLimit)) {
                    ForEach([100_000, 500_000, 2_000_000, 10_000_000], id: \.self) { Text($0.formatted()).tag($0) }
                } label: {
                    Text("Load up to")
                    Text("A million keys use about 30 MB of memory.")
                }
                Picker(selection: Binding($scanCount)) {
                    Text("Gentle").tag(250)
                    Text("Balanced").tag(1000)
                    Text("Fast").tag(4000)
                } label: {
                    Text("Scan speed")
                    Text("Faster scans hold the server longer with each call. Medis slows down when the server gets busy.")
                }
            }
            Section("Updates") {
                Toggle(isOn: Binding($updatesLive)) {
                    Text("Update the open value live")
                    Text("The server tells Medis when the open key changes. This needs Redis 6 or later.")
                }
            }
        }
    }
}
