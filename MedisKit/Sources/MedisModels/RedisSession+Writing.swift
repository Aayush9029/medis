import Foundation
import RedisClient
import RESP

public enum EditError: Error, Equatable, LocalizedError {
    case conflict
    case alreadyExists(String)
    case invalidNumber(String)

    public var errorDescription: String? {
        switch self {
        case .conflict: "Someone else changed this value after you opened it."
        case let .alreadyExists(name): "“\(name)” already exists."
        case let .invalidNumber(text): "“\(text)” isn’t a number."
        }
    }
}

public extension RedisSession {
    /// Saves a string or JSON document and keeps its expiration.
    ///
    /// When `expected` is set, the server refuses the write if the stored value is different.
    func save(_ value: Bytes, to key: Bytes, type: KeyType, expected: Bytes?) async throws {
        if type == .json {
            if let expected, try await run(Command("JSON.GET", .bytes(key))).bytes != expected { throw EditError.conflict }
            _ = try await run(Command("JSON.SET", .bytes(key), "$", .bytes(value)))
            return
        }
        guard let expected else {
            _ = try await evaluate("""
            local ttl = redis.call('PTTL', KEYS[1])
            redis.call('SET', KEYS[1], ARGV[1])
            if ttl > 0 then redis.call('PEXPIRE', KEYS[1], ttl) end
            return 1
            """, key, [.bytes(value)])
            return
        }
        if server.supportsConditionalSet {
            let reply = try await run(Command("SET", .bytes(key), .bytes(value), "IFEQ", .bytes(expected), "KEEPTTL"))
            if reply.isNull { throw EditError.conflict }
            return
        }
        try await expectOne(evaluate("""
        if redis.call('GET', KEYS[1]) ~= ARGV[2] then return 0 end
        local ttl = redis.call('PTTL', KEYS[1])
        redis.call('SET', KEYS[1], ARGV[1])
        if ttl > 0 then redis.call('PEXPIRE', KEYS[1], ttl) end
        return 1
        """, key, [.bytes(value), .bytes(expected)]))
    }

    /// Changes the value of a member that the table shows.
    func save(_ value: Bytes, to member: Member, of key: Bytes, type: KeyType) async throws {
        switch type {
        case .hash:
            if member.expiration != nil, server.product == .redis, server.isAtLeast(8) {
                _ = try await run(Command("HSETEX", .bytes(key), "KEEPTTL", "FIELDS", 1, .bytes(member.name), .bytes(value)))
            } else {
                _ = try await run(Command("HSET", .bytes(key), .bytes(member.name), .bytes(value)))
            }
        case .list:
            try await expectOne(evaluate("""
            if redis.call('LINDEX', KEYS[1], ARGV[1]) ~= ARGV[2] then return 0 end
            redis.call('LSET', KEYS[1], ARGV[1], ARGV[3])
            return 1
            """, key, [.bytes(member.name), .bytes(member.value ?? []), .bytes(value)]))
        case .array:
            _ = try await run(Command("ARSET", .bytes(key), .bytes(member.name), .bytes(value)))
        case .set, .sortedSet:
            try await rename(member, to: value, of: key, type: type)
        default:
            throw CocoaError(.featureUnsupported)
        }
    }

    func rename(_ member: Member, to name: Bytes, of key: Bytes, type: KeyType) async throws {
        guard name != member.name else { return }
        let script: String
        switch type {
        case .hash:
            script = """
            if redis.call('HEXISTS', KEYS[1], ARGV[2]) == 1 then return 0 end
            local value = redis.call('HGET', KEYS[1], ARGV[1])
            if not value then return -1 end
            redis.call('HSET', KEYS[1], ARGV[2], value)
            redis.call('HDEL', KEYS[1], ARGV[1])
            return 1
            """
        case .set:
            script = """
            if redis.call('SISMEMBER', KEYS[1], ARGV[2]) == 1 then return 0 end
            if redis.call('SREM', KEYS[1], ARGV[1]) == 0 then return -1 end
            redis.call('SADD', KEYS[1], ARGV[2])
            return 1
            """
        case .sortedSet:
            script = """
            if redis.call('ZSCORE', KEYS[1], ARGV[2]) then return 0 end
            local score = redis.call('ZSCORE', KEYS[1], ARGV[1])
            if not score then return -1 end
            redis.call('ZADD', KEYS[1], score, ARGV[2])
            redis.call('ZREM', KEYS[1], ARGV[1])
            return 1
            """
        default:
            throw CocoaError(.featureUnsupported)
        }
        let result = try await evaluate(script, key, [.bytes(member.name), .bytes(name)]).int
        if result == 0 { throw EditError.alreadyExists(String(decoding: name, as: UTF8.self)) }
        if result == -1 { throw EditError.conflict }
    }

    func setScore(_ score: Double, of member: Member, in key: Bytes) async throws {
        _ = try await run(Command("ZADD", .bytes(key), "XX", .text(Reply.format(score)), .bytes(member.name)))
    }

