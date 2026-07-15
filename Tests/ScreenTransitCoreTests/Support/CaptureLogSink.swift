import Foundation
@testable import ScreenTransitCore

// =============================================================================
/// Test `LogSink` that records every emitted entry in memory instead of writing
/// to stderr or a file. Entries arrive already sanitized — the seam sanitizes
/// before any sink is called — so tests assert on the escaped output directly.
final class CaptureLogSink: LogSink {

    // -------------------------------------------------------------------------
    /// Every entry emitted since this sink was installed, in order.
    private(set) var entries: [(level: String, message: String)] = []

    // -------------------------------------------------------------------------
    /// The message text of each emitted entry, in order.
    var messages: [String] { entries.map(\.message) }

    // -------------------------------------------------------------------------
    /// Records an emitted entry.
    func write(level: String, message: String, date: Date) {
        entries.append((level: level, message: message))
    }
}
