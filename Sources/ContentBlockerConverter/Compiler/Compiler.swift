import Foundation

/// Compiler accepts a list of Rule objects (AdGuard rules representations)
/// and converts them to Safari content blocking format.
class Compiler {
    /// Max number of CSS selectors per rule.
    ///
    /// For more details take a look at `compactCssRules` at `compactDomainCssRules` functions.
    private static let MAX_SELECTORS_PER_RULE = 250

    private let blockerEntryFactory: BlockerEntryFactory

    /// Initializes Safari content blocker compiler.
    init(errorsCounter: ErrorsCounter, version: SafariVersion) {
        blockerEntryFactory = BlockerEntryFactory(
            errorsCounter: errorsCounter,
            version: version
        )
    }

    /// Compiles the list of AdGuard rules into an intermediate compilation result object
    /// that later will be converted to JSON.
    func compileRules(rules: [Rule], progress: Progress? = nil) -> CompilationResult {
        var shouldContinue: Bool {
            !(progress?.isCancelled ?? false)
        }

        // `css-display-none` rules will be post-processed after the first stage of conversion.
        var cssBlocking: [BlockerEntry] = []

        // A list of domains disabled by `$specifichide` rules.
        var specifichideExceptionDomains: [String] = []

        // Prepare the object that will be this function result.
        var compilationResult = CompilationResult()

        // Stage 1. Convert rules to content blocker entries.

        for rule in rules {
            if let networkRule = rule as? NetworkRule {
                if networkRule.isOptionEnabled(option: .specifichide) {
                    let res = NetworkRuleParser.extractDomain(pattern: networkRule.urlRuleText)
                    if !res.domain.isEmpty && !res.patternMatchesPath {
                        // Prepend wildcard as we'll be excluding wildcard domains.
                        specifichideExceptionDomains.append("*" + res.domain)

                        // There's no need to convert $specifichide rule.
                        continue
                    }
                }
            }

            guard let items = blockerEntryFactory.createBlockerEntries(rule: rule) else {
                continue
            }

            for item in items {
                switch item.action.type {
                case "block":
                    compilationResult.addBlockTypedEntry(entry: item, source: rule)
                case "css-display-none":
                    cssBlocking.append(item)
                case "ignore-previous-rules":
                    compilationResult.addIgnorePreviousTypedEntry(entry: item, rule: rule)
                default:
                    Logger.log(
                        "(ContentBlockerConverter) - Unexpected action type \(item.action.type)"
                    )
                }
            }
        }

        guard shouldContinue else { return CompilationResult() }

        // Stage 2. Compact cosmetic rules.

        let cssCompact = Compiler.compactCssRules(cssBlocking: cssBlocking)

        compilationResult.cssBlockingWide = cssCompact.cssBlockingWide
        compilationResult.cssBlockingDomainSensitive = cssCompact.cssBlockingDomainSensitive
        compilationResult.cssBlockingGenericDomainSensitive =
            cssCompact.cssBlockingGenericDomainSensitive

        guard shouldContinue else { return CompilationResult() }

        // Stage 3: Apply `$specifichide` exceptions.

        let specifichideContext = Compiler.makeSpecifichideContext(specifichideExceptionDomains)

        compilationResult.cssBlockingDomainSensitive = Compiler.applySpecifichide(
            blockingItems: compilationResult.cssBlockingDomainSensitive,
            context: specifichideContext
        )
        compilationResult.cssBlockingGenericDomainSensitive = Compiler.applySpecifichide(
            blockingItems: compilationResult.cssBlockingGenericDomainSensitive,
            context: specifichideContext
        )

        return compilationResult
    }

    /// Applies `$specifichide` exceptions to domain-sensitive cosmetic rules.
    ///
    /// For `if-domain` entries, candidates covered by an exception (including
    /// subdomains) are removed. When an exception is a subdomain of a
    /// candidate, the candidate is narrowed into a separate entry using a
    /// domain `url-filter` and an `unless-domain` exclusion.
    ///
    /// For `if-frame-url` entries (Safari 26+ wildcard and regex domains), the
    /// overlapping pattern is moved to `url-filter` and the exception is added
    /// to `unless-domain`. If the pattern is fully covered by the exception,
    /// it is removed.
    ///
    /// Generic domain-sensitive rules (`unless-domain` / `unless-frame-url`
    /// with an unrestricted `url-filter`) are intentionally not modified
    /// because `$specifichide` does not apply to generic element hiding rules.
    /// Mixed permitted/restricted cosmetic rules are marked by the entry
    /// factory and processed as specific rules.
    ///
    /// TODO: [ameshkov]: The algorithm is very ineffective, reconsider later.
    private static func applySpecifichide(
        blockingItems: [BlockerEntry],
        context: SpecifichideContext
    ) -> [BlockerEntry] {
        guard !context.exceptions.isEmpty else {
            return blockingItems.filter { !($0.trigger.ifDomain?.isEmpty ?? false) }
        }

        var result: [BlockerEntry] = []
        result.reserveCapacity(blockingItems.count)

        for item in blockingItems {
            // Rules that originate from generic element hiding rules keep
            // generic semantics and are not affected by `$specifichide`.
            if item.trigger.isGenericRule {
                result.append(item)
                continue
            }

            if let ifDomain = item.trigger.ifDomain {
                result.append(
                    contentsOf: applySpecifichideToIfDomain(
                        item: item,
                        ifDomain: ifDomain,
                        context: context
                    )
                )
                continue
            }

            if let ifFrameUrls = item.trigger.ifFrameUrl, !ifFrameUrls.isEmpty {
                let processed = applySpecifichideToFrameUrl(
                    item: item,
                    patterns: ifFrameUrls,
                    context: context
                )
                result.append(contentsOf: processed)
                continue
            }

            if item.trigger.isMixedDomainsRule,
                let unlessDomain = item.trigger.unlessDomain, !unlessDomain.isEmpty,
                let urlFilter = item.trigger.urlFilter
            {
                if let updated = applySpecifichideToMixedDomains(
                    item: item,
                    urlFilter: urlFilter,
                    unlessDomain: unlessDomain,
                    context: context
                ) {
                    result.append(updated)
                }
                continue
            }

            result.append(item)
        }

        return result
    }

