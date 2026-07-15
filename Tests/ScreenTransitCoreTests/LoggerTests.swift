import XCTest
@testable import ScreenTransitCore

final class LoggerTests: CoreTestCase {

    // -------------------------------------------------------------------------
    /// An ANSI/OSC escape sequence in an externally supplied name (the classic
    /// "set the terminal title" injection against a `tail -f` reader) must reach
    /// the sink as a single, escaped line — no raw ESC or BEL scalar survives.
    func testInfo_MessageWithEscapeSequence_EmitsSingleEscapedLine() {
        Log.info("connect name=\u{1B}]0;pwned\u{07}")

        XCTAssertEqual(logSink.entries.count, 1)
        let message = logSink.messages[0]
        XCTAssertFalse(
            message.unicodeScalars.contains { $0.value == 0x1B },
            "Raw ESC must not reach the sink"
        )
        XCTAssertFalse(
            message.unicodeScalars.contains { $0.value == 0x07 },
            "Raw BEL must not reach the sink"
        )
        XCTAssertTrue(message.contains("\\x1B"))
        XCTAssertTrue(message.contains("\\x07"))
    }

    // -------------------------------------------------------------------------
    /// An embedded newline must be escaped so an attacker cannot forge a second
    /// log entry; the sink receives exactly one entry with no raw newline.
    func testInfo_MessageWithNewline_EmitsSingleLineWithNoRawNewline() {
        Log.info("line one\nline two")

        XCTAssertEqual(logSink.entries.count, 1)
        let message = logSink.messages[0]
        XCTAssertFalse(message.contains("\n"), "Raw newline must not reach the sink")
        XCTAssertTrue(message.contains("\\x0A"))
    }

    // -------------------------------------------------------------------------
    /// Debug lines are suppressed entirely when debug mode is off (the default);
    /// the sink is never called.
    func testDebug_WhenDebugDisabled_EmitsNothing() {
        Log.isDebugEnabled = false

        Log.debug("should not appear")

        XCTAssertTrue(logSink.entries.isEmpty)
    }

    // -------------------------------------------------------------------------
    /// Debug lines are emitted (and sanitized) when debug mode is on.
    func testDebug_WhenDebugEnabled_EmitsOneLine() {
        Log.isDebugEnabled = true

        Log.debug("visible debug line")

        XCTAssertEqual(logSink.entries.count, 1)
        XCTAssertEqual(logSink.messages[0], "visible debug line")
    }

    // -------------------------------------------------------------------------
    /// An ordinary device name passes through the seam unchanged (printable
    /// text, including non-ASCII, must not be mangled).
    func testInfo_OrdinaryDeviceName_PassesThroughUnchanged() {
        Log.info("Logitech MX Keys S — café")

        XCTAssertEqual(logSink.entries.count, 1)
        XCTAssertEqual(logSink.messages[0], "Logitech MX Keys S — café")
    }
}
