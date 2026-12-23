# Safari Converter

This is a library that provides a compatibility layer between
[AdGuard filtering rules][adguardrules] and [Safari content blocking rules][safarirules].

[adguardrules]: https://adguard.com/kb/general/ad-filtering/create-own-filters/
[safarirules]: https://developer.apple.com/documentation/safariservices/creating-a-content-blocker

- [Converter](#converter)
    - [Using as a library](#using-as-a-library)
    - [Command-line interface](#command-line-interface)
- [Supported rules and limitations](#supported-rules-and-limitations)
    - [Basic (network) rules](#basic-network-rules)
    - [Cosmetic rules](#cosmetic-rules)
    - [Script/scriptlet rules](#scriptscriptlet-rules)
    - [HTML filtering rules](#html-filtering-rules)
- [For developers](#for-developers)
    - [How to build, test, debug](#how-to-build-test-debug)
    - [Releasing new version](#releasing-new-version)
    - [Third-party dependencies](#third-party-dependencies)

## Converter

The main purpose of this project is converting AdGuard rules into the format
that Safari can understand.

Here's a simple example of how it works.

- AdGuard rule:

  ```adblock
  ||example.org^$third-party
  ```

- Safari rule that does the same:

  ```json
  {
    "action": {
      "type": "block"
    },
    "trigger": {
      "load-type": [
        "third-party"
      ],
      "url-filter": "^[htpsw]+:\\\/\\\/([a-z0-9-]+\\.)?test\\.com([\\\/:&\\?].*)?$"
    }
  }
  ```

Note that not every rule can be supported natively, so there's also a concept of
"advanced rules," the rules that have to be interpreted by a separate extension,
either a [WebExtension][safariwebextension] or a
[Safari App Extension][safariappextension].

[safariwebextension]: https://developer.apple.com/documentation/safariservices/safari-web-extensions
[safariappextension]: https://developer.apple.com/documentation/safariservices/safari-app-extensions

### Using as a library

You can check out the [demo project][safariblocker] to see how to use the
library. It showcases all the features of the library.

The first step is to use an instance of [ContentBlockerConverter] to convert
AdGuard rules into the rules that Safari understands.

```swift
    let result: ConversionResult = ContentBlockerConverter().convertArray(
        rules: lines,
        safariVersion: SafariVersion.autodetect(),
        advancedBlocking: true,
        maxJsonSizeBytes: nil,
        progress: nil
    )
```

> [!TIP]
> In order to keep parsing fast, we heavily rely on `UTF8View`. Users need to
> avoid extra conversion to UTF-8. Please make sure that the filter's content
> is stored with this encoding. You can ensure this by calling
> [`makeContiguousUTF8`][makecontiguousutf8] before splitting the filter
> content into rules to pass them to the converter. If the `String` is already
> contiguous, this call does not cost anything.

Once the conversion is finished, you'll have a [ConversionResult] object that
contains two important fields:

- `safariRulesJSON` - JSON with Safari content blocking rules. This JSON should
  be interpreted by [a content blocker][safarirules].
- `advancedRulesText` - AdGuard rules that need to be interpreted by
  web extension (or app extension). Please refer to the
  [extension's README][extension-readme] for details.

> [!IMPORTANT]
> Please read the [extension's README][extension-readme] for the explanation
> on how to use the advanced rules.

In addition to that you can use `ContentBlockerConverterVersion` class to get
the version of the library and its components in your app.

```swift
let version = ContentBlockerConverterVersion.library
let scriptletsVersion = ContentBlockerConverterVersion.scriptlets
let extendedCSSVersion = ContentBlockerConverterVersion.extendedCSS
```

This type is generated during the build from `CHANGELOG.md`, so the version is
not stored anywhere in the repository.

[ConversionResult]: Sources/ContentBlockerConverter/ConversionResult.swift
[ContentBlockerConverter]: Sources/ContentBlockerConverter/ContentBlockerConverter.swift
[makecontiguousutf8]: https://developer.apple.com/documentation/swift/string/makecontiguousutf8()
[safariblocker]: https://github.com/ameshkov/safari-blocker
[extension-readme]: Extension/README.md

#### Using with CocoaPods

The library is also packaged as CocoaPods pods. `FilterEngine` depends on
`ContentBlockerConverter`, so both are installed together. Replace `vX.Y.Z` with
a release tag that contains the podspecs:

```ruby
pod 'ContentBlockerConverter', :git => 'https://github.com/AdguardTeam/SafariConverterLib.git', :tag => 'vX.Y.Z'
pod 'FilterEngine', :git => 'https://github.com/AdguardTeam/SafariConverterLib.git', :tag => 'vX.Y.Z'
pod 'PunycodeSwift', :podspec => 'https://raw.githubusercontent.com/AdguardTeam/SafariConverterLib/vX.Y.Z/PunycodeSwift.podspec'
pod 'swift-psl', :podspec => 'https://raw.githubusercontent.com/AdguardTeam/SafariConverterLib/vX.Y.Z/swift-psl.podspec'
```

`PunycodeSwift` and `swift-psl` are bridge pods: the upstream projects publish
no podspec, so this repository provides specs that build them from source.

### Command-line interface

Converter can be built as a command-line tool with the following interface:

```text
OVERVIEW: Tool for converting rules to JSON or building the FilterEngine binary.

USAGE: ConverterTool <subcommand>

OPTIONS:
  -h, --help              Show help information.

SUBCOMMANDS:
  convert (default)       Convert AdGuard rules to Safari content blocking JSON
                          and advanced rules for a web extension.
  buildengine             Build the FilterEngine binary.

  See 'ConverterTool help <subcommand>' for detailed help.
```

## Supported rules and limitations

Safari Converter aims to support [AdGuard filtering rules syntax][adguardrules]
as much as possible, but still there are limitations and shortcomings that are
hard to overcome.

### Basic (network) rules

Safari Converter supports a substantial subset of [basic rules][basicrules] and
certainly supports the most important types of those rules.

[basicrules]: https://adguard.com/kb/general/ad-filtering/create-own-filters/#basic-rules

#### Supported with limitations

- [Regular expression rules][regexrules] are limited to the subset of regex that
  is [supported by Safari][safariregex].

- `$domain` - [domain modifier][domainmodifier] is supported with several
  limitations.

    - It's impossible to mix allowed and disallowed domains (like
    `$domain=example.org|~sub.example.org`). Please upvote the
    [feature request][webkitmixeddomainsissue] to WebKit to lift this
    limitation.
    - "Any TLD" (i.e. `domain.*`):
        - Safari 26+: supported via `if-frame-url`/`unless-frame-url`.
        - Safari < 26: the converter replaces `.*` with top 100 popular TLDs.
    - Using regular expressions in `$domain` (i.e. `$domain=/regexp/`):
        - Safari 26+: supported via `if-frame-url`/`unless-frame-url` (limited to
          regex that is [supported by Safari][safariregex]).
        - Safari < 26: not supported.

- `$denyallow` - this modifier is supported via converting `$denyallow` rule to
  a set of rules (one blocking rule + several unblocking rules).

  Due to that limitation `$denyallow` is only allowed when the rule also has
  `$domain` modifier.

    - Generic rule `*$denyallow=x.com,image,domain=a.com` will be converted to:

    ```adblock
    *$image,domain=a.com
    @@||x.com$image,domain=a.com
    ```

    - Rule `/banner.png$image,denyallow=test1.com|test2.com,domain=example.org`
    will be converted to:

    ```adblock
    /banner.png$image,domain=example.org
    @@||test1.com/banner.png$image,domain=example.org
    @@||test1.com/*/banner.png$image,domain=example.org
    @@||test2.com/banner.png$image,domain=example.org
    @@||test2.com/*/banner.png$image,domain=example.org
    ```

    - Rule without `$domain` is **not supported**: `$denyallow=a.com|b.com`.

- `$popup` - popup rules are supported, but they're basically the same as
  `$document`-blocking rules and will not attempt to close the tab. Starting with
  Safari 15 they don't block iframes unless the rule also has `$subdocument` or
  `$document`.

- Exception rules (`@@`) disable cosmetic filtering on matching domains.

  Exception rules in Safari rely on the rule type `ignore-previous-rules` so to
  make it work we have to order the rules in a specific order. Exception rules
  without modifiers are placed at the end of the list and therefore they disable
  not just URL blocking, but cosmetic rules as well.

  This limitation may be lifted if [#70] is implemented.

- `$urlblock`, `$genericblock` is basically the same as `$document`, i.e., it
  disables all kinds of filtering on websites.

  These limitations may be lifted when [#69] and [#71] are implemented.

- `$content` makes no sense in the case of Safari since HTML filtering rules
  are not supported so it's there for compatibility purposes only. Rules with
  `$content` modifier are limited to `document` resource type.

- `$specifichide` is implemented by scanning existing element hiding rules and
  excluding the target domain from their domain restrictions.

    - `$specifichide` rules MUST target a domain, i.e. be like this:
    `||example.org^$specifichide`. Rules with more specific patterns will be
    discarded, i.e. `||example.org/path$specifichide` will not be supported.
    - `$specifichide` rules cover the target domain and its subdomains. I.e.
    the rule `@@||example.org^$specifichide` will disable both
    `example.org##.banner` and `sub.example.org##.banner`.
    - Starting with Safari 26, `$specifichide` also applies to cosmetic rules
    with "Any TLD" (`example.*##.banner`) and regex domains
    (`/example\.[a-z]+/##.banner`). The rule is kept for domains that are not
    covered by the exception.
    - Narrowing a parent domain or `if-frame-url` rule requires replacing
    `url-filter`, so rules with `$path` (custom `url-filter`) are not narrowed
    when the exception targets a subdomain. Fully covered `if-frame-url`
    patterns are still removed.
    - Rules that originate as generic element hiding rules keep generic
    semantics even after cosmetic exceptions narrow them to specific domains.
    For example, `##.banner` narrowed by `~example.org#@#.banner` remains a
    generic rule: it is controlled by `$generichide` and is not affected by
    `$specifichide`.

- `urlblock`, `genericblock`, `generichide`, `elemhide`, `specifichide`, and
  `jsinject` modifiers can be used only as a single modifier in a rule. This
  limitation may be lifted in the future: [#73].

- `$websocket` is fully supported starting with Safari 15.

- `$ping` is fully supported starting with Safari 14.

- `$method` is only supported starting with Safari 26+. Negating `$method` is
  not supported, i.e. rules like `||example.org^$method=~get` are not supported.

- `$jsinject` - rules with this modifier are converted to advanced blocking rules.
  Currently, `$jsinject` modifier can be used only as a single modifier in a rule. This
  limitation may be lifted in the future: [#73].

[regexrules]: https://adguard.com/kb/general/ad-filtering/create-own-filters/#regexp-support
[safariregex]: https://developer.apple.com/documentation/safariservices/creating-a-content-blocker#Capture-URLs-by-pattern
[webkitmixeddomainsissue]: https://bugs.webkit.org/show_bug.cgi?id=226076
[domainmodifier]: https://adguard.com/kb/general/ad-filtering/create-own-filters/#domain-modifier
[#69]: https://github.com/AdguardTeam/SafariConverterLib/issues/69
[#70]: https://github.com/AdguardTeam/SafariConverterLib/issues/70
[#71]: https://github.com/AdguardTeam/SafariConverterLib/issues/71
[#73]: https://github.com/AdguardTeam/SafariConverterLib/issues/73

#### Not supported

- `$app`
- `$header`
- `$strict-first-party` (to be supported in the future: [#64])
- `$strict-third-party` (to be supported in the future: [#65])
- `$to` (to be supported in the future: [#60])
- `$extension`
- `$stealth`
- `$cookie` (partial support in the future: [#54])
- `$csp`
- `$hls`
- `$inline-script`
- `$inline-font`
- `$jsonprune`
- `$xmlprune`
- `$network`
- `$permissions`
- `$redirect`
- `$redirect-rule`
- `$referrerpolicy`
- `$removeheader`
- `$removeparam`
- `$replace`
- `$urltransform`

[#64]: https://github.com/AdguardTeam/SafariConverterLib/issues/64
[#65]: https://github.com/AdguardTeam/SafariConverterLib/issues/65
[#60]: https://github.com/AdguardTeam/SafariConverterLib/issues/60
[#54]: https://github.com/AdguardTeam/SafariConverterLib/issues/54

### Cosmetic rules

Safari Converter supports most of the [cosmetic rules][cosmeticrules] although
only element hiding rules with basic CSS selectors are supported natively via
Safari Content Blocking, everything else needs to be interpreted by an
additional extension.

[cosmeticrules]: https://adguard.com/kb/general/ad-filtering/create-own-filters/#cosmetic-rules

#### Limitations of cosmetic rules

- Specifying domains is subject to limitations:
    - "Any TLD" (i.e. `domain.*`):
        - Safari 26+: supported via `if-frame-url`/`unless-frame-url`.
        - Safari < 26: the converter replaces `.*` with top 100 popular TLDs.
    - Using regular expressions in `$domain` (i.e. `$domain=/regexp/`):
        - Safari 26+: supported via `if-frame-url`/`unless-frame-url` (limited to
          regex that is [supported by Safari][safariregex]).
        - Safari < 26: not supported.

- CSS exception rules (`#@#`) are supported with limitations:
    - The same limitations for specifying domains as with other cosmetic rules.
    - Won't work for "Any TLD" rules (like `google.*#@#.banner`).
    - On Safari 16.4+, exceptions with a concrete domain can narrow wildcard
      subdomain cosmetic rules derived from `domain.*` without `$path`. For
      example, `google.com#@#.banner` disables `www.google.*##.banner` on
      `www.google.com`. On older Safari versions, and for rules with `$path`,
      such exceptions do not cover those rules.
    - Rules with `$path` are not supported (like `[$path=/path]#@#.banner`).

- CSS injection rules (`#$#`, `#$?#`) and extended element hiding rules with
  a style block are rejected if their styles can load external resources:
    - `url()`, `image-set()` and `-webkit-image-set()` in any form: letter
      case, CSS escapes and string arguments.
    - `@import`.
    - Known over-blocks: `@namespace url()` in CSS injection rules, at-rule
      names in pseudo-class arguments of rules with a style block, and
      `url()` inside quoted values, selector strings or comments of scanned
      rules.

- [Non-basic rules modifiers][nonbasicmodifiers] are supported with some
  limitations:

    - `$domain` - the same limitations as everywhere else.
    - `$path` - supported, but if you use regular expressions, they will be
    limited to the subset of regex that is [supported by Safari][safariregex].
    - `$url` - to be supported in the future: [#68]

[nonbasicmodifiers]: https://adguard.com/kb/general/ad-filtering/create-own-filters/#non-basic-rules-modifiers
[#68]: https://github.com/AdguardTeam/SafariConverterLib/issues/68

### Script/scriptlet rules

Safari Converter fully supports both [script rules][scriptrules] and
[scriptlet rules][scriptletrules]. However, these rules can only be interpreted
by a separate extension.

> [!WARNING]
> For scriptlet rules it is **very important** to run them as soon as possible
> when the page is loaded. The reason for that is that it's important to run
> earlier than the page scripts do. Unfortunately, with Safari there will always
> be a slight delay that can decrease the quality of blocking.

[scriptrules]: https://adguard.com/kb/general/ad-filtering/create-own-filters/#javascript-rules
[scriptletrules]: https://adguard.com/kb/general/ad-filtering/create-own-filters/#scriptlets

#### Scriptlet exceptions

Scriptlet exceptions are supported:

- `example.org#@%#//scriptlet()` disables all scriptlets on `example.org`
  and its subdomains. `#@%#//scriptlet('')` and `#@%#//scriptlet("")` are
  equivalent to it.
- `example.org#@%#//scriptlet('name')` disables the scriptlet with the given
  name regardless of its arguments.
- `example.org#@%#//scriptlet('name', 'arg')` disables only the scriptlet
  with the exact arguments.
- Domains can be negated, e.g. `~example.org#@%#//scriptlet()` disables
  scriptlets everywhere except `example.org`. TLD wildcard domains are
  supported as well, e.g. `~sub.example.*#@%#//scriptlet()`.

### HTML filtering rules

[HTML filtering rules][htmlfilteringrules] are **not supported** and will not be
supported in the future. Unfortunately, Safari does not provide necessary
technical capabilities to implement them.

[htmlfilteringrules]: https://adguard.com/kb/general/ad-filtering/create-own-filters/#html-filtering-rules

### Safari affinity

Safari limits each content blocker to 150,000 active rules. AdGuard for Safari
and AdGuard for iOS split rules into 6 content blockers (General, Privacy,
Social, Security, Other, Custom), increasing the limit to 900,000 rules.

The main disadvantage of using multiple content blockers is that rules from
different blockers are applied independently. Blocking rules are not affected,
but unblocking rules may cause problems. If a blocking rule is in one content
blocker and an exception is in another, the exception will not work.

Filter maintainers use `!#safari_cb_affinity` to define Safari content blocker
affinity for the rules inside of the directive block. See the
[full documentation][safari-affinity] for syntax and examples.

Affinity blocks can be nested: an opening `!#safari_cb_affinity(...)` directive
pushes onto a stack and a closing `!#safari_cb_affinity` pops it. An inner
block temporarily overrides the outer affinity, and closing it restores the
outer affinity. Closing an empty stack is a no-op. An empty or malformed
opening directive, such as `!#safari_cb_affinity()`, sets no affinity and the
rules fall back to the default content blocker of their batch.

Keywords are case-sensitive and whitespace around them is trimmed. If the
opening directive contains an unknown keyword, the whole block is ignored
until its matching closing directive, including nested blocks inside it;
advanced directives inside an ignored block are consumed without changing
state. If `all` is combined with other known keywords, `all` wins and selects
all six content blockers; combined with an unknown keyword, the block is
ignored.

Rules can also be gated by Advanced Protection using the separate
`!#safari_advanced` directive. A bare `!#safari_advanced` opens a block with
status `true` when no advanced block is active and closes the active block
otherwise. `!#safari_advanced(true)` and `!#safari_advanced(false)` set the
active status, opening a block or overriding the current status. Rules inside
an active block are included only when its status matches
`advancedBlockingEnabled` (`true` blocks are kept when Advanced Protection is
enabled, `false` blocks when it is disabled). Advanced state is independent
from the affinity stack: opening or closing either directive does not reset
the other. An invalid status in `!#safari_advanced(...)` ignores the whole
advanced block until its matching closing directive. Unknown directives such
as `!#safari_future` are ignored as comments and do not change state.

The library provides `AffinityRulesGrouper` utility for grouping rules across
Safari content blocker types based on `!#safari_cb_affinity(...)` and
`!#safari_advanced` directives:

```swift
// Group rules with Advanced Protection disabled (the default)
let grouped = AffinityRulesGrouper.group(rules: rules)

// Group rules with Advanced Protection enabled
let advancedGrouped = AffinityRulesGrouper.group(
    rules: rules,
    advancedBlockingEnabled: true
)

// Wrap a rule with affinity directives
let wrappedRule = AffinityRulesGrouper.rule(rule, withAffinity: affinity)

// Wrap a rule for the General content blocker
let generalRule = AffinityRulesGrouper.rule(rule, withAffinity: .general)

// Affinity.all is the empty option set; this wraps the rule with
// !#safari_cb_affinity(all)
let allRule = AffinityRulesGrouper.rule(rule, withAffinity: .all)
```

[safari-affinity]: https://adguard.com/kb/general/ad-filtering/create-own-filters/#safari-affinity-directive

## For developers

Please note, that the library is published under GPLv3.

### How to build, test, debug

Please refer to [DEVELOPMENT.md](DEVELOPMENT.md) for details.

### Releasing new version

1. Choose the new version using [Semantic Versioning][semver].
2. Make sure the changes are described under `## [Unreleased]` in
   [CHANGELOG.md](CHANGELOG.md).
3. Run the `Prepare release` workflow and pass the tag **with** the `v` prefix,
   for example `v4.4.0`. It rolls `Unreleased` over to that version, bumps
   `spec.version` in the podspecs and opens a release PR.
4. Merge the release PR. `Publish release` then tags the commit as `v*.*.*`,
   stamps the version into the npm package, publishes
   [@adguard/safari-extension][adguard-safari-extension] and creates a GitHub
   release with the `ConverterTool` binary on
   [SafariConverterLib][safari-converter-lib].

[semver]: https://semver.org/
[adguard-safari-extension]: https://www.npmjs.com/package/@adguard/safari-extension
[safari-converter-lib]: https://github.com/AdguardTeam/SafariConverterLib

### Third-party dependencies

- [Punycode][punycode]
- [ArgumentParser][argumentparser]
- [swift-psl][swift-psl]

CocoaPods consumers get Punycode and swift-psl through the bridge podspecs
shipped in this repository. ArgumentParser is only used by the CLI tool and is
not part of the pods.

[punycode]: https://github.com/gumob/PunycodeSwift
[argumentparser]: https://github.com/apple/swift-argument-parser
[swift-psl]: https://github.com/ameshkov/swift-psl
