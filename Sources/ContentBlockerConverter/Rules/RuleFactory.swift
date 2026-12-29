import Foundation

/// RuleFactory is responsible for parsing AdGuard rules.
public enum RuleFactory {
    /// Creates AdGuard rules from the specified lines.
    ///
    /// `$badfilter` rules are interpreted when creating rules, the rules that are negated
    /// will be filtered out.
    ///
    /// It also applies cosmetic exceptions, i.e. rules like `#@#.banner` by modifying the
    /// corresponding rules permitted/restricted domains.
    public static func createRules(
        lines: [String],
        for version: SafariVersion,
        errorsCounter: ErrorsCounter? = nil
    ) -> [Rule] {
        var result: [Rule] = []

        for line in lines {
            var ruleLine = line
            if !ruleLine.isContiguousUTF8 {
                // This is of UTMOST importance for the conversion performance.
                // Converter heavily relies on the UTF-8 view when parsing the rules
                // and without having contigious UTF-8 any operation is painfully
                // slow.
                ruleLine.makeContiguousUTF8()
            }

            ruleLine = ruleLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if ruleLine.isEmpty || RuleFactory.isComment(ruleText: ruleLine) {
                continue
            }

            let convertedLines = RuleConverter.convertRule(ruleText: ruleLine)
            for convertedLine in convertedLines where convertedLine != nil {
                do {
                    if let convertedText = convertedLine,
                        let rule = try RuleFactory.createRule(ruleText: convertedText, for: version)
                    {
                        result.append(rule)
                    }
                } catch {
                    errorsCounter?.add()
                }
            }
        }

        return result
    }

    /// This function filters out rules that are disabled `$badfilter` and modifies domain restrictions
    /// using cosmetic exceptions. The first step is to find all `$badfilter` and cosmetic exceptions,
    /// and the second step is to filter out disabled rules.
    ///
    /// Depending on the Safari version the behavior may be different. For older Safari version we do not
    /// support mixing permitted and restricted domains so `#@#` (cosmetic exceptions) support is limited.
    /// For newer versions we support it for almost all cosmetic rules save for those with `$path` modifier.
    ///
    /// ## Examples
    ///
    /// ### $badfilter
    ///
    /// Rule `||example.org^` will be filtered out by `||example.org^$third-party,badfilter`.
    ///
    /// ### Cosmetic exceptions
    ///
    /// Rule `##.banner` will be changed by `example.org#@#.banner` and the final form will
    /// be `~example.org##.banner`.
    ///
    /// - Parameters:
    ///   - rules: source AdGuard rules that needs to be filtered.
    ///   - version: Safari version for which we perform
    public static func filterOutExceptions(from rules: [Rule], version: SafariVersion) -> [Rule] {
        var networkRules: [NetworkRule] = []
        var cosmeticRules: [CosmeticRule] = []

        var badfilterRules: [String: [NetworkRule]] = [:]
        var cosmeticExceptions: [String: [CosmeticRule]] = [:]
        var scriptletExceptions = ScriptletExceptionIndex()
        var exceptionOrder = 0

        var result: [Rule] = []

        for rule in rules {
            if let networkRule = rule as? NetworkRule {
                if networkRule.isBadfilter {
                    badfilterRules[networkRule.urlRuleText, default: []].append(networkRule)
                } else {
                    networkRules.append(networkRule)
                }
            } else if let cosmeticRule = rule as? CosmeticRule {
                if cosmeticRule.isWhiteList {
                    if cosmeticRule.isScriptlet {
                        scriptletExceptions.add(
                            rule: cosmeticRule,
                            order: exceptionOrder
                        )
                    } else {
                        cosmeticExceptions[cosmeticRule.content, default: []].append(
                            cosmeticRule
                        )
                    }
                    exceptionOrder += 1
                } else {
                    cosmeticRules.append(cosmeticRule)
                }
            }
        }

        result += RuleFactory.applyBadFilterExceptions(
            rules: networkRules,
            badfilterRules: badfilterRules
        )
        result += RuleFactory.applyCosmeticExceptions(
            rules: cosmeticRules,
            cosmeticExceptions: cosmeticExceptions,
            scriptletExceptions: scriptletExceptions,
            version: version
        )

        return result
    }

