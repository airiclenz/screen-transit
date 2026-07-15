import XCTest
@testable import ScreenTransitCore

// =============================================================================
/// Base class for every core test suite. It installs a `CaptureLogSink` before
/// each test so `swift test` never writes to ~/Library/Logs/screen-transit, and
/// restores the global logger state afterwards. Suites that need to inspect log
/// output read `logSink`; suites that merely must not spray files inherit the
/// isolation for free.
class CoreTestCase: XCTestCase {

    // -------------------------------------------------------------------------
    /// The capture sink installed for the duration of the current test.
    var logSink: CaptureLogSink!

    private var savedSink: LogSink!
    private var savedDebugEnabled: Bool!

    // -------------------------------------------------------------------------
    /// Swaps the production sink for a fresh capture sink and resets debug mode
    /// to its default (off) so each test starts from a known logger state.
    override func setUp() {
        super.setUp()
        savedSink = Log.sink
        savedDebugEnabled = Log.isDebugEnabled

        logSink = CaptureLogSink()
        Log.sink = logSink
        Log.isDebugEnabled = false
    }

    // -------------------------------------------------------------------------
    /// Restores the logger state captured in `setUp`.
    override func tearDown() {
        Log.sink = savedSink
        Log.isDebugEnabled = savedDebugEnabled
        logSink = nil
        super.tearDown()
    }
}
