import ContentBlockerConverter
import Foundation
import XCTest

@testable import FilterEngine

final class FilterRuleTests: XCTestCase {
    // MARK: - Codable

    func testDecodeJSONWithoutIsGeneric() throws {
        let json = """
            {
              "action" : 16,
              "urlPattern" : "*",
              "priority" : 0,
              "permittedDomains" : [
                "example.org"
              ],
              "restrictedDomains" : [

              ],
              "cosmeticContent" : ".banner"
            }
            """

        let rule = try JSONDecoder().decode(
            FilterRule.self,
            from: Data(json.utf8)
        )

        XCTAssertFalse(rule.isGeneric)
        XCTAssertEqual(rule.action, [.cssDisplayNone])
        XCTAssertEqual(rule.urlPattern, "*")
        XCTAssertEqual(rule.priority, 0)
        XCTAssertEqual(rule.permittedDomains, ["example.org"])
        XCTAssertEqual(rule.restrictedDomains, [])
        XCTAssertEqual(rule.cosmeticContent, ".banner")
    }

    func testEncodeDecodeJSONPreservesIsGeneric() throws {
        let rule = FilterRule(
            action: [.cssDisplayNone],
            urlPattern: "*",
            urlRegex: nil,
            pathRegex: nil,
            priority: 0,
            permittedDomains: ["example.org"],
            restrictedDomains: [],
            isGeneric: true,
            cosmeticContent: ".banner"
        )

        let data = try JSONEncoder().encode(rule)
        let decoded = try JSONDecoder().decode(FilterRule.self, from: data)

        XCTAssertTrue(decoded.isGeneric)
        XCTAssertEqual(decoded.permittedDomains, ["example.org"])
        XCTAssertEqual(decoded.cosmeticContent, ".banner")
    }
    // MARK: - Init from rules