    /// Creates an AdGuard rule from the rule text.
    public static func createRule(ruleText: String, for version: SafariVersion) throws -> Rule? {
        do {
            if ruleText.isEmpty || RuleFactory.isComment(ruleText: ruleText) {
                return nil
            }

            if ruleText.utf8.count < 3 {
                throw SyntaxError.invalidRule(message: "The rule is too short")
            }

            if RuleFactory.isCosmetic(ruleText: ruleText) {
                return try CosmeticRule(ruleText: ruleText, for: version)
            }

            return try NetworkRule(ruleText: ruleText, for: version)
        } catch {
            Logger.log(
                "(RuleFactory) - Unexpected error: \(error) while creating rule from: \(String(describing: ruleText))"
            )
            throw error
        }
    }

    /// Filters out rules that are negated by `$badfilter` rules.
    private static func applyBadFilterExceptions(
        rules: [NetworkRule],
        badfilterRules: [String: [NetworkRule]]
    ) -> [Rule] {
        var result: [Rule] = []
        for rule in rules {
            let negatingRule = badfilterRules[rule.urlRuleText]?.first {
                $0.negatesBadfilter(specifiedRule: rule)
            }
            if negatingRule == nil {
                result.append(rule)
            }
        }

        return result
    }

    /// Applies cosmetic exception rules by modifying the cosmetic rule's permitted and restricted domains.
    private static func applyCosmeticExceptions(
        rules: [CosmeticRule],
        cosmeticExceptions: [String: [CosmeticRule]],
        scriptletExceptions: ScriptletExceptionIndex,
        version: SafariVersion
    ) -> [Rule] {
        var result: [Rule] = []

        for rule in rules {
            let exceptionRules: [CosmeticRule]?
            if rule.isScriptlet {
                exceptionRules = scriptletExceptions.matchingExceptions(for: rule)
            } else {
                exceptionRules = cosmeticExceptions[rule.content]
            }

            guard let exceptionRules, !exceptionRules.isEmpty else {
                result.append(rule)
                continue
            }

            result.append(
                contentsOf: applyCosmeticExceptions(
                    rule: rule,
                    exceptionRules: exceptionRules,
                    version: version
                )
            )
        }

        return result
    }

    /// Applies cosmetic exception rules to a cosmetic rule by modifying its permitted/restricted domains.
    ///
    /// Depending on Safari version it either supports mixing permitted/restricted domains or not.
    ///
    /// ## Examples
    ///
    /// For example, if we have two rules like this:
    ///
    /// ```
    /// example.org#@#.banner
    /// ##.banner
    /// ```
    ///
    /// They will be transformed to a single rule equivalent to `~example.org##.banner`.
    ///
    /// ## Edge cases
    ///
    /// There're some edge cases where the rule is completely redundant.
    ///
    /// ## Edge case #1: negate all domains
    ///
    /// This rule disables `##.banner` on all domains
    ///
    /// ```
    /// #@#.banner
    /// ```
    ///
    /// ## Edge case #2: all domains in the rule are negated
    ///
    /// In this case the final rule has no permitted domains, i.e. it's redundant and can be skipped.
    ///
    /// ```
    /// example.org,example.com##.banner
    /// example.org#@#.banner
    /// example.com#@#.banner
    /// ```
    ///
    /// - Parameters:
    ///    - rule: Rule to modify
    ///    - exceptionRules: Cosmetic exception rules to apply
    ///    - version: Safari version
    /// - Returns: Modified rules. May be empty or contain multiple rules when
    ///   mixed permitted/restricted exception domains produce carve-outs.
    private static func applyCosmeticExceptions(
        rule: CosmeticRule,
        exceptionRules: [CosmeticRule],
        version: SafariVersion
    ) -> [CosmeticRule] {
        var currentRules: [CosmeticRule]

        if exceptionRules.count == 1 {
            currentRules = applyCosmeticException(
                rule: rule,
                exceptionRule: exceptionRules[0],
                version: version
            )
        } else {
            currentRules = [rule]

            for exceptionRule in exceptionRules {
                var nextRules: [CosmeticRule] = []
                for currentRule in currentRules {
                    nextRules += applyCosmeticException(
                        rule: currentRule,
                        exceptionRule: exceptionRule,
                        version: version
                    )
                }

                currentRules = nextRules
                if currentRules.isEmpty {
                    break
                }
            }
        }

        var result: [CosmeticRule] = []
        result.reserveCapacity(currentRules.count)
        for currentRule in currentRules
        where normalizeRuleDomains(currentRule, version: version) {
            result.append(currentRule)
        }
        return result
    }

