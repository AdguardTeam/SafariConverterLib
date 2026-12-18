import Foundation

/// Groups filter rules by their content blocker affinity.
///
/// `AffinityRulesGrouper` parses `!#safari_cb_affinity(...)` directives
/// embedded in filter rule lists and redistributes rules accordingly.
///
/// ## Affinity directive format
///
/// ```
/// !#safari_cb_affinity(general,privacy)
/// @@||example.com/js/ad.js
/// @@||example.org/tracker.js
/// !#safari_cb_affinity
/// ```
///
/// The rules between the opening and closing directives are assigned to the
/// content blockers listed in the opening directive (`general` and `privacy`
/// in the example above). Opening directives push onto a stack and closing
/// directives pop from it, so nested blocks temporarily override the affinity
/// and closing an inner block restores the outer affinity. Extra closing
/// directives with an empty stack are no-ops.
///
/// Keywords are compared case-sensitively and whitespace around them is
/// trimmed. The `all` keyword selects every content blocker and wins over
/// other known keywords. If a directive contains any unknown keyword, the
/// whole block is ignored until its matching closing directive, including
/// nested blocks inside it; advanced directives inside an ignored block are
/// consumed without changing state. An empty or malformed opening directive
/// sets no affinity, so rules fall back to the batch default type.
///
/// ## Advanced directive format
///
/// ```
/// !#safari_advanced
/// example.org#%#//scriptlet('some-scriptlet')
/// !#safari_advanced
///
/// !#safari_advanced(false)
/// @@||example.org^
/// !#safari_advanced
/// ```
///
/// A bare `!#safari_advanced` opens a block with status `true` when no
/// advanced block is active and closes the active block otherwise. Explicit
/// `!#safari_advanced(true)` and `!#safari_advanced(false)` set the active
/// status, opening or overriding it. Status values are compared
/// case-sensitively and whitespace is trimmed. An invalid status ignores the
/// whole advanced block until its matching closing directive. Advanced state
/// uses a single value and is independent from the affinity stack: opening or
/// closing either directive does not reset the other.
///
/// Rules inside an active advanced block are included only when the active
/// status equals `advancedBlockingEnabled`. When no advanced block is active,
/// rules are included regardless of `advancedBlockingEnabled`. Unknown
/// directive lines such as `!#safari_future` are ignored as comments and do
/// not change state.
///
/// ## Usage
///
/// Callers prepare batches of rules grouped by their *default* content blocker
/// type (determined by the filter group). The grouper redistributes rules
/// within each batch according to any affinity directives found:
///
/// ```swift
/// let result = AffinityRulesGrouper.group(rules: [
///     (.general, generalRules),
///     (.privacy, privacyRules),
/// ])
/// // result[.general] includes:
/// //   - generalRules that have no affinity (default)
/// //   - rules from any batch directed to .general via affinity
/// ```
public enum AffinityRulesGrouper {
    /// Parses affinity directives within rule lists and redistributes rules
    /// to the appropriate content blocker types.
    ///
    /// - Parameter rules: An array of (defaultContentBlockerType, rules) pairs.
    ///   Each pair represents a batch of rules that *by default* belong to
    ///   `defaultContentBlockerType`. Rules inside the batch may override this
    ///   default via `!#safari_cb_affinity(...)` directives. Directive state is
    ///   local to each batch and does not leak into the next batch.
    /// - Parameter advancedBlockingEnabled: Whether Advanced Protection is
    ///   enabled in the host application. Rules inside `!#safari_advanced`
    ///   blocks are included only when their active status equals this value.
    ///   Defaults to `false`.
    ///
    /// - Returns: A dictionary mapping each `ContentBlockerType` to the rules
    ///   assigned to it after affinity redistribution and advanced filtering.
    public static func group(
        rules: [(ContentBlockerType, [String])],
        advancedBlockingEnabled: Bool = false
    ) -> [ContentBlockerType: [String]] {
        var result: [ContentBlockerType: [String]] = [:]

        for contentType in ContentBlockerType.allCases {
            result[contentType] = []
        }

        for (defaultType, lines) in rules {
            processBatch(
                lines: lines,
                defaultType: defaultType,
                advancedBlockingEnabled: advancedBlockingEnabled,
                result: &result
            )
        }

        return result
    }

