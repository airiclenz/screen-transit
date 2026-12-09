import Foundation

// =============================================================================
/// A destination for log entries. The production adapter (`FileLogSink`) writes
/// to stderr and the dated file; tests swap in a capture adapter so `swift test`
/// never touches ~/Library/Logs. Every message handed to a sink has already been
/// sanitized at the seam, so no raw control character can cross this boundary.
public protocol LogSink {

    // -------------------------------------------------------------------------
    /// Emits one already-sanitized log entry. `date` drives file rotation.
    func write(level: String, message: String, date: Date)
}

public enum Log {

    // =========================================================================
    /// Controls whether debug-level messages are emitted.
    public static var isDebugEnabled = false

    // =========================================================================
    /// The active log destination. Defaults to the production file sink; tests
    /// replace it with a capture sink so no files are written to the developer's
    /// home directory.
    public static var sink: LogSink = FileLogSink()

    // -------------------------------------------------------------------------
    /// Writes a timestamped debug message when debug mode is active.
    public static func debug(_ message: String) {
        guard isDebugEnabled else { return }
        emit("DEBUG", message)
    }

    // -------------------------------------------------------------------------
    /// Writes a timestamped informational message.
    public static func info(_ message: String) {
        emit("INFO", message)
    }

    // -------------------------------------------------------------------------
    /// Writes a timestamped error message.
    public static func error(_ message: String) {
        emit("ERROR", message)
    }

    // -------------------------------------------------------------------------
    /// Sanitizes the message and hands it to the active sink. Sanitizing here —
    /// at the seam, before any sink sees the entry — guarantees that no raw
    /// escape sequence or newline from an externally supplied value (e.g. a
    /// Bluetooth device name) ever reaches stderr, a `tail -f`'d log file, or the
    /// capture sink used by tests.
    private static func emit(_ level: String, _ message: String) {
        sink.write(level: level, message: sanitize(message), date: Date())
    }

    // -------------------------------------------------------------------------
    /// Replaces every control character (Unicode scalar below 0x20, plus the
    /// 0x7F delete) with a visible `\xHH` escape. A newline becomes `\x0A`, so
    /// the only line terminator is the one the sink appends; ANSI/OSC escape
    /// sequences become inert text. Printable characters (including non-ASCII)
    /// pass through unchanged.
    private static func sanitize(_ message: String) -> String {
        var result = ""
        result.reserveCapacity(message.count)

        for scalar in message.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                result += String(format: "\\x%02X", scalar.value)
            } else {
                result.unicodeScalars.append(scalar)
            }
        }

        return result
    }
}

// =============================================================================
/// Production `LogSink`: writes each entry to stderr and to a dated file under
/// ~/Library/Logs/screen-transit/, rotating by filename each day and purging
/// files older than `maxLogAgeDays`. For ordinary (control-character-free)
/// messages the emitted line is byte-for-byte identical to the pre-seam logger.
public final class FileLogSink: LogSink {

    // -------------------------------------------------------------------------
    /// Creates a production file sink.
    public init() {}

    // =========================================================================
    /// Directory for daily log files.
    private let logDirectory: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/screen-transit")
    }()

    // =========================================================================
    /// Maximum age in days before a log file is deleted.
    private let maxLogAgeDays = 7

    // =========================================================================
    /// Cached file handle and the date string it belongs to.
    private var currentLogFile: (date: String, handle: FileHandle)?

    // =========================================================================
    /// Date formatter for log file names (yyyy-MM-dd).
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    // =========================================================================
    /// ISO 8601 date formatter with fractional seconds for log timestamps.
    private let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [
            .withInternetDateTime,
            .withFractionalSeconds
        ]
        return formatter
    }()

    // =========================================================================
    /// Whether file logging has been disabled after a failure this session.
    private var fileLoggingFailed = false

    // -------------------------------------------------------------------------
    /// Formats and writes a log entry to stderr and the daily log file.
    public func write(level: String, message: String, date: Date) {
        let timestamp = timestampFormatter.string(from: date)
        let line = Data("[\(timestamp)] [\(level)] \(message)\n".utf8)

        FileHandle.standardError.write(line)
        writeToFile(line, date: date)
    }

    // -------------------------------------------------------------------------
    /// Appends data to the daily log file, rotating when the date changes.
    private func writeToFile(_ data: Data, date: Date) {
        let today = dateFormatter.string(from: date)

        if currentLogFile?.date != today {
            currentLogFile?.handle.closeFile()
            currentLogFile = nil

            let manager = FileManager.default
            let filePath = logDirectory
                .appendingPathComponent("\(today).log")

            do {
                try manager.createDirectory(
                    at: logDirectory,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            } catch {
                warnFileLoggingOnce(
                    "Cannot create log directory: \(error.localizedDescription)"
                )
                return
            }

            if !manager.fileExists(atPath: filePath.path) {
                guard manager.createFile(
                    atPath: filePath.path,
                    contents: nil,
                    attributes: [.posixPermissions: 0o600]
                ) else {
                    warnFileLoggingOnce(
                        "Cannot create log file: \(filePath.path)"
                    )
                    return
                }
            }

            guard let handle = try? FileHandle(
                forWritingTo: filePath
            ) else {
                warnFileLoggingOnce(
                    "Cannot open log file for writing: \(filePath.path)"
                )
                return
            }

            handle.seekToEndOfFile()
            currentLogFile = (date: today, handle: handle)
            fileLoggingFailed = false

            purgeOldLogs(manager: manager, today: date)
        }

        currentLogFile?.handle.write(data)
    }

    // -------------------------------------------------------------------------
    /// Prints a file-logging failure warning to stderr once per session.
    private func warnFileLoggingOnce(_ message: String) {
        guard !fileLoggingFailed else { return }
        fileLoggingFailed = true
        let warning = Data(
            "[WARNING] File logging disabled: \(message)\n".utf8
        )
        FileHandle.standardError.write(warning)
    }

    // -------------------------------------------------------------------------
    /// Deletes log files older than maxLogAgeDays.
    private func purgeOldLogs(
        manager: FileManager,
        today: Date
    ) {
        guard let cutoff = Calendar.current.date(
            byAdding: .day,
            value: -maxLogAgeDays,
            to: today
        ) else {
            return
        }

        guard let files = try? manager.contentsOfDirectory(
            atPath: logDirectory.path
        ) else {
            return
        }

        for file in files where file.hasSuffix(".log") {
            let datePart = String(file.dropLast(4))

            guard let fileDate = dateFormatter.date(from: datePart),
                  fileDate < cutoff else {
                continue
            }

            let filePath = logDirectory.appendingPathComponent(file)
            try? manager.removeItem(at: filePath)
        }
    }
}
