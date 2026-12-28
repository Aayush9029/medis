import AppKit
import MedisModels
import SwiftUI

extension KeyType {
    var symbol: String {
        switch self {
        case .string: "textformat"
        case .list: "list.number"
        case .set: "circle.grid.2x2"
        case .sortedSet: "chart.bar.xaxis"
        case .hash: "number"
        case .stream: "water.waves"
        case .json: "curlybraces"
        case .vectorSet: "point.3.connected.trianglepath.dotted"
        case .timeSeries: "chart.xyaxis.line"
        case .array: "square.grid.3x1.below.line.grid.1x2"
        case .bloom, .cuckoo: "line.3.horizontal.decrease.circle"
        case .countMinSketch, .topK, .tDigest: "function"
        case .missing: "questionmark"
        case .other: "shippingbox"
        }
    }

    var nsColor: NSColor {
        switch self {
        case .string: .systemBlue
        case .list: .systemGreen
        case .set: .systemOrange
        case .sortedSet: .systemPink
        case .hash: .systemPurple
        case .stream: .systemTeal
        case .json: .systemYellow
        case .vectorSet: .systemIndigo
        case .timeSeries: .systemMint
        case .array: .systemCyan
        default: .systemGray
        }
    }

    var color: Color { Color(nsColor: nsColor) }
}

extension ServerProfile.Tint {
    var color: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .blue: .blue
        case .purple: .purple
        case .gray: .gray
        }
    }
}