    /// Preprocessed `$specifichide` exception data shared by all helpers.
    private final class SpecifichideException {
        let index: Int
        let raw: String
        let domain: String
        let publicSuffix: String?

        /// Lazily created plain-domain frame-url pattern; only needed for
        /// regex-source `if-frame-url` rules.
        lazy var plainDomainPattern: String? =
            try? BlockerEntryFactory
            .createPlainDomainFrameUrlPattern(domain: domain)

        init(index: Int, raw: String, domain: String, publicSuffix: String?) {
            self.index = index
            self.raw = raw
            self.domain = domain
            self.publicSuffix = publicSuffix
        }
    }

    /// Precomputed lookup structures for `$specifichide` exceptions.
    private struct SpecifichideContext {
        let exceptions: [SpecifichideException]
        let exceptionDomainSet: Set<String>
        let subdomainExceptionsByParent: [String: [String]]
        let exceptionsByDomain: [String: [SpecifichideException]]
        let exceptionsUnderDomain: [String: [SpecifichideException]]
        let exceptionsByPreSuffix: [String: [SpecifichideException]]
        let exceptionsContainingLabelSequence: [String: [SpecifichideException]]
        let exceptionsByPublicSuffix: [String: [SpecifichideException]]
        let exceptionsByPublicSuffixLabelSuffix: [String: [SpecifichideException]]
    }

    /// Precomputed information about the source domain of a frame-url pattern.
    private struct FrameUrlSourceDomainInfo {
        let lowerDomain: String
        let isWildcardTld: Bool
        let isRegex: Bool
        let hostAnchored: Bool
        let literalDomain: String?
        let literalSuffix: String?
        let literalPrefix: String?

        /// Whether matching requires a compiled regular expression.
        var needsPatternRegex: Bool {
            if isWildcardTld {
                return false
            }
            return isRegex && literalDomain == nil
        }
    }

    /// Builds the `$specifichide` context, deduplicating exceptions while
    /// preserving their order and precomputing lookups.
    private static func makeSpecifichideContext(
        _ specifichideExceptions: [String]
    ) -> SpecifichideContext {
        var seenRaw = Set<String>()
        let uniqueExceptions = specifichideExceptions.filter { seenRaw.insert($0).inserted }

        var exceptions: [SpecifichideException] = []
        exceptions.reserveCapacity(uniqueExceptions.count)

        var exceptionDomainSet = Set<String>()
        var subdomainExceptionsByParent: [String: [String]] = [:]
        var exceptionsByDomain: [String: [SpecifichideException]] = [:]
        var exceptionsUnderDomain: [String: [SpecifichideException]] = [:]
        var exceptionsByPreSuffix: [String: [SpecifichideException]] = [:]
        var exceptionsContainingLabelSequence: [String: [SpecifichideException]] = [:]
        var exceptionsByPublicSuffix: [String: [SpecifichideException]] = [:]
        var exceptionsByPublicSuffixLabelSuffix: [String: [SpecifichideException]] = [:]

        for (exceptionIndex, raw) in uniqueExceptions.enumerated() {
            let domain = stripWildcardPrefix(raw).lowercased()
            let publicSuffix = DomainUtils.publicSuffix(of: domain)

            let exception = SpecifichideException(
                index: exceptionIndex,
                raw: raw,
                domain: domain,
                publicSuffix: publicSuffix
            )
            exceptions.append(exception)
            exceptionDomainSet.insert(domain)
            exceptionsByDomain[domain, default: []].append(exception)

            let labels = domain.split(separator: ".")
            if labels.count > 1 {
                for index in 1..<labels.count {
                    let parent = labels[index...].joined(separator: ".")
                    subdomainExceptionsByParent[parent, default: []].append(raw)
                    exceptionsUnderDomain[parent, default: []].append(exception)
                }
                exceptionsUnderDomain[domain, default: []].append(exception)

                for start in 0..<labels.count {
                    for end in (start + 1)...labels.count {
                        let sequence = labels[start..<end].joined(separator: ".")
                        exceptionsContainingLabelSequence[sequence, default: []].append(exception)
                    }
                }
            } else {
                exceptionsUnderDomain[domain, default: []].append(exception)
                exceptionsContainingLabelSequence[domain, default: []].append(exception)
            }

            let suffixLabels = publicSuffix?.split(separator: ".") ?? []
            if !suffixLabels.isEmpty, labels.count >= suffixLabels.count {
                let preSuffix = labels[0..<(labels.count - suffixLabels.count)]
                    .joined(separator: ".")
                exceptionsByPreSuffix[preSuffix, default: []].append(exception)
            }
            if let publicSuffix {
                exceptionsByPublicSuffix[publicSuffix, default: []].append(exception)
                for index in 0..<suffixLabels.count {
                    let suffix = suffixLabels[index...].joined(separator: ".")
                    exceptionsByPublicSuffixLabelSuffix[suffix, default: []].append(exception)
                }
            }
        }

        return SpecifichideContext(
            exceptions: exceptions,
            exceptionDomainSet: exceptionDomainSet,
            subdomainExceptionsByParent: subdomainExceptionsByParent,
            exceptionsByDomain: exceptionsByDomain,
            exceptionsUnderDomain: exceptionsUnderDomain,
            exceptionsByPreSuffix: exceptionsByPreSuffix,
            exceptionsContainingLabelSequence: exceptionsContainingLabelSequence,
            exceptionsByPublicSuffix: exceptionsByPublicSuffix,
            exceptionsByPublicSuffixLabelSuffix: exceptionsByPublicSuffixLabelSuffix
        )
    }

