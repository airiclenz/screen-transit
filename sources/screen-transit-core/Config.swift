import Foundation

public struct ScreenTransitConfig {

    // =========================================================================
    /// Seconds to wait before executing a DDC/CI command after a trigger event.
    let delay: Double

    // =========================================================================
    /// Ordered list of rules that map trigger events to display input switches.
    public let rules: [SwitchRule]

    // =========================================================================
    /// A configuration with no rules — the daemon's idle posture. Used when a
    /// config file fails to load: the daemon logs the descriptive error and
    /// stays up idle with this config rather than exiting into a launchd
    /// `KeepAlive` crash loop. Mirrors the documented empty-rules case.
    public static let empty = ScreenTransitConfig(delay: 1.0, rules: [])
}

public struct SwitchRule {

    // =========================================================================
    /// Human-readable label for this rule, used in log output.
    public let name: String

    // =========================================================================
    /// Event source type that this rule responds to (e.g. "bluetooth").
    public let source: String

    // =========================================================================
    /// Source-specific device identifier (MAC address for Bluetooth).
    public let deviceIdentifier: String

    // =========================================================================
    /// Target display number as reported by m1ddc display list (1-based).
    public let display: Int

    // =========================================================================
    /// DDC/CI VCP 0x60 input source code to switch to.
    public let input: Int

    // =========================================================================
    /// Whether this rule fires on device connect or disconnect.
    public let trigger: Trigger

    public enum Trigger: String {
        case connect
        case disconnect
    }
}

public enum ConfigLoader {

    // -------------------------------------------------------------------------
    /// Reads, parses, and validates a YAML configuration file at the given path.
    public static func load(from path: URL) -> ScreenTransitConfig? {
        guard let content = try? String(
            contentsOf: path,
            encoding: .utf8
        ) else {
            Log.error("Cannot read config file: \(path.path)")
            return nil
        }

        return parse(content)
    }

    // -------------------------------------------------------------------------
    /// Parses YAML content string into a validated configuration.
    ///
    /// Internal (not private) so tests can characterise parsing string-in via
    /// `@testable import`, without touching the filesystem through `load(from:)`.
    static func parse(_ content: String) -> ScreenTransitConfig? {
        let lines = content.components(separatedBy: .newlines)
        var delay = 1.0
        var rules: [SwitchRule] = []
        var currentRule: [String: String] = [:]
        var isParsingRules = false

        // Drains the accumulated fields for the current rule into `rules`.
        // Returns false on a validation failure so every caller aborts the
        // whole load — the fail-fast contract: one invalid rule fails the
        // entire config rather than being silently dropped.
        func flushCurrentRule() -> Bool {
            switch flushRule(&currentRule) {
            case .empty:
                return true
            case .invalid:
                return false
            case .valid(let rule):
                rules.append(rule)
                return true
            }
        }

        for line in lines {
            let stripped = line.trimmingCharacters(in: .whitespaces)

            if stripped.isEmpty || stripped.hasPrefix("#") {
                continue
            }

            // YAML forbids tab indentation; the parser measures indentation in
            // spaces only, so a tab-indented line would be silently misread as
            // top-level and mangle the rule set. Reject it with a clear error.
            let leadingWhitespace = line.prefix { $0 == " " || $0 == "\t" }
            if leadingWhitespace.contains("\t") {
                Log.error(
                    "Config uses tab indentation (near '\(stripped)') — "
                        + "indent with spaces (YAML forbids tabs)"
                )
                return nil
            }

            let indentation = leadingWhitespace.count

            if indentation == 0 {
                guard flushCurrentRule() else { return nil }

                // A `- `-prefixed line at column 0 is a rule start once we are
                // inside the `rules:` block — a common, legal YAML sequence
                // style that must be accepted, not swallowed as top-level.
                if isParsingRules && stripped.hasPrefix("- ") {
                    let pair = String(stripped.dropFirst(2))
                    let (key, value) = parseKeyValue(pair)
                    currentRule[key] = value
                    continue
                }

                if stripped.hasPrefix("delay:") {
                    let parsed = Double(extractValue(from: stripped)) ?? 1.0
                    delay = max(0.0, min(parsed, 30.0))
                } else if stripped.hasPrefix("rules:") {
                    isParsingRules = true
                }
                continue
            }

            guard isParsingRules else { continue }

            if stripped.hasPrefix("- ") {
                guard flushCurrentRule() else { return nil }

                let pair = String(stripped.dropFirst(2))
                let (key, value) = parseKeyValue(pair)
                currentRule[key] = value
            } else {
                let (key, value) = parseKeyValue(stripped)
                currentRule[key] = value
            }
        }

        guard flushCurrentRule() else { return nil }

        // Reject duplicate rule names at the end of the load. A Rule is
        // identified by its name in every log line, so two rules sharing a
        // name could not be told apart: a duplicate is a config error — not a
        // rule to silently keep.
        var seenNames: Set<String> = []
        for rule in rules {
            guard seenNames.insert(rule.name).inserted else {
                Log.error(
                    "Duplicate rule name: '\(rule.name)' "
                        + "(rule names must be unique)"
                )
                return nil
            }
        }

        if rules.isEmpty {
            Log.info("Config contains no rules — running idle")
        }

        return ScreenTransitConfig(delay: delay, rules: rules)
    }