    func testInitFromRule() {
        struct TestCase {
            let ruleText: String
            var expectedError: Bool = false
            var expectedAction: Action?
            var safariVersion = SafariVersion.safari16_4
            var expectedUrlPattern: String?
            var expectedUrlRegex: String?
            var expectedPathRegex: String?
            var expectedPriority: UInt8 = 1
            var expectedPermittedDomains: [String]? = []
            var expectedRestrictedDomains: [String]? = []
            var expectedIsGeneric: Bool?
            var expectedCosmeticContent: String?
        }

        let testCases: [TestCase] = [
            TestCase(
                ruleText: "@@||example.org^$elemhide",
                expectedAction: [.disableCSS],
                expectedUrlPattern: "||example.org^",
                expectedUrlRegex: "^[^:]+://+([^:/]+\\.)?example\\.org[/:]"
            ),
            TestCase(
                ruleText: "@@||example.org^$elemhide,jsinject",
                expectedAction: [.disableCSS, .disableScript],
                expectedUrlPattern: "||example.org^",
                expectedUrlRegex: "^[^:]+://+([^:/]+\\.)?example\\.org[/:]"
            ),
            TestCase(
                ruleText: "##.banner",
                expectedAction: [.cssDisplayNone],
                expectedUrlPattern: "*",
                expectedPriority: 0,
                expectedIsGeneric: true,
                expectedCosmeticContent: ".banner"
            ),
            TestCase(
                // Not a whitelist network rule
                ruleText: "example.org#@#.banner",
                expectedError: true
            ),
            TestCase(
                ruleText: "@@||example.com^$jsinject",
                expectedAction: [.disableScript],
                expectedUrlPattern: "||example.com^",
                expectedUrlRegex: "^[^:]+://+([^:/]+\\.)?example\\.com[/:]",
                expectedPriority: 1
            ),
            TestCase(
                ruleText: "@@||example.com^$specifichide",
                expectedAction: [.disableSpecificCSS],
                expectedUrlPattern: "||example.com^",
                expectedUrlRegex: "^[^:]+://+([^:/]+\\.)?example\\.com[/:]",
                expectedPriority: 1
            ),
            TestCase(
                ruleText: "example.org#$#div[id^=\"imAd_\"] { visibility: hidden!important; }",
                expectedAction: [.cssInject],
                expectedUrlPattern: "*",
                expectedPriority: 0,
                expectedPermittedDomains: ["example.org"],
                expectedCosmeticContent: "div[id^=\"imAd_\"] { visibility: hidden!important; }"
            ),
            TestCase(
                // Not a whitelist rule
                ruleText: "||example.org^$third-party",
                expectedError: true
            ),
            TestCase(
                // Does not unblock anything cosmetic
                ruleText: "@@||example.org^$important",
                expectedError: true
            ),
            TestCase(
                // $method modifier is not supported
                ruleText: "@@||example.org^$document,method=post",
                expectedError: true
            ),
            TestCase(
                ruleText: "@@||example.org^$important,elemhide",
                expectedAction: [.disableCSS],
                expectedUrlPattern: "||example.org^",
                expectedUrlRegex: "^[^:]+://+([^:/]+\\.)?example\\.org[/:]",
                expectedPriority: 2
            ),
            TestCase(
                // Not a whitelist rule
                ruleText: "||example.org^$important",
                expectedError: true
            ),
            TestCase(
                ruleText: "[$domain=example.org|~example.com]##.banner",
                expectedAction: [.cssDisplayNone],
                expectedUrlPattern: "*",
                expectedUrlRegex: nil,
                expectedPriority: 0,
                expectedPermittedDomains: ["example.org"],
                expectedRestrictedDomains: ["example.com"],
                expectedIsGeneric: false,
                expectedCosmeticContent: ".banner"
            ),
            TestCase(
                ruleText: "[$path=/]##.banner",
                expectedAction: [.cssDisplayNone],
                expectedUrlPattern: "*",
                expectedPathRegex: "\\/",
                expectedPriority: 0,
                expectedCosmeticContent: ".banner"
            ),
            TestCase(
                ruleText: "##div:has(.banner)",
                expectedAction: [.cssDisplayNone],
                expectedUrlPattern: "*",
                expectedPriority: 0,
                expectedCosmeticContent: "div:has(.banner)"
            ),
            TestCase(
                ruleText: "##div:is(.banner)",
                expectedAction: [.cssDisplayNone],
                expectedUrlPattern: "*",
                expectedPriority: 0,
                expectedCosmeticContent: "div:is(.banner)"
            ),
            TestCase(
                ruleText: "##div:contains(banner)",
                expectedAction: [.cssDisplayNone, .extendedCSS],
                expectedUrlPattern: "*",
                expectedPriority: 0,
                expectedCosmeticContent: "div:contains(banner)"
            ),
            TestCase(
                ruleText: "#$#div:contains(banner) { display: none; }",
                expectedAction: [.cssInject, .extendedCSS],
                expectedUrlPattern: "*",
                expectedPriority: 0,
                expectedCosmeticContent: "div:contains(banner) { display: none; }"
            ),
        ]

        for testCase in testCases {
            do {
                let rule = try RuleFactory.createRule(
                    ruleText: testCase.ruleText,
                    for: testCase.safariVersion
                )
                let filterRule = try FilterRule(from: rule!)

                let msg = "Rule (\(testCase.ruleText)) does not match expected"

                XCTAssertEqual(filterRule.action, testCase.expectedAction, msg)
                XCTAssertEqual(filterRule.urlPattern, testCase.expectedUrlPattern, msg)
                XCTAssertEqual(filterRule.urlRegex, testCase.expectedUrlRegex, msg)
                XCTAssertEqual(filterRule.priority, testCase.expectedPriority, msg)
                XCTAssertEqual(filterRule.permittedDomains, testCase.expectedPermittedDomains, msg)
                XCTAssertEqual(
                    filterRule.restrictedDomains,
                    testCase.expectedRestrictedDomains,
                    msg
                )
                if let expectedIsGeneric = testCase.expectedIsGeneric {
                    XCTAssertEqual(filterRule.isGeneric, expectedIsGeneric, msg)
                }
                XCTAssertEqual(filterRule.cosmeticContent, testCase.expectedCosmeticContent, msg)
                XCTAssertFalse(
                    testCase.expectedError,
                    "Unexpected success for rule: \(testCase.ruleText)"
                )
            } catch {
                XCTAssertTrue(
                    testCase.expectedError,
                    "Unexpected error for rule: \(testCase.ruleText)"
                )
            }
        }
    }
}
