## 3.0.0 (2026-12-28)

Medis is now a native Swift app. It replaces the Electron version and needs macOS 26 and Apple silicon.

### Added

* Streams, JSON, time series, vector sets, arrays and HyperLogLog
* Valkey, RESP3, ACL users, Unix sockets and expiration for hash fields
* Live updates for the open value, and a warning before you save over another change
* Read-only connections
* Live metrics, the slow log, client list and pub/sub
* `redis://` and `rediss://` addresses from the clipboard

### Changed

* Keys load through parallel scans on a separate connection
* TLS connections check the server certificate, which earlier versions did not do
* Passwords are in the macOS keychain
* SSH tunnels use the system `ssh`, so your config, agent and known hosts apply

Connections from earlier versions are not imported.

<a name="0.6.1"></a>
## [0.6.1](https://github.com/luin/medis/compare/v0.5.0...v0.6.1) (2017-02-19)


### Bug Fixes

* detect database number for Heroku Redis ([f2c6d7e](https://github.com/luin/medis/commit/f2c6d7e)), closes [#55](https://github.com/luin/medis/issues/55) [#52](https://github.com/luin/medis/issues/52)
* UI for edit button ([3599392](https://github.com/luin/medis/commit/3599392))
* zset delete wrong element when sorting desc ([3d3f29a](https://github.com/luin/medis/commit/3d3f29a)), closes [#60](https://github.com/luin/medis/issues/60)

### Features

* support search/find within a key ([9ecce73](https://github.com/luin/medis/commit/9ecce73)), closes [#61](https://github.com/luin/medis/issues/61)



<a name="0.6.0"></a>
# [0.6.0](https://github.com/luin/medis/compare/v0.5.0...v0.6.0) (2017-02-19)


### Bug Fixes

* detect database number for Heroku Redis ([f2c6d7e](https://github.com/luin/medis/commit/f2c6d7e)), closes [#55](https://github.com/luin/medis/issues/55) [#52](https://github.com/luin/medis/issues/52)
* UI for edit button ([3599392](https://github.com/luin/medis/commit/3599392))
* zset delete wrong element when sorting desc ([3d3f29a](https://github.com/luin/medis/commit/3d3f29a)), closes [#60](https://github.com/luin/medis/issues/60)

### Features

* support search/find within a key ([9ecce73](https://github.com/luin/medis/commit/9ecce73)), closes [#61](https://github.com/luin/medis/issues/61)



<a name="0.5.0"></a>
# [0.5.0](https://github.com/luin/medis/compare/v0.3.0...v0.5.0) (2016-12-04)


### Bug Fixes

* check err first before update the database status ([dd46cc3](https://github.com/luin/medis/commit/dd46cc3))
* clear the state before leaving the favorite page ([498a077](https://github.com/luin/medis/commit/498a077))
* don't show error multiple times when lost connection to SSH tunnel ([2b732bd](https://github.com/luin/medis/commit/2b732bd))
* fix psubscribe not working. Close #32 ([586a943](https://github.com/luin/medis/commit/586a943)), closes [#32](https://github.com/luin/medis/issues/32)
* provide details error when connection is failed ([99d2757](https://github.com/luin/medis/commit/99d2757))
* tweak config panel style ([d92faf2](https://github.com/luin/medis/commit/d92faf2))
* ui issues when switching between tabs ([330f52f](https://github.com/luin/medis/commit/330f52f)), closes [#1](https://github.com/luin/medis/issues/1)

### Features

* add support for SSL connection. ([ca29384](https://github.com/luin/medis/commit/ca29384)), closes [#41](https://github.com/luin/medis/issues/41)
* allow quick connecting by double clicking ([53a284e](https://github.com/luin/medis/commit/53a284e))
* support Elastic Cache Redis & RedisLabs for selecting database ([18e5629](https://github.com/luin/medis/commit/18e5629))
* support to duplicate favorites ([c2bc438](https://github.com/luin/medis/commit/c2bc438)), closes [#30](https://github.com/luin/medis/issues/30)
* use Consolas font instead ([bd9d1c9](https://github.com/luin/medis/commit/bd9d1c9)), closes [#2](https://github.com/luin/medis/issues/2) [#39](https://github.com/luin/medis/issues/39)



<a name="0.5.0"></a>
# [0.5.0](https://github.com/luin/medis/compare/v0.3.0...v0.5.0) (2016-12-04)


### Bug Fixes

* check err first before update the database status ([dd46cc3](https://github.com/luin/medis/commit/dd46cc3))
* clear the state before leaving the favorite page ([498a077](https://github.com/luin/medis/commit/498a077))
* don't show error multiple times when lost connection to SSH tunnel ([2b732bd](https://github.com/luin/medis/commit/2b732bd))
* fix psubscribe not working. Close #32 ([586a943](https://github.com/luin/medis/commit/586a943)), closes [#32](https://github.com/luin/medis/issues/32)
* provide details error when connection is failed ([99d2757](https://github.com/luin/medis/commit/99d2757))
* tweak config panel style ([d92faf2](https://github.com/luin/medis/commit/d92faf2))
* ui issues when switching between tabs ([330f52f](https://github.com/luin/medis/commit/330f52f)), closes [#1](https://github.com/luin/medis/issues/1)

### Features

* add support for SSL connection. ([ca29384](https://github.com/luin/medis/commit/ca29384)), closes [#41](https://github.com/luin/medis/issues/41)
* allow quick connecting by double clicking ([53a284e](https://github.com/luin/medis/commit/53a284e))
* support Elastic Cache Redis & RedisLabs for selecting database ([18e5629](https://github.com/luin/medis/commit/18e5629))
* support to duplicate favorites ([c2bc438](https://github.com/luin/medis/commit/c2bc438)), closes [#30](https://github.com/luin/medis/issues/30)
* use Consolas font instead ([bd9d1c9](https://github.com/luin/medis/commit/bd9d1c9)), closes [#2](https://github.com/luin/medis/issues/2) [#39](https://github.com/luin/medis/issues/39)



<a name="0.3.0"></a>
# [0.3.0](https://github.com/luin/medis/compare/v0.2.1...v0.3.0) (2016-03-25)


### Bug Fixes

* **windows:** hide app menu in Windows version ([d31bd6c](https://github.com/luin/medis/commit/d31bd6c))

### Features

* support inputing spaces in terminal ([04e7bcf](https://github.com/luin/medis/commit/04e7bcf)), closes [#24](https://github.com/luin/medis/issues/24)



<a name="0.2.1"></a>
## [0.2.1](https://github.com/luin/medis/compare/v0.2.0...v0.2.1) (2016-02-01)


### Bug Fixes

* **ssh:** fix ssh password being ignored ([4dfdbcd](https://github.com/luin/medis/commit/4dfdbcd)), closes [#13](https://github.com/luin/medis/issues/13)



