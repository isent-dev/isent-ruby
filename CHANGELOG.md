# Changelog

## [1.2.0](https://github.com/isent-dev/isent-ruby/compare/v1.1.0...v1.2.0) (2026-12-15)


### Features

* Supply an inline image with a content ID on a single send, then reference it with `cid:` in the HTML. Attachments without a content ID stay regular downloads. ([#9](https://github.com/isent-dev/isent-ruby/issues/9)) ([5820b43](https://github.com/isent-dev/isent-ruby/commit/5820b43c2c04aa9e871c4cf4e6bb16240de22070))

## [1.1.0](https://github.com/isent-dev/isent-ruby/compare/v1.0.1...v1.1.0) (2026-12-15)


### Features

* List or retrieve received mail and download attachments with a live full-access key. Simulate delivery, bounce, complaint or inbound events with a test-mode key without a domain restriction. No message is stored or delivered by the simulator. ([#7](https://github.com/isent-dev/isent-ruby/issues/7)) ([8ad3bed](https://github.com/isent-dev/isent-ruby/commit/8ad3bed1be25faa1a36e302ff8042a26e4cadcce))

## [1.0.1](https://github.com/isent-dev/isent-ruby/compare/v1.0.0...v1.0.1) (2026-12-15)


### Bug Fixes

* **events:** Expose partial automation acceptance ([ae4ef03](https://github.com/isent-dev/isent-ruby/commit/ae4ef031c07dbe4c05560a276e6fb294683ac20e))

## [1.0.0](https://github.com/isent-dev/isent-ruby/compare/v0.1.0...v1.0.0) (2026-12-10)


### Features

* first release of isent-ruby ([0ab9828](https://github.com/isent-dev/isent-ruby/commit/0ab98281a1b1da6f1a206e22e13eecf64e458a54))


### Bug Fixes

* eliminate polynomial regexes in base_url trimming and webhook signature parsing ([#3](https://github.com/isent-dev/isent-ruby/issues/3)) ([56b174f](https://github.com/isent-dev/isent-ruby/commit/56b174fdfb97b4ef7c6a066363b352eeaf3b5073))
* **release:** Use the RubyGems account ID for the pending publisher ([#4](https://github.com/isent-dev/isent-ruby/issues/4)) ([5feb87b](https://github.com/isent-dev/isent-ruby/commit/5feb87b6efc92843ceb1a5a5e7b2fd354e6faf83))

## Changelog
