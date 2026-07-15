import IOBluetooth
import Foundation

// -----------------------------------------------------------------------------
/// Connection State: the interface through which the Bluetooth Event Source reads
/// whether a watched device is currently connected. Isolating this single impure
/// lookup behind a protocol makes the otherwise-pure poll state machine testable.
/// Adapters: `IOBluetoothConnectionStateReader` in production, a scripted fake in
/// tests.
public protocol ConnectionStateReading {

    // -------------------------------------------------------------------------
    /// Reports whether the paired device with the given normalised identifier is
    /// currently connected. Returns false if no such paired device exists.
    func isConnected(_ identifier: String) -> Bool
}

// -----------------------------------------------------------------------------
/// Production Connection State reader: resolves a normalised identifier against
/// the paired Bluetooth fleet and reports the device's live connection state.
public struct IOBluetoothConnectionStateReader: ConnectionStateReading {

    // -------------------------------------------------------------------------
    /// Creates an IOBluetooth-backed connection-state reader.
    public init() {}

    // -------------------------------------------------------------------------
    /// Looks up the paired Bluetooth device with the given identifier and returns
    /// its current connection state. Returns false if the device is not paired or
    /// no paired devices exist.
    public func isConnected(_ identifier: String) -> Bool {
        guard let pairedDevices = IOBluetoothDevice.pairedDevices()
                as? [IOBluetoothDevice] else {
            return false
        }

        for device in pairedDevices {
            guard let rawAddress = device.addressString else { continue }
            if MACAddress.normalise(rawAddress) == identifier {
                return device.isConnected()
            }
        }

        return false
    }
}

public class BluetoothEventSource: NSObject, EventSource {

    // =========================================================================
    /// Identifies this source as "bluetooth" for rule matching.
    public let sourceType = EventSourceType.bluetooth

    // =========================================================================
    /// Delegate that receives connect and disconnect events.
    public weak var delegate: EventSourceDelegate?

    // =========================================================================
    /// Device identifiers (normalised MACs) that need disconnect monitoring.
    private let disconnectIdentifiers: Set<String>

    // =========================================================================
    /// Connection State seam: reads whether a watched device is currently
    /// connected. Injected so the poll state machine can be driven by a scripted
    /// fake in tests instead of the live IOBluetooth fleet.
    private let connectionStateReader: ConnectionStateReading

    // =========================================================================
    /// Retained reference to the global connect notification registration.
    /// `IOBluetoothUserNotification` holds an *unsafe* target reference to this
    /// source: the registrant must outlive the registration, or a delivered
    /// notification is a use-after-free (not merely a leak). `stop()` — called
    /// from `deinit` — unregisters it, so the lifetime invariant no longer rests
    /// solely on a strong reference in `main.swift`.
    private var connectNotification: IOBluetoothUserNotification?

    // =========================================================================
    /// Repeating timer that polls connection state of devices in
    /// disconnectIdentifiers. Used in place of IOBluetooth's per-device
    /// disconnect notification, which does not fire reliably for multi-host
    /// keyboards (e.g. Logitech MX Keys S) when they switch channels.
    private var pollTimer: Timer?

    // =========================================================================
    /// Last known connection state per disconnect-watched identifier, as reported
    /// by the Connection State reader on the previous tick (or the baseline seed).
    private var lastConnectedState: [String: Bool] = [:]

    // =========================================================================
    /// Set once `stop()` has run so a stray `pollTick()` (e.g. a timer callback
    /// already queued when teardown happened) emits nothing after teardown.
    private var isStopped = false

    // =========================================================================
    /// How often to poll connection state. 1s gives near-immediate UX response
    /// without measurable CPU cost.
    private let pollInterval: TimeInterval = 1.0

    // =========================================================================
    /// Upper bound on a logged Bluetooth device name. Names are attacker-
    /// controlled — any nearby radio can advertise up to ~248 bytes — so the
    /// interpolated value is capped here to bound the log line. Control
    /// characters within it are additionally escaped by the Logger sink seam.
    private let maxLoggedNameLength = 64

    // -------------------------------------------------------------------------
    /// Creates a source that monitors Bluetooth events for the given identifiers.
    /// The Connection State reader defaults to the IOBluetooth-backed adapter, so
    /// production callers construct the source unchanged.
    public init(
        disconnectIdentifiers: Set<String>,
        connectionStateReader: ConnectionStateReading = IOBluetoothConnectionStateReader()
    ) {
        self.disconnectIdentifiers = disconnectIdentifiers
        self.connectionStateReader = connectionStateReader
        super.init()
    }

