import Foundation
import XCTest

@testable import ContentBlockerConverter

final class RuleFactoryTests: XCTestCase {
    func testCreateRule() {
        struct TestCase {
            let ruleText: String
            var expectedNil: Bool = false
            var expectedError: Bool = false
            var expectedNetworkRule: Bool = false
            var expectedCosmeticRule: Bool = false
        }

        let testCases: [TestCase] = [
            // Empty rule
            TestCase(
                ruleText: "",
                expectedNil: true
            ),

            // Comment
            TestCase(
                ruleText: "! test",
                expectedNil: true
            ),

            // Invalid modifier
            TestCase(
                ruleText: "test$domain=",
                expectedNil: true,
                expectedError: true
            ),

            // Simple network rule
            TestCase(
                ruleText: "test",
                expectedNetworkRule: true
            ),

            // Complex network rule
            TestCase(
                ruleText: "@@||test$image,font",
                expectedNetworkRule: true
            ),

            // Element hiding rule
            TestCase(
                ruleText: "##.banner",
                expectedCosmeticRule: true
            ),

            // Scriptlet rule
            TestCase(
                ruleText: "#%#//scriptlet(\"test\")",
                expectedCosmeticRule: true
            ),

            // CSS injection rule
            TestCase(
                ruleText: "example.org#$#banner { display: none }",
                expectedCosmeticRule: true
            ),
        ]

        for testCase in testCases {
            var rule: Rule?

            do {
                rule = try RuleFactory.createRule(
                    ruleText: testCase.ruleText,
                    for: DEFAULT_SAFARI_VERSION
                )
            } catch {
                if !testCase.expectedError {
                    XCTAssertTrue(
                        false,
                        "Did not expect error \(error.localizedDescription) for \(testCase.ruleText)"
                    )
                    continue
                }
            }

            if testCase.expectedNil {
                XCTAssertNil(rule, "Expected nil for \(testCase.ruleText)")
            }

            if testCase.expectedNetworkRule {
                XCTAssertNotNil(rule, "Expected not nil for \(testCase.ruleText)")
                XCTAssertTrue(rule is NetworkRule, "Expected network rule for \(testCase.ruleText)")
            }

            if testCase.expectedCosmeticRule {
                XCTAssertNotNil(rule, "Expected not nil for \(testCase.ruleText)")
                XCTAssertTrue(
                    rule is CosmeticRule,
                    "Expected cosmetic rule for \(testCase.ruleText)"
                )
            }
        }
    }