    /// Applies a single cosmetic exception rule to the cosmetic rule.
    ///
    /// - Returns: Rules that remain after applying the exception. May be empty
    ///   when the rule is completely disabled, or contain additional rules when
    ///   a mixed permitted/restricted exception creates carve-outs.
    private static func applyCosmeticException(
        rule: CosmeticRule,
        exceptionRule: CosmeticRule,
        version: SafariVersion
    ) -> [CosmeticRule] {
        let exceptionPermitted = exceptionRule.permittedDomains
        let exceptionRestricted = exceptionRule.restrictedDomains

        if exceptionPermitted.isEmpty && exceptionRestricted.isEmpty {
            // Completely disables the rule on all domains
            // I.e. `#@#.banner`
            return []
        }

        if exceptionPermitted.isEmpty {
            // The exception works everywhere except the restricted domains,
            // i.e. `~example.org#@#.banner`. Keep the rule only on the domains
            // where the exception is not applied.
            return restrictRuleToDomains(
                rule: rule,
                domains: exceptionRestricted,
                version: version
            ) ? [rule] : []
        }

        if rule.permittedDomains.isEmpty {
            return applyExceptionToGenericRule(
                rule: rule,
                exceptionPermitted: exceptionPermitted,
                exceptionRestricted: exceptionRestricted,
                version: version
            )
        }

        return applyExceptionToDomainRule(
            rule: rule,
            exceptionPermitted: exceptionPermitted,
            exceptionRestricted: exceptionRestricted,
            version: version
        )
    }

    /// Restricts a cosmetic rule to the specified domains.
    ///
    /// - Returns: `false` if the rule has no remaining domains.
    private static func restrictRuleToDomains(
        rule: CosmeticRule,
        domains: [String],
        version: SafariVersion
    ) -> Bool {
        if rule.permittedDomains.isEmpty {
            rule.permittedDomains = pruneCovered(deduplicated(domains))
            return normalizeRuleDomains(rule, version: version)
        }

        var newPermittedDomains = UniqueDomains()
        for ruleDomain in rule.permittedDomains {
            for domain in domains {
                if let intersection = domainIntersection(ruleDomain, domain) {
                    newPermittedDomains.append(intersection)
                }
            }
        }

        guard !newPermittedDomains.values.isEmpty else {
            return false
        }
        rule.permittedDomains = pruneCovered(newPermittedDomains.values)
        return normalizeRuleDomains(rule, version: version)
    }