    // -------------------------------------------------------------------------
    /// Releases the connect-notification registration and poll timer when the
    /// source is deallocated, so the IOBluetooth registration never outlives it.
    deinit {
        stop()
    }

    // -------------------------------------------------------------------------
    /// Registers for global Bluetooth connect notifications and starts polling
    /// for disconnects. Polling is only enabled when at least one rule needs
    /// disconnect tracking.
    public func start() {
        connectNotification = IOBluetoothDevice.register(
            forConnectNotifications: self,
            selector: #selector(deviceDidConnect(_:device:))
        )

        if connectNotification != nil {
            Log.info("Bluetooth event source registered")
        } else {
            Log.error("Failed to register Bluetooth connect notifications")
        }

        guard !disconnectIdentifiers.isEmpty else { return }

        seedDisconnectBaseline()

        Log.debug(
            "Disconnect polling started "
                + "(\(pollInterval)s interval, "
                + "\(disconnectIdentifiers.count) device(s))"
        )

        pollTimer = Timer.scheduledTimer(
            withTimeInterval: pollInterval,
            repeats: true
        ) { [weak self] _ in
            self?.pollTick()
        }
    }

    // -------------------------------------------------------------------------
    /// Invalidates the poll timer and unregisters the connect notification. Both
    /// operations are idempotent, so `stop()` is safe to call repeatedly and even
    /// when `start()` never ran. After `stop()`, `pollTick()` emits nothing.
    public func stop() {
        isStopped = true

        pollTimer?.invalidate()
        pollTimer = nil

        connectNotification?.unregister()
        connectNotification = nil
    }

    // -------------------------------------------------------------------------
    /// Seeds the last-known connection state for every watched device from the
    /// Connection State reader, so an already-connected device on the first tick
    /// is not misread as a fresh disconnect. Internal so tests can establish the
    /// baseline without the IOBluetooth registration that the full `start()`
    /// performs.
    func seedDisconnectBaseline() {
        for identifier in disconnectIdentifiers {
            lastConnectedState[identifier] = connectionStateReader.isConnected(identifier)
        }
    }

    // -------------------------------------------------------------------------
    /// Handles a Bluetooth device connection event from IOBluetooth. Keeps only
    /// the `IOBluetoothDevice` unwrapping; the pure handling lives in
    /// `handleConnect(identifier:name:)`.
    @objc private func deviceDidConnect(
        _ notification: IOBluetoothUserNotification,
        device: IOBluetoothDevice
    ) {
        guard let rawAddress = device.addressString else {
            Log.debug("Connect event with nil address, skipping")
            return
        }

        handleConnect(
            identifier: MACAddress.normalise(rawAddress),
            name: device.name
        )
    }

    // -------------------------------------------------------------------------
    /// Processes a connect for a device with an already-normalised identifier:
    /// logs it, forwards it to the delegate, and re-arms the poll baseline for a
    /// watched device so a subsequent disconnect fires again. Internal so tests
    /// can drive it directly without an `IOBluetoothDevice`.
    func handleConnect(identifier: String, name: String?) {
        let deviceName = String((name ?? "unknown").prefix(maxLoggedNameLength))
        Log.info("Bluetooth device connected: \(identifier)")
        Log.debug(
            "Bluetooth connect detail: mac=\(identifier) "
                + "name=\"\(deviceName)\""
        )

        delegate?.eventSource(
            self,
            didDetect: .connect,
            forDevice: identifier
        )

        // Keep the poll baseline in sync so a transient connect doesn't get
        // mistakenly classified as a fresh disconnect on the next tick.
        if disconnectIdentifiers.contains(identifier) {
            lastConnectedState[identifier] = true
        }
    }

    // -------------------------------------------------------------------------
    /// One poll iteration: compares the Connection State reader's current view
    /// against the previous state for each watched device, synthesising a
    /// disconnect event on a true → false transition. Internal so tests can drive
    /// the poll state machine with a scripted reader and no Timer.
    func pollTick() {
        guard !isStopped else { return }

        for identifier in disconnectIdentifiers {
            let nowConnected = connectionStateReader.isConnected(identifier)
            let wasConnected = lastConnectedState[identifier] ?? false

            if wasConnected && !nowConnected {
                Log.info("Bluetooth device disconnected: \(identifier)")
                delegate?.eventSource(
                    self,
                    didDetect: .disconnect,
                    forDevice: identifier
                )
            }

            lastConnectedState[identifier] = nowConnected
        }
    }

}
