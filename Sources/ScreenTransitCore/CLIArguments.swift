import Foundation

public enum CLIArguments {

    // =========================================================================
    /// Lowest valid display index (1-based, matching the config `display` rule).
    public static let minimumDisplay = 1

    // =========================================================================
    /// Inclusive DDC/CI VCP input-code range (mirrors the config `input` rule).
    public static let inputRange = 0...255

    // -------------------------------------------------------------------------
    /// Parses the `--test <display> <input>` operands from an argument list.
    /// Returns nil unless `--test` is present with two following values that
    /// both parse as integers, `display >= 1`, and `input` is in 0...255.
    /// Guarding the `Int` → `UInt16` conversion here means the only interactive
    /// entry point to `DDCService.setInput` can no longer crash on a negative
    /// or out-of-range input code (the config path already validates 0–255).
    public static func parseTest(
        _ arguments: [String]
    ) -> (display: Int, input: Int)? {
        guard let testIndex = arguments.firstIndex(of: "--test"),
              testIndex + 2 < arguments.count,
              let display = Int(arguments[testIndex + 1]),
              let input = Int(arguments[testIndex + 2]),
              display >= minimumDisplay,
              inputRange.contains(input) else {
            return nil
        }

        return (display: display, input: input)
    }
}
