import Foundation
import RESP

extension String {
    /// One line of text for a table cell. Line breaks become visible marks.
    init(cell bytes: Bytes, limit: Int = 400) {
        let text = String(decoding: bytes.prefix(limit), as: UTF8.self)
        self = text.contains(where: \.isNewline) ? text.replacing("\r\n", with: "⏎").replacing("\n", with: "⏎") : text
    }

    init(bytes count: Int) {
        self = count.formatted(.byteCount(style: .memory))
    }

    /// The largest two units of a duration in milliseconds.
    init(milliseconds: Int) {
        guard milliseconds >= 1000 else {
            self = "\(milliseconds) ms"
            return
        }
        self = Duration.milliseconds(milliseconds).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
    }
}