    /// Applies an exception rule to a generic cosmetic rule.
    private static func applyExceptionToGenericRule(
        rule: CosmeticRule,
        exceptionPermitted: [String],
        exceptionRestricted: [String],
        version: SafariVersion
    ) -> [CosmeticRule] {
        var domainsToRestrict = UniqueDomains()
        var carveouts = UniqueDomains()

        for domain in exceptionPermitted {
            if isCovered(domain, by: exceptionRestricted) {
                // The exception is not applied on this domain.
                continue
            }

            domainsToRestrict.append(domain)

            for restrictedDomain in exceptionRestricted {
                if let intersection = domainIntersection(domain, restrictedDomain) {
                    carveouts.append(intersection)
                }
            }
        }

        if domainsToRestrict.values.isEmpty {
            return [rule]
        }

        if carveouts.values.isEmpty {
            rule.restrictedDomains = mergeUnique(
                rule.restrictedDomains,
                pruneCovered(domainsToRestrict.values)
            )
            return [rule]
        }

        let carveoutRule = CosmeticRule(copying: rule)

        rule.restrictedDomains = mergeUnique(
            rule.restrictedDomains,
            domainsToRestrict.values
        )
        carveoutRule.permittedDomains = pruneCovered(deduplicated(carveouts.values))

        var result: [CosmeticRule] = []
        if normalizeRuleDomains(rule, version: version) {
            result.append(rule)
        }
        if normalizeRuleDomains(carveoutRule, version: version) {
            result.append(carveoutRule)
        }
        return result
    }

    /// Applies an exception rule to a cosmetic rule with permitted domains.
    private static func applyExceptionToDomainRule(
        rule: CosmeticRule,
        exceptionPermitted: [String],
        exceptionRestricted: [String],
        version: SafariVersion
    ) -> [CosmeticRule] {
        // Fast path for rules with multiple domains: if the exception domains
        // do not intersect any of the rule domains, the exception has no effect
        // and we can skip rebuilding the permitted domains array.
        if rule.permittedDomains.count > 1 {
            let hasOverlap = rule.permittedDomains.contains { ruleDomain in
                exceptionPermitted.contains {
                    domainIntersection(ruleDomain, $0) != nil
                }
                    || exceptionRestricted.contains {
                        domainIntersection(ruleDomain, $0) != nil
                    }
            }
            guard hasOverlap else {
                return [rule]
            }
        }

        var newPermittedDomains = UniqueDomains()
        var domainsToRestrict = UniqueDomains()
        var carveouts = UniqueDomains()

        for ruleDomain in rule.permittedDomains {
            if isCovered(ruleDomain, by: exceptionRestricted) {
                // The exception is not applied on this rule domain.
                newPermittedDomains.append(ruleDomain)
            } else if isCovered(ruleDomain, by: exceptionPermitted) {
                // The rule domain is fully covered by the exception.
                // Keep only the parts excluded by the restricted domains.
                for restrictedDomain in exceptionRestricted {
                    if let intersection = domainIntersection(
                        ruleDomain,
                        restrictedDomain
                    ) {
                        newPermittedDomains.append(intersection)
                    }
                }
            } else {
                newPermittedDomains.append(ruleDomain)

                // When permitted and restricted domains can be mixed, add the
                // exception domain as a restriction and emit a carve-out for
                // the part where the exception is negated.
                guard canMixPermittedAndRestrictedDomains(rule, version: version) else {
                    continue
                }

                for exceptionDomain in exceptionPermitted {
                    guard
                        let narrowedException = domainIntersection(
                            exceptionDomain,
                            ruleDomain
                        ),
                        !isCovered(narrowedException, by: exceptionRestricted)
                    else {
                        continue
                    }

                    domainsToRestrict.append(narrowedException)

                    for restrictedDomain in exceptionRestricted {
                        if let intersection = domainIntersection(
                            narrowedException,
                            restrictedDomain
                        ) {
                            carveouts.append(intersection)
                        }
                    }
                }
            }
        }

        if carveouts.values.isEmpty {
            guard !newPermittedDomains.values.isEmpty else {
                return []
            }
            rule.permittedDomains = newPermittedDomains.values
            rule.restrictedDomains = mergeUnique(
                rule.restrictedDomains,
                domainsToRestrict.values
            )
            return normalizeRuleDomains(rule, version: version) ? [rule] : []
        }

        let carveoutRule = CosmeticRule(copying: rule)

        rule.permittedDomains = newPermittedDomains.values
        rule.restrictedDomains = mergeUnique(
            rule.restrictedDomains,
            domainsToRestrict.values
        )
        carveoutRule.permittedDomains = pruneCovered(deduplicated(carveouts.values))

        var result: [CosmeticRule] = []
        if normalizeRuleDomains(rule, version: version) {
            result.append(rule)
        }
        if normalizeRuleDomains(carveoutRule, version: version) {
            result.append(carveoutRule)
        }
        return result
    }

