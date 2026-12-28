public enum HexDump {
    /// The classic layout: offset, sixteen bytes and their printable characters.
    public static func text(_ bytes: [UInt8], limit: Int = 1 << 18) -> String {
        let digits = Array("0123456789abcdef".utf8)
        let count = min(bytes.count, limit)
        var output: [UInt8] = []
        output.reserveCapacity(count / 16 * 78 + 80)
        for line in stride(from: 0, to: count, by: 16) {
            for shift in stride(from: 28, through: 0, by: -4) { output.append(digits[line >> shift & 0xF]) }
            output.append(contentsOf: [0x20, 0x20])
            for index in line ..< line + 16 {
                if index < count {
                    output.append(digits[Int(bytes[index] >> 4)])
                    output.append(digits[Int(bytes[index] & 0xF)])
                } else {
                    output.append(contentsOf: [0x20, 0x20])
                }
                output.append(0x20)
                if index - line == 7 { output.append(0x20) }
            }
            output.append(0x20)
            for index in line ..< min(line + 16, count) {
                output.append(0x20 ..< 0x7F ~= bytes[index] ? bytes[index] : UInt8(ascii: "."))
            }
            output.append(0x0A)
        }
        return String(decoding: output, as: UTF8.self)
    }
}
