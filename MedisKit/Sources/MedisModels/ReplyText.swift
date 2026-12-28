import RESP

/// Formats replies the way `redis-cli` does.
public enum ReplyText {
    public static func format(_ reply: Reply, limit: Int = 200_000) -> String {
        var output = ""
        append(reply, indent: "", to: &output, limit: limit)
        return output
    }

    private static func append(_ reply: Reply, indent: String, to output: inout String, limit: Int) {
        guard output.utf8.count < limit else {
            if !output.hasSuffix("…") { output += "…" }
            return
        }
        switch reply.kind {
        case .null: output += "(nil)"
        case .integer: output += "(integer) \(reply.int ?? 0)"
        case .double: output += "(double) \(reply.string ?? "")"
        case .boolean: output += reply.int == 1 ? "(true)" : "(false)"
        case .error: output += "(error) \(reply.string ?? "")"
        case .simple, .verbatim, .bigNumber: output += reply.string ?? ""
        case .bulk: output += quoted(reply.bytes ?? [], limit: limit)
        case .array, .set, .push, .attribute: appendItems(reply.children, indent, &output, limit)
        case .map: appendPairs(reply.pairs, indent, &output, limit)
        }
    }

    private static func appendItems(_ items: [Reply], _ indent: String, _ output: inout String, _ limit: Int) {
        guard !items.isEmpty else {
            output += "(empty)"
            return
        }
        let width = String(items.count).count
        for (index, item) in items.enumerated() {
            guard output.utf8.count < limit else {
                output += "\n\(indent)…"
                return
            }
            if index > 0 { output += "\n" + indent }
            let number = String(index + 1)
            let label = String(repeating: " ", count: width - number.count) + number + ") "
            output += label
            append(item, indent: indent + String(repeating: " ", count: label.count), to: &output, limit: limit)
        }
    }

    private static func appendPairs(_ pairs: [(key: Reply, value: Reply)], _ indent: String, _ output: inout String, _ limit: Int) {
        guard !pairs.isEmpty else {
            output += "(empty)"
            return
        }
        for (index, pair) in pairs.enumerated() {
            guard output.utf8.count < limit else {
                output += "\n\(indent)…"
                return
            }
            if index > 0 { output += "\n" + indent }
            append(pair.key, indent: indent, to: &output, limit: limit)
            output += " => "
            append(pair.value, indent: indent + "    ", to: &output, limit: limit)
        }
    }

    static func quoted(_ bytes: Bytes, limit: Int) -> String {
        guard let text = String(validating: bytes.prefix(limit), as: UTF8.self) else {
            let digits = Array("0123456789abcdef")
            return "\"" + bytes.prefix(limit / 4).map { byte in
                0x20 ..< 0x7F ~= byte && byte != 0x22 && byte != 0x5C
                    ? String(UnicodeScalar(byte))
                    : "\\x\(digits[Int(byte >> 4)])\(digits[Int(byte & 0xF)])"
            }.joined() + "\""
        }
        return "\"" + text.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"").replacing("\n", with: "\\n").replacing("\r", with: "\\r") + "\""
    }
}