    /// Returns true if the rule can have both permitted and restricted domains.
    ///
    /// Advanced rules are evaluated by `FilterEngine` which supports mixed
    /// domains on any Safari version. Plain element hiding rules are converted
    /// to content blocking rules and can only be mixed on Safari 16.4+ and
    /// without a `$path` modifier.
    private static func canMixPermittedAndRestrictedDomains(
        _ rule: CosmeticRule,
        version: SafariVersion
    ) -> Bool {
        if rule.isScript || rule.isExtendedCss || rule.isInjectCss {
            return true
        }
        return version.isSafari16_4orGreater() && rule.pathModifier == nil
    }

    /// Removes redundant and conflicting domains from a rule.
    ///
    /// - Returns: `false` if the rule had permitted domains and all of them
    ///   were removed by the restricted domains.
    private static func normalizeRuleDomains(
        _ rule: CosmeticRule,
        version: SafariVersion
    ) -> Bool {
        if rule.restrictedDomains.isEmpty {
            return true
        }

        let hadPermittedDomains = !rule.permittedDomains.isEmpty
        var permitted = deduplicated(rule.permittedDomains)
        var restricted = pruneCovered(rule.restrictedDomains)

        if !permitted.isEmpty {
            permitted.removeAll { permittedDomain in
                restricted.contains { restrictedDomain in
                    covers(restrictedDomain, permittedDomain)
                }
            }
            guard !permitted.isEmpty else {
                return false
            }

            restricted.removeAll { restrictedDomain in
                !permitted.contains { permittedDomain in
                    domainIntersection(restrictedDomain, permittedDomain) != nil
                }
            }

            if !restricted.isEmpty
                && !canMixPermittedAndRestrictedDomains(rule, version: version)
            {
                restricted = []
            }
        } else if hadPermittedDomains {
            return false
        }

        rule.permittedDomains = permitted
        rule.restrictedDomains = restricted
        return true
    }

    /// Removes domains that are already covered by another domain in the list.
    private static func pruneCovered(_ domains: [String]) -> [String] {
        let unique = deduplicated(domains)
        guard unique.count > 1 else {
            return unique
        }

        let domainSet = Set(unique)
        let hasWildcardDomains = unique.contains { $0.hasSuffix(".*") }

        return unique.filter { domain in
            if domain.hasSuffix(".*") {
                let prefix = String(domain.dropLast(2))
                return !hasCoveringWildcardAncestor(prefix: prefix, in: domainSet)
            }

            if hasWildcardDomains,
                let suffix = DomainUtils.publicSuffix(of: domain),
                !suffix.isEmpty
            {
                let suffixWithDot = "." + suffix
                if domain.hasSuffix(suffixWithDot) {
                    let remainder = String(domain.dropLast(suffixWithDot.count))
                    let labels = remainder.split(separator: ".")
                    for index in 0..<labels.count {
                        let prefix = labels[index...].joined(separator: ".")
                        if domainSet.contains(prefix + ".*") {
                            return false
                        }
                    }
                }
            }

            var remaining = domain[...]
            while let dotIndex = remaining.firstIndex(of: ".") {
                remaining = remaining[remaining.index(after: dotIndex)...]
                if domainSet.contains(String(remaining)) {
                    return false
                }
            }

            return true
        }
    }

