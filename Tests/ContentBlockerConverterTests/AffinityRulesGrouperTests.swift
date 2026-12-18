import XCTest

@testable import ContentBlockerConverter

final class AffinityRulesGrouperTests: XCTestCase {
    // MARK: - group(rules:)

    func testGroupWithoutAffinity() {
        let generalRules = [
            "||cdn.allsportsflix.best^$third-party",
            "||vurobyde.xyz^$third-party",
            "||adnxs-simple.com^$third-party",
            "||main-ti-hub.com^",
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.general, generalRules)
        ])

        XCTAssertEqual(result[.general]?.count, 4)
        XCTAssertEqual(result[.privacy]?.count, 0)
        XCTAssertEqual(result[.socialWidgetsAndAnnoyances]?.count, 0)
        XCTAssertEqual(result[.other]?.count, 0)
        XCTAssertEqual(result[.custom]?.count, 0)
        XCTAssertEqual(result[.security]?.count, 0)
    }

    func testGroupWithAffinity() {
        let rules = [
            "! Checksum: ZfQYKYYCHnYvVSRxWh6gNw",
            "",
            "ally.sh#@#.adsBox",
            "ondemandkorea.com#@#.afs_ads",
            "!#safari_cb_affinity(general,privacy)",
            "@@||imasdk.googleapis.com/js/sdkloader/ima3.js$domain=ondemandkorea.com",
            "@@||production-static.ondemandkorea.com/images^",
            "@@||openx.net/|$domain=ondemandkorea.com",
            "!#safari_cb_affinity",
            "||vurobyde.xyz^$third-party",
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.general, rules)
        ])

        // 2 rules without affinity + 3 affinity rules + 1 after closing = 6
        XCTAssertEqual(result[.general]?.count, 6)
        // 3 rules with affinity (general, privacy)
        XCTAssertEqual(result[.privacy]?.count, 3)
        // No rules for other types
        XCTAssertEqual(result[.socialWidgetsAndAnnoyances]?.count, 0)
        XCTAssertEqual(result[.other]?.count, 0)
        XCTAssertEqual(result[.custom]?.count, 0)
        XCTAssertEqual(result[.security]?.count, 0)
    }

    func testGroupWithAllKeyword() {
        let rules = [
            "||cdn.allsportsflix.best^$third-party",
            "!#safari_cb_affinity(all)",
            "@@||imasdk.googleapis.com/js/sdkloader/ima3.js",
            "!#safari_cb_affinity",
            "||main-ti-hub.com^",
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.custom, rules)
        ])

        // custom gets: 2 default rules + 1 all-rules affinity = 3
        XCTAssertEqual(result[.custom]?.count, 3, "Type custom should have 3 rules")
        // Other types get only the affinity rule
        for type in ContentBlockerType.allCases where type != .custom {
            XCTAssertEqual(result[type]?.count, 1, "Type \(type) should have 1 rule")
        }
    }

    func testGroupWithMultipleBatches() {
        let generalBatch = [
            "||ad1.com^",
            "!#safari_cb_affinity(privacy)",
            "@@||tracker.com/analytics.js",
            "!#safari_cb_affinity",
        ]

        let privacyBatch = [
            "||tracker.org^"
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.general, generalBatch),
            (.privacy, privacyBatch),
        ])

        // general: "||ad1.com^" (default) + tracker rule redirected
        XCTAssertEqual(result[.general]?.count, 1)
        // privacy: "||tracker.org^" (default) + affinity redirect
        XCTAssertEqual(result[.privacy]?.count, 2)
    }

    func testGroupWithNestedAffinityBlocks() {
        let rules = [
            "||default.com^",
            "!#safari_cb_affinity(general)",
            "||affinity-general.com^",
            "!#safari_cb_affinity(general,privacy)",
            "||affinity-privacy.com^",
            "!#safari_cb_affinity",
            "||after-first-close.com^",
            "!#safari_cb_affinity",
            "||default2.com^",
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.security, rules)
        ])

        XCTAssertEqual(
            result[.security],
            ["||default.com^", "||default2.com^"]
        )
        XCTAssertEqual(
            result[.general],
            [
                "||affinity-general.com^",
                "||affinity-privacy.com^",
                "||after-first-close.com^",
            ]
        )
        XCTAssertEqual(result[.privacy], ["||affinity-privacy.com^"])
        XCTAssertEqual(result[.socialWidgetsAndAnnoyances], [])
        XCTAssertEqual(result[.other], [])
        XCTAssertEqual(result[.custom], [])
    }

    func testGroupWithNestedAffinityBlocksInsideConditionalComments() {
        let rules = [
            "!#if (adguard_ext_safari)",
            "! comment before",
            "!#safari_cb_affinity(general)",
            "||outer-before.com^",
            "! comment inside outer",
            "!#safari_cb_affinity(privacy)",
            "!#if (adguard)",
            "||inner.com^",
            "!#endif",
            "!#safari_cb_affinity",
            "||outer-after.com^",
            "!#safari_cb_affinity",
            "!#endif",
            "||default.com^",
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.security, rules)
        ])

        XCTAssertEqual(
            result[.general],
            ["||outer-before.com^", "||outer-after.com^"]
        )
        XCTAssertEqual(result[.privacy], ["||inner.com^"])
        XCTAssertEqual(result[.security], ["||default.com^"])
        XCTAssertEqual(result[.socialWidgetsAndAnnoyances], [])
        XCTAssertEqual(result[.other], [])
        XCTAssertEqual(result[.custom], [])
    }

    func testGroupWithExtraAffinityClosingDirectives() {
        let rules = [
            "!#safari_cb_affinity",
            "||before.com^",
            "!#safari_cb_affinity(general)",
            "||general-rule.com^",
            "!#safari_cb_affinity",
            "!#safari_cb_affinity",
            "||after.com^",
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.security, rules)
        ])

        XCTAssertEqual(result[.security], ["||before.com^", "||after.com^"])
        XCTAssertEqual(result[.general], ["||general-rule.com^"])
        XCTAssertEqual(result[.privacy], [])
        XCTAssertEqual(result[.socialWidgetsAndAnnoyances], [])
        XCTAssertEqual(result[.other], [])
        XCTAssertEqual(result[.custom], [])
    }

    func testGroupWithNestedIgnoredAffinityBlock() {
        let rules = [
            "!#safari_cb_affinity(general)",
            "||outer-before.com^",
            "!#safari_cb_affinity(unknown)",
            "||ignored-rule.com^",
            "!#safari_cb_affinity(privacy)",
            "||ignored-nested-rule.com^",
            "!#safari_cb_affinity",
            "||ignored-after-nested.com^",
            "!#safari_cb_affinity",
            "||outer-after.com^",
            "!#safari_cb_affinity",
            "||default.com^",
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.security, rules)
        ])

        let ignoredRules = [
            "||ignored-rule.com^",
            "||ignored-nested-rule.com^",
            "||ignored-after-nested.com^",
        ]
        for type in ContentBlockerType.allCases {
            for ignoredRule in ignoredRules {
                XCTAssertFalse(
                    result[type]?.contains(ignoredRule) ?? false,
                    "Type \(type) should not contain \(ignoredRule)"
                )
            }
        }
        XCTAssertEqual(
            result[.general],
            ["||outer-before.com^", "||outer-after.com^"]
        )
        XCTAssertEqual(result[.security], ["||default.com^"])
        XCTAssertEqual(result[.privacy], [])
        XCTAssertEqual(result[.socialWidgetsAndAnnoyances], [])
        XCTAssertEqual(result[.other], [])
        XCTAssertEqual(result[.custom], [])
    }

    func testGroupWithAllAndUnknownKeywordIgnoresBlock() {
        let rules = [
            "!#safari_cb_affinity(all,unknown)",
            "||ignored.com^",
            "!#safari_cb_affinity",
            "||default.com^",
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.privacy, rules)
        ])

        for type in ContentBlockerType.allCases {
            XCTAssertFalse(
                result[type]?.contains("||ignored.com^") ?? false,
                "Type \(type) should not contain the ignored rule"
            )
        }
        XCTAssertEqual(result[.privacy], ["||default.com^"])
        XCTAssertEqual(result[.general], [])
        XCTAssertEqual(result[.socialWidgetsAndAnnoyances], [])
        XCTAssertEqual(result[.other], [])
        XCTAssertEqual(result[.custom], [])
        XCTAssertEqual(result[.security], [])
    }

    func testGroupWithAllKeywordWhitespaceAndOrder() {
        let rules = [
            "!#safari_cb_affinity( general , all )",
            "||all-rule.com^",
            "!#safari_cb_affinity",
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.privacy, rules)
        ])

        for type in ContentBlockerType.allCases {
            XCTAssertEqual(result[type], ["||all-rule.com^"], "Type \(type) should have the rule")
        }
    }

    func testGroupWithMalformedAffinityDirective() {
        let rules = [
            "!#safari_cb_affinity(general",
            "||inside.com^",
            "!#safari_cb_affinity",
            "||after.com^",
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.security, rules)
        ])

        XCTAssertEqual(result[.security], ["||inside.com^", "||after.com^"])
        XCTAssertEqual(result[.general], [])
        XCTAssertEqual(result[.privacy], [])
        XCTAssertEqual(result[.socialWidgetsAndAnnoyances], [])
        XCTAssertEqual(result[.other], [])
        XCTAssertEqual(result[.custom], [])
    }

    func testGroupWithRemovedAdvancedKeywordInAffinityBlock() {
        let rules = [
            "!#safari_cb_affinity(general,advanced)",
            "||ignored.com^",
            "!#safari_cb_affinity",
            "||after.com^",
        ]

        let result = AffinityRulesGrouper.group(
            rules: [(.privacy, rules)],
            advancedBlockingEnabled: true
        )

        for type in ContentBlockerType.allCases {
            XCTAssertFalse(
                result[type]?.contains("||ignored.com^") ?? false,
                "Type \(type) should not contain the ignored rule"
            )
        }
        XCTAssertEqual(result[.privacy], ["||after.com^"])
        XCTAssertEqual(result[.general], [])
        XCTAssertEqual(result[.socialWidgetsAndAnnoyances], [])
        XCTAssertEqual(result[.other], [])
        XCTAssertEqual(result[.custom], [])
        XCTAssertEqual(result[.security], [])
    }

    func testGroupWithUnclosedAffinityBlockDoesNotLeakAcrossBatches() {
        let generalBatch = [
            "!#safari_cb_affinity(privacy)",
            "||first.com^",
        ]
        let securityBatch = [
            "||second.com^"
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.general, generalBatch),
            (.security, securityBatch),
        ])

        XCTAssertEqual(result[.privacy], ["||first.com^"])
        XCTAssertEqual(result[.security], ["||second.com^"])
        XCTAssertEqual(result[.general], [])
        XCTAssertEqual(result[.socialWidgetsAndAnnoyances], [])
        XCTAssertEqual(result[.other], [])
        XCTAssertEqual(result[.custom], [])
    }

    func testGroupSkipsCommentsAndFirstLine() {
        let rules = [
            "[Adblock Plus 2.0]",
            "! This is a comment",
            "||real-rule.com^",
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.general, rules)
        ])

        XCTAssertEqual(result[.general]?.count, 1)
        XCTAssertTrue(result[.general]?.first?.contains("real-rule") ?? false)
    }

    func testGroupWithEmptyAffinityDirective() {
        let rules = [
            "||default1.com^",
            "!#safari_cb_affinity()",
            "||should-be-default.com^",
            "!#safari_cb_affinity",
            "||default2.com^",
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.general, rules)
        ])

        // Empty directive does not set affinity; all rules stay in default
        XCTAssertEqual(result[.general]?.count, 3)
    }

    func testGroupWithUnknownAffinityKeyword() {
        let rules = [
            "||default.com^",
            "!#safari_cb_affinity(unknown,general)",
            "||affinity-rule.com^",
            "!#safari_cb_affinity",
            "||after.com^",
        ]

        let result = AffinityRulesGrouper.group(rules: [
            (.privacy, rules)
        ])

        for type in ContentBlockerType.allCases {
            XCTAssertFalse(
                result[type]?.contains("||affinity-rule.com^") ?? false,
                "Type \(type) should not contain the ignored rule"
            )
        }
        XCTAssertEqual(result[.privacy], ["||default.com^", "||after.com^"])
        XCTAssertEqual(result[.general], [])
        XCTAssertEqual(result[.socialWidgetsAndAnnoyances], [])
        XCTAssertEqual(result[.other], [])
        XCTAssertEqual(result[.custom], [])
        XCTAssertEqual(result[.security], [])
    }

    func testGroupWithEmptyInput() {
        let result = AffinityRulesGrouper.group(rules: [])

        for type in ContentBlockerType.allCases {
            XCTAssertEqual(result[type]?.count, 0)
        }
    }

    // MARK: - group(rules:advancedBlockingEnabled:)

    func testGroupWithSlotAffinityWithAdvancedBlockingEnabled() {
        let rules = [
            "!#safari_cb_affinity(general)",
            "||slot-rule.com^",
            "!#safari_cb_affinity",
        ]

        let result = AffinityRulesGrouper.group(
            rules: [(.privacy, rules)],
            advancedBlockingEnabled: true
        )

        XCTAssertEqual(result[.general], ["||slot-rule.com^"])
        for type in ContentBlockerType.allCases where type != .general {
            XCTAssertEqual(result[type]?.count, 0, "Type \(type) should be empty")
        }
    }

    func testGroupWithAllAndGeneralAffinityDistributesToAllSlots() {
        let rules = [
            "!#safari_cb_affinity(all,general)",
            "||all-rule.com^",
            "!#safari_cb_affinity",
        ]

        let result = AffinityRulesGrouper.group(
            rules: [(.privacy, rules)],
            advancedBlockingEnabled: false
        )
        for type in ContentBlockerType.allCases {
            XCTAssertEqual(result[type], ["||all-rule.com^"], "Type \(type) should have the rule")
        }
    }

    func testGroupWithAllKeywordWithAdvancedBlockingEnabled() {
        let rules = [
            "!#safari_cb_affinity(all)",
            "||all-rule.com^",
            "!#safari_cb_affinity",
        ]

        let result = AffinityRulesGrouper.group(
            rules: [(.custom, rules)],
            advancedBlockingEnabled: true
        )

        for type in ContentBlockerType.allCases {
            XCTAssertEqual(result[type], ["||all-rule.com^"], "Type \(type) should have the rule")
        }
    }

    func testGroupWithoutAffinityWithAdvancedBlockingEnabled() {
        let rules = [
            "||default-rule.com^"
        ]

        let result = AffinityRulesGrouper.group(
            rules: [(.security, rules)],
            advancedBlockingEnabled: true
        )

        XCTAssertEqual(result[.security], ["||default-rule.com^"])
        for type in ContentBlockerType.allCases where type != .security {
            XCTAssertEqual(result[type]?.count, 0, "Type \(type) should be empty")
        }
    }

    // MARK: - Advanced directive

    func testGroupWithAdvancedDirectiveIncludesRulesWhenEnabled() {
        let rules = [
            "||before.com^",
            "!#safari_advanced",
            "||advanced-rule.com^",
            "!#safari_advanced",
            "||after.com^",
        ]

        let result = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: true
        )

        XCTAssertEqual(
            result[.general],
            ["||before.com^", "||advanced-rule.com^", "||after.com^"]
        )
        for type in ContentBlockerType.allCases where type != .general {
            XCTAssertEqual(result[type], [], "Type \(type) should be empty")
        }
    }

    func testGroupWithRuleAfterAdvancedDirectiveWhenDisabled() {
        let rules = [
            "||before.com^",
            "!#safari_advanced",
            "||advanced-rule.com^",
            "!#safari_advanced",
            "||after.com^",
        ]

        let result = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: false
        )

        XCTAssertEqual(result[.general], ["||before.com^", "||after.com^"])
        for type in ContentBlockerType.allCases {
            XCTAssertFalse(
                result[type]?.contains("||advanced-rule.com^") ?? false,
                "Type \(type) should not contain the gated rule"
            )
        }
    }

    func testGroupWithAdvancedDirectiveExplicitTrue() {
        let rules = [
            "!#safari_advanced(true)",
            "||gated.com^",
            "!#safari_advanced",
            "||after.com^",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.privacy, rules)],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(enabledResult[.privacy], ["||gated.com^", "||after.com^"])

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.privacy, rules)],
            advancedBlockingEnabled: false
        )
        XCTAssertEqual(disabledResult[.privacy], ["||after.com^"])
        for type in ContentBlockerType.allCases {
            XCTAssertFalse(
                disabledResult[type]?.contains("||gated.com^") ?? false,
                "Type \(type) should not contain the gated rule"
            )
        }
    }

    func testGroupWithAdvancedDirectiveExplicitFalse() {
        let rules = [
            "!#safari_advanced(true)",
            "||enabled-only.com^",
            "!#safari_advanced(false)",
            "||disabled-only.com^",
            "!#safari_advanced",
            "||after.com^",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(
            enabledResult[.general],
            ["||enabled-only.com^", "||after.com^"]
        )

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: false
        )
        XCTAssertEqual(
            disabledResult[.general],
            ["||disabled-only.com^", "||after.com^"]
        )
    }

    func testGroupWithAdvancedDirectiveUsesDisabledDefaultFlag() {
        let rules = [
            "!#safari_advanced",
            "||gated.com^",
            "!#safari_advanced",
            "!#safari_advanced(false)",
            "||inverse.com^",
            "!#safari_advanced",
        ]

        let result = AffinityRulesGrouper.group(rules: [(.general, rules)])

        XCTAssertEqual(result[.general], ["||inverse.com^"])
    }

    func testGroupWithAdvancedDirectiveBareTogglesOpenAndClose() {
        let rules = [
            "||plain-before.com^",
            "!#safari_advanced",
            "||gated-first.com^",
            "!#safari_advanced",
            "||plain-middle.com^",
            "!#safari_advanced",
            "||gated-second.com^",
            "!#safari_advanced",
            "||plain-after.com^",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(
            enabledResult[.general],
            [
                "||plain-before.com^",
                "||gated-first.com^",
                "||plain-middle.com^",
                "||gated-second.com^",
                "||plain-after.com^",
            ]
        )

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: false
        )
        XCTAssertEqual(
            disabledResult[.general],
            ["||plain-before.com^", "||plain-middle.com^", "||plain-after.com^"]
        )
    }

    func testGroupWithAdvancedDirectiveExplicitStatusOverridesActiveBlock() {
        let rules = [
            "!#safari_advanced(false)",
            "||disabled-only.com^",
            "!#safari_advanced(true)",
            "||enabled-only.com^",
            "!#safari_advanced",
            "||after.com^",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(
            enabledResult[.general],
            ["||enabled-only.com^", "||after.com^"]
        )

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: false
        )
        XCTAssertEqual(
            disabledResult[.general],
            ["||disabled-only.com^", "||after.com^"]
        )
    }

    func testGroupWithAdvancedDirectiveTrimsStatusWhitespace() {
        let rules = [
            "!#safari_advanced( false )",
            "||inverse.com^",
            "!#safari_advanced",
            "!#safari_advanced( true )",
            "||gated.com^",
            "!#safari_advanced",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(enabledResult[.general], ["||gated.com^"])

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: false
        )
        XCTAssertEqual(disabledResult[.general], ["||inverse.com^"])
    }

    func testGroupWithUnknownAdvancedStatusIgnoresBlock() {
        let rules = [
            "!#safari_advanced(future)",
            "||future-rule.com^",
            "!#safari_advanced",
            "||normal-rule-after.com^",
        ]

        for advancedBlockingEnabled in [false, true] {
            let result = AffinityRulesGrouper.group(
                rules: [(.general, rules)],
                advancedBlockingEnabled: advancedBlockingEnabled
            )

            XCTAssertEqual(result[.general], ["||normal-rule-after.com^"])
            for type in ContentBlockerType.allCases where type != .general {
                XCTAssertEqual(result[type], [], "Type \(type) should be empty")
            }
        }
    }

    func testGroupWithInvalidAdvancedStatusIsIgnored() {
        let rules = [
            "!#safari_advanced(maybe)",
            "||ignored-maybe.com^",
            "!#safari_advanced",
            "!#safari_advanced()",
            "||ignored-empty.com^",
            "!#safari_advanced",
            "!#safari_advanced(true",
            "||ignored-unclosed-paren.com^",
            "!#safari_advanced",
            "!#safari_advanced(true) extra",
            "||ignored-trailing.com^",
            "!#safari_advanced",
            "!#safari_advanced(true)",
            "||gated.com^",
            "!#safari_advanced",
            "||after.com^",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(
            enabledResult[.general],
            ["||gated.com^", "||after.com^"]
        )

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: false
        )
        XCTAssertEqual(disabledResult[.general], ["||after.com^"])
    }

    func testGroupWithCaseSensitiveKeywordsAndStatuses() {
        let rules = [
            "||before.com^",
            "!#safari_cb_affinity(General)",
            "||blocked.com^",
            "!#safari_cb_affinity",
            "!#safari_advanced(TRUE)",
            "||ignored.com^",
            "!#safari_advanced",
            "||after.com^",
        ]

        for advancedBlockingEnabled in [false, true] {
            let result = AffinityRulesGrouper.group(
                rules: [(.privacy, rules)],
                advancedBlockingEnabled: advancedBlockingEnabled
            )

            XCTAssertEqual(result[.privacy], ["||before.com^", "||after.com^"])
            for type in ContentBlockerType.allCases {
                XCTAssertFalse(
                    result[type]?.contains("||blocked.com^") ?? false,
                    "Type \(type) should not contain the blocked rule"
                )
                XCTAssertFalse(
                    result[type]?.contains("||ignored.com^") ?? false,
                    "Type \(type) should not contain the ignored rule"
                )
                if type != .privacy {
                    XCTAssertEqual(
                        result[type],
                        [],
                        "Type \(type) should be empty"
                    )
                }
            }
        }
    }

    func testGroupWithAdvancedDirectiveInsideAffinityBlock() {
        let rules = [
            "||before.com^",
            "!#safari_cb_affinity(general)",
            "||outer-before.com^",
            "!#safari_advanced",
            "||advanced-inner.com^",
            "!#safari_advanced",
            "||outer-after.com^",
            "!#safari_cb_affinity",
            "||after.com^",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.privacy, rules)],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(
            enabledResult[.general],
            [
                "||outer-before.com^",
                "||advanced-inner.com^",
                "||outer-after.com^",
            ]
        )
        XCTAssertEqual(
            enabledResult[.privacy],
            ["||before.com^", "||after.com^"]
        )
        for type in ContentBlockerType.allCases
        where type != .general && type != .privacy {
            XCTAssertEqual(enabledResult[type], [], "Type \(type) should be empty")
        }

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.privacy, rules)],
            advancedBlockingEnabled: false
        )
        XCTAssertEqual(
            disabledResult[.general],
            ["||outer-before.com^", "||outer-after.com^"]
        )
        XCTAssertEqual(
            disabledResult[.privacy],
            ["||before.com^", "||after.com^"]
        )
        for type in ContentBlockerType.allCases {
            XCTAssertFalse(
                disabledResult[type]?.contains("||advanced-inner.com^") ?? false,
                "Type \(type) should not contain the gated rule"
            )
            if type != .general && type != .privacy {
                XCTAssertEqual(
                    disabledResult[type],
                    [],
                    "Type \(type) should be empty"
                )
            }
        }
    }

    func testGroupWithAffinityDirectiveInsideAdvancedBlock() {
        let rules = [
            "!#safari_advanced",
            "||advanced-before.com^",
            "!#safari_cb_affinity(privacy)",
            "||advanced-privacy.com^",
            "!#safari_cb_affinity",
            "||advanced-after-affinity.com^",
            "!#safari_advanced",
            "||after.com^",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(
            enabledResult[.privacy],
            ["||advanced-privacy.com^"]
        )
        XCTAssertEqual(
            enabledResult[.general],
            [
                "||advanced-before.com^",
                "||advanced-after-affinity.com^",
                "||after.com^",
            ]
        )
        for type in ContentBlockerType.allCases
        where type != .general && type != .privacy {
            XCTAssertEqual(enabledResult[type], [], "Type \(type) should be empty")
        }

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: false
        )
        XCTAssertEqual(disabledResult[.privacy], [])
        XCTAssertEqual(disabledResult[.general], ["||after.com^"])
        for type in ContentBlockerType.allCases
        where type != .general && type != .privacy {
            XCTAssertEqual(disabledResult[type], [], "Type \(type) should be empty")
        }
    }

    func testGroupWithAdvancedDirectiveAndAllAffinity() {
        let rules = [
            "!#safari_advanced",
            "!#safari_cb_affinity(all)",
            "||rule.com^",
            "!#safari_cb_affinity",
            "!#safari_advanced",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: true
        )
        for type in ContentBlockerType.allCases {
            XCTAssertEqual(
                enabledResult[type],
                ["||rule.com^"],
                "Type \(type) should have the rule"
            )
        }

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: false
        )
        for type in ContentBlockerType.allCases {
            XCTAssertEqual(
                disabledResult[type],
                [],
                "Type \(type) should be empty"
            )
        }
    }

    func testGroupWithUnknownDirectiveDoesNotChangeState() {
        let rules = [
            "!#safari_advanced",
            "!#safari_cb_affinity(privacy)",
            "!#safari_future",
            "!#safari_future(general)",
            "||inside.com^",
            "!#safari_cb_affinity",
            "!#safari_advanced",
            "||after.com^",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(enabledResult[.privacy], ["||inside.com^"])
        XCTAssertEqual(enabledResult[.general], ["||after.com^"])
        for type in ContentBlockerType.allCases
        where type != .general && type != .privacy {
            XCTAssertEqual(enabledResult[type], [], "Type \(type) should be empty")
        }

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: false
        )
        XCTAssertEqual(disabledResult[.privacy], [])
        XCTAssertEqual(disabledResult[.general], ["||after.com^"])
        for type in ContentBlockerType.allCases
        where type != .general && type != .privacy {
            XCTAssertEqual(disabledResult[type], [], "Type \(type) should be empty")
        }
    }

    func testGroupWithCommentsAndBlankLinesInsideBlocks() {
        let rules = [
            "!#safari_cb_affinity(privacy)",
            "! comment",
            "",
            "!#safari_advanced",
            "! comment",
            "||rule.com^",
            "!#safari_advanced",
            "!#safari_cb_affinity",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(enabledResult[.privacy], ["||rule.com^"])

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: false
        )
        for type in ContentBlockerType.allCases {
            XCTAssertEqual(
                disabledResult[type],
                [],
                "Type \(type) should be empty"
            )
        }
    }

    func testGroupWithSpacedEmptyAffinityDirective() {
        let rules = [
            "||before.com^",
            "!#safari_cb_affinity( )",
            "||inside.com^",
            "!#safari_cb_affinity",
            "||after.com^",
        ]

        let result = AffinityRulesGrouper.group(rules: [(.general, rules)])

        XCTAssertEqual(
            result[.general],
            ["||before.com^", "||inside.com^", "||after.com^"]
        )
        for type in ContentBlockerType.allCases where type != .general {
            XCTAssertEqual(result[type], [], "Type \(type) should be empty")
        }
    }

    func testGroupWithInterleavedAffinityAndAdvancedDirectives() {
        let rules = [
            "!#safari_cb_affinity(privacy)",
            "!#safari_advanced",
            "!#safari_cb_affinity",
            "||inside.com^",
            "!#safari_advanced",
            "||after.com^",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(enabledResult[.general], ["||inside.com^", "||after.com^"])
        for type in ContentBlockerType.allCases where type != .general {
            XCTAssertEqual(enabledResult[type], [], "Type \(type) should be empty")
        }

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.general, rules)],
            advancedBlockingEnabled: false
        )
        XCTAssertEqual(disabledResult[.general], ["||after.com^"])
        for type in ContentBlockerType.allCases where type != .general {
            XCTAssertEqual(disabledResult[type], [], "Type \(type) should be empty")
        }
    }

    func testGroupWithAdvancedDirectiveInsideIgnoredAffinityBlockDoesNotChangeState() {
        let rules = [
            "!#safari_cb_affinity(unknown)",
            "!#safari_advanced(true)",
            "!#safari_cb_affinity",
            "||after.com^",
        ]

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.privacy, rules)],
            advancedBlockingEnabled: false
        )
        XCTAssertEqual(disabledResult[.privacy], ["||after.com^"])
        for type in ContentBlockerType.allCases where type != .privacy {
            XCTAssertEqual(disabledResult[type]?.count, 0, "Type \(type) should be empty")
        }

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.privacy, rules)],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(enabledResult[.privacy], ["||after.com^"])
        for type in ContentBlockerType.allCases where type != .privacy {
            XCTAssertEqual(enabledResult[type]?.count, 0, "Type \(type) should be empty")
        }
    }

    func testGroupWithBareAdvancedDirectiveInsideIgnoredAffinityBlockDoesNotClearOuterState() {
        let rules = [
            "!#safari_advanced",
            "!#safari_cb_affinity(unknown)",
            "!#safari_advanced",
            "!#safari_cb_affinity",
            "||gated.com^",
            "!#safari_advanced",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [(.privacy, rules)],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(enabledResult[.privacy], ["||gated.com^"])
        for type in ContentBlockerType.allCases where type != .privacy {
            XCTAssertEqual(enabledResult[type]?.count, 0, "Type \(type) should be empty")
        }

        let disabledResult = AffinityRulesGrouper.group(
            rules: [(.privacy, rules)],
            advancedBlockingEnabled: false
        )
        for type in ContentBlockerType.allCases {
            XCTAssertEqual(disabledResult[type]?.count, 0, "Type \(type) should be empty")
        }
    }

    func testGroupWithUnclosedAdvancedBlockDoesNotLeakAcrossBatches() {
        let generalBatch = [
            "!#safari_advanced",
            "||advanced-general.com^",
        ]
        let privacyBatch = [
            "||default-privacy.com^",
            "!#safari_advanced",
            "||advanced-privacy.com^",
            "!#safari_advanced",
        ]

        let enabledResult = AffinityRulesGrouper.group(
            rules: [
                (.general, generalBatch),
                (.privacy, privacyBatch),
            ],
            advancedBlockingEnabled: true
        )
        XCTAssertEqual(
            enabledResult[.general],
            ["||advanced-general.com^"]
        )
        XCTAssertEqual(
            enabledResult[.privacy],
            ["||default-privacy.com^", "||advanced-privacy.com^"]
        )
        for type in ContentBlockerType.allCases
        where type != .general && type != .privacy {
            XCTAssertEqual(enabledResult[type], [], "Type \(type) should be empty")
        }

        let disabledResult = AffinityRulesGrouper.group(
            rules: [
                (.general, generalBatch),
                (.privacy, privacyBatch),
            ],
            advancedBlockingEnabled: false
        )
        XCTAssertEqual(disabledResult[.general], [])
        XCTAssertEqual(disabledResult[.privacy], ["||default-privacy.com^"])
        for type in ContentBlockerType.allCases
        where type != .general && type != .privacy {
            XCTAssertEqual(disabledResult[type], [], "Type \(type) should be empty")
        }
    }

    // MARK: - Affinity

    func testAffinityRawValues() {
        XCTAssertEqual(Affinity.general.rawValue, 1 << 0)
        XCTAssertEqual(Affinity.privacy.rawValue, 1 << 1)
        XCTAssertEqual(Affinity.socialWidgetsAndAnnoyances.rawValue, 1 << 2)
        XCTAssertEqual(Affinity.other.rawValue, 1 << 3)
        XCTAssertEqual(Affinity.custom.rawValue, 1 << 4)
        XCTAssertEqual(Affinity.security.rawValue, 1 << 5)
        XCTAssertEqual(Affinity.all.rawValue, 0)

        let allSlots = Affinity.general
            .union(.privacy)
            .union(.socialWidgetsAndAnnoyances)
            .union(.other)
            .union(.custom)
            .union(.security)
        XCTAssertEqual(allSlots.rawValue, (1 << 6) - 1)
    }

    // MARK: - rule(_:withAffinity:)

    func testRuleWithAllAffinity() {
        let rule = "@@||imasdk.googleapis.com"
        let result = AffinityRulesGrouper.rule(rule, withAffinity: .all)

        let expected = """
            !#safari_cb_affinity(all)
            @@||imasdk.googleapis.com
            !#safari_cb_affinity
            """

        XCTAssertEqual(result, expected)
    }

    func testRuleWithAllAffinityRoundTrip() {
        let rule = "||example.com^"
        let wrapped = AffinityRulesGrouper.rule(rule, withAffinity: .all)
        let lines = wrapped.components(separatedBy: "\n")

        let result = AffinityRulesGrouper.group(rules: [(.privacy, lines)])
        for type in ContentBlockerType.allCases {
            XCTAssertEqual(result[type], [rule], "Type \(type) should have the rule")
        }
    }

    func testRuleWithAffinity() {
        let rule = "@@||imasdk.googleapis.com"
        let result = AffinityRulesGrouper.rule(
            rule,
            withAffinity: [.security, .general, .custom]
        )

        let expected = """
            !#safari_cb_affinity(general,custom,security)
            @@||imasdk.googleapis.com
            !#safari_cb_affinity
            """

        XCTAssertEqual(result, expected)
    }

    func testRuleWithEmptyAffinity() {
        let rule = "@@||imasdk.googleapis.com"
        let result = AffinityRulesGrouper.rule(rule, withAffinity: [])

        let expected = """
            !#safari_cb_affinity(all)
            @@||imasdk.googleapis.com
            !#safari_cb_affinity
            """

        XCTAssertEqual(result, expected)
    }

    func testRuleWithNilAffinity() {
        let rule = "@@||imasdk.googleapis.com"
        let result = AffinityRulesGrouper.rule(rule, withAffinity: nil)

        XCTAssertEqual(result, rule)
    }

    func testRuleWithEmptyRuleAndAffinity() {
        let rule = "  "
        let result = AffinityRulesGrouper.rule(rule, withAffinity: [.general])

        XCTAssertEqual(result, rule)
    }

    // MARK: - Performance

    func testGroupPerformance10kRules() {
        // Generate 10,000 rules with mixed affinity directives
        var rules: [String] = []
        for i in 0..<10_000 {
            // Every 100th rule starts an affinity block
            if i % 100 == 0 {
                rules.append("!#safari_cb_affinity(general,privacy)")
            }
            // Every 50th rule closes an affinity block
            if i % 50 == 49 {
                rules.append("!#safari_cb_affinity")
            }
            // Regular rule
            rules.append("||example\(i).com^$third-party")
        }

        // Measure grouping performance
        measure {
            _ = AffinityRulesGrouper.group(rules: [(.general, rules)])
        }
    }
}
