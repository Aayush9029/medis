<p align="center">
  <img src="assets/readme/AppIcon.png" width="128" alt="Medis icon">
</p>

<h1 align="center">Medis</h1>

<p align="center">A fast, native macOS app for Redis and Valkey.</p>

<p align="center">
  <a href="https://github.com/Aayush9029/medis/releases/latest"><img src="https://img.shields.io/github/v/release/Aayush9029/medis" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-black" alt="macOS 26 or later">
  <img src="https://img.shields.io/badge/license-MIT-black" alt="MIT license">
</p>

<p align="center">
  <img src="assets/readme/browser.jpg" width="900" alt="Medis with a hash open">
</p>

## Why

[Medis](https://github.com/luin/medis) by luin is a Redis client that had its last release in 2017. This fork replaces the Electron app with Swift.

- Loads a million keys in about 0.2 seconds from a local server. Filters them in about a millisecond.
- Opens strings, hashes, lists, sets, sorted sets, streams, JSON, time series, vector sets and arrays.
- Shows JSON, MessagePack, gzip and zlib values as text you can read.
- Updates the open value when it changes on the server.
- Asks before it saves over a change that someone else made.
- Has a read-only mode that refuses every command that can change data.
- Connects with TLS or through SSH, with your existing `~/.ssh/config`.
- Includes a console, live metrics, the slow log, pub/sub and server configuration.

## Speed

Time to list every key, original key loop against this version, on an M5 Pro. The original loop was run in Node with the same Redis library and settings.

| Server | Original | Medis 3 | |
|---|---:|---:|---:|
| 100,000 keys, simulated 80 ms round trip | 17.2 s | 0.47 s | 36× |
| 12,320 keys, hosted server through SSH | 3.5 s | 0.95 s | 3.7× |
| 1,000,000 keys, simulated 80 ms round trip | not measured | 2.1 s | |

The gain comes from scanning parts of the keyspace at the same time, so it grows with distance and key count. On a slow link, the size of the key names sets the limit.

## Install

Download the DMG from [Releases](https://github.com/Aayush9029/medis/releases/latest). Medis needs macOS 26 and Apple silicon.

To build it yourself, install [Tuist](https://tuist.dev) and run:

```bash
MEDIS_IDENTITY=- scripts/build-app.sh
```

## Limits

A connection to a Redis Cluster shows only the keys of the node that it connects to. You can delete vector set members but not add them.

## License

MIT. The original Medis is © Zihua Li.
