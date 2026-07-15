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

    // -------------------------------------------------------------------------
    /// The fail-fast contract (item 5): a single invalid field fails the *whole*
    /// load rather than silently dropping the offending Rule. Each case is an
    /// otherwise-valid single-Rule config with exactly one defect.
    func testParse_InvalidRule_FailsTheEntireLoad() {
        let tabIndented = [
            "rules:",
            "  - name: Tabbed",
            "\tdevice_id: AA:BB:CC:DD:EE:FF",
            "    display: 1",
            "    input: 15",
            "    trigger: connect",
        ].joined(separator: "\n")

        let cases: [(label: String, yaml: String)] = [
            ("misspelled trigger", ruleYAML(trigger: "conect")),
            ("non-positive display", ruleYAML(display: "0")),
            ("out-of-range input", ruleYAML(input: "256")),
            ("malformed MAC", ruleYAML(deviceID: "AA:BB:CC:DD:EE")),
            ("unknown source", ruleYAML(source: "bluetoth")),
            ("tab indentation", tabIndented),
        ]

        for testCase in cases {
            XCTAssertNil(
                ConfigLoader.parse(testCase.yaml),
                "expected '\(testCase.label)' to fail the load"
            )
        }
    }

    // -------------------------------------------------------------------------
    /// Two Rules that share a `name` collide in the Switch Orchestrator's
    /// debounce keying, so a duplicate name is a config error, not a silent
    /// drop — the whole load fails.
    func testParse_DuplicateRuleNames_FailsTheLoad() {
        let yaml = [
            "rules:",
            "  - name: Shared",
            "    device_id: AA:BB:CC:DD:EE:FF",
            "    display: 1",
            "    input: 15",
            "    trigger: connect",
            "  - name: Shared",
            "    device_id: 11:22:33:44:55:66",
            "    display: 2",
            "    input: 17",
            "    trigger: disconnect",
        ].joined(separator: "\n")

        XCTAssertNil(ConfigLoader.parse(yaml))
    }

    // -------------------------------------------------------------------------
    /// Sequence items written at column 0 (`- name:` flush against the `rules:`
    /// key) are a common, legal YAML style and must parse, not be swallowed as
    /// top-level lines.
    func testParse_ZeroIndentSequenceItems_ParseCorrectly() {
        let yaml = [
            "rules:",
            "- name: Flat",
            "  device_id: aa:bb:cc:dd:ee:ff",
            "  display: 3",
            "  input: 15",
            "  trigger: connect",
        ].joined(separator: "\n")

        guard let rule = ConfigLoader.parse(yaml)?.rules.first else {
            XCTFail("zero-indent sequence item produced no rule")
            return
        }
        XCTAssertEqual(rule.name, "Flat")
        XCTAssertEqual(rule.deviceIdentifier, "AA:BB:CC:DD:EE:FF")
        XCTAssertEqual(rule.display, 3)
    }

    // -------------------------------------------------------------------------
    /// Single-quoted values are stripped symmetrically with double-quoted ones,
    /// so `'AA:BB:CC:DD:EE:FF'` reaches MAC validation without its quotes.
    func testParse_SingleQuotedValues_StripSymmetrically() {
        let yaml = [
            "rules:",
            "  - name: 'Quoted keyboard'",
            "    device_id: 'AA:BB:CC:DD:EE:FF'",
            "    display: 1",
            "    input: 15",
            "    trigger: connect",
        ].joined(separator: "\n")

        guard let rule = ConfigLoader.parse(yaml)?.rules.first else {
            XCTFail("single-quoted values produced no rule")
            return
        }
        XCTAssertEqual(rule.name, "Quoted keyboard")
        XCTAssertEqual(rule.deviceIdentifier, "AA:BB:CC:DD:EE:FF")
    }

    // -------------------------------------------------------------------------
    /// Builds a single-Rule config, indent-2 style, with each field overridable
    /// so a test can inject exactly one defect. `source` is omitted from the
    /// YAML when nil so the parser's default applies.
    private func ruleYAML(
        name: String = "Probe",
        source: String? = nil,
        deviceID: String = "AA:BB:CC:DD:EE:FF",
        display: String = "1",
        input: String = "15",
        trigger: String = "connect"
    ) -> String {
        var lines = ["rules:", "  - name: \(name)"]
        if let source {
            lines.append("    source: \(source)")
        }
        lines.append("    device_id: \(deviceID)")
        lines.append("    display: \(display)")
        lines.append("    input: \(input)")
        lines.append("    trigger: \(trigger)")
        return lines.joined(separator: "\n")
    }
}
