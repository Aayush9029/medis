import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case performance
    case about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .performance: "Performance"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .performance: "gauge.with.dots.needle.67percent"
        case .about: "info.circle"
        }
    }

    var tint: Color {
        switch self {
        case .general: .gray
        case .performance: .red
        case .about: .blue
        }
    }
}
