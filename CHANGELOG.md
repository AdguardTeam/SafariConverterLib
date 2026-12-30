# Safari Converter Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Added support for the separate `!#safari_advanced` directive: bare
  `!#safari_advanced` toggles an advanced block, explicit
  `!#safari_advanced(true)`/`!#safari_advanced(false)` set its status, and
  rules are included only when the active status matches
  `advancedBlockingEnabled`. Invalid statuses ignore the whole advanced block
  until its closing directive.
- Added the `advancedBlockingEnabled` parameter to
  `AffinityRulesGrouper.group(rules:advancedBlockingEnabled:)`, defaulting to
  `false`.
- Added stack support for nested `!#safari_cb_affinity(...)` blocks, ignoring
  the whole block when a directive contains an unknown keyword, and `all`
  priority over other known affinity keywords.

### Changed

- Filter engine binary serialization schema version bumped to 3 to persist
  whether a cosmetic rule originated as a generic rule.

### Deprecated

### Removed

### Fixed

- Fixed `$specifichide` so it also disables specific cosmetic rules for
  subdomains of the exception domain: [#72]
- Fixed `$specifichide` so it applies to cosmetic rules with wildcard TLD and
  regex domains on Safari 26+ by excluding the exception domain from
  `if-frame-url` rules: [#119]
- Fixed scriptlet exception rules so `#@%#//scriptlet()`,
  `#@%#//scriptlet('')`, and `#@%#//scriptlet('name')` disable scriptlets as
  expected, including with negated and TLD wildcard domains: [#103]
- Fixed cosmetic exception rules with mixed permitted and negated domains
  (including TLD wildcard domains) so they no longer over-restrict rules, do
  not produce unsupported mixed domains for Safari < 16.4 or `$path` rules,
  keep carve-outs within the original rule domains, narrow wildcard exception
  domains to concrete domains before restricting rules, and drop redundant
  restricted domains when a negated-only exception narrows a generic rule.
- Fixed conversion of uBO scriptlet rules with empty arguments: only scriptlet
  exceptions like `#@#+js()` are converted to `#@%#//scriptlet()` now, regular
  rules like `##+js()` are ignored.
- Fixed generic element hiding rules narrowed by cosmetic exceptions so they
  keep generic semantics: `$generichide` disables them and `$specifichide`
  does not, including after CSS rule compaction.
- Fixed `$popup` rules so they don't block iframes on Safari 15+ unless they
  also have `$subdocument` or `$document`: [#125]

### Security

## [4.3.4] - 2026-12-10

### Fixed

- Fixed conversion of scriptlet and snippet rules whose raw arguments contain quotes or backslashes: such rules were emitted with broken quoting and silently dropped by the filter engine.

## [4.3.3] - 2026-12-08

### Changed

- Updated [@adguard/extended-css] to `2.3.0`.
- Updated [@adguard/scriptlets] to `2.6.0`.

## [4.3.2] - 2026-11-19

### Changed

- CSS injection rules and extended element hiding rules with a style block
  are now rejected if they contain `url()`, `image-set()` or `@import`
  anywhere in the rule text.

### Security

- CSS injection rules and extended element hiding rules with a style block
  can no longer load external resources (GHSA-m8p4-xghg-8g4c).

## [4.3.1] - 2026-10-15

### Added

- CocoaPods support: podspecs for `ContentBlockerConverter` and `FilterEngine`,
  plus bridge podspecs for the SwiftPM dependencies.

## [4.3.0] - 2026-06-04

### Added

- Added `AffinityRulesGrouper` utility, `Affinity` OptionSet, and
  `ContentBlockerType` enum for grouping rules across Safari content blocker
  types based on `!#safari_cb_affinity(...)` directives.

### Changed

- Documented a limitation for Safari < 26: a concrete-domain cosmetic
  exception like `google.com#@#.selector` does not disable wildcard subdomain
  rules derived from `domain.*` such as `www.google.*##.selector`: [#120]
- Restructured `AGENTS.md` with new sections: System Design, Architecture, Code
  Quality, Testing, Dependency Management, Configuration & Documentation, and
  Markdown Formatting guidelines.
- Added "Safari affinity" section to `README.md` documenting the
  `AffinityRulesGrouper` API with usage examples.

## [4.2.2] - 2026-03-25

### Added

- Added performance benchmarking tooling (`scripts/perf/`) and
  `make test-performance` target for CPU profiling with `xctrace`.

### Changed

- Restructured `AGENTS.md` documentation.
- Updated [@adguard/scriptlets] to `2.3.1`.

### Fixed

- Fixed separator `^` conversion at the end of a rule pattern. Rules ending with `regexEndSeparator` are now split into two content blocker triggers — one matching the separator character class (`[/:&?]`) and one matching the end of the URL (`$`): [#110]

## [4.2.1] - 2026-02-19

### Changed

- Updated [@adguard/scriptlets] to `2.2.16`.

## [4.2.0] - 2026-02-19

### Added

- Support domain wildcards (`domain.*`) and domain regexes on Safari 26+ using `if-frame-url`/`unless-frame-url`, thanks to @hyeonjongyang: [#100]

## [4.1.1] - 2026-02-02

### Fixed

- Fixed a crash when extracting URL host on macOS 13.0–13.3 and iOS 16.0–16.3.

## [4.1.0] - 2025-12-23

### Added

- Adopted `$method` modifier by using Safari's `request-method` trigger field
  (Safari 26+), thanks to @hyeonjongyang: [#88]

## [4.0.4] - 2025-08-15

### Changed

- Updated `@adguard/safari-extension` to `2.2.9`: [#107]

## [4.0.3] - 2025-08-09

### Fixed

- Fixed the issue with matching subdomain wildcard rules, e.g. `sub.example.*`,
  that were not matched before, this is the second fix for [#106].

## [4.0.2] - 2025-08-08

### Fixed

- Fixed the issue with matching cosmetic rules that use `.*` in domains, e.g.
  `example.*###banner` or `example.*#%#//scriptlet('log', 'test')`: [#106]

## [4.0.1] - 2025-08-01

### Changed

- A small change has been made to `@adguard/safari-extension` library and the
  way `adguard` global variable is defined. It should simplify using the library
  with webpack.

## [4.0.0] - 2025-08-01

### Changed

- **BREAKING:** in `@adguard/safari-extension` the interface of `ContentScript`
  has been changed, it is now supposed to be used like this:

  ```ts
  const contentScript = new ContentScript();
  contentScript.applyConfiguration(configuration);
  ```

- Started using `browser.scripting.executeScript()` to inject scripts and JS
  into web pages. This approach allows us to avoid issues with websites' CSP
  policies: [#98]. There is one exception, however: we can't inject scripts
  into the `about:` iframes so in this case the old approach is required.

- Specified exact versions for [@adguard/extended-css] and [@adguard/scriptlets]
  dependencies: [#95].

- Moved `setupDelayedEventDispatcher` from sample code to the library: [#96].

- Changed the regular expressions that are used when converting `||` and `^`
  special characters of AdGuard rules: [#102].

  This solved several problems:

    - Improved performance of the compilation process by Safari itself, it
    now compiles the rules **up to 5.5 times faster**.
    - The content blocker file is now up to 10% smaller.
    - Fixed the issue with matching multiple levels of subdomains. Before that
    change `||example.org` would not much `sub.sub.example.org`, now it does.

### Fixed

- Fixed the issue with rules for TLD: [#99]
- Incorrectly extracting target domain name from document-level exceptions: [#74]
- Added support for mixing permitted/restricted domains in cosmetic rules: [#66]

  Here are some examples of the rules that can now be used in AdGuard:

  ```adblock
  ! Before the change these rules were discarded
  example.org,~sub.example.org##.banner

  ! Before the change the exception rule was ignored
  example.org##.banner
  sub.example.org#@#.banner
  ```

## [3.1.0] - 2025-07-11

### Changed

- `WebExtension` does not require shared `UserDefaults` anymore: [#91]
- `WebExtension.shared()` now uses both group and version as a key: [#84]
- Web extension schema migration now takes into account that the extension
  process can be interrupted and in this case it won't make another attempt
  to migrate.
- Updated [@adguard/scriptlets] to `2.2.8`: [#92]

### Fixed

- Fixed bugs with parsing scriptlet arguments: 1-character arguments, escaped quotes: [#93]

## [3.0.1] - 2025-07-10

### Fixed

- `$jsinject` rules should not be included into regular content blockers: [#90]

## [3.0.0] - 2025-04-17

### Added

#### `ContentBlockerConverterVersion` [#78]

The library now exposes the version of its components and of the library itself.
This information can be useful to the apps that are using that library. For
example, to print it to the about page.

#### [FilterEngine]

One of the main challenges when developing Safari extension is its async nature.
For a content blocker it is critically important to be inject scripts and styles
as soon as possible; in the ideal scenario it should be injected before page own
scripts are executed.

There are several challenges here:

1. Messaging between the parts of the extension is not free. It takes several
   milliseconds to send a message and wait for a response. We need to avoid
   adding any overhead on top of it.

2. The native host initialization time is very important. The problem is that
   in the case of both Safari Web Extension and Safari App Extension the native
   extension host process is ephemeral and does not persist for a long time,
   even a very short period of inactivity is enough to cause the process to be
   terminated. Initialization time of an empty extension may take ~100ms which
   is by itself is a very high cost, but we should avoid making it higher.

Therefore, in order to solve these challenges we need to provide
an implementation of a filtering engine that is focused on two points:

- Fast initialization
- Fast rules lookup

In order to achieve that we developed `FilterEngine`. This `FilterEngine` is
based on a binary trie implementation which allows zero-time deserialization
and fast rules lookup at the same time.

#### [@adguard/safari-extension][extensionreadme] and [WebExtension]

[FilterEngine] is a rather low-level component and integrating it would take
a lot of work. To avoid that we implemented two new high-level components:

- [WebExtension] takes care of the engine serialization and deserialization.
- [@adguard/safari-extension][extensionreadme] is a javascript module that
  should be used by the browser extension.

> [!IMPORTANT]
> If you're migrating from a different scheme, you need to make sure that the
> new [WebExtension] can seamlessly replace the old one without requesting the
> user to open the app (i.e. migration is done in the extension). The easiest
> way to achieve that would be to create `./webext` directory in the shared
> container and placing the plain text advanced rules there to
> `./webext/rules.txt`. [WebExtension] will be able to detect that the
> serialized engine is missing and will rebuild it.

#### `SafariVersion.autodetect()`

Every app that uses SafariConverterLib had to come up with the Safari version
auto-detection code. Adding this function will save some time.

### Changed

#### `ContentBlockerConverter`

Several deprecated arguments were removed from the `convertArray` function:

- Removed `optimize` flag as it does provide any real value to the users.
- Removed `advancedBlockingFormat`. The old engine that was using `json`
  format is removed so now only plain text advanced rules format is required.

#### `CommandLineWrapper`

- In accordance to the changes of `ContentBlockerConverter.convertArray()` we
  changed the arguments that the command line wrapper accepts.
- Added `--input-path` option for specifying the file with source AdGuard rules.

  Now there are two options of passing the rules to the tool: stdin (default)
  or via an `--input-path` file.
- Added `buildengine` command that builds the `FilterEngine` serialized binary.

### Removed

#### Node module

AdGuard for Safari will soon switch from Electron so the node wrapper is not
required anymore.

## [2.1.1] - 2024-12-17

### Added

- Added `$from` as an alias of `$domain`: [#60] (partly, yet to support `$to`)

### Changed

#### Performance

Several important changes were made to the conversion code that allowed us to
increase the library's performance by about **~4 times**.

CPU profiler results before the changes:

![Profiler results before changes][profilebefore]

CPU profiler results after the changes:

![Profiler results after changes][profileafter]

Here's how it was achieved:

- Conversion logic does not use `NSString` anymore. In the past, when the
  library was initially developed, we discovered that the native `String`
  performance was far from ideal for tasks like parsing. Back then, we thought
  that the solution would be to switch to `NSString`, and it did partly help,
  although it was never ideal.

  Since then, a lot of things have changed in Swift. `String`
  [switched][swiftutf8] to UTF-8 storage and received quite a lot of performance
  improvements. Note that `NSString` is UTF-16 and keeping using it creates
  additional overhead because of that.

  Now it's time to start using `String` again, but it still needs to be done
  very carefully to avoid spending extra time on reading graphemes instead of
  reading characters.

  > [!TIP]
  > In order to keep parsing fast, we heavily rely on `UTF8View`. Users need to
  > avoid extra conversion to UTF-8. Please make sure that the filter's content
  > is stored with this encoding. You can ensure this by calling
  > [`makeContiguousUTF8`][makecontiguousutf8] before splitting the filter
  > content into rules to pass them to the converter. If the `String` is already
  > contiguous, this call does not cost anything.
- Improved the way `$badfilter` rules are interpreted. The library was using a
  simple ineffective algorithm without any "indexing". Now `$badfilter` rules
  are grouped by the rule pattern, which significantly speeds up searching for
  a matching `$badfilter` rule.
- Switched to one-pass algorithms in several places: `NetworkRuleParser`,
  `SimpleRegex`, `SafariRegex`, `CosmeticRuleMarker`, parsing `$domain`.
- Replaced `enum` with `OptionSet` for handling `NetworkRule` modifiers and
  content types.

#### Other changes

- Improved the `domain.TLD` implementation. There is still no full support for
  matching `domain.TLD` (although, [in the future][iftopurlissue] we'll be able
  to support it better), but it should still be better now. Instead of replacing
  `.TLD` with the seemingly randomly selected top 200 TLDs we now rely on the
  [filters stats][toptld] and we hope it makes this feature more useful.

- Refactoring

    - Removed `SafariService`; `SafariVersion` is now passed down to the
    underlying code instead of relying on a singleton.

    - Removed `allTests`; it's not required anymore in modern Swift.

    - Moved the logic from `ConversionResult` to `Distributor`.

    - Improved unit tests, adding quite a lot of cases that were not covered by
    tests before.

### Fixed

- Improved Safari-compatible regular expression validation. In the past we
  relied on a set of simple validation regular expressions that were checking
  for known unsupported sequences. Now the check does not rely on any regular
  expressions (which made it much faster), but at the same time it is more
  thorough and careful. Check out `SafariRegex` to see how it's done.

## [2.0.48] - 2023-10-25

### Added

- Allow specifying the final CB JSON file size limit: [#56]

## [2.0.43] - 2023-09-27

### Fixed

- `$match-case` modifier does not work: [#55]

## [2.0.40] - 2023-07-14

### Changed

- Pseudo-classes `:not()` and `:is()` should be handled natively in the same
  way as `:has()`: [#47]

### Fixed

- Do not split rules with many domains in the `unless-domain` and `if-domain`: [#51]
- Exclude rules containing `if-domain` and `unless-domain` with regex values: [#53]

## [2.0.39] - 2023-04-03

### Added

- Support for the native `:has()` pseudo-class in Safari 16.4 and later [#43].
  However, its ExtendedCss implementation can still be enforced using the `#?#` rule marker.

### Fixed

- Handling provided Safari version for minor version as well, not just the major
  one.

## [2.0.38] - 2023-03-23

### Fixed

- Handling provided Safari version.

## [2.0.34] - 2022-12-08

### Fixed

- Reverted native support of `:has` selector in the content blocker because
  Safari 16 is not supporting it yet.
  Corresponding [bug][webkit248868].

[Unreleased]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.3.4...HEAD
[4.3.4]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.3.3...v4.3.4
[4.3.3]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.3.2...v4.3.3
[4.3.2]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.3.1...v4.3.2
[4.3.1]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.3.0...v4.3.1
[4.3.0]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.2.2...v4.3.0
[4.2.2]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.2.1...v4.2.2
[4.2.1]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.2.0...v4.2.1
[4.2.0]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.1.1...v4.2.0
[4.1.1]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.1.0...v4.1.1
[4.1.0]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.0.4...v4.1.0
[4.0.4]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.0.3...v4.0.4
[4.0.3]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.0.2...v4.0.3
[4.0.2]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.0.1...v4.0.2
[4.0.1]: https://github.com/AdguardTeam/SafariConverterLib/compare/v4.0.0...v4.0.1
[4.0.0]: https://github.com/AdguardTeam/SafariConverterLib/compare/v3.1.0...v4.0.0
[3.1.0]: https://github.com/AdguardTeam/SafariConverterLib/compare/v3.0.1...v3.1.0
[3.0.1]: https://github.com/AdguardTeam/SafariConverterLib/compare/v3.0.0...v3.0.1
[3.0.0]: https://github.com/AdguardTeam/SafariConverterLib/compare/v2.1.1...v3.0.0
[2.1.1]: https://github.com/AdguardTeam/SafariConverterLib/compare/v2.0.48...v2.1.1
[2.0.48]: https://github.com/AdguardTeam/SafariConverterLib/compare/v2.0.43...v2.0.48
[2.0.43]: https://github.com/AdguardTeam/SafariConverterLib/compare/v2.0.40...v2.0.43
[2.0.40]: https://github.com/AdguardTeam/SafariConverterLib/compare/v2.0.39...v2.0.40
[2.0.39]: https://github.com/AdguardTeam/SafariConverterLib/compare/v2.0.38...v2.0.39
[2.0.38]: https://github.com/AdguardTeam/SafariConverterLib/compare/v2.0.34...v2.0.38
[2.0.34]: https://github.com/AdguardTeam/SafariConverterLib/releases/tag/v2.0.34
[#120]: https://github.com/AdguardTeam/SafariConverterLib/issues/120
[#119]: https://github.com/AdguardTeam/SafariConverterLib/issues/119
[#103]: https://github.com/AdguardTeam/SafariConverterLib/issues/103
[#125]: https://github.com/AdguardTeam/SafariConverterLib/issues/125
[#72]: https://github.com/AdguardTeam/SafariConverterLib/issues/72
[#110]: https://github.com/AdguardTeam/SafariConverterLib/issues/110
[#100]: https://github.com/AdguardTeam/SafariConverterLib/issues/100
[#88]: https://github.com/AdguardTeam/SafariConverterLib/issues/88
[#107]: https://github.com/AdguardTeam/SafariConverterLib/issues/107
[#106]: https://github.com/AdguardTeam/SafariConverterLib/issues/106
[#95]: https://github.com/AdguardTeam/SafariConverterLib/issues/95
[#96]: https://github.com/AdguardTeam/SafariConverterLib/issues/96
[#98]: https://github.com/AdguardTeam/SafariConverterLib/issues/98
[#102]: https://github.com/AdguardTeam/SafariConverterLib/issues/102
[#99]: https://github.com/AdguardTeam/SafariConverterLib/issues/99
[#74]: https://github.com/AdguardTeam/SafariConverterLib/issues/74
[#66]: https://github.com/AdguardTeam/SafariConverterLib/issues/66
[#84]: https://github.com/AdguardTeam/SafariConverterLib/issues/84
[#91]: https://github.com/AdguardTeam/SafariConverterLib/issues/91
[#92]: https://github.com/AdguardTeam/SafariConverterLib/issues/92
[#93]: https://github.com/AdguardTeam/SafariConverterLib/issues/93
[#90]: https://github.com/AdguardTeam/SafariConverterLib/issues/90
[#78]: https://github.com/AdguardTeam/SafariConverterLib/issues/78
[FilterEngine]: ./Sources/FilterEngine/FilterEngine.swift
[extensionreadme]: ./Extension/README.md
[WebExtension]: ./Sources/FilterEngine/WebExtension.swift
[profilebefore]: https://cdn.adtidy.org/content/blog/articles/safari_converter_2_1/profile_before.png
[profileafter]: https://cdn.adtidy.org/content/blog/articles/safari_converter_2_1/profile_after.png
[swiftutf8]: https://www.swift.org/blog/utf8-string/
[makecontiguousutf8]: https://developer.apple.com/documentation/swift/string/makecontiguousutf8()
[#60]: https://github.com/AdguardTeam/SafariConverterLib/issues/60
[iftopurlissue]: https://github.com/AdguardTeam/SafariConverterLib/issues/20
[toptld]: https://github.com/AdguardTeam/FiltersRegistry/blob/master/scripts/wildcard-domain-processor/wildcard_domains.json
[#56]: https://github.com/AdguardTeam/SafariConverterLib/issues/56
[#55]: https://github.com/AdguardTeam/SafariConverterLib/issues/55
[#47]: https://github.com/AdguardTeam/SafariConverterLib/issues/47
[#51]: https://github.com/AdguardTeam/SafariConverterLib/issues/51
[#53]: https://github.com/AdguardTeam/SafariConverterLib/issues/53
[#43]: https://github.com/AdguardTeam/SafariConverterLib/issues/43
[webkit248868]: https://bugs.webkit.org/show_bug.cgi?id=248868
[@adguard/extended-css]: https://github.com/AdguardTeam/ExtendedCss/blob/master/CHANGELOG.md
[@adguard/scriptlets]: https://github.com/AdguardTeam/Scriptlets/blob/master/CHANGELOG.md