    // -------------------------------------------------------------------------
    /// Outcome of draining the accumulated fields for the current rule.
    private enum FlushResult {

        // =====================================================================
        /// No fields were accumulated (nothing to flush).
        case empty

        // =====================================================================
        /// Fields were present but failed validation — fails the whole load.
        case invalid

        // =====================================================================
        /// Fields validated into a complete rule.
        case valid(SwitchRule)
    }

    // -------------------------------------------------------------------------
    /// Validates accumulated fields into a SwitchRule, then clears the
    /// dictionary. Distinguishes an empty accumulator from a validation failure
    /// so an invalid rule propagates out of `parse` as a load failure instead
    /// of being cleared away and silently dropped.
    private static func flushRule(
        _ fields: inout [String: String]
    ) -> FlushResult {
        guard !fields.isEmpty else { return .empty }
        defer { fields.removeAll() }

        guard let rule = buildRule(from: fields) else { return .invalid }
        return .valid(rule)
    }

    // -------------------------------------------------------------------------
    /// Constructs and validates a SwitchRule from parsed YAML key-value pairs.
    private static func buildRule(
        from fields: [String: String]
    ) -> SwitchRule? {
        guard let name = fields["name"] else {
            Log.error("Rule missing required field: name")
            return nil
        }

        let source = fields["source"] ?? EventSourceType.bluetooth

        guard EventSourceType.all.contains(source) else {
            Log.error(
                "Rule '\(name)' has unknown source: '\(source)' "
                    + "(valid: "
                    + EventSourceType.all.sorted().joined(separator: ", ")
                    + ")"
            )
            return nil
        }

        guard let deviceIdentifier = fields["device_id"]
            ?? fields["bluetooth_mac"] else {
            Log.error("Rule '\(name)' missing required field: device_id")
            return nil
        }

        guard let displayString = fields["display"],
              let display = Int(displayString),
              display > 0 else {
            Log.error(
                "Rule '\(name)' missing or invalid field: display "
                    + "(must be a positive integer)"
            )
            return nil
        }

        guard let inputString = fields["input"],
              let input = Int(inputString),
              input >= 0, input <= 255 else {
            Log.error(
                "Rule '\(name)' missing or invalid field: input "
                    + "(must be 0–255)"
            )
            return nil
        }

        guard let triggerString = fields["trigger"],
              let trigger = SwitchRule.Trigger(rawValue: triggerString) else {
            Log.error(
                "Rule '\(name)' missing or invalid trigger "
                    + "(must be 'connect' or 'disconnect')"
            )
            return nil
        }

        let normalisedIdentifier = MACAddress.normalise(deviceIdentifier)

        if source == EventSourceType.bluetooth {
            guard MACAddress.isValid(normalisedIdentifier) else {
                Log.error(
                    "Rule '\(name)' has invalid MAC address: "
                        + "\(deviceIdentifier)"
                )
                return nil
            }
        }

        return SwitchRule(
            name: name,
            source: source,
            deviceIdentifier: normalisedIdentifier,
            display: display,
            input: input,
            trigger: trigger
        )
    }

    // -------------------------------------------------------------------------
    /// Extracts the value portion from a "key: value" YAML line.
    private static func extractValue(from line: String) -> String {
        guard let colonIndex = line.firstIndex(of: ":") else {
            return ""
        }

        let raw = String(line[line.index(after: colonIndex)...])
            .trimmingCharacters(in: .whitespaces)

        return stripQuotesAndComments(raw)
    }

    // -------------------------------------------------------------------------
    /// Splits a "key: value" string into its key and cleaned value components.
    private static func parseKeyValue(
        _ text: String
    ) -> (String, String) {
        guard let colonIndex = text.firstIndex(of: ":") else {
            return (text.trimmingCharacters(in: .whitespaces), "")
        }

        let key = String(text[..<colonIndex])
            .trimmingCharacters(in: .whitespaces)
        let raw = String(text[text.index(after: colonIndex)...])
            .trimmingCharacters(in: .whitespaces)

        return (key, stripQuotesAndComments(raw))
    }

    // -------------------------------------------------------------------------
    /// Removes surrounding quotes and trailing inline comments from a raw value.
    private static func stripQuotesAndComments(
        _ value: String
    ) -> String {
        for quote in ["\"", "'"] as [Character] {
            guard value.hasPrefix(String(quote)) else { continue }

            let content = value.dropFirst()
            if let endQuote = content.firstIndex(of: quote) {
                return String(content[..<endQuote])
            }
            return String(content)
        }

        if let hashIndex = value.firstIndex(of: "#") {
            return String(value[..<hashIndex])
                .trimmingCharacters(in: .whitespaces)
        }

        return value
    }

}