    func testFilterOutRules() {
        struct ExpectedRule {
            /// For network rules we'll only check urlPattern
            var networkPattern: String?
            /// For cosmetic rules we'll only check content
            var cosmeticContent: String?
            var permittedDomains: [String] = []
            var restrictedDomains: [String] = []
        }

        struct TestCase {
            let name: String
            let rules: [String]
            let expectedRules: [ExpectedRule]
            let expectedErrorsCount: Int
            var version: SafariVersion = DEFAULT_SAFARI_VERSION
        }

        let testCases: [TestCase] = [
            TestCase(
                name: "simple rules",
                rules: [
                    "||example.org^",
                    "##.banner",
                ],
                expectedRules: [
                    ExpectedRule(networkPattern: "||example.org^"),
                    ExpectedRule(cosmeticContent: ".banner"),
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "all rules badfiltered",
                rules: [
                    "||example.org^",
                    "||example.org^$badfilter",
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate css",
                rules: [
                    "##.banner",
                    "example.org#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        restrictedDomains: ["example.org"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate completely",
                rules: [
                    "example.org##.banner",
                    "example.org#@#.banner",
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate all domains",
                rules: [
                    "example.org##.banner",
                    "#@#.banner",
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate domain",
                rules: [
                    "sub.example.org##.banner",
                    "example.org#@#.banner",
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate subdomain (not supported in old Safari)",
                rules: [
                    "example.org##.banner",
                    "sub.example.org#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["example.org"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate subdomain",
                rules: [
                    "example.org##.banner",
                    "sub.example.org#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["example.org"],
                        restrictedDomains: ["sub.example.org"]
                    )
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16_4
            ),
            TestCase(
                name: "negate and not invalidate",
                rules: [
                    "example.com##.banner",
                    "example.org#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate css with negated exception domain",
                rules: [
                    "##.banner",
                    "~example.org#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["example.org"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate scriptlet regardless of arguments",
                rules: [
                    #"example.org,example.com#%#//scriptlet("abort-on-property-read", "alert")"#,
                    #"example.com#@%#//scriptlet("abort-on-property-read")"#,
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent:
                            #"//scriptlet("abort-on-property-read", "alert")"#,
                        permittedDomains: ["example.org"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate scriptlet with different quotes and spaces",
                rules: [
                    #"example.org,example.com#%#//scriptlet("abort-on-property-read", "alert")"#,
                    #"example.com#@%#//scriptlet( 'abort-on-property-read' , "alert" )"#,
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent:
                            #"//scriptlet("abort-on-property-read", "alert")"#,
                        permittedDomains: ["example.org"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate all scriptlets on domain",
                rules: [
                    #"example.org,example.com#%#//scriptlet("abort-on-property-read", "alert")"#,
                    "example.com#@%#//scriptlet()",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent:
                            #"//scriptlet("abort-on-property-read", "alert")"#,
                        permittedDomains: ["example.org"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate all scriptlets with spaces in exception",
                rules: [
                    #"example.org,example.com#%#//scriptlet("abort-on-property-read", "alert")"#,
                    "example.com#@%#//scriptlet(   )",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent:
                            #"//scriptlet("abort-on-property-read", "alert")"#,
                        permittedDomains: ["example.org"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate all scriptlets completely",
                rules: [
                    #"example.org#%#//scriptlet("abort-on-property-read", "alert")"#,
                    "#@%#//scriptlet()",
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "do not negate scriptlet with different name",
                rules: [
                    #"example.org,example.com#%#//scriptlet("abort-on-property-read", "alert")"#,
                    #"example.com#@%#//scriptlet("prevent-fetch")"#,
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent:
                            #"//scriptlet("abort-on-property-read", "alert")"#,
                        permittedDomains: ["example.org", "example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "do not negate scriptlet with different arguments",
                rules: [
                    #"example.org,example.com#%#//scriptlet("abort-on-property-read", "alert")"#,
                    #"example.com#@%#//scriptlet("abort-on-property-read", "other")"#,
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent:
                            #"//scriptlet("abort-on-property-read", "alert")"#,
                        permittedDomains: ["example.org", "example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "do not negate scriptlet on another domain",
                rules: [
                    #"example.org#%#//scriptlet("abort-on-property-read", "alert")"#,
                    #"example.com#@%#//scriptlet("abort-on-property-read")"#,
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent:
                            #"//scriptlet("abort-on-property-read", "alert")"#,
                        permittedDomains: ["example.org"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "do not negate regular script with scriptlet exception",
                rules: [
                    "example.org,example.com#%#console.log('1')",
                    "example.com#@%#//scriptlet()",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: "console.log('1')",
                        permittedDomains: ["example.org", "example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate scriptlet with negated exception domain",
                rules: [
                    #"#%#//scriptlet("abort-on-property-read", "alert")"#,
                    "~example.com#@%#//scriptlet()",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent:
                            #"//scriptlet("abort-on-property-read", "alert")"#,
                        permittedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate scriptlet by name on negated exception domain",
                rules: [
                    #"example.org,example.com#%#//scriptlet("abort-on-property-read", "alert")"#,
                    #"~example.com#@%#//scriptlet("abort-on-property-read")"#,
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent:
                            #"//scriptlet("abort-on-property-read", "alert")"#,
                        permittedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negated exception does not disable scriptlet on its domain",
                rules: [
                    #"example.com#%#//scriptlet("abort-on-property-read", "alert")"#,
                    "~example.com#@%#//scriptlet()",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent:
                            #"//scriptlet("abort-on-property-read", "alert")"#,
                        permittedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negate scriptlet with mixed exception domains",
                rules: [
                    #"example.org,example.com#%#//scriptlet("abort-on-property-read", "alert")"#,
                    #"example.org,~sub.example.org#@%#//scriptlet("abort-on-property-read")"#,
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent:
                            #"//scriptlet("abort-on-property-read", "alert")"#,
                        permittedDomains: ["sub.example.org", "example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "generic rule with mixed exception domains",
                rules: [
                    #"#%#//scriptlet("x")"#,
                    "example.com,~sub.example.com#@%#//scriptlet()",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        restrictedDomains: ["example.com"]
                    ),
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["sub.example.com"]
                    ),
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "domain rule with mixed exception domains",
                rules: [
                    #"example.com#%#//scriptlet("x")"#,
                    "sub.example.com,~sub2.sub.example.com#@%#//scriptlet()",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["example.com"],
                        restrictedDomains: ["sub.example.com"]
                    ),
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["sub2.sub.example.com"]
                    ),
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16_4
            ),
            TestCase(
                name: "advanced rule with mixed exception domains on old Safari",
                rules: [
                    #"example.com#%#//scriptlet("x")"#,
                    "sub.example.com,~sub2.sub.example.com#@%#//scriptlet()",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["example.com"],
                        restrictedDomains: ["sub.example.com"]
                    ),
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["sub2.sub.example.com"]
                    ),
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "css rule with mixed exception domains on old Safari",
                rules: [
                    "example.com##.banner",
                    "sub.example.com,~sub2.sub.example.com#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negated exception drops unrelated restrictions",
                rules: [
                    "##.banner",
                    "bad.com#@#.banner",
                    "~example.org#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["example.org"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "negated exception keeps related restrictions",
                rules: [
                    "##.banner",
                    "sub.example.org#@#.banner",
                    "~example.org#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["example.org"],
                        restrictedDomains: ["sub.example.org"]
                    )
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16_4
            ),
            TestCase(
                name: "negated exception drops restrictions on old Safari",
                rules: [
                    "##.banner",
                    "sub.example.org#@#.banner",
                    "~example.org#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["example.org"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "css rule with path drops mixed restrictions",
                rules: [
                    "[$path=/news]example.com##.banner",
                    "sub.example.com#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16_4
            ),
            TestCase(
                name: "scriptlet rule with negated wildcard exception",
                rules: [
                    #"google.com#%#//scriptlet("x")"#,
                    "~sub.google.*#@%#//scriptlet()",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["sub.google.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "scriptlet rule with mixed wildcard exception",
                rules: [
                    #"google.*#%#//scriptlet("x")"#,
                    "google.com,~sub.google.*#@%#//scriptlet()",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["google.*"],
                        restrictedDomains: ["google.com"]
                    ),
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["sub.google.com"]
                    ),
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16_4
            ),
            TestCase(
                name: "css rule with mixed wildcard exception",
                rules: [
                    "google.*##.banner",
                    "google.com,~sub.google.*#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["google.*"],
                        restrictedDomains: ["google.com"]
                    ),
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["sub.google.com"]
                    ),
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16_4
            ),
            TestCase(
                name: "concrete rule with mixed wildcard exception",
                rules: [
                    #"google.com#%#//scriptlet("x")"#,
                    "sub.google.*,~sub2.sub.google.com#@%#//scriptlet()",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["google.com"],
                        restrictedDomains: ["sub.google.com"]
                    ),
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["sub2.sub.google.com"]
                    ),
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16_4
            ),
            TestCase(
                name: "carve-out stays within rule domain",
                rules: [
                    #"google.com#%#//scriptlet("abort-on-property-read", "alert")"#,
                    "sub.google.*,~deep.sub.google.*#@%#//scriptlet()",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent:
                            #"//scriptlet("abort-on-property-read", "alert")"#,
                        permittedDomains: ["google.com"],
                        restrictedDomains: ["sub.google.com"]
                    ),
                    ExpectedRule(
                        cosmeticContent:
                            #"//scriptlet("abort-on-property-read", "alert")"#,
                        permittedDomains: ["deep.sub.google.com"]
                    ),
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16_4
            ),
            TestCase(
                name: "css carve-out stays within rule domain",
                rules: [
                    "google.com##.banner",
                    "sub.google.*,~deep.sub.google.*#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["google.com"],
                        restrictedDomains: ["sub.google.com"]
                    ),
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["deep.sub.google.com"]
                    ),
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16_4
            ),
            TestCase(
                name: "wildcard exception is narrowed to concrete rule domain",
                rules: [
                    "google.by##.banner",
                    "sub.google.*#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["google.by"],
                        restrictedDomains: ["sub.google.by"]
                    )
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16_4
            ),
            TestCase(
                name: "narrowed wildcard exception keeps neighbor domain",
                rules: [
                    #"www.google.*,sub.mail.google.com#%#//scriptlet("x")"#,
                    "google.com,~mail.google.com#@%#//scriptlet()",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: [
                            "www.google.*",
                            "sub.mail.google.com",
                        ],
                        restrictedDomains: ["www.google.com"]
                    )
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16_4
            ),
            TestCase(
                name: "fully negated exception does not split wildcard rule",
                rules: [
                    "www.google.*##.banner",
                    "google.com,~www.google.com#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["www.google.*"]
                    )
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16_4
            ),
            TestCase(
                name: "css rule with negated wildcard exception",
                rules: [
                    "google.com##.banner",
                    "~sub.google.*#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["sub.google.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "wildcard css rule with negated wildcard exception",
                rules: [
                    "google.*##.banner",
                    "~sub.google.*#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["sub.google.*"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "concrete multi-psl rule with negated wildcard exception",
                rules: [
                    "google.co.uk##.banner",
                    "~sub.google.*#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["sub.google.co.uk"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "multiple negated-only exceptions intersection",
                rules: [
                    "##.banner",
                    "~example.org#@#.banner",
                    "~example.com#@#.banner",
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "multiple negated domains in one exception",
                rules: [
                    "##.banner",
                    "~example.com,~sub.example.com#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "degenerate mixed exception leaves generic rule unchanged",
                rules: [
                    "##.banner",
                    "example.com,~example.com#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(cosmeticContent: ".banner")
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "degenerate mixed subdomain exception leaves generic rule unchanged",
                rules: [
                    "##.banner",
                    "sub.example.com,~example.com#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(cosmeticContent: ".banner")
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "nested exception domains are canonicalized",
                rules: [
                    "##.banner",
                    "example.com,sub.example.com#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        restrictedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "nested restricted domains are canonicalized",
                rules: [
                    "##.banner",
                    "sub.example.com#@#.banner",
                    "example.com,~sub.example.com#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        restrictedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "nested restricted domains from multiple exceptions are canonicalized",
                rules: [
                    "##.banner",
                    "sub.example.com#@#.banner",
                    "example.com#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        restrictedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "mixed exception on equal rule domain creates carve-out",
                rules: [
                    "example.com##.banner",
                    "example.com,~sub.example.com#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["sub.example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "mixed exception on equal rule domain creates carve-out on Safari 16.3",
                rules: [
                    "example.com##.banner",
                    "example.com,~sub.example.com#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["sub.example.com"]
                    )
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16
            ),
            TestCase(
                name: "mixed exception on equal rule domain creates carve-out on Safari 16.4",
                rules: [
                    "example.com##.banner",
                    "example.com,~sub.example.com#@#.banner",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner",
                        permittedDomains: ["sub.example.com"]
                    )
                ],
                expectedErrorsCount: 0,
                version: SafariVersion.safari16_4
            ),
            TestCase(
                name: "negated-only exception that does not overlap domain rule removes it",
                rules: [
                    "example.org##.banner",
                    "~example.com#@#.banner",
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "multiple exception kinds applied in order",
                rules: [
                    #"example.org,example.com,example.net#%#//scriptlet("x", "a")"#,
                    "example.org#@%#//scriptlet()",
                    #"example.com#@%#//scriptlet("x")"#,
                    #"example.net#@%#//scriptlet("x", "a")"#,
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "multiple exception kinds applied in reverse order",
                rules: [
                    #"example.org,example.com,example.net#%#//scriptlet("x", "a")"#,
                    #"example.net#@%#//scriptlet("x", "a")"#,
                    #"example.com#@%#//scriptlet("x")"#,
                    "example.org#@%#//scriptlet()",
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "multiple mixed scriptlet exceptions on domain rule",
                rules: [
                    #"example.org,example.com,example.net#%#//scriptlet("x")"#,
                    #"example.org,~sub.example.org#@%#//scriptlet("x")"#,
                    #"example.com,~sub.example.com#@%#//scriptlet("x")"#,
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: [
                            "sub.example.org",
                            "sub.example.com",
                            "example.net",
                        ]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "multiple mixed scriptlet exceptions on generic rule",
                rules: [
                    #"#%#//scriptlet("x")"#,
                    "example.com,~sub.example.com#@%#//scriptlet()",
                    "example.org,~sub.example.org#@%#//scriptlet()",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        restrictedDomains: ["example.com", "example.org"]
                    ),
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["sub.example.org"]
                    ),
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["sub.example.com"]
                    ),
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "scriptlet argument signature does not collide on separator chars",
                rules: [
                    #"example.com#%#//scriptlet("x", "a|b", "c")"#,
                    #"example.com#@%#//scriptlet("x", "a", "b|c")"#,
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x", "a|b", "c")"#,
                        permittedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "scriptlet argument signature supports unusual characters",
                rules: [
                    #"example.com#%#//scriptlet("x", "a|b", "c:d", "e,f")"#,
                    #"example.com#@%#//scriptlet('x', 'a|b', 'c:d', 'e,f')"#,
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "scriptlet argument signature supports escaped quotes and backslashes",
                rules: [
                    #"example.com#%#//scriptlet("x", "a\"b", "c\\d")"#,
                    #"example.com#@%#//scriptlet('x', 'a"b', 'c\\d')"#,
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "scriptlet argument signature supports unicode",
                rules: [
                    #"example.com#%#//scriptlet("x", "привет", "мир")"#,
                    #"example.com#@%#//scriptlet('x', 'привет', 'мир')"#,
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "scriptlet argument signature distinguishes unicode arguments",
                rules: [
                    #"example.com#%#//scriptlet("x", "привет")"#,
                    #"example.com#@%#//scriptlet("x", "пока")"#,
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x", "привет")"#,
                        permittedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "missing scriptlet argument does not match empty argument exception",
                rules: [
                    #"example.com#%#//scriptlet("x")"#,
                    #"example.com#@%#//scriptlet("x", "")"#,
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "empty scriptlet argument matches exact empty argument exception",
                rules: [
                    #"example.com#%#//scriptlet("x", "")"#,
                    #"example.com#@%#//scriptlet("x", "")"#,
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "empty scriptlet argument matches name-only exception",
                rules: [
                    #"example.com#%#//scriptlet("x", "")"#,
                    #"example.com#@%#//scriptlet("x")"#,
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "scriptlet without arguments matches name-only exception",
                rules: [
                    #"example.com#%#//scriptlet("x")"#,
                    #"example.com#@%#//scriptlet("x")"#,
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "malformed scriptlet exceptions do not disable valid rules",
                rules: [
                    #"example.org#%#//scriptlet("x")"#,
                    "#@%#//scriptlet(",
                    #"#@%#//scriptlet("x""#,
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: #"//scriptlet("x")"#,
                        permittedDomains: ["example.org"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "quoted empty scriptlet name disables all scriptlets",
                rules: [
                    #"example.org#%#//scriptlet("x")"#,
                    "#@%#//scriptlet('')",
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "malformed scriptlet exception exact content fallback",
                rules: [
                    #"example.org#%#//scriptlet("x""#,
                    #"example.org#@%#//scriptlet("x""#,
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "ubo scriptlet exception converted end-to-end",
                rules: [
                    "example.com##+js(noeval)",
                    "example.com#@#+js(noeval)",
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "ubo empty scriptlet exception converted end-to-end",
                rules: [
                    "example.org##+js(noeval)",
                    "example.org#@#+js()",
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "abp snippet exception converted end-to-end",
                rules: [
                    "example.org#$#hide-if-contains .ad",
                    "example.org#@$#hide-if-contains .ad",
                ],
                expectedRules: [],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "css injection exception with negated domain",
                rules: [
                    "example.org,example.com#$#.banner { display: none }",
                    "~example.com#@$#.banner { display: none }",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner { display: none }",
                        permittedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "extended css exception with multiple negated domains",
                rules: [
                    "##.banner:has(a)",
                    "~example.com,~sub.example.com#@?#.banner:has(a)",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: ".banner:has(a)",
                        permittedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
            TestCase(
                name: "regular script exception with negated domain",
                rules: [
                    "example.org,example.com#%#console.log('1')",
                    "~example.com#@%#console.log('1')",
                ],
                expectedRules: [
                    ExpectedRule(
                        cosmeticContent: "console.log('1')",
                        permittedDomains: ["example.com"]
                    )
                ],
                expectedErrorsCount: 0
            ),
        ]

        for testCase in testCases {
            let errorsCounter = ErrorsCounter()

            var rules = RuleFactory.createRules(
                lines: testCase.rules,
                for: testCase.version,
                errorsCounter: errorsCounter
            )

            // TODO: Add tests for different Safari versions
            // Filter out CSS exceptions and $badfilter.
            rules = RuleFactory.filterOutExceptions(from: rules, version: testCase.version)

            XCTAssertEqual(testCase.expectedErrorsCount, errorsCounter.getCount())
            XCTAssertEqual(testCase.expectedRules.count, rules.count, testCase.name)

            if testCase.expectedRules.count == rules.count {
                for (index, expectedRule) in testCase.expectedRules.enumerated() {
                    let rule = rules[index]

                    XCTAssertEqual(
                        expectedRule.permittedDomains,
                        rule.permittedDomains,
                        testCase.name
                    )
                    XCTAssertEqual(
                        expectedRule.restrictedDomains,
                        rule.restrictedDomains,
                        testCase.name
                    )

                    if expectedRule.networkPattern != nil {
                        XCTAssertTrue(rule is NetworkRule, testCase.name)
                        let networkRule = rule as! NetworkRule
                        XCTAssertEqual(
                            expectedRule.networkPattern!,
                            networkRule.urlRuleText,
                            testCase.name
                        )
                    } else if expectedRule.cosmeticContent != nil {
                        XCTAssertTrue(rule is CosmeticRule, testCase.name)
                        let cosmeticRule = rule as! CosmeticRule
                        XCTAssertEqual(
                            expectedRule.cosmeticContent!,
                            cosmeticRule.content,
                            testCase.name
                        )
                    }
                }
            }
        }
    }

    func testCarveOutPreservesRuleMetadata() throws {
        func makeRules(_ lines: [String]) -> [CosmeticRule] {
            var rules = RuleFactory.createRules(lines: lines, for: .safari16_4)
            rules = RuleFactory.filterOutExceptions(from: rules, version: .safari16_4)
            return rules.compactMap { $0 as? CosmeticRule }
        }

        let extendedCssRules = makeRules([
            "#?#.banner:has(a)",
            "example.com,~sub.example.com#@?#.banner:has(a)",
        ])
        XCTAssertEqual(extendedCssRules.count, 2)
        XCTAssertTrue(extendedCssRules.allSatisfy(\.isExtendedCss))
        XCTAssertEqual(extendedCssRules[1].permittedDomains, ["sub.example.com"])

        let injectCssRules = makeRules([
            "#$#.banner { display: none }",
            "example.com,~sub.example.com#@$#.banner { display: none }",
        ])
        XCTAssertEqual(injectCssRules.count, 2)
        XCTAssertTrue(injectCssRules.allSatisfy(\.isInjectCss))
        XCTAssertEqual(injectCssRules[1].permittedDomains, ["sub.example.com"])

        let scriptRules = makeRules([
            "#%#console.log('1')",
            "example.com,~sub.example.com#@%#console.log('1')",
        ])
        XCTAssertEqual(scriptRules.count, 2)
        XCTAssertTrue(scriptRules.allSatisfy(\.isScript))
        XCTAssertTrue(scriptRules.allSatisfy { !$0.isScriptlet })
        XCTAssertEqual(scriptRules[1].permittedDomains, ["sub.example.com"])

        let pathRules = makeRules([
            #"[$path=/foo]example.com#%#//scriptlet("x")"#,
            "sub.example.com,~sub2.sub.example.com#@%#//scriptlet()",
        ])
        XCTAssertEqual(pathRules.count, 2)
        XCTAssertTrue(pathRules.allSatisfy { $0.pathModifier == "/foo" })
        XCTAssertTrue(pathRules.allSatisfy { $0.pathRegExpSource != nil })
        XCTAssertEqual(pathRules[1].permittedDomains, ["sub2.sub.example.com"])
    }
}
