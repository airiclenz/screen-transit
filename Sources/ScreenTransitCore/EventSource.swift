import Foundation

public enum EventSourceType {

    // =========================================================================
    /// Identifier for Bluetooth connect/disconnect events.
    public static let bluetooth = "bluetooth"

    // =========================================================================
    /// Every event-source type a config rule may declare. Registering a source
    /// here keeps config validation and the runtime source list in one place,
    /// so an unknown `source:` value fails the load instead of loading as an
    /// inert rule that never matches.
    public static let all: Set<String> = [bluetooth]
}

public protocol EventSourceDelegate: AnyObject {

    // -------------------------------------------------------------------------
    /// Notifies the delegate that a device event was detected.
    func eventSource(
        _ source: EventSource,
        didDetect trigger: SwitchRule.Trigger,
        forDevice identifier: String
    )
}

public protocol EventSource: AnyObject {

    // =========================================================================
    /// Identifier for the type of events this source monitors (e.g. "bluetooth").
    var sourceType: String { get }

    // =========================================================================
    /// Delegate that receives trigger events from this source.
    var delegate: EventSourceDelegate? { get set }

    // -------------------------------------------------------------------------
    /// Begins monitoring for device events.
    func start()

    // -------------------------------------------------------------------------
    /// Stops monitoring and releases any OS registrations and timers held since
    /// `start()`. Must be idempotent: calling it more than once (or without a
    /// prior `start()`) is safe.
    func stop()
}
