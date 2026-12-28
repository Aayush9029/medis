import Compression
import Foundation

public enum Inflater {
    /// Expands gzip or zlib data, up to `limit` bytes.
    public static func inflate(_ input: [UInt8], limit: Int = 64 << 20) -> [UInt8]? {
        guard let start = payloadOffset(input) else { return nil }
        do {
            var offset = start
            let filter = try InputFilter(.decompress, using: .zlib) { (count: Int) -> Data? in
                guard offset < input.count else { return nil }
                let end = min(offset + count, input.count)
                defer { offset = end }
                return Data(input[offset ..< end])
            }
            var output: [UInt8] = []
            while let chunk = try filter.readData(ofLength: 1 << 16), !chunk.isEmpty {
                output.append(contentsOf: chunk)
                if output.count > limit { return nil }
            }
            return output.isEmpty ? nil : output
        } catch {
            return nil
        }
    }

    public static func isCompressed(_ input: [UInt8]) -> Bool { payloadOffset(input) != nil }

    private static func payloadOffset(_ input: [UInt8]) -> Int? {
        if input.count > 18, input[0] == 0x1F, input[1] == 0x8B, input[2] == 8 {
            let flags = input[3]
            var offset = 10
            if flags & 4 != 0 {
                guard offset + 2 <= input.count else { return nil }
                offset += 2 + Int(input[offset]) + Int(input[offset + 1]) << 8
            }
            for flag: UInt8 in [8, 16] where flags & flag != 0 {
                guard offset < input.count, let end = input[offset...].firstIndex(of: 0) else { return nil }
                offset = end + 1
            }
            if flags & 2 != 0 { offset += 2 }
            return offset < input.count ? offset : nil
        }
        if input.count > 6, input[0] == 0x78, (Int(input[0]) << 8 | Int(input[1])) % 31 == 0, input[1] & 0x20 == 0 {
            return 2
        }
        return nil
    }
}