    /// Checks whether a candidate domain is covered by an exception domain or
    /// one of its subdomains.
    private static func isDomainCoveredByExceptions(
        candidateDomain: String,
        context: SpecifichideContext
    ) -> Bool {
        let labels = candidateDomain.split(separator: ".")
        for index in 0..<labels.count {
            let suffix = labels[index...].joined(separator: ".")
            if context.exceptionDomainSet.contains(suffix) {
                return true
            }
        }
        return false
    }

    /// Applies `$specifichide` exceptions to an `if-domain` entry.
    ///
    /// Narrowing a parent candidate replaces the trigger's `url-filter` with a
    /// domain pattern, which is only possible when the trigger matches any URL.
    /// Rules with a custom `url-filter` (for example, from `$path`) are left
    /// unchanged. Unlike mixed-domain conversion, the `url-filter` +
    /// `unless-domain` representation used here is valid for all Safari
    /// versions.
    private static func applySpecifichideToIfDomain(
        item: BlockerEntry,
        ifDomain: [String],
        context: SpecifichideContext
    ) -> [BlockerEntry] {
        var remainingDomains: [String] = []
        var narrowedItems: [BlockerEntry] = []

        for candidate in ifDomain {
            let candidateDomain = stripWildcardPrefix(candidate).lowercased()

            if isDomainCoveredByExceptions(candidateDomain: candidateDomain, context: context) {
                continue
            }

            guard let subdomainExceptions = context.subdomainExceptionsByParent[candidateDomain],
                !subdomainExceptions.isEmpty
            else {
                remainingDomains.append(candidate)
                continue
            }

            guard !candidateDomain.hasSuffix(".*"),
                !SimpleRegex.isRegexPattern(candidateDomain),
                item.trigger.urlFilter == BlockerEntryFactory.URL_FILTER_ANY_URL,
                let pattern = try? BlockerEntryFactory.createPlainDomainFrameUrlPattern(
                    domain: candidateDomain
                )
            else {
                remainingDomains.append(candidate)
                continue
            }

            var narrowed = item
            narrowed.trigger.ifDomain = nil
            narrowed.trigger.urlFilter = pattern
            narrowed.trigger.unlessDomain = subdomainExceptions
            narrowedItems.append(narrowed)
        }

        var result: [BlockerEntry] = []

        if !remainingDomains.isEmpty {
            var updated = item
            updated.trigger.ifDomain = remainingDomains
            result.append(updated)
        }

        result.append(contentsOf: narrowedItems)
        return result
    }

    /// Applies `$specifichide` exceptions to mixed permitted/restricted
    /// cosmetic rules represented as a domain-specific `url-filter` with an
    /// `unless-domain` exclusion list.
    private static func applySpecifichideToMixedDomains(
        item: BlockerEntry,
        urlFilter: String,
        unlessDomain: [String],
        context: SpecifichideContext
    ) -> BlockerEntry? {
        guard
            let permittedDomain = item.trigger.sourceDomainsByPattern[urlFilter].map({
                stripWildcardPrefix($0).lowercased()
            })
        else {
            return item
        }

        var updatedUnlessDomain = unlessDomain

        let candidates: [SpecifichideException]
        if permittedDomain.hasSuffix(".*") {
            candidates = wildcardOverlappingExceptions(
                wildcardDomain: permittedDomain,
                context: context
            )
        } else if SimpleRegex.isRegexPattern(permittedDomain) {
            candidates = context.exceptions
        } else {
            candidates = relatedExceptions(to: permittedDomain, context: context)
        }

        for exception in candidates {
            if permittedDomain.hasSuffix(".*") {
                if DomainUtils.isDomainOrSubdomain(
                    candidate: exception.domain,
                    domain: permittedDomain,
                    candidatePublicSuffix: exception.publicSuffix
                )
                    || DomainUtils.isWildcardTldOverlapping(
                        exceptionDomain: exception.domain,
                        exceptionSuffix: exception.publicSuffix,
                        wildcardDomain: permittedDomain
                    )
                {
                    if !updatedUnlessDomain.contains(exception.raw) {
                        updatedUnlessDomain.append(exception.raw)
                    }
                }
                continue
            }

            if DomainUtils.isDomainOrSubdomain(
                candidate: permittedDomain,
                domain: exception.domain
            ) {
                // The exception fully covers the permitted domain.
                return nil
            }

            if DomainUtils.isDomainOrSubdomain(
                candidate: exception.domain,
                domain: permittedDomain
            ) {
                if !updatedUnlessDomain.contains(exception.raw) {
                    updatedUnlessDomain.append(exception.raw)
                }
            }
        }

        if updatedUnlessDomain == unlessDomain {
            return item
        }

        var updated = item
        updated.trigger.unlessDomain = updatedUnlessDomain
        return updated
    }

