# Medis

A native macOS client for Redis and Valkey, written in Swift. It is a fork of `luin/medis`; versions before 3.0 were an Electron app and are only in the git history.

## Commands

| Task | Command |
|------|---------|
| Generate the workspace | `tuist generate --no-open` |
| Build and sign the app | `scripts/build-app.sh` (set `MEDIS_IDENTITY=-` without the certificate) |
| Run the package tests | `cd MedisKit && swift test` |
| Include the server tests | `redis-server --port 6399 --save ''`, then `MEDIS_TEST_PORT=6399 swift test` (flushes databases 8 to 14) |
| Include the transport tests | `MEDIS_TEST_TLS`, `MEDIS_TEST_RESP2` and `MEDIS_TEST_SSH`, described in `TransportTests` |
| Fill a sample server | `scripts/sample-server.sh 6390` (flushes database 0 of that port) |
| Run the UI tests | Start the sample server, then test the `Medis` scheme. `testScrollsOneMillionKeys` needs 1 million keys on port 6391 |
| Measure | `swift run -c release medis-bench micro`, `seed`, `scan` or `latency` with `REDIS_HOST` and `REDIS_PORT` |

## Architecture

The app target only declares scenes. Everything else is in the `MedisKit` package, from the bottom up:

- `RESP` parses replies into one flat array of nodes that point into the receive buffer.
- `RedisClient` owns the sockets, TLS, the SSH tunnel, pub/sub and the command policy.
- `Keyspace` scans, sorts, filters and groups key names in one byte arena.
- `ValueFormats` reads JSON, MessagePack, gzip and zlib without Foundation parsers.
- `MedisModels` holds the domain types and the Point-Free dependency clients.
- `MedisFeatures` holds one `@Observable` model for each screen. Views have no logic.
- `MedisUI` holds the views. `FastTable` wraps `NSTableView` for lists that can have a million rows.

## Rules

- Never create a `String` for each key. Keep key names as bytes in `KeyIndex` and make text only for visible rows. Key names can be any bytes, so a round trip through `String` can address the wrong key.
- Work that depends on the total key count belongs in `Keyspace` and off the main actor. Anything that runs per frame must depend only on the visible rows.
- Scans use the bulk connection. Clicks use the interactive connection.
- `CommandPolicy` lists the commands that a read-only connection may send. A new command is refused until you add it there.
- Partitioned scans depend on the reverse-binary cursors of the Redis and Valkey hash tables. Keep the exactness test in `ScannerTests` when you change them.
- Each write to an open value compares it with the value that was read first. Keep the conflict alert.
- Nested formats stop at 128 levels, because background threads have small stacks.
- A cluster connection shows the keys of the node that it connects to.
- Test targets link `DependenciesTestSupport`, never `Dependencies`.
- `medis-bench seed` refuses remote hosts. Never point a test at a production server.
