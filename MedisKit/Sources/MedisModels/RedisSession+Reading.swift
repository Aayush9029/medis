import Foundation
import RedisClient
import RESP

public extension RedisSession {
    static let documentLimit = 4 << 20
    static let pageSize = 500

    func types(of keys: [Bytes]) async throws -> [KeyType] {
        try await send(keys.map { Command("TYPE", .bytes($0)) }, .interactive).map { KeyType(name: $0.string ?? "none") }
    }

    /// Reads the facts and the first page of a key. With a correct type hint this is one round trip.
    func open(_ key: Bytes, hint: KeyType?, isNewestFirst: Bool = true, readsAll: Bool = false, isWatched: Bool = false) async throws -> OpenedKey {
        var type = hint ?? .missing
        if hint == nil { type = try await types(of: [key])[0] }
        for _ in 0 ..< 3 {
            guard type != .missing else { return OpenedKey(summary: KeySummary(type: .missing), content: .unavailable("This key no longer exists.")) }
            let page = pageCommand(key, type, cursor: nil, isDescending: isNewestFirst, readsAll: readsAll)
            var commands = [
                Command("TYPE", .bytes(key)),
                Command("PTTL", .bytes(key)),
                Command("OBJECT", "ENCODING", .bytes(key)),
                Command("MEMORY", "USAGE", .bytes(key)),
            ]
            if let length = type.lengthCommand { commands.append(Command(length, .bytes(key))) }
            if let page { commands.append(page) }
            let replies = isWatched ? try await watch(commands) : try await send(commands, .interactive)

            let actual = KeyType(name: replies[0].string ?? "none")
            guard actual == type else {
                type = actual
                continue
            }
            var summary = KeySummary(type: type)
            summary.expiration = replies[1].int.flatMap { $0 >= 0 ? $0 : nil }
            summary.encoding = replies[2].error == nil ? replies[2].string : nil
            summary.memory = replies[3].int
            if type.lengthCommand != nil { summary.length = replies[4].int }

            guard page != nil else {
                return OpenedKey(summary: summary, content: .unavailable("Medis can’t show \(type.title) values. Use the console instead."))
            }
            let reply = try replies[replies.count - 1].checked()
            if type.isDocument {
                let bytes = reply.bytes ?? []
                if type == .json { summary.length = bytes.count }
                return OpenedKey(summary: summary, content: .document(bytes, isTruncated: type == .string && (summary.length ?? 0) > bytes.count))
            }
            var parsed = self.page(reply, type, firstRow: 0, offset: 0, length: summary.length)
            parsed.members = await addingExpirations(parsed.members, key: key, type: type)
            return OpenedKey(summary: summary, content: .members(parsed))
        }
        throw RESPError.server("This key keeps changing its type.")
    }

    func members(
        of key: Bytes,
        _ type: KeyType,
        after cursor: MemberPage.Cursor,
        firstRow: Int,
        isNewestFirst: Bool = true
    ) async throws -> MemberPage {
        guard let command = pageCommand(key, type, cursor: cursor, isDescending: isNewestFirst, readsAll: false) else {
            return MemberPage(members: [])
        }
        let reply = try await run(command)
        var offset = 0
        if case let .offset(start) = cursor { offset = start }
        var page = page(reply, type, firstRow: firstRow, offset: offset, length: nil)
        page.members = await addingExpirations(page.members, key: key, type: type)
        return page
    }

    func similar(to element: Bytes, in key: Bytes, count: Int = 50) async throws -> [Member] {
        let reply = try await run(Command("VSIM", .bytes(key), "ELE", .bytes(element), "WITHSCORES", "COUNT", .int(count)))
        return reply.pairs.enumerated().map { Member(id: $0, name: $1.key.bytes ?? [], score: $1.value.double) }
    }

    private func pageCommand(_ key: Bytes, _ type: KeyType, cursor: MemberPage.Cursor?, isDescending: Bool, readsAll: Bool) -> Command? {
        let key = Command.Argument.bytes(key)
        let size = Self.pageSize
        var scan: UInt64 = 0
        var offset = 0
        var before: String?
        switch cursor {
        case let .scan(value): scan = value
        case let .offset(value): offset = value
        case let .before(value): before = value
        case nil: break
        }
        switch type {
        case .string:
            return readsAll ? Command("GET", key) : Command("GETRANGE", key, 0, .int(Self.documentLimit - 1))
        case .json:
            return Command("JSON.GET", key)
        case .hash:
            return Command("HSCAN", key, .text(String(scan)), "COUNT", .int(size))
        case .set:
            return Command("SSCAN", key, .text(String(scan)), "COUNT", .int(size))
        case .list:
            return Command("LRANGE", key, .int(offset), .int(offset + size - 1))
        case .sortedSet:
            let name = isDescending ? "ZREVRANGE" : "ZRANGE"
            return Command(name, key, .int(offset), .int(offset + size - 1), "WITHSCORES")
        case .array:
            return Command("ARSCAN", key, .int(offset), .text("4294967295"), "LIMIT", .int(size))
        case .stream:
            return Command("XREVRANGE", key, .text(before.map { "(" + $0 } ?? "+"), "-", "COUNT", .int(size))
        case .timeSeries:
            return Command("TS.REVRANGE", key, "-", .text(before ?? "+"), "COUNT", .int(size))
        case .vectorSet:
            return server.isAtLeast(8, 4)
                ? Command("VRANGE", key, .text(before.map { "(" + $0 } ?? "-"), "+", .int(size))
                : Command("VRANDMEMBER", key, .int(size))
        default:
            return type.infoCommand.map { Command($0, key) }
        }
    }