    /// Applies `$specifichide` exceptions to an `if-frame-url` trigger.
    ///
    /// Each overlapping pattern is converted into a separate entry whose
    /// `url-filter` matches the original pattern and whose `unless-domain`
    /// excludes the matching exception domains. A fully covered pattern is
    /// removed even when the trigger has a custom `url-filter`.
    private static func applySpecifichideToFrameUrl(
        item: BlockerEntry,
        patterns: [String],
        context: SpecifichideContext
    ) -> [BlockerEntry] {
        var remainingPatterns: [String] = []
        var transformedItems: [BlockerEntry] = []
        let canNarrow = item.trigger.urlFilter == BlockerEntryFactory.URL_FILTER_ANY_URL

        for pattern in patterns {
            let sourceInfo = item.trigger.sourceDomainsByPattern[pattern].map(
                analyzeFrameUrlSourceDomain
            )
            let regex: NSRegularExpression?
            if let sourceInfo, !sourceInfo.needsPatternRegex {
                regex = nil
            } else {
                regex = compilePatternRegex(pattern)
            }
            var matchingExceptions: [String] = []
            var isFullyCovered = false

            let candidates = candidateExceptions(
                sourceInfo: sourceInfo,
                context: context
            )
            for exception in candidates {
                let relation = frameUrlPatternRelation(
                    pattern: pattern,
                    regex: regex,
                    sourceInfo: sourceInfo,
                    exception: exception
                )
                guard relation.overlaps else {
                    continue
                }

                matchingExceptions.append(exception.raw)
                if relation.fullyCovered {
                    isFullyCovered = true
                }
            }

            if isFullyCovered {
                continue
            }

            if matchingExceptions.isEmpty || !canNarrow {
                remainingPatterns.append(pattern)
                continue
            }

            var transformed = item
            transformed.trigger.ifFrameUrl = nil
            transformed.trigger.urlFilter = pattern
            transformed.trigger.unlessDomain = matchingExceptions
            transformedItems.append(transformed)
        }

        var result: [BlockerEntry] = []

        if !remainingPatterns.isEmpty {
            var remaining = item
            remaining.trigger.ifFrameUrl = remainingPatterns
            result.append(remaining)
        }

        result.append(contentsOf: transformedItems)
        return result
    }

    /// Precomputes domain information for a frame-url pattern source domain.
    private static func analyzeFrameUrlSourceDomain(
        _ sourceDomain: String
    ) -> FrameUrlSourceDomainInfo {
        let lowerDomain = sourceDomain.lowercased()

        if lowerDomain.hasSuffix(".*") {
            return FrameUrlSourceDomainInfo(
                lowerDomain: lowerDomain,
                isWildcardTld: true,
                isRegex: false,
                hostAnchored: false,
                literalDomain: nil,
                literalSuffix: nil,
                literalPrefix: nil
            )
        }

        if SimpleRegex.isRegexPattern(sourceDomain) {
            let hostAnchored = regexDomainIsHostAnchored(sourceDomain)
            let literalDomain = extractLiteralDomain(fromRegexDomain: sourceDomain)
            let literalSuffix =
                literalDomain == nil
                ? extractLiteralDomainSuffix(fromRegexDomain: sourceDomain) : nil
            let literalPrefix =
                literalDomain == nil
                ? extractLiteralDomainPrefix(fromRegexDomain: sourceDomain) : nil

            return FrameUrlSourceDomainInfo(
                lowerDomain: lowerDomain,
                isWildcardTld: false,
                isRegex: true,
                hostAnchored: hostAnchored,
                literalDomain: literalDomain,
                literalSuffix: literalSuffix,
                literalPrefix: literalPrefix
            )
        }

        return FrameUrlSourceDomainInfo(
            lowerDomain: lowerDomain,
            isWildcardTld: false,
            isRegex: false,
            hostAnchored: false,
            literalDomain: nil,
            literalSuffix: nil,
            literalPrefix: nil
        )
    }

    /// Returns the exceptions that can overlap with the frame-url pattern.
    private static func candidateExceptions(
        sourceInfo: FrameUrlSourceDomainInfo?,
        context: SpecifichideContext
    ) -> [SpecifichideException] {
        guard let sourceInfo else {
            return context.exceptions
        }

        if sourceInfo.isWildcardTld {
            return wildcardOverlappingExceptions(
                wildcardDomain: sourceInfo.lowerDomain,
                context: context
            )
        }

        if sourceInfo.isRegex {
            if let literalDomain = sourceInfo.literalDomain {
                return relatedExceptions(to: literalDomain, context: context)
            }

            let suffix = sourceInfo.literalSuffix
            let prefix = sourceInfo.literalPrefix
            var candidatesByIndex: [Int: SpecifichideException] = [:]

            func add(_ list: [SpecifichideException]?) {
                guard let list else { return }
                for exception in list {
                    candidatesByIndex[exception.index] = exception
                }
            }

            if let suffix {
                let baseDomain = suffix.hasPrefix(".") ? String(suffix.dropFirst()) : suffix
                add(context.exceptionsUnderDomain[baseDomain])
                add(parentsOf(domain: baseDomain, context: context))
            }

            if let prefix {
                if let suffix {
                    let usesPublicSuffix = prefix.hasSuffix(".")
                    let prefixVariants =
                        usesPublicSuffix
                        ? [prefix] : [prefix + "1.", prefix + "a."]

                    for variant in prefixVariants {
                        var suffixStart = suffix.startIndex
                        while suffixStart < suffix.endIndex {
                            let stringSuffix = String(suffix[suffixStart...])
                            let prefixNeeded = suffix.dropLast(stringSuffix.count)
                            if variant.hasSuffix(prefixNeeded) {
                                add(context.exceptionsByDomain[stringSuffix])
                                if usesPublicSuffix {
                                    add(context.exceptionsByPublicSuffix[stringSuffix])
                                }
                            }
                            suffixStart = suffix.index(after: suffixStart)
                        }
                    }

                    if usesPublicSuffix {
                        let publicSuffixKey =
                            suffix.hasPrefix(".") ? String(suffix.dropFirst()) : suffix
                        add(context.exceptionsByPublicSuffixLabelSuffix[publicSuffixKey])
                    }
                } else {
                    add(context.exceptions)
                }
            }

            if suffix == nil && prefix == nil {
                return context.exceptions
            }

            return candidatesByIndex.values.sorted { $0.index < $1.index }
        }

        return relatedExceptions(to: sourceInfo.lowerDomain, context: context)
    }