    /// Wraps a rule string with `!#safari_cb_affinity(...)` directives.
    ///
    /// - Parameters:
    ///   - rule: The rule string to wrap.
    ///   - affinity: The affinity mask. Pass `nil` to return the rule
    ///     unchanged. Pass `[]` (or `.all`) to return the rule wrapped
    ///     with `all` affinity. Other masks produce the corresponding list of
    ///     slot keywords.
    ///
    /// - Returns: The rule wrapped with affinity directives, or the original
    ///   rule unchanged if `affinity` is `nil` or the rule is empty/whitespace.
    public static func rule(_ rule: String, withAffinity affinity: Affinity?) -> String {
        guard let affinity = affinity, !rule.trimmingCharacters(in: .whitespaces).isEmpty else {
            return rule
        }

        let affinityString = buildAffinityDirective(affinity)

        return """
            \(Constants.affinityPrefix)(\(affinityString))
            \(rule)
            \(Constants.affinitySuffix)
            """
    }

    // MARK: - Private

    private enum Constants {
        static let adblockFirstLine = "Adblock Plus"
        static let affinityPrefix = "!#safari_cb_affinity"
        static let affinitySuffix = "!#safari_cb_affinity"
        static let advancedDirective = "!#safari_advanced"
        static let advancedPrefix = "!#safari_advanced("
    }

    private enum AffinityStackEntry {
        case slotMask(Affinity)
        case fallback
        case ignored
    }

    private enum AdvancedDirectiveState {
        case active(Bool)
        case ignored
    }

    /// Mask of all six content blocker slots.
    private static let allSlotsMask = Affinity(rawValue: (1 << 6) - 1)

    /// String-to-Affinity mapping. The `all` keyword maps to the mask of
    /// all content blocker slots.
    private static let stringToAffinity: [String: Affinity] = [
        "general": .general,
        "privacy": .privacy,
        "social": .socialWidgetsAndAnnoyances,
        "other": .other,
        "custom": .custom,
        "security": .security,
        "all": allSlotsMask,
    ]

    private static func processBatch(
        lines: [String],
        defaultType: ContentBlockerType,
        advancedBlockingEnabled: Bool,
        result: inout [ContentBlockerType: [String]]
    ) {
        var affinityStack: [AffinityStackEntry] = []
        var ignoredAffinityDepth = 0
        var advancedState: AdvancedDirectiveState?

        for (index, line) in lines.enumerated() {
            // Skip "Adblock Plus" first line
            if index == 0, line.lowercased().contains(Constants.adblockFirstLine.lowercased()) {
                continue
            }

            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Skip empty lines
            if trimmed.isEmpty {
                continue
            }

            let isIgnored = ignoredAffinityDepth > 0

            // Advanced directive
            if trimmed == Constants.advancedDirective {
                if !isIgnored {
                    if advancedState == nil {
                        advancedState = .active(true)
                    } else {
                        advancedState = nil
                    }
                }
                continue
            }

            if trimmed.hasPrefix(Constants.advancedPrefix) {
                if !isIgnored {
                    advancedState = parseAdvancedState(from: trimmed)
                }
                continue
            }

            // Affinity opening directive
            if trimmed.hasPrefix(Constants.affinityPrefix + "(") {
                let entry = parseAffinityEntry(from: trimmed)
                affinityStack.append(entry)
                if case .ignored = entry {
                    ignoredAffinityDepth += 1
                }
                continue
            }

            // Affinity closing directive
            if trimmed == Constants.affinitySuffix {
                if let removed = affinityStack.popLast(), case .ignored = removed {
                    ignoredAffinityDepth -= 1
                }
                continue
            }

            // Skip comments
            if trimmed.hasPrefix("!") {
                continue
            }

            // Skip rules inside an ignored affinity block
            if isIgnored {
                continue
            }

            // Skip rules gated by the advanced directive
            if let advancedState = advancedState {
                switch advancedState {
                case .ignored:
                    continue
                case .active(let required):
                    if required != advancedBlockingEnabled {
                        continue
                    }
                }
            }

            // Resolve affinity from the top of the stack
            let currentAffinity: Affinity?
            if case .slotMask(let mask)? = affinityStack.last {
                currentAffinity = mask
            } else {
                currentAffinity = nil
            }

            // Distribute the rule
            distributeRule(
                trimmed,
                affinity: currentAffinity,
                defaultType: defaultType,
                result: &result
            )
        }
    }

