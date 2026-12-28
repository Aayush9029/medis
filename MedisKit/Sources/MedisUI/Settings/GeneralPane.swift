import MedisModels
import Sharing
import SwiftUI

struct GeneralPane: View {
    @Shared(.groupsKeys) private var groupsKeys
    @Shared(.keySeparator) private var keySeparator
    @Shared(.startsReadOnly) private var startsReadOnly
    @Shared(.confirmsDangerousCommands) private var confirmsDangerousCommands

    var body: some View {
        SettingsForm {
            Section("Key list") {
                Toggle("Group keys into folders", isOn: Binding($groupsKeys))
                TextField("Separator", text: Binding($keySeparator))
                    .disabled(!groupsKeys)
            }
            Section("Safety") {
                Toggle(isOn: Binding($startsReadOnly)) {
                    Text("Make new connections read-only")
                    Text("You can change this for each connection.")
                }
                Toggle(isOn: Binding($confirmsDangerousCommands)) {
                    Text("Confirm risky console commands")
                    Text("Asks before FLUSHALL, KEYS and other commands that can block the server or delete data.")
                }
            }
        }
    }
}