    private func page(_ reply: Reply, _ type: KeyType, firstRow: Int, offset: Int, length: Int?) -> MemberPage {
        let size = Self.pageSize
        switch type {
        case .hash, .set:
            let parts = reply.children
            guard parts.count == 2 else { return MemberPage(members: []) }
            let next = parts[0].string.flatMap(UInt64.init) ?? 0
            let members = type == .hash
                ? parts[1].pairs.enumerated().map { Member(id: firstRow + $0, name: $1.key.bytes ?? [], value: $1.value.bytes) }
                : parts[1].children.enumerated().map { Member(id: firstRow + $0, name: $1.bytes ?? []) }
            return MemberPage(members: members, next: next == 0 ? nil : .scan(next))

        case .list:
            let members = reply.children.enumerated().map {
                Member(id: firstRow + $0, name: Bytes(String(offset + $0).utf8), value: $1.bytes)
            }
            return MemberPage(members: members, next: members.count < size ? nil : .offset(offset + size))

        case .sortedSet:
            let members = reply.pairs.enumerated().map {
                Member(id: firstRow + $0, name: $1.key.bytes ?? [], score: $1.value.double)
            }
            return MemberPage(members: members, next: members.count < size ? nil : .offset(offset + size))

        case .array:
            let members = reply.pairs.enumerated().map { Member(id: firstRow + $0, name: $1.key.bytes ?? [], value: $1.value.bytes) }
            let last = reply.pairs.last?.key.int
            return MemberPage(members: members, next: members.count < size ? nil : last.map { .offset($0 + 1) })

        case .stream:
            let members = reply.children.enumerated().map { row, entry in
                let parts = entry.children
                return Member(id: firstRow + row, name: parts.first?.bytes ?? [], value: parts.last.map(Self.fieldsJSON))
            }
            let last = members.last.map { String(decoding: $0.name, as: UTF8.self) }
            return MemberPage(members: members, next: members.count < size ? nil : last.map { .before($0) })

        case .timeSeries:
            let members = reply.pairs.enumerated().map {
                Member(id: firstRow + $0, name: $1.key.bytes ?? [], value: $1.value.bytes, score: $1.value.double)
            }
            let last = reply.pairs.last?.key.int
            return MemberPage(members: members, next: members.count < size ? nil : last.map { .before(String($0 - 1)) })

        case .vectorSet:
            let members = reply.children.enumerated().map { Member(id: firstRow + $0, name: $1.bytes ?? []) }
            let last = members.last.map { String(decoding: $0.name, as: UTF8.self) }
            let hasMore = server.isAtLeast(8, 4) && members.count == size
            return MemberPage(members: members, next: hasMore ? last.map { .before($0) } : nil)

        default:
            return MemberPage(members: reply.pairs.enumerated().map {
                Member(id: firstRow + $0, name: $1.key.bytes ?? [], value: $1.value.bytes ?? Bytes(ReplyText.format($1.value).utf8))
            })
        }
    }

    private static func fieldsJSON(_ fields: Reply) -> Bytes {
        var output = Bytes("{".utf8)
        for (index, pair) in fields.pairs.enumerated() {
            if index > 0 { output += Bytes(", ".utf8) }
            output += quoted(pair.key.string ?? "") + Bytes(": ".utf8) + quoted(pair.value.string ?? "")
        }
        return output + Bytes("}".utf8)
    }

    private static func quoted(_ text: String) -> Bytes {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? Bytes(encoder.encode(text))) ?? Bytes("\"\"".utf8)
    }

    private func addingExpirations(_ members: [Member], key: Bytes, type: KeyType) async -> [Member] {
        let command: (name: String, keyword: String)? = switch type {
        case .hash where server.supportsFieldExpiration: ("HPTTL", "FIELDS")
        case .set where server.supportsMemberExpiration: ("SPTTL", "MEMBERS")
        default: nil
        }
        guard let command, !members.isEmpty else { return members }
        let arguments: [Command.Argument] = [.bytes(key), .text(command.keyword), .int(members.count)] + members.map { .bytes($0.name) }
        guard let reply = try? await run(Command(command.name, arguments: arguments)), reply.count == members.count else { return members }
        return zip(members, reply.children).map { member, expiration in
            var member = member
            member.expiration = expiration.int.flatMap { $0 >= 0 ? $0 : nil }
            return member
        }
    }
}
