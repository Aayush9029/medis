import Foundation
import IdentifiedCollections
import Sharing
import Tagged

public extension SharedKey where Self == FileStorageKey<IdentifiedArrayOf<ServerProfile>>.Default {
    static var profiles: Self {
        Self[.fileStorage(.applicationSupportDirectory.appending(components: "Medis", "connections.json")), default: []]
    }
}

public extension SharedKey where Self == AppStorageKey<Bool>.Default {
    static var groupsKeys: Self { Self[.appStorage("groupsKeys"), default: true] }
    static var updatesLive: Self { Self[.appStorage("updatesLive"), default: true] }
    static var confirmsDangerousCommands: Self { Self[.appStorage("confirmsDangerousCommands"), default: true] }
    static var startsReadOnly: Self { Self[.appStorage("startsReadOnly"), default: false] }
}

public extension SharedKey where Self == AppStorageKey<String>.Default {
    static var keySeparator: Self { Self[.appStorage("keySeparator"), default: ":"] }
}

public extension SharedKey where Self == AppStorageKey<Int>.Default {
    static var keyLimit: Self { Self[.appStorage("keyLimit"), default: 2_000_000] }
    static var scanCount: Self { Self[.appStorage("scanCount"), default: 1000] }
}