    private static func parseAffinityEntry(from line: String) -> AffinityStackEntry {
        // +1 for "("
        let prefixCount = Constants.affinityPrefix.count + 1

        guard line.count > prefixCount + 1,
            line.last == ")"
        else {
            return .fallback
        }

        let startIndex = line.index(line.startIndex, offsetBy: prefixCount)
        let endIndex = line.index(before: line.endIndex)

        guard startIndex < endIndex else {
            return .fallback
        }

        let content = String(line[startIndex..<endIndex])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if content.isEmpty {
            return .fallback
        }

        let keywords = content.components(separatedBy: ",")

        var result = Affinity([])
        for keyword in keywords {
            let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let affinity = stringToAffinity[trimmed] else {
                return .ignored
            }
            result.insert(affinity)
        }

        return .slotMask(result)
    }

    private static func parseAdvancedState(from line: String) -> AdvancedDirectiveState {
        guard line.hasPrefix(Constants.advancedPrefix), line.hasSuffix(")") else {
            return .ignored
        }

        let startIndex = line.index(line.startIndex, offsetBy: Constants.advancedPrefix.count)
        let endIndex = line.index(before: line.endIndex)
        guard startIndex < endIndex else {
            return .ignored
        }

        let content = String(line[startIndex..<endIndex])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        switch content {
        case "true":
            return .active(true)
        case "false":
            return .active(false)
        default:
            return .ignored
        }
    }

    private static func distributeRule(
        _ rule: String,
        affinity: Affinity?,
        defaultType: ContentBlockerType,
        result: inout [ContentBlockerType: [String]]
    ) {
        guard let affinity = affinity else {
            // No affinity — use default type
            result[defaultType]?.append(rule)
            return
        }

        // Distribute to matching types
        for type in ContentBlockerType.allCases where affinity.contains(type.affinity) {
            result[type]?.append(rule)
        }
    }

    private static func buildAffinityDirective(_ affinity: Affinity) -> String {
        if affinity.rawValue == 0 {
            return "all"
        }

        var keywords: [String] = []
        if affinity.contains(.general) { keywords.append("general") }
        if affinity.contains(.custom) { keywords.append("custom") }
        if affinity.contains(.other) { keywords.append("other") }
        if affinity.contains(.privacy) { keywords.append("privacy") }
        if affinity.contains(.security) { keywords.append("security") }
        if affinity.contains(.socialWidgetsAndAnnoyances) { keywords.append("social") }

        return keywords.joined(separator: ",")
    }
}

private extension ContentBlockerType {
    /// Maps a ``ContentBlockerType`` case to its corresponding ``Affinity`` bit.
    var affinity: Affinity {
        switch self {
        case .general: return .general
        case .privacy: return .privacy
        case .socialWidgetsAndAnnoyances: return .socialWidgetsAndAnnoyances
        case .other: return .other
        case .custom: return .custom
        case .security: return .security
        }
    }
}