    /// Returns true if any parent of the wildcard prefix is in the set.
    private static func hasCoveringWildcardAncestor(
        prefix: String,
        in domainSet: Set<String>
    ) -> Bool {
        var remaining = prefix[...]
        while let dotIndex = remaining.firstIndex(of: ".") {
            remaining = remaining[remaining.index(after: dotIndex)...]
            if domainSet.contains(remaining + ".*") {
                return true
            }
        }
        return false
    }

    /// Returns true if every host matched by `target` is also matched by
    /// `cover`. Supports TLD wildcard domains (`domain.*`).
    private static func covers(_ cover: String, _ target: String) -> Bool {
        if target.hasSuffix(".*") {
            guard cover.hasSuffix(".*") else {
                return false
            }
            let coverPrefix = String(cover.dropLast(2))
            let targetPrefix = String(target.dropLast(2))
            guard !coverPrefix.isEmpty, !targetPrefix.isEmpty else {
                return false
            }
            return DomainUtils.isDomainOrSubdomain(
                candidate: targetPrefix,
                domain: coverPrefix
            )
        }

        return DomainUtils.isDomainOrSubdomain(candidate: target, domain: cover)
    }

    /// Returns true if the domain is equal to or covered by any of the
    /// provided domains.
    private static func isCovered(_ domain: String, by domains: [String]) -> Bool {
        return domains.contains { covers($0, domain) }
    }

    /// Returns the narrowest domain if the two domains intersect.
    ///
    /// Supports TLD wildcard domains (`domain.*`). For example, the
    /// intersection of `google.com` and `sub.google.*` is `sub.google.com`,
    /// while the intersection of `google.*` and `sub.google.*` is
    /// `sub.google.*`.
    private static func domainIntersection(_ lhs: String, _ rhs: String) -> String? {
        let lhsIsWildcard = lhs.hasSuffix(".*")
        let rhsIsWildcard = rhs.hasSuffix(".*")

        if lhsIsWildcard && rhsIsWildcard {
            let lhsPrefix = String(lhs.dropLast(2))
            let rhsPrefix = String(rhs.dropLast(2))
            guard !lhsPrefix.isEmpty, !rhsPrefix.isEmpty,
                let prefix = concreteDomainIntersection(lhsPrefix, rhsPrefix)
            else {
                return nil
            }
            return prefix + ".*"
        }

        if !lhsIsWildcard && !rhsIsWildcard {
            return concreteDomainIntersection(lhs, rhs)
        }

        let concrete = lhsIsWildcard ? rhs : lhs
        let wildcard = lhsIsWildcard ? lhs : rhs
        let wildcardPrefix = String(wildcard.dropLast(2))
        guard !wildcardPrefix.isEmpty,
            let suffix = DomainUtils.publicSuffix(of: concrete),
            !suffix.isEmpty
        else {
            return nil
        }

        let concreteWildcard = wildcardPrefix + "." + suffix
        return concreteDomainIntersection(concrete, concreteWildcard)
    }

    /// Returns the narrowest domain if one concrete domain is a subdomain of
    /// another.
    private static func concreteDomainIntersection(_ lhs: String, _ rhs: String) -> String? {
        if DomainUtils.isDomainOrSubdomain(candidate: lhs, domain: rhs) {
            return lhs
        }
        if DomainUtils.isDomainOrSubdomain(candidate: rhs, domain: lhs) {
            return rhs
        }
        return nil
    }

    /// Accumulates unique domains while preserving insertion order.
    private struct UniqueDomains {
        private(set) var values: [String] = []
        private var seen: Set<String> = []

        mutating func append(_ domain: String) {
            if seen.insert(domain).inserted {
                values.append(domain)
            }
        }
    }

