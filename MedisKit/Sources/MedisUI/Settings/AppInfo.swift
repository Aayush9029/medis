import Foundation

struct AppInfo {
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–"
    let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "–"
    let year = Calendar.current.component(.year, from: .now).description

    static let repository = URL(string: "https://github.com/Aayush9029/medis")!
    static let profile = URL(string: "https://github.com/Aayush9029")!
    static let website = URL(string: "https://aayush.art")!
    static let original = URL(string: "https://github.com/luin/medis")!
}