    /// Returns exceptions that can overlap a TLD wildcard domain.
    private static func wildcardOverlappingExceptions(
        wildcardDomain: String,
        context: SpecifichideContext
    ) -> [SpecifichideException] {
        let prefix = String(wildcardDomain.dropLast(2))
        let prefixLabels = prefix.split(separator: ".")
        var candidatesByIndex: [Int: SpecifichideException] = [:]

        func add(_ list: [SpecifichideException]?) {
            guard let list else { return }
            for exception in list {
                candidatesByIndex[exception.index] = exception
            }
        }

        add(context.exceptionsContainingLabelSequence[prefix])
        for index in 0..<prefixLabels.count {
            let suffix = prefixLabels[index...].joined(separator: ".")
            add(context.exceptionsByPreSuffix[suffix])
        }
        add(context.exceptionsByPreSuffix[""])

        return candidatesByIndex.values.sorted { $0.index < $1.index }
    }

    /// Returns exceptions equal to, under, or above the domain.
    private static func relatedExceptions(
        to domain: String,
        context: SpecifichideContext
    ) -> [SpecifichideException] {
        var candidatesByIndex: [Int: SpecifichideException] = [:]

        for exception in context.exceptionsUnderDomain[domain] ?? [] {
            candidatesByIndex[exception.index] = exception
        }
        for exception in parentsOf(domain: domain, context: context) {
            candidatesByIndex[exception.index] = exception
        }

        return candidatesByIndex.values.sorted { $0.index < $1.index }
    }

    /// Returns exceptions that are parent domains of the domain.
    private static func parentsOf(
        domain: String,
        context: SpecifichideContext
    ) -> [SpecifichideException] {
        var result: [SpecifichideException] = []
        let labels = domain.split(separator: ".")
        for index in 0..<labels.count {
            let suffix = labels[index...].joined(separator: ".")
            if let exceptions = context.exceptionsByDomain[suffix] {
                result.append(contentsOf: exceptions)
            }
        }
        return result
    }

    /// Determines whether a frame-url pattern overlaps with the given exception
    /// domain and whether the exception fully covers the pattern.
    private static func frameUrlPatternRelation(
        pattern: String,
        regex: NSRegularExpression?,
        sourceInfo: FrameUrlSourceDomainInfo?,
        exception: SpecifichideException
    ) -> (overlaps: Bool, fullyCovered: Bool) {
        let exceptionDomain = exception.domain

        guard let sourceInfo else {
            let overlaps = frameUrlPatternMatchesDomain(
                regex: regex,
                domain: exceptionDomain
            )
            return (overlaps, false)
        }

        if sourceInfo.isWildcardTld {
            let overlaps =
                wildcardTldPatternMatchesDomain(
                    wildcardDomain: sourceInfo.lowerDomain,
                    domain: exceptionDomain
                )
                || DomainUtils.isDomainOrSubdomain(
                    candidate: exceptionDomain,
                    domain: sourceInfo.lowerDomain,
                    candidatePublicSuffix: exception.publicSuffix
                )
                || DomainUtils.isWildcardTldOverlapping(
                    exceptionDomain: exceptionDomain,
                    exceptionSuffix: exception.publicSuffix,
                    wildcardDomain: sourceInfo.lowerDomain
                )
            return (overlaps, false)
        }

        if sourceInfo.isRegex {
            if let literalDomain = sourceInfo.literalDomain {
                if DomainUtils.isDomainOrSubdomain(
                    candidate: literalDomain,
                    domain: exceptionDomain
                ) {
                    return (true, true)
                }

                var overlaps = false
                if !sourceInfo.hostAnchored
                    && DomainUtils.isDomainOrSubdomain(
                        candidate: exceptionDomain,
                        domain: literalDomain
                    )
                {
                    overlaps = true
                }

                if let exceptionPattern = exception.plainDomainPattern,
                    exceptionPattern.lowercased() == pattern.lowercased()
                {
                    return (true, true)
                }

                return (overlaps, false)
            }

            var overlaps = false
            let suffix = sourceInfo.literalSuffix
            let prefix = sourceInfo.literalPrefix

            if let suffix {
                let baseDomain = suffix.hasPrefix(".") ? String(suffix.dropFirst()) : suffix
                if suffix == exceptionDomain || suffix.hasSuffix("." + exceptionDomain) {
                    overlaps = true
                } else if !DomainUtils.isPublicSuffix(baseDomain),
                    DomainUtils.isDomainOrSubdomain(candidate: exceptionDomain, domain: baseDomain)
                {
                    overlaps = true
                }
            }

            if !overlaps,
                literalDomainMatchIsPossible(
                    domain: exceptionDomain,
                    prefix: prefix,
                    suffix: suffix,
                    hostAnchored: sourceInfo.hostAnchored
                ),
                frameUrlPatternMatchesDomain(regex: regex, domain: exceptionDomain)
            {
                overlaps = true
            }

            if !overlaps, let prefix {
                var candidates: [String] = []
                if prefix.hasSuffix(".") {
                    candidates.append(prefix + exceptionDomain)
                    if let publicSuffix = exception.publicSuffix {
                        candidates.append(prefix + publicSuffix)
                    }
                } else {
                    candidates.append(prefix + "1." + exceptionDomain)
                    candidates.append(prefix + "a." + exceptionDomain)
                }

                for candidate in candidates
                where DomainUtils.isDomainOrSubdomain(
                    candidate: candidate,
                    domain: exceptionDomain
                )
                    && literalDomainMatchIsPossible(
                        domain: candidate,
                        prefix: prefix,
                        suffix: suffix,
                        hostAnchored: sourceInfo.hostAnchored
                    )
                    && frameUrlPatternMatchesDomain(regex: regex, domain: candidate)
                {
                    overlaps = true
                    break
                }
            }

            if let exceptionPattern = exception.plainDomainPattern,
                exceptionPattern.lowercased() == pattern.lowercased()
            {
                return (true, true)
            }

            return (overlaps, false)
        }

        let source = sourceInfo.lowerDomain
        if DomainUtils.isDomainOrSubdomain(candidate: source, domain: exceptionDomain) {
            return (true, true)
        }

        var overlaps = false
        if DomainUtils.isDomainOrSubdomain(candidate: exceptionDomain, domain: source) {
            overlaps = true
        }

        return (overlaps, false)
    }

