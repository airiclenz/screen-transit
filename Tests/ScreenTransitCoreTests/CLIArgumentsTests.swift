import XCTest
@testable import ScreenTransitCore

final class CLIArgumentsTests: CoreTestCase {

    // -------------------------------------------------------------------------
    /// A well-formed `--test <display> <input>` invocation yields both operands.
    func testParseTest_ValidPair_ReturnsOperands() {
        let parsed = CLIArguments.parseTest(["--test", "1", "15"])

        XCTAssertEqual(parsed?.display, 1)
        XCTAssertEqual(parsed?.input, 15)
    }

    // -------------------------------------------------------------------------
    /// Regression: a negative input code used to force `UInt16(-1)` in
    /// `DDCService.setInput` and crash. It must now be rejected before it gets
    /// there.
    func testParseTest_NegativeInput_ReturnsNil() {
        XCTAssertNil(CLIArguments.parseTest(["--test", "1", "-1"]))
    }

    // -------------------------------------------------------------------------
    /// Input codes above the 0...255 VCP range are rejected.
    func testParseTest_InputAboveRange_ReturnsNil() {
        XCTAssertNil(CLIArguments.parseTest(["--test", "1", "300"]))
    }

    // -------------------------------------------------------------------------
    /// Values beyond the `UInt16` scale never reach the conversion.
    func testParseTest_UInt16ScaleInput_ReturnsNil() {
        XCTAssertNil(CLIArguments.parseTest(["--test", "1", "65536"]))
    }

    // -------------------------------------------------------------------------
    /// A display index below 1 does not map onto the 1-based enumeration.
    func testParseTest_DisplayBelowMinimum_ReturnsNil() {
        XCTAssertNil(CLIArguments.parseTest(["--test", "0", "15"]))
    }

    // -------------------------------------------------------------------------
    /// `--test` with only one operand is incomplete and must be rejected.
    func testParseTest_MissingSecondOperand_ReturnsNil() {
        XCTAssertNil(CLIArguments.parseTest(["--test", "1"]))
    }

    // -------------------------------------------------------------------------
    /// Non-numeric operands cannot be parsed into a switch target.
    func testParseTest_NonNumericOperand_ReturnsNil() {
        XCTAssertNil(CLIArguments.parseTest(["--test", "one", "fifteen"]))
    }

    // -------------------------------------------------------------------------
    /// Without `--test` present there is nothing to parse.
    func testParseTest_FlagAbsent_ReturnsNil() {
        XCTAssertNil(CLIArguments.parseTest(["--list-displays"]))
    }
}
