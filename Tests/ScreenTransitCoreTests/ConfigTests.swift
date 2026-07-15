import XCTest
@testable import ScreenTransitCore

// =============================================================================
/// Characterization tests pinning the *current accepted* behavior of
/// `ConfigLoader.parse` before item 5 changes the rejection semantics. These
/// tests deliberately assert only what must survive that change — they never
/// assert that an invalid Rule is silently dropped (that is item 5's concern).
final class ConfigTests: CoreTestCase {

    // -------------------------------------------------------------------------
    /// A two-Rule config exercises the accepting path end to end: a double-quoted
    /// MAC with an inline comment, a Rule using the legacy `bluetooth_mac` key,
    /// device identifiers normalised to the canonical form, and `source`
    /// defaulting to "bluetooth" when omitted.
    func testParse_TwoRuleConfig_ParsesBothRulesNormalisedWithDefaultSource() {
        let yaml = [
            "rules:",
            "  - name: \"Keyboard connect\"",
            "    device_id: \"aa:bb:cc:dd:ee:ff\"  # primary keyboard",
            "    display: 1",
            "    input: 15",
            "    trigger: connect",
            "  - name: Legacy mouse",
            "    bluetooth_mac: 11-22-33-44-55-66",
            "    display: 2",
            "    input: 17",
            "    trigger: disconnect",
        ].joined(separator: "\n")

        let config = ConfigLoader.parse(yaml)

        guard let rules = config?.rules, rules.count == 2 else {
            XCTFail("Expected exactly two parsed rules")
            return
        }
        XCTAssertEqual(rules[0].name, "Keyboard connect")
        XCTAssertEqual(rules[0].source, "bluetooth")
        XCTAssertEqual(rules[0].deviceIdentifier, "AA:BB:CC:DD:EE:FF")
        XCTAssertEqual(rules[0].display, 1)
        XCTAssertEqual(rules[0].input, 15)
        XCTAssertEqual(rules[0].trigger, .connect)

        XCTAssertEqual(rules[1].name, "Legacy mouse")
        XCTAssertEqual(rules[1].source, "bluetooth")
        XCTAssertEqual(rules[1].deviceIdentifier, "11:22:33:44:55:66")
        XCTAssertEqual(rules[1].display, 2)
        XCTAssertEqual(rules[1].input, 17)
        XCTAssertEqual(rules[1].trigger, .disconnect)
    }

    // -------------------------------------------------------------------------
    /// The Delay Window is clamped to 0–30 s; an absent key or a non-numeric
    /// value falls back to the 1.0 s default.
    func testParse_DelayValues_ClampedIntoRange() {
        let cases: [(value: String, expected: Double)] = [
            ("", 1.0),      // empty value → default
            ("abc", 1.0),   // non-numeric → default
            ("-5", 0.0),    // below range → clamped up to 0
            ("100", 30.0),  // above range → clamped down to 30
            ("2.5", 2.5),   // in range → unchanged
        ]

        for testCase in cases {
            guard let config = ConfigLoader.parse("delay: \(testCase.value)") else {
                XCTFail("delay '\(testCase.value)' produced a nil config")
                continue
            }

            XCTAssertEqual(
                config.delay,
                testCase.expected,
                accuracy: 0.0001,
                "delay '\(testCase.value)'"
            )
        }
    }

    // -------------------------------------------------------------------------
    /// A `rules:` key present but with no entries is the documented "running
    /// idle" path: a non-nil config with zero rules and the default Delay Window.
    func testParse_RulesPresentButEmpty_ReturnsIdleConfigWithNoRules() {
        guard let config = ConfigLoader.parse("rules:") else {
            XCTFail("Empty rules list produced a nil config")
            return
        }

        XCTAssertEqual(config.rules.count, 0)
        XCTAssertEqual(config.delay, 1.0, accuracy: 0.0001)
    }

    // -------------------------------------------------------------------------
    /// Trigger parsing accepts exactly `connect` and `disconnect`, mapping each
    /// to its enum case.
    func testParse_TriggerValues_AcceptsConnectAndDisconnect() {
        let cases: [(raw: String, expected: SwitchRule.Trigger)] = [
            ("connect", .connect),
            ("disconnect", .disconnect),
        ]

        for testCase in cases {
            let yaml = [
                "rules:",
                "  - name: Probe",
                "    device_id: AA:BB:CC:DD:EE:FF",
                "    display: 1",
                "    input: 15",
                "    trigger: \(testCase.raw)",
            ].joined(separator: "\n")

            guard let rule = ConfigLoader.parse(yaml)?.rules.first else {
                XCTFail("trigger '\(testCase.raw)' produced no rule")
                continue
            }

            XCTAssertEqual(rule.trigger, testCase.expected)
        }
    }
}
