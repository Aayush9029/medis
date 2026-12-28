import RESP

/// Decides which commands a read-only connection can send. Unknown commands are refused.
public enum CommandPolicy {
    public static func isReadOnly(_ command: Command) -> Bool {
        let name = command.name
        if reads.contains(name) { return true }
        guard let allowed = containers[name], let subcommand = command.subcommand else { return false }
        return allowed.contains(subcommand)
    }

    /// Commands that can stall a busy server, destroy a lot of data, or change how the server runs.
    public static func isDangerous(_ command: Command) -> Bool {
        let name = command.name
        if ["FLUSHALL", "FLUSHDB", "KEYS", "SHUTDOWN", "MONITOR", "DEBUG", "SAVE", "REPLICAOF", "SLAVEOF", "FAILOVER", "SWAPDB", "MIGRATE"].contains(name) {
            return true
        }
        return switch (name, command.subcommand) {
        case ("CONFIG", "SET"), ("CONFIG", "REWRITE"), ("CONFIG", "RESETSTAT"), ("SCRIPT", "FLUSH"), ("FUNCTION", "FLUSH"), ("CLIENT", "KILL"), ("CLIENT", "PAUSE"): true
        default: false
        }
    }

    /// Commands that change the state of the socket and would break the shared connection.
    public static func isUnsupported(_ command: Command) -> Bool {
        switch command.name {
        case "SUBSCRIBE", "PSUBSCRIBE", "SSUBSCRIBE", "MONITOR", "SYNC", "PSYNC", "HELLO", "RESET", "QUIT", "MULTI", "EXEC", "WATCH", "SELECT", "AUTH":
            true
        case "CLIENT":
            ["REPLY", "TRACKING", "CACHING"].contains(command.subcommand)
        case "BLPOP", "BRPOP", "BRPOPLPUSH", "BLMOVE", "BLMPOP", "BZPOPMIN", "BZPOPMAX", "BZMPOP", "WAIT", "WAITAOF":
            true
        case "XREAD", "XREADGROUP":
            command.arguments.contains { $0.string.uppercased() == "BLOCK" }
        default:
            false
        }
    }

    private static let reads: Set<String> = [
        "ARCOUNT", "ARGET", "ARGETRANGE", "ARGREP", "ARINFO", "ARLASTITEMS", "ARLEN", "ARMGET", "ARSCAN",
        "AUTH", "BF.CARD", "BF.EXISTS", "BF.INFO", "BF.MEXISTS", "BITCOUNT", "BITFIELD_RO", "BITPOS",
        "CF.COUNT", "CF.EXISTS", "CF.INFO", "CF.MEXISTS", "CMS.INFO", "CMS.QUERY",
        "DBSIZE", "DIGEST", "DUMP", "ECHO", "EVAL_RO", "EVALSHA_RO", "EXISTS", "EXPIRETIME", "FCALL_RO",
        "FT._LIST", "FT.AGGREGATE", "FT.EXPLAIN", "FT.INFO", "FT.SEARCH", "FT.TAGVALS",
        "GEODIST", "GEOHASH", "GEOPOS", "GEORADIUS_RO", "GEORADIUSBYMEMBER_RO", "GEOSEARCH",
        "GET", "GETBIT", "GETRANGE", "HELLO", "HEXISTS", "HEXPIRETIME", "HGET", "HGETALL", "HKEYS", "HLEN", "HMGET",
        "HPEXPIRETIME", "HPTTL", "HRANDFIELD", "HSCAN", "HSTRLEN", "HTTL", "HVALS", "INFO",
        "JSON.ARRINDEX", "JSON.ARRLEN", "JSON.GET", "JSON.MGET", "JSON.OBJKEYS", "JSON.OBJLEN", "JSON.RESP", "JSON.STRLEN", "JSON.TYPE",
        "KEYS", "LASTSAVE", "LCS", "LINDEX", "LLEN", "LOLWUT", "LPOS", "LRANGE", "MGET", "PEXPIRETIME", "PFCOUNT", "PING", "PTTL",
        "RANDOMKEY", "ROLE", "SCAN", "SCARD", "SDIFF", "SELECT", "SEXPIRETIME", "SINTER", "SINTERCARD", "SISMEMBER", "SMEMBERS", "SMISMEMBER",
        "SORT_RO", "SPTTL", "SRANDMEMBER", "SSCAN", "STRLEN", "STTL", "SUBSTR", "SUNION",
        "TDIGEST.INFO", "TDIGEST.MAX", "TDIGEST.MIN", "TDIGEST.QUANTILE", "TIME", "TOPK.COUNT", "TOPK.INFO", "TOPK.LIST", "TOPK.QUERY",
        "TS.GET", "TS.INFO", "TS.MGET", "TS.MRANGE", "TS.MREVRANGE", "TS.QUERYINDEX", "TS.RANGE", "TS.REVRANGE", "TTL", "TYPE",
        "VCARD", "VDIM", "VEMB", "VGETATTR", "VINFO", "VISMEMBER", "VLINKS", "VRANDMEMBER", "VRANGE", "VSIM",
        "XLEN", "XPENDING", "XRANGE", "XREAD", "XREVRANGE",
        "ZCARD", "ZCOUNT", "ZDIFF", "ZINTER", "ZINTERCARD", "ZLEXCOUNT", "ZMSCORE", "ZRANDMEMBER", "ZRANGE", "ZRANGEBYLEX", "ZRANGEBYSCORE",
        "ZRANK", "ZREVRANGE", "ZREVRANGEBYLEX", "ZREVRANGEBYSCORE", "ZREVRANK", "ZSCAN", "ZSCORE", "ZUNION",
    ]

    private static let containers: [String: Set<String>] = [
        "ACL": ["CAT", "DRYRUN", "GETUSER", "LIST", "USERS", "WHOAMI"],
        "CLIENT": ["CACHING", "GETNAME", "GETREDIR", "ID", "INFO", "LIST", "NO-TOUCH", "SETINFO", "SETNAME", "TRACKING", "TRACKINGINFO"],
        "CLUSTER": ["COUNTKEYSINSLOT", "GETKEYSINSLOT", "INFO", "KEYSLOT", "LINKS", "MYID", "NODES", "SHARDS", "SLOTS"],
        "COMMAND": ["COUNT", "DOCS", "GETKEYS", "GETKEYSANDFLAGS", "INFO", "LIST"],
        "CONFIG": ["GET"],
        "FUNCTION": ["LIST", "STATS"],
        "HOTKEYS": ["GET"],
        "LATENCY": ["DOCTOR", "GRAPH", "HISTOGRAM", "HISTORY", "LATEST"],
        "MEMORY": ["DOCTOR", "MALLOC-STATS", "STATS", "USAGE"],
        "MODULE": ["LIST"],
        "OBJECT": ["ENCODING", "FREQ", "IDLETIME", "REFCOUNT"],
        "PUBSUB": ["CHANNELS", "NUMPAT", "NUMSUB", "SHARDCHANNELS", "SHARDNUMSUB"],
        "SCRIPT": ["EXISTS"],
        "SLOWLOG": ["GET", "LEN"],
        "XINFO": ["CONSUMERS", "GROUPS", "STREAM"],
    ]
}