    /// Appends domains that are not already present, preserving order.
    private static func mergeUnique(
        _ existing: [String],
        _ additions: [String]
    ) -> [String] {
        if additions.isEmpty {
            return existing
        }
        if existing.isEmpty {
            return deduplicated(additions)
        }
        return deduplicated(existing + additions)
    }

    /// Returns the array with duplicate domains removed while preserving order.
    private static func deduplicated(_ domains: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        result.reserveCapacity(domains.count)
        for domain in domains where seen.insert(domain).inserted {
            result.append(domain)
        }
        return result
    }

    /// Checks if the rule is a cosmetic (CSS/JS) or not.
    private static func isCosmetic(ruleText: String) -> Bool {
        let markerInfo = CosmeticRuleMarker.findCosmeticRuleMarker(ruleText: ruleText)
        return markerInfo.index != -1
    }

    /// Checks if the rule is a comment.
    ///
    /// There are two types of comments:
    /// A line starts with '!'
    /// A line starts with '# '
    private static func isComment(ruleText: String) -> Bool {
        switch ruleText.utf8.first {
        case Chars.EXCLAMATION:
            return true
        case Chars.HASH:
            if ruleText.utf8.count == 1 {
                return true
            }
            let nextChar = ruleText.utf8[ruleText.utf8.index(after: ruleText.utf8.startIndex)]
            if nextChar == Chars.WHITESPACE {
                return true
            }

            return false
        default:
            return false
        }
    }

    /// Scriptlet exception rule with its original position.
    private struct IndexedException {
        let order: Int
        let rule: CosmeticRule
    }

    /// Index of scriptlet exception rules.
    ///
    /// Exceptions are grouped by how they should be matched:
    /// - `//scriptlet()` matches all scriptlets;
    /// - `//scriptlet('name')` matches scriptlets with the specified name;
    /// - `//scriptlet('name', 'arg')` matches exact name and arguments;
    /// - malformed rules fall back to exact content matching.
    private struct ScriptletExceptionIndex {
        private var matchingAll: [IndexedException] = []
        private var byName: [String: [IndexedException]] = [:]
        private var bySignature: [String: [String: [IndexedException]]] = [:]
        private var byContent: [String: [IndexedException]] = [:]

        mutating func add(rule: CosmeticRule, order: Int) {
            let indexed = IndexedException(order: order, rule: rule)

            if ScriptletParser.hasEmptyArguments(cosmeticRuleContent: rule.content) {
                matchingAll.append(indexed)
                return
            }

            if let parsed = try? ScriptletParser.parse(
                cosmeticRuleContent: rule.content
            ) {
                if parsed.args.isEmpty {
                    byName[parsed.name, default: []].append(indexed)
                } else {
                    let signature = Self.argumentsSignature(args: parsed.args)
                    bySignature[parsed.name, default: [:]][signature, default: []]
                        .append(indexed)
                }
                return
            }

            byContent[rule.content, default: []].append(indexed)
        }

        func matchingExceptions(for rule: CosmeticRule) -> [CosmeticRule] {
            var matches = matchingAll

            if !byName.isEmpty || !bySignature.isEmpty {
                if let parsed = try? ScriptletParser.parse(
                    cosmeticRuleContent: rule.content
                ) {
                    matches += byName[parsed.name] ?? []

                    if let signatures = bySignature[parsed.name] {
                        let signature = Self.argumentsSignature(args: parsed.args)
                        matches += signatures[signature] ?? []
                    }
                }
            }

            matches += byContent[rule.content] ?? []

            guard matches.count > 1 else {
                return matches.first.map { [$0.rule] } ?? []
            }

            return matches.sorted { $0.order < $1.order }.map(\.rule)
        }

        private static func argumentsSignature(args: [String]) -> String {
            var key = ""
            for arg in args {
                key += "\(arg.utf8.count):\(arg)|"
            }
            return key
        }
    }
}