    /// Checks whether a domain can match the pattern based on its leading and
    /// trailing literal parts.
    private static func literalDomainMatchIsPossible(
        domain: String,
        prefix: String?,
        suffix: String?,
        hostAnchored: Bool
    ) -> Bool {
        if let suffix, !domain.hasSuffix(suffix) {
            return false
        }

        if let prefix {
            if hostAnchored {
                if !domain.hasPrefix(prefix) {
                    return false
                }
            } else if !domain.hasPrefix(prefix) && !domain.contains("." + prefix) {
                return false
            }
        }

        return true
    }

    /// Matches a TLD wildcard pattern against a domain without compiling a
    /// regular expression.
    private static func wildcardTldPatternMatchesDomain(
        wildcardDomain: String,
        domain: String
    ) -> Bool {
        guard wildcardDomain.hasSuffix(".*") else {
            return false
        }

        let prefix = String(wildcardDomain.dropLast(2))
        guard !prefix.isEmpty else {
            return false
        }

        let lowerDomain = domain.lowercased()
        let lowerPrefix = prefix.lowercased()
        var searchStart = lowerDomain.startIndex

        while let range = lowerDomain.range(
            of: lowerPrefix,
            range: searchStart..<lowerDomain.endIndex
        ) {
            let beforeOK =
                range.lowerBound == lowerDomain.startIndex
                || lowerDomain[lowerDomain.index(before: range.lowerBound)] == "."
            let hasDotAfter =
                range.upperBound < lowerDomain.endIndex
                && lowerDomain[range.upperBound] == "."
            if beforeOK && hasDotAfter {
                let afterDot = lowerDomain.index(after: range.upperBound)
                if afterDot < lowerDomain.endIndex {
                    return true
                }
            }

            searchStart = lowerDomain.index(after: range.lowerBound)
        }

        return false
    }

