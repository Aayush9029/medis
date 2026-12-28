import Dependencies
import Foundation
import MedisModels
import Sharing

public enum LaunchEnvironment {
    /// UI tests set `MEDIS_UI_TEST`, so they never read or change saved connections, settings or passwords.
    public static func prepare() {
        guard ProcessInfo.processInfo.environment["MEDIS_UI_TEST"] != nil else { return }
        prepareDependencies {
            $0.defaultFileStorage = .inMemory
            $0.defaultAppStorage = .inMemory
            $0.secrets = .previewValue
        }
    }
}