    func add(name: Bytes, value: Bytes, to key: Bytes, type: KeyType) async throws {
        let reply: Reply
        switch type {
        case .hash:
            reply = try await run(Command("HSETNX", .bytes(key), .bytes(name), .bytes(value)))
        case .list:
            reply = try await run(Command("RPUSH", .bytes(key), .bytes(value)))
        case .set:
            reply = try await run(Command("SADD", .bytes(key), .bytes(name)))
        case .sortedSet:
            let score = String(decoding: value, as: UTF8.self)
            guard Double(score) != nil else { throw EditError.invalidNumber(score) }
            reply = try await run(Command("ZADD", .bytes(key), "NX", .text(score), .bytes(name)))
        case .stream:
            _ = try await run(Command("XADD", .bytes(key), "*", .bytes(name), .bytes(value)))
            return
        case .timeSeries:
            let sample = String(decoding: value, as: UTF8.self)
            guard Double(sample) != nil else { throw EditError.invalidNumber(sample) }
            _ = try await run(Command("TS.ADD", .bytes(key), name.isEmpty ? "*" : .bytes(name), .text(sample)))
            return
        case .array:
            _ = try await run(name.isEmpty ? Command("ARINSERT", .bytes(key), .bytes(value)) : Command("ARSET", .bytes(key), .bytes(name), .bytes(value)))
            return
        default:
            throw CocoaError(.featureUnsupported)
        }
        if reply.int == 0 { throw EditError.alreadyExists(String(decoding: name, as: UTF8.self)) }
    }

    func delete(_ member: Member, from key: Bytes, type: KeyType) async throws {
        let command: Command
        switch type {
        case .hash: command = Command("HDEL", .bytes(key), .bytes(member.name))
        case .set: command = Command("SREM", .bytes(key), .bytes(member.name))
        case .sortedSet: command = Command("ZREM", .bytes(key), .bytes(member.name))
        case .stream: command = Command("XDEL", .bytes(key), .bytes(member.name))
        case .vectorSet: command = Command("VREM", .bytes(key), .bytes(member.name))
        case .array: command = Command("ARDEL", .bytes(key), .bytes(member.name))
        case .timeSeries: command = Command("TS.DEL", .bytes(key), .bytes(member.name), .bytes(member.name))
        case .list:
            // Lists have no delete by index. Mark the item with a unique value, then remove the mark.
            try await expectOne(evaluate("""
            if redis.call('LINDEX', KEYS[1], ARGV[1]) ~= ARGV[2] then return 0 end
            redis.call('LSET', KEYS[1], ARGV[1], ARGV[3])
            redis.call('LREM', KEYS[1], 1, ARGV[3])
            return 1
            """, key, [.bytes(member.name), .bytes(member.value ?? []), .text("medis-deleted-\(UUID().uuidString)")]))
            return
        default:
            throw CocoaError(.featureUnsupported)
        }
        _ = try await run(command)
    }

    func create(_ key: Bytes, type: KeyType) async throws {
        guard try await run(Command("EXISTS", .bytes(key))).int == 0 else {
            throw EditError.alreadyExists(String(decoding: key, as: UTF8.self))
        }
        let command: Command = switch type {
        case .hash: Command("HSET", .bytes(key), "field", "value")
        case .list: Command("RPUSH", .bytes(key), "item")
        case .set: Command("SADD", .bytes(key), "member")
        case .sortedSet: Command("ZADD", .bytes(key), 0, "member")
        case .stream: Command("XADD", .bytes(key), "*", "field", "value")
        case .json: Command("JSON.SET", .bytes(key), "$", "{}", "NX")
        case .timeSeries: Command("TS.CREATE", .bytes(key))
        case .array: Command("ARINSERT", .bytes(key), "item")
        default: Command("SET", .bytes(key), "", "NX")
        }
        _ = try await run(command)
    }

    func rename(_ key: Bytes, to name: Bytes) async throws {
        guard name != key else { return }
        if try await run(Command("RENAMENX", .bytes(key), .bytes(name))).int == 0 {
            throw EditError.alreadyExists(String(decoding: name, as: UTF8.self))
        }
    }

    func duplicate(_ key: Bytes, to name: Bytes) async throws {
        let copied: Int?
        if server.product == .valkey || server.isAtLeast(6, 2) {
            copied = try await run(Command("COPY", .bytes(key), .bytes(name))).int
        } else {
            copied = try await run(Command("EVAL", .text("""
            if redis.call('EXISTS', KEYS[2]) == 1 then return 0 end
            local ttl = redis.call('PTTL', KEYS[1])
            redis.call('RESTORE', KEYS[2], ttl > 0 and ttl or 0, redis.call('DUMP', KEYS[1]))
            return 1
            """), 2, .bytes(key), .bytes(name))).int
        }
        if copied == 0 { throw EditError.alreadyExists(String(decoding: name, as: UTF8.self)) }
    }

    /// Sets the expiration in milliseconds, or removes it.
    func expire(_ key: Bytes, after milliseconds: Int?) async throws {
        if let milliseconds {
            _ = try await run(Command("PEXPIRE", .bytes(key), .int(milliseconds)))
        } else {
            _ = try await run(Command("PERSIST", .bytes(key)))
        }
    }

    /// Frees the memory on a background thread of the server, so a large key doesn’t stall it.
    func delete(_ keys: [Bytes]) async throws {
        let name = server.product != .redis || server.isAtLeast(4) ? "UNLINK" : "DEL"
        for start in stride(from: 0, to: keys.count, by: 500) {
            try Task.checkCancellation()
            let batch = keys[start ..< min(start + 500, keys.count)]
            _ = try await send([Command(name, arguments: batch.map { .bytes($0) })], .bulk)[0].checked()
        }
    }

    private func evaluate(_ script: String, _ key: Bytes, _ arguments: [Command.Argument]) async throws -> Reply {
        try await run(Command("EVAL", arguments: [.text(script), 1, .bytes(key)] + arguments))
    }

    private func expectOne(_ reply: Reply) throws {
        if reply.int != 1 { throw EditError.conflict }
    }
}
