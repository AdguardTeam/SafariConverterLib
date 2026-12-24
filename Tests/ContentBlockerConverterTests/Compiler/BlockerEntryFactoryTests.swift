import Foundation
import XCTest

@testable import ContentBlockerConverter

final class BlockerEntryFactoryTests: XCTestCase {

    struct TestCase {
        let ruleText: String
        var version: SafariVersion
        var expectedEntry: BlockerEntry?
        var expectedEntries: [BlockerEntry]?
        var expectedErrorsCount: Int
        var file: StaticString
        var line: UInt

        init(
            ruleText: String,
            version: SafariVersion = DEFAULT_SAFARI_VERSION,
            expectedEntry: BlockerEntry? = nil,
            expectedEntries: [BlockerEntry]? = nil,
            expectedErrorsCount: Int = 0,
            file: StaticString = #filePath,
            line: UInt = #line
        ) {
            self.ruleText = ruleText
            self.version = version
            self.expectedEntry = expectedEntry
            self.expectedEntries = expectedEntries
            self.expectedErrorsCount = expectedErrorsCount
            self.file = file
            self.line = line
        }
    }

    func runTest(_ testCase: TestCase) {
        let errorsCounter = ErrorsCounter()
        let converter = BlockerEntryFactory(
            errorsCounter: errorsCounter,
            version: testCase.version
        )

        let rule = try! RuleFactory.createRule(
            ruleText: testCase.ruleText,
            for: testCase.version
        )

        guard let rule = rule else {
            XCTAssert(
                false,
                "Failed to create a rule for \(testCase.ruleText)",
                file: testCase.file,
                line: testCase.line
            )

            return
        }

        let result = converter.createBlockerEntries(rule: rule)

        XCTAssertEqual(
            errorsCounter.getCount(),
            testCase.expectedErrorsCount,
            "Rule \(testCase.ruleText) conversion errors count didn't match",
            file: testCase.file,
            line: testCase.line
        )

        if let result = result {
            if let expectedEntry = testCase.expectedEntry {
                XCTAssertEqual(
                    result,
                    [expectedEntry],
                    "Rule \(testCase.ruleText) conversion result didn't match",
                    file: testCase.file,
                    line: testCase.line
                )
            } else if let expectedEntries = testCase.expectedEntries {
                XCTAssertEqual(
                    result,
                    expectedEntries,
                    "Rule \(testCase.ruleText) conversion result didn't match",
                    file: testCase.file,
                    line: testCase.line
                )
            }
        }
    }