    /// Compiles a frame-url regex for case-insensitive matching, matching
    /// Safari content blocker semantics.
    private static func compilePatternRegex(_ pattern: String) -> NSRegularExpression? {
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    /// Extracts a literal host from a domain regex if the regex contains only
    /// escaped dots and literal characters.
    private static func extractLiteralDomain(fromRegexDomain domain: String) -> String? {
        guard var inner = SimpleRegex.extractRegex(domain) else {
            return nil
        }

        inner = SimpleRegex.unescapeDomainRegex(inner)

        if inner.utf8.first == Chars.CARET {
            inner.removeFirst()
        }
        if inner.utf8.last == Chars.DOLLAR {
            inner.removeLast()
        }

        guard !inner.isEmpty else {
            return nil
        }

        var bytes: [UInt8] = []
        let utf8 = inner.utf8
        var index = utf8.startIndex
        while index < utf8.endIndex {
            let char = utf8[index]

            if char == UInt8(ascii: "\\") {
                let next = utf8.index(after: index)
                guard next < utf8.endIndex else {
                    return nil
                }
                let escaped = utf8[next]
                guard escaped == UInt8(ascii: ".") || escaped == UInt8(ascii: "-") else {
                    return nil
                }
                bytes.append(escaped)
                index = utf8.index(after: next)
                continue
            }

            let isLetter =
                (char >= UInt8(ascii: "a") && char <= UInt8(ascii: "z"))
                || (char >= UInt8(ascii: "A") && char <= UInt8(ascii: "Z"))
            let isDigit = char >= UInt8(ascii: "0") && char <= UInt8(ascii: "9")
            guard isLetter || isDigit || char == UInt8(ascii: "-") else {
                return nil
            }

            bytes.append(char)
            index = utf8.index(after: index)
        }

        guard let result = String(bytes: bytes, encoding: .utf8),
            !result.isEmpty,
            !result.hasPrefix("."),
            !result.hasSuffix(".")
        else {
            return nil
        }

        return result.lowercased()
    }

    /// Extracts the trailing literal labels from a domain regex, if any.
    ///
    /// For example, `/sub\.[a-z]+\.example\.org/` yields `.example.org`.
    /// Incomplete labels before the first dot are discarded when scanning
    /// stops at a metacharacter.
    private static func extractLiteralDomainSuffix(fromRegexDomain domain: String) -> String? {
        guard var inner = SimpleRegex.extractRegex(domain) else {
            return nil
        }

        inner = SimpleRegex.unescapeDomainRegex(inner)

        if inner.utf8.last == Chars.DOLLAR {
            inner.removeLast()
        }

        guard !inner.isEmpty else {
            return nil
        }

        let utf8 = inner.utf8
        var index = utf8.endIndex
        var reversedBytes: [UInt8] = []
        var stoppedEarly = false

        while index > utf8.startIndex {
            let previous = utf8.index(before: index)
            let char = utf8[previous]

            let isLetter =
                (char >= UInt8(ascii: "a") && char <= UInt8(ascii: "z"))
                || (char >= UInt8(ascii: "A") && char <= UInt8(ascii: "Z"))
            let isDigit = char >= UInt8(ascii: "0") && char <= UInt8(ascii: "9")
            guard isLetter || isDigit || char == UInt8(ascii: "-") || char == UInt8(ascii: ".")
            else {
                stoppedEarly = true
                break
            }

            reversedBytes.append(char)

            if char == UInt8(ascii: ".") && previous > utf8.startIndex {
                let beforePrevious = utf8.index(before: previous)
                if utf8[beforePrevious] == UInt8(ascii: "\\") {
                    index = beforePrevious
                    continue
                }
            }

            index = previous
        }

        guard var suffix = String(bytes: reversedBytes.reversed(), encoding: .utf8),
            !suffix.isEmpty
        else {
            return nil
        }

        if stoppedEarly {
            guard let dotIndex = suffix.firstIndex(of: ".") else {
                return nil
            }
            suffix = String(suffix[dotIndex...])
        }

        guard suffix.contains("."),
            suffix.utf8.count > 1,
            !suffix.hasSuffix(".")
        else {
            return nil
        }

        return suffix.lowercased()
    }

    /// Extracts the leading literal host prefix from a domain regex, if any.
    ///
    /// For example, `/sub\.example\.[a-z]+/` yields `sub.example.`.
    private static func extractLiteralDomainPrefix(fromRegexDomain domain: String) -> String? {
        guard var inner = SimpleRegex.extractRegex(domain) else {
            return nil
        }

        inner = SimpleRegex.unescapeDomainRegex(inner)

        if inner.utf8.first == Chars.CARET {
            inner.removeFirst()
        }

        guard !inner.isEmpty else {
            return nil
        }

        var bytes: [UInt8] = []
        let utf8 = inner.utf8
        var index = utf8.startIndex
        while index < utf8.endIndex {
            let char = utf8[index]

            if char == UInt8(ascii: "\\") {
                let next = utf8.index(after: index)
                guard next < utf8.endIndex else {
                    break
                }
                let escaped = utf8[next]
                guard escaped == UInt8(ascii: ".") || escaped == UInt8(ascii: "-") else {
                    break
                }
                bytes.append(escaped)
                index = utf8.index(after: next)
                continue
            }

            let isLetter =
                (char >= UInt8(ascii: "a") && char <= UInt8(ascii: "z"))
                || (char >= UInt8(ascii: "A") && char <= UInt8(ascii: "Z"))
            let isDigit = char >= UInt8(ascii: "0") && char <= UInt8(ascii: "9")
            guard isLetter || isDigit || char == UInt8(ascii: "-") || char == UInt8(ascii: ".")
            else {
                break
            }

            bytes.append(char)
            index = utf8.index(after: index)
        }

        guard let prefix = String(bytes: bytes, encoding: .utf8), !prefix.isEmpty else {
            return nil
        }

        return prefix.lowercased()
    }

    /// Checks whether a domain regex starts with `^`.
    private static func regexDomainIsHostAnchored(_ domain: String) -> Bool {
        guard var inner = SimpleRegex.extractRegex(domain) else {
            return false
        }
        inner = SimpleRegex.unescapeDomainRegex(inner)
        return inner.utf8.first == Chars.CARET
    }

    /// Checks whether a frame-url regex pattern matches the given domain.
    private static func frameUrlPatternMatchesDomain(
        regex: NSRegularExpression?,
        domain: String
    ) -> Bool {
        guard let regex else {
            return false
        }

        let candidate = "https://\(domain.lowercased())/"
        let range = NSRange(location: 0, length: candidate.utf16.count)
        guard let match = regex.firstMatch(in: candidate, options: [], range: range) else {
            return false
        }

        return match.range == range
    }

    /// Removes the leading wildcard prepended to domains in Safari triggers.
    private static func stripWildcardPrefix(_ domain: String) -> String {
        if domain.utf8.first == UInt8(ascii: "*") {
            return String(domain.dropFirst())
        }
        return domain
    }

    private static func createWideRule(wideSelectors: [String]) -> BlockerEntry {
        return BlockerEntry(
            trigger: BlockerEntry.Trigger(urlFilter: BlockerEntryFactory.URL_FILTER_COSMETIC_RULES),
            action: BlockerEntry.Action(
                type: "css-display-none",
                selector: wideSelectors.joined(separator: ", ")
            )
        )
    }

    /// Tries to compress CSS rules by combining generic rules into a single rule.
    ///
    /// The explanation below uses AdGuard rules syntax, but it still explains the idea well enough.
    ///
    /// For generic rules without domain limitations they're united into a single rule, i.e.
    /// ```
    /// ###banner
    /// ###ad
    /// ```
    ///
    /// Will be united into a single rule: `###banner,#ad`.
    ///
    /// Domain sensitive rules are compacted using the same approach:
    ///
    /// ```
    /// example.org###banner
    /// example.org###ad
    /// ```
    ///
    /// Becomes `example.org###banner,#ad`
    ///
    /// - Parameters:
    ///   - cssBlocking: A list of `css-display-none` content blocking rules that need to be converted.
    /// - Returns: an object with cosmetic rules split into three arrays (wide/generic/domain-sensitive)
    static func compactCssRules(cssBlocking: [BlockerEntry]) -> CompactCssRulesData {
        var cssBlockingWide: [BlockerEntry] = []
        var cssBlockingDomainSensitive: [BlockerEntry] = []
        var cssBlockingGenericDomainSensitive: [BlockerEntry] = []

        var wideSelectors: [String] = []

        for entry in cssBlocking {
            if let domains = entry.trigger.ifDomain, !domains.isEmpty {
                if entry.trigger.isGenericRule {
                    cssBlockingGenericDomainSensitive.append(entry)
                } else {
                    cssBlockingDomainSensitive.append(entry)
                }
            } else if let frameUrls = entry.trigger.ifFrameUrl, !frameUrls.isEmpty {
                if entry.trigger.isGenericRule {
                    cssBlockingGenericDomainSensitive.append(entry)
                } else {
                    cssBlockingDomainSensitive.append(entry)
                }
            } else if let domains = entry.trigger.unlessDomain, !domains.isEmpty {
                cssBlockingGenericDomainSensitive.append(entry)
            } else if let frameUrls = entry.trigger.unlessFrameUrl, !frameUrls.isEmpty {
                cssBlockingGenericDomainSensitive.append(entry)
            } else if let selector = entry.action.selector,
                entry.trigger.urlFilter == BlockerEntryFactory.URL_FILTER_COSMETIC_RULES
            {
                wideSelectors.append(selector)
                if wideSelectors.count >= MAX_SELECTORS_PER_RULE {
                    cssBlockingWide.append(createWideRule(wideSelectors: wideSelectors))
                    wideSelectors = []
                }
            } else {
                cssBlockingWide.append(entry)
            }
        }

        if !wideSelectors.isEmpty {
            cssBlockingWide.append(createWideRule(wideSelectors: wideSelectors))
        }

        // Now try to also compact domain-sensitive rules
        cssBlockingDomainSensitive = Compiler.compactDomainCssRules(
            entries: cssBlockingDomainSensitive
        )
        cssBlockingGenericDomainSensitive = Compiler.compactDomainCssRules(
            entries: cssBlockingGenericDomainSensitive
        )

        return CompactCssRulesData(
            cssBlockingWide: cssBlockingWide,
            cssBlockingDomainSensitive: cssBlockingDomainSensitive,
            cssBlockingGenericDomainSensitive: cssBlockingGenericDomainSensitive
        )
    }

    /// Compacts cosmetic rules for the same domain to one entry.
    ///
    /// For instance, if there're rules like these:
    /// ```
    /// example.org##.banner
    /// example.org##.otherbanner
    /// ```
    ///
    /// They will be essentially compacted to `example.org##.banner,.otherbanner`
    ///
    /// - Parameters:
    ///   - entries: Rules to compact.
    /// - Returns: the new compacted list of rules.
    static func compactDomainCssRules(entries: [BlockerEntry]) -> [BlockerEntry] {
        var result: [BlockerEntry] = []
        var domainsDictionary: [String: [BlockerEntry]] = [:]

        for entry in entries {
            let urlFilter = entry.trigger.urlFilter
            let ifDomain = entry.trigger.ifDomain
            let unlessDomain = entry.trigger.unlessDomain

            if let domains = ifDomain, domains.count == 1,
                urlFilter == BlockerEntryFactory.URL_FILTER_ANY_URL,
                unlessDomain?.isEmpty ?? true
            {
                let domain = domains[0]

                var current = domainsDictionary[domain] ?? []
                current.append(entry)
                domainsDictionary[domain] = current
            } else {
                // This entry cannot be compressed.
                result.append(entry)
            }
        }

        for domain in domainsDictionary.keys {
            guard let domainEntries = domainsDictionary[domain] else {
                continue
            }

            if domainEntries.count <= 1 {
                result.append(contentsOf: domainEntries)
                continue
            }

            let compactEntries = Compiler.createDomainWideEntries(
                domain: domain,
                domainEntries: domainEntries
            )
            result.append(contentsOf: compactEntries)
        }

        return result
    }

    /// Takes several rules that are limited to the same domain and compacts them
    /// by uniting these rules into a single entry.
    private static func createDomainWideEntries(
        domain: String,
        domainEntries: [BlockerEntry]
    ) -> [BlockerEntry] {
        var result: [BlockerEntry] = []

        var trigger = BlockerEntry.Trigger(ifDomain: [domain], urlFilter: ".*")
        trigger.isGenericRule = domainEntries.first?.trigger.isGenericRule ?? false
        trigger.isMixedDomainsRule =
            domainEntries.first?.trigger.isMixedDomainsRule ?? false

        let chunked = domainEntries.chunked(into: MAX_SELECTORS_PER_RULE)
        for chunk in chunked {
            var selectors: [String] = []
            for entry in chunk {
                if let selector = entry.action.selector {
                    selectors.append(selector)
                }
            }

            let wideRuleEntry = BlockerEntry(
                trigger: trigger,
                action: BlockerEntry.Action(
                    type: "css-display-none",
                    selector: selectors.joined(separator: ", ")
                )
            )

            result.append(wideRuleEntry)
        }

        return result
    }

    /// Represents the result of compacting `css-display-none` rules.
    struct CompactCssRulesData {
        var cssBlockingWide: [BlockerEntry]
        var cssBlockingDomainSensitive: [BlockerEntry]
        var cssBlockingGenericDomainSensitive: [BlockerEntry]
    }
}