    func testBlockerEntryFactory() throws {
        let testCases: [TestCase] = [
            TestCase(
                // Normal rule with domain modifier.
                ruleText: "||example.com/path$domain=test.com",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifDomain: ["*test.com"],
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // Regular expression rule.
                ruleText: "/regex/$script,css",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: "regex",
                        resourceType: ["style-sheet", "script"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                ruleText: "||example.com/log^",
                expectedEntries: [
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/log[/:&?]"#
                        ),
                        action: BlockerEntry.Action(
                            type: "block"
                        )
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/log$"#
                        ),
                        action: BlockerEntry.Action(
                            type: "block"
                        )
                    ),
                ]
            ),
            TestCase(
                ruleText: "||example.com^",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com[/:]"#
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // Split + $domain: both triggers get ifDomain.
                ruleText: "||example.com/path^$domain=test.com",
                expectedEntries: [
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            ifDomain: ["*test.com"],
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path[/:&?]"#
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            ifDomain: ["*test.com"],
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path$"#
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                ]
            ),
            TestCase(
                // Split + $third-party: both triggers get loadType.
                ruleText: "||example.com/path^$third-party",
                version: SafariVersion.safari16_4,
                expectedEntries: [
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path[/:&?]"#,
                            loadType: ["third-party"]
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path$"#,
                            loadType: ["third-party"]
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                ]
            ),
            TestCase(
                // Split + $image: both triggers get resourceType.
                ruleText: "||example.com/path^$image",
                expectedEntries: [
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path[/:&?]"#,
                            resourceType: ["image"]
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path$"#,
                            resourceType: ["image"]
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                ]
            ),
            TestCase(
                // Split + $match-case: both triggers get caseSensitive.
                ruleText: "||example.com/path^$match-case",
                expectedEntries: [
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path[/:&?]"#,
                            caseSensitive: true
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path$"#,
                            caseSensitive: true
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                ]
            ),
            TestCase(
                // Split + allowlist: both triggers get ignore-previous-rules.
                ruleText: "@@||example.com/path^",
                expectedEntries: [
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path[/:&?]"#
                        ),
                        action: BlockerEntry.Action(type: "ignore-previous-rules")
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path$"#
                        ),
                        action: BlockerEntry.Action(type: "ignore-previous-rules")
                    ),
                ]
            ),
            TestCase(
                // Split + $method: both triggers get requestMethod.
                ruleText: "||example.com/path^$method=post",
                version: SafariVersion.safari26,
                expectedEntries: [
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path[/:&?]"#,
                            requestMethod: "post"
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path$"#,
                            requestMethod: "post"
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                ]
            ),
            TestCase(
                // Split + multiple methods: 2 methods × 2 split = 4 entries.
                ruleText: "||example.com/path^$method=get|post",
                version: SafariVersion.safari26,
                expectedEntries: [
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path[/:&?]"#,
                            requestMethod: "get"
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path$"#,
                            requestMethod: "get"
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path[/:&?]"#,
                            requestMethod: "post"
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path$"#,
                            requestMethod: "post"
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                ]
            ),
            TestCase(
                // Rule matching path.
                ruleText: "/addyn|*|adtech",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"\/addyn\|.*\|adtech"#
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $match-case rule.
                ruleText: "||example.org^$match-case",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        caseSensitive: true
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $all rule.
                ruleText: "||example.org^$all",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Safari 26 domains

    func testSafari26FrameUrlDomainOptions() {
        let testCases: [TestCase] = [
            TestCase(
                ruleText: "||example.com/path$domain=test.com",
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifDomain: ["*test.com"],
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            TestCase(
                ruleText: "||example.com/path$domain=test.*",
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifFrameUrl: [#"^[^:]+://+([^:/]+\.)?test\.[^/:]+([/:?#].*)?$"#],
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            TestCase(
                ruleText: "||example.com/path$domain=test.com|test.*",
                version: SafariVersion.safari26,
                expectedEntries: [
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            ifDomain: ["*test.com"],
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            ifFrameUrl: [#"^[^:]+://+([^:/]+\.)?test\.[^/:]+([/:?#].*)?$"#],
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                ]
            ),
            TestCase(
                ruleText: "||example.com/path$domain=~test.*",
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#,
                        unlessFrameUrl: [#"^[^:]+://+([^:/]+\.)?test\.[^/:]+([/:?#].*)?$"#]
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            TestCase(
                ruleText: #"||example.com/path$domain=/test\.[a-z]+/"#,
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifFrameUrl: [#"^[^:]+://+([^:/]+\.)?test\.[a-z]+([/:?#].*)?$"#],
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            TestCase(
                // Restricted regex domain for network rule.
                ruleText: #"||example.com/path$domain=~/test\.[a-z]+/"#,
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#,
                        unlessFrameUrl: [#"^[^:]+://+([^:/]+\.)?test\.[a-z]+([/:?#].*)?$"#]
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Safari 26 mixed restricted domains

    func testSafari26MixedRestrictedDomains() {
        let testCases: [TestCase] = [
            // Mixed restricted plain + TLD wildcard.
            // Must produce a single rule with unless-frame-url.
            TestCase(
                ruleText: "||example.com/path$domain=~test.com|~test.*",
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#,
                        unlessFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?test\.com([/:?#].*)?$"#,
                            #"^[^:]+://+([^:/]+\.)?test\.[^/:]+([/:?#].*)?$"#,
                        ]
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            // Mixed restricted plain + regex domain.
            TestCase(
                ruleText: #"||example.com/path$domain=~test.com|~/test\.[a-z]+/"#,
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#,
                        unlessFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?test\.com([/:?#].*)?$"#,
                            #"^[^:]+://+([^:/]+\.)?test\.[a-z]+([/:?#].*)?$"#,
                        ]
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            // Multiple plain + one TLD wildcard restricted.
            TestCase(
                ruleText: "||example.com$domain=~test.com|~other.org|~foo.*",
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com"#,
                        unlessFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?test\.com([/:?#].*)?$"#,
                            #"^[^:]+://+([^:/]+\.)?other\.org([/:?#].*)?$"#,
                            #"^[^:]+://+([^:/]+\.)?foo\.[^/:]+([/:?#].*)?$"#,
                        ]
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            // Only plain restricted — no regression.
            TestCase(
                ruleText: "||example.com/path$domain=~test.com|~other.org",
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#,
                        unlessDomain: ["*test.com", "*other.org"]
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            // Single plain restricted — no regression.
            TestCase(
                ruleText: "||example.com$domain=~test.com",
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com"#,
                        unlessDomain: ["*test.com"]
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            // Only regex restricted — no regression.
            TestCase(
                ruleText: #"||example.com/path$domain=~/test\.[a-z]+/"#,
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#,
                        unlessFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?test\.[a-z]+([/:?#].*)?$"#
                        ]
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            // Mixed restricted + $method modifier.
            TestCase(
                ruleText: "||example.com$domain=~test.com|~test.*,method=post",
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com"#,
                        unlessFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?test\.com([/:?#].*)?$"#,
                            #"^[^:]+://+([^:/]+\.)?test\.[^/:]+([/:?#].*)?$"#,
                        ],
                        requestMethod: "post"
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            // Mixed restricted with whitelist rule.
            TestCase(
                ruleText: "@@||example.com$domain=~test.com|~test.*",
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com"#,
                        unlessFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?test\.com([/:?#].*)?$"#,
                            #"^[^:]+://+([^:/]+\.)?test\.[^/:]+([/:?#].*)?$"#,
                        ]
                    ),
                    action: BlockerEntry.Action(type: "ignore-previous-rules")
                )
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Request methods

    func testRequestMethodRules() {
        let testCases: [TestCase] = [
            TestCase(
                ruleText: "||example.com/path$domain=test.com,method=post",
                version: SafariVersion.safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifDomain: ["*test.com"],
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#,
                        requestMethod: "post"
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            TestCase(
                ruleText: "||example.com/path$domain=test.com,method=get|post",
                version: SafariVersion.safari26,
                expectedEntries: [
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            ifDomain: ["*test.com"],
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#,
                            requestMethod: "get"
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            ifDomain: ["*test.com"],
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com\/path"#,
                            requestMethod: "post"
                        ),
                        action: BlockerEntry.Action(type: "block")
                    ),
                ]
            ),
            TestCase(
                // Not supported in Safari before 26
                ruleText: "||example.com^$method=post",
                version: SafariVersion.safari16_4,
                expectedErrorsCount: 1
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Third-party

    func testThirdPartyRules() {
        let testCases: [TestCase] = [
            TestCase(
                // $third-party rule.
                ruleText: "||example.org^$third-party",
                version: SafariVersion.safari16_4,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        loadType: ["third-party"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $third-party rule for older Safari versions.
                ruleText: "||example.org^$third-party",
                version: SafariVersion.safari13,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        unlessDomain: ["*example.org"],
                        loadType: ["third-party"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $first-party rule.
                ruleText: "||example.org^$~third-party",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        loadType: ["first-party"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Resource types

    func testResourceTypes() {
        let testCases: [TestCase] = [
            TestCase(
                // $image rule.
                ruleText: "||example.org^$image",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["image"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $image rule.
                ruleText: "||example.org^$image,font",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["image", "font"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $~image rule.
                ruleText: "||example.org^$image,font,~font",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["image"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $~image rule.
                ruleText: "||example.org^$~image",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["style-sheet", "script", "media", "raw", "font", "document"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $xmlhttprequest rule in older Safari versions maps to "raw".
                ruleText: "||example.org^$xmlhttprequest",
                version: SafariVersion.safari14,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["raw"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $xmlhttprequest rule in new Safari versions maps to "fetch".
                ruleText: "||example.org^$xmlhttprequest",
                version: SafariVersion.safari15,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["fetch"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $other rule in older Safari versions maps to "raw".
                ruleText: "||example.org^$other",
                version: SafariVersion.safari14,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["raw"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $other rule in new Safari versions maps to "other".
                ruleText: "||example.org^$other",
                version: SafariVersion.safari15,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["other"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $websocket rule in older Safari versions maps to "raw".
                ruleText: "||example.org^$websocket",
                version: SafariVersion.safari14,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["raw"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $websocket rule in older Safari versions maps to "websocket".
                ruleText: "||example.org^$websocket",
                version: SafariVersion.safari15,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["websocket"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $ping rule supported starting with Safari 14.
                ruleText: "||example.org^$ping",
                version: SafariVersion.safari14,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["ping"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Document-level rules

    func testDocumentLevelRules() {
        let testCases: [TestCase] = [
            TestCase(
                // Blocklist $document rule.
                ruleText: "||example.org^$document",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["document"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // Blocklist $popup rule.
                ruleText: "||example.org^$popup",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["document"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // Blocklist $popup rule on a newer Safari must not block iframes.
                ruleText: "||example.org^$popup",
                version: SafariVersion.safari15,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["document"],
                        loadContext: ["top-frame"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // $popup together with $subdocument blocks both.
                ruleText: "||example.org^$popup,subdocument",
                version: SafariVersion.safari15,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: ["document"],
                        loadContext: ["child-frame", "top-frame"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Allowlist rules

    func testAllowlistRules() {
        let testCases: [TestCase] = [
            TestCase(
                // Simple whitelist rule.
                ruleText: "@@||example.com^",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com[/:]"#
                    ),
                    action: BlockerEntry.Action(
                        type: "ignore-previous-rules"
                    )
                )
            ),
            TestCase(
                // Whitelist $document rule.
                ruleText: "@@||example.com^$document",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifDomain: ["*example.com"],
                        urlFilter: ".*"
                    ),
                    action: BlockerEntry.Action(
                        type: "ignore-previous-rules"
                    )
                )
            ),
            TestCase(
                // Whitelist $document rule still unblocks iframes with $popup.
                ruleText: "@@||example.com^$document,popup",
                version: SafariVersion.safari15,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifDomain: ["*example.com"],
                        urlFilter: ".*"
                    ),
                    action: BlockerEntry.Action(
                        type: "ignore-previous-rules"
                    )
                )
            ),
            TestCase(
                // Whitelist $elemhide rule.
                ruleText: "@@||example.com^$elemhide",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifDomain: ["*example.com"],
                        urlFilter: ".*"
                    ),
                    action: BlockerEntry.Action(
                        type: "ignore-previous-rules"
                    )
                )
            ),
            TestCase(
                // Whitelist $jsinject rule.
                ruleText: "@@||example.com^$jsinject",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifDomain: ["*example.com"],
                        urlFilter: ".*"
                    ),
                    action: BlockerEntry.Action(
                        type: "ignore-previous-rules"
                    )
                )
            ),
            TestCase(
                // Whitelist $urlblock rule.
                ruleText: "@@||example.com^$urlblock",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifDomain: ["*example.com"],
                        urlFilter: ".*"
                    ),
                    action: BlockerEntry.Action(
                        type: "ignore-previous-rules"
                    )
                )
            ),
            TestCase(
                // Domain cannot be extracted so relying just on url-filter.
                ruleText: "@@test.com/path^$document",
                expectedEntries: [
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"test\.com\/path[/:&?]"#
                        ),
                        action: BlockerEntry.Action(
                            type: "ignore-previous-rules"
                        )
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"test\.com\/path$"#
                        ),
                        action: BlockerEntry.Action(
                            type: "ignore-previous-rules"
                        )
                    ),
                ]
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Handle $subdocument

    func testSubdocumentRules() {
        let testCases: [TestCase] = [
            TestCase(
                // $subdocument without $third-party on a newer Safari.
                ruleText: "||example.org^$subdocument,~third-party",
                version: SafariVersion.safari16_4,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        loadType: ["first-party"],
                        loadContext: ["child-frame"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
            TestCase(
                // ~$subdocument on a newer Safari.
                ruleText: "||example.org^$~subdocument",
                version: SafariVersion.safari16_4,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        resourceType: [
                            "image",
                            "style-sheet",
                            "script",
                            "media",
                            "fetch",
                            "other",
                            "websocket",
                            "font",
                            "ping",
                            "document",
                        ],
                        loadContext: ["top-frame"]
                    ),
                    action: BlockerEntry.Action(
                        type: "block"
                    )
                )
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Element hiding rules

    func testElemhideRules() {
        let testCases: [TestCase] = [
            TestCase(
                // Element hiding rule.
                ruleText: "example.org##.banner",
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifDomain: ["*example.org"],
                        urlFilter: ".*"
                    ),
                    action: BlockerEntry.Action(
                        type: "css-display-none",
                        selector: ".banner"
                    )
                )
            ),
            TestCase(
                // Whitelist element hiding rule.
                ruleText: "example.org#@#.banner",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Mixed domains

    func testMixedDomains() {
        let testCases: [TestCase] = [
            TestCase(
                // Mixed if-domain and unless-domain is not supported for network rules.
                ruleText: "||example.org^$domain=example.org|~example.com",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
            TestCase(
                // Mixed if-domain and unless-domain is not supported for network rules.
                ruleText: "||example.org^$domain=example.org|~example.com",
                version: SafariVersion.safari16_4,
                expectedEntry: nil,
                expectedErrorsCount: 1,
            ),
            TestCase(
                // Mixed if-domain and unless-domain is not supporteed in old Safari.
                ruleText: "example.org,~example.com##.banner",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
            TestCase(
                // Mixed if-domain and unless-domain is supported for Safari 16.4 or newer.
                ruleText: "example.org,~example.com##.banner",
                version: SafariVersion.safari16_4,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                        unlessDomain: ["*example.com"]
                    ),
                    action: BlockerEntry.Action(
                        type: "css-display-none",
                        selector: ".banner"
                    )
                ),
                expectedErrorsCount: 0
            ),
            TestCase(
                // Mixed if-domain and unless-domain is supported even for several domains (for Safari 16.4 or newer).
                ruleText: "example.org,example.com,~sub.example.org,~sub.example.com##.banner",
                version: SafariVersion.safari16_4,
                expectedEntries: [
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.org[/:]"#,
                            unlessDomain: ["*sub.example.org", "*sub.example.com"]
                        ),
                        action: BlockerEntry.Action(
                            type: "css-display-none",
                            selector: ".banner"
                        )
                    ),
                    BlockerEntry(
                        trigger: BlockerEntry.Trigger(
                            urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com[/:]"#,
                            unlessDomain: ["*sub.example.org", "*sub.example.com"]
                        ),
                        action: BlockerEntry.Action(
                            type: "css-display-none",
                            selector: ".banner"
                        )
                    ),
                ],
                expectedErrorsCount: 0
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Unsupported regexes

    func testUnsupportedRegexes() {
        let testCases: [TestCase] = [
            TestCase(
                // Unsupported regular expression.
                ruleText: "/regex{0,9}/",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
            TestCase(
                // Unsupported regular expression.
                ruleText: "/regex|test/",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
            TestCase(
                // Unsupported regular expression.
                ruleText: "/test(?!test)/",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
            TestCase(
                // Unsupported regular expression.
                ruleText: "/test\\b/",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Unsupported cosmetic rules

    func testUnsupportedCosmeticRules() {
        let testCases: [TestCase] = [
            TestCase(
                // Converting simple script rule.
                ruleText: "example.org,example.com#%#test",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
            TestCase(
                // Whitelist script rule.
                ruleText: "example.org,example.com#@%#test",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
            TestCase(
                // Scriptlet rule.
                ruleText: "~example.org#%#//scriptlet(\"test-name\")",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
            TestCase(
                // Scriptlet with parameters rule.
                ruleText:
                    "~example.org,~example.com#%#//scriptlet('test scriptlet', 'test scriptlet param')",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
            TestCase(
                // Whitelist scriptlet with parameters rule.
                ruleText:
                    "~example.org,~example.com#@%#//scriptlet('test scriptlet', 'test scriptlet param')",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
            TestCase(
                // Extended CSS element hiding rule.
                ruleText: "example.com#?#.banner",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
            TestCase(
                // CSS injection rule.
                ruleText: "example.com#$#.banner { display: none; }",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
            TestCase(
                // Extended CSS injection rule.
                ruleText: "example.com#$?#.banner { display: none; }",
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Safari 26 vs legacy TLD wildcard

    func testSafari26VsLegacyTldWildcard() throws {
        // TLD wildcard on Safari 16.4 — legacy TLD expansion.
        let legacyConverter = BlockerEntryFactory(
            errorsCounter: ErrorsCounter(),
            version: .safari16_4
        )
        let legacyRule = try NetworkRule(
            ruleText: "||ads.example^$domain=example.*",
            for: .safari16_4
        )
        let legacyResult = legacyConverter.createBlockerEntries(rule: legacyRule)
        XCTAssertNotNil(legacyResult)
        XCTAssertEqual(legacyResult!.count, 1)
        XCTAssertNotNil(legacyResult![0].trigger.ifDomain)
        XCTAssertTrue(legacyResult![0].trigger.ifDomain!.count >= 100)
        XCTAssertTrue(legacyResult![0].trigger.ifDomain!.contains("*example.com"))
        XCTAssertTrue(legacyResult![0].trigger.ifDomain!.contains("*example.net"))
        XCTAssertNil(legacyResult![0].trigger.ifFrameUrl)

        // Safari 26 and regression tests.
        let testCases: [TestCase] = [
            TestCase(
                // TLD wildcard on Safari 26 — if-frame-url.
                ruleText: "||ads.example^$domain=example.*",
                version: .safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?example\.[^/:]+([/:?#].*)?$"#
                        ],
                        urlFilter: #"^[^:]+://+([^:/]+\.)?ads\.example[/:]"#
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            TestCase(
                // Restricted TLD wildcard on Safari 26 — unless-frame-url.
                ruleText: "||ads.example^$domain=~example.*",
                version: .safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?ads\.example[/:]"#,
                        unlessFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?example\.[^/:]+([/:?#].*)?$"#
                        ]
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            TestCase(
                // Mixed restricted plain + TLD wildcard on Safari 26.
                ruleText: "||ads.example^$domain=~example.com|~example.*",
                version: .safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?ads\.example[/:]"#,
                        unlessFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?example\.com([/:?#].*)?$"#,
                            #"^[^:]+://+([^:/]+\.)?example\.[^/:]+([/:?#].*)?$"#,
                        ]
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
            TestCase(
                // Restricted TLD wildcard with different domain.
                ruleText: "||example.com^$domain=~test.*",
                version: .safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: #"^[^:]+://+([^:/]+\.)?example\.com[/:]"#,
                        unlessFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?test\.[^/:]+([/:?#].*)?$"#
                        ]
                    ),
                    action: BlockerEntry.Action(type: "block")
                )
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }

        // Unicode regex domain on old Safari — rejected at parsing.
        // Before the Safari 26 PR, this was incorrectly punycode-encoded
        // instead of being rejected. Now it throws at parsing stage.
        XCTAssertThrowsError(
            try NetworkRule(
                ruleText: #"||example.org$domain=/реклама\.рф/"#,
                for: .safari16_4
            )
        )
    }

    // MARK: - Cosmetic rule frame-url domains (Safari 26)

    func testSafari26CosmeticRuleFrameUrlDomains() {
        let testCases: [TestCase] = [
            TestCase(
                // TLD wildcard cosmetic rule — if-frame-url.
                ruleText: "example.*##.banner",
                version: .safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?example\.[^/:]+([/:?#].*)?$"#
                        ],
                        urlFilter: ".*"
                    ),
                    action: BlockerEntry.Action(
                        type: "css-display-none",
                        selector: ".banner"
                    )
                )
            ),
            TestCase(
                // Restricted TLD wildcard cosmetic rule — unless-frame-url.
                ruleText: "~example.*##.banner",
                version: .safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: ".*",
                        unlessFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?example\.[^/:]+([/:?#].*)?$"#
                        ]
                    ),
                    action: BlockerEntry.Action(
                        type: "css-display-none",
                        selector: ".banner"
                    )
                )
            ),
            TestCase(
                // Regex domain cosmetic rule — if-frame-url.
                ruleText: "/example/##.banner",
                version: .safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?example([/:?#].*)?$"#
                        ],
                        urlFilter: ".*"
                    ),
                    action: BlockerEntry.Action(
                        type: "css-display-none",
                        selector: ".banner"
                    )
                )
            ),
            TestCase(
                // Restricted regex domain cosmetic rule — unless-frame-url.
                ruleText: "~/example/##.banner",
                version: .safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        urlFilter: ".*",
                        unlessFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?example([/:?#].*)?$"#
                        ]
                    ),
                    action: BlockerEntry.Action(
                        type: "css-display-none",
                        selector: ".banner"
                    )
                )
            ),
            TestCase(
                // Regex domain with \| alternation must be gracefully discarded
                // (pipe alternation is unsupported in Safari URL filter), NOT produce
                // invalid broken domain entries that crash the WebKit content blocker
                // compiler.
                ruleText: #"[$domain=/foo\.(com\|net)/]##.banner"#,
                version: .safari26,
                expectedEntry: nil,
                expectedErrorsCount: 1
            ),
            TestCase(
                // Two regex domains: one valid (no pipe), one with \| — the valid one
                // must still produce a rule while the invalid one is reported as error.
                ruleText: #"[$domain=/foo\.com/|/bar\.(com\|net)/]##.banner"#,
                version: .safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifFrameUrl: [
                            #"^[^:]+://+([^:/]+\.)?foo\.com([/:?#].*)?$"#
                        ],
                        urlFilter: ".*"
                    ),
                    action: BlockerEntry.Action(
                        type: "css-display-none",
                        selector: ".banner"
                    )
                ),
                expectedErrorsCount: 1
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - Document-level exception regression (Safari 26)

    func testDocumentExceptionSafari26() {
        let testCases: [TestCase] = [
            TestCase(
                // @@||example.org^$document on Safari 26.
                ruleText: "@@||example.org^$document",
                version: .safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifDomain: ["*example.org"],
                        urlFilter: ".*"
                    ),
                    action: BlockerEntry.Action(type: "ignore-previous-rules")
                )
            ),
            TestCase(
                // @@||example.org^$urlblock on Safari 26.
                ruleText: "@@||example.org^$urlblock",
                version: .safari26,
                expectedEntry: BlockerEntry(
                    trigger: BlockerEntry.Trigger(
                        ifDomain: ["*example.org"],
                        urlFilter: ".*"
                    ),
                    action: BlockerEntry.Action(type: "ignore-previous-rules")
                )
            ),
        ]

        for testCase in testCases {
            runTest(testCase)
        }
    }

    // MARK: - TLD domains conversion

    func testTldDomains() throws {
        let converter = BlockerEntryFactory(
            errorsCounter: ErrorsCounter(),
            version: DEFAULT_SAFARI_VERSION
        )
        let rule = try CosmeticRule(ruleText: "example.*##.banner")

        let result = converter.createBlockerEntries(rule: rule)
        XCTAssertNotNil(result)
        XCTAssertEqual(result!.count, 1)
        XCTAssertTrue(result![0].trigger.ifDomain!.count >= 100)
        XCTAssertTrue(result![0].trigger.ifDomain!.contains("*example.com"))
        XCTAssertTrue(result![0].trigger.ifDomain!.contains("*example.com.tr"))
    }
}
