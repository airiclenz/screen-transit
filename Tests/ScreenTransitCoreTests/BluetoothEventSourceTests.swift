import XCTest
@testable import ScreenTransitCore

// =============================================================================
/// Tests for the Bluetooth Event Source's poll state machine, driven entirely
/// through the Connection State seam. They never call `start()` — which would
/// register real IOBluetooth notifications — instead seeding the baseline with
/// `seedDisconnectBaseline()` and advancing the state machine with `pollTick()`
/// directly, so the true → false disconnect logic is observable with no Timer and
/// no Bluetooth hardware. Extends `CoreTestCase` so log output is captured rather
/// than written to ~/Library/Logs.
final class BluetoothEventSourceTests: CoreTestCase {

    private let device = "AA:BB:CC:DD:EE:FF"
    private let otherDevice = "11:22:33:44:55:66"

    // -------------------------------------------------------------------------
    /// A scripted Connection State reader: each identifier has a queue of
    /// connection states consumed one per `isConnected` call (baseline first, then
    /// one per tick). Once an identifier's queue is exhausted it returns
    /// `defaultState`. A reference type so the source and the test share the same
    /// consuming queues.
    private final class ScriptedConnectionStateReader: ConnectionStateReading {
        private var states: [String: [Bool]]
        private let defaultState: Bool

        init(states: [String: [Bool]], defaultState: Bool = false) {
            self.states = states
            self.defaultState = defaultState
        }

        func isConnected(_ identifier: String) -> Bool {
            guard var queue = states[identifier], !queue.isEmpty else {
                return defaultState
            }
            let next = queue.removeFirst()
            states[identifier] = queue
            return next
        }
    }

    // -------------------------------------------------------------------------
    /// Records every event forwarded to the delegate so tests assert the exact
    /// sequence of triggers and identifiers.
    private final class RecordingEventSourceDelegate: EventSourceDelegate {
        struct Event: Equatable {
            let trigger: SwitchRule.Trigger
            let identifier: String
        }

        private(set) var events: [Event] = []

        func eventSource(
            _ source: EventSource,
            didDetect trigger: SwitchRule.Trigger,
            forDevice identifier: String
        ) {
            events.append(Event(trigger: trigger, identifier: identifier))
        }
    }

    // -------------------------------------------------------------------------
    /// Wires a source with the given scripted reader to a recording delegate and
    /// returns both. The delegate is returned so the test retains it (the
    /// source's `delegate` reference is weak).
    private func makeSource(
        watching identifiers: Set<String>,
        reader: ScriptedConnectionStateReader
    ) -> (BluetoothEventSource, RecordingEventSourceDelegate) {
        let source = BluetoothEventSource(
            disconnectIdentifiers: identifiers,
            connectionStateReader: reader
        )
        let delegate = RecordingEventSourceDelegate()
        source.delegate = delegate
        return (source, delegate)
    }

    // -------------------------------------------------------------------------
    /// A device connected at baseline that stays connected on the first tick
    /// produces no disconnect: seeding the baseline prevents an already-connected
    /// device from being misread as a fresh disconnect.
    func testConnectedDeviceAtBaselineDoesNotDisconnectOnFirstTick() {
        let reader = ScriptedConnectionStateReader(states: [device: [true, true]])
        let (source, delegate) = makeSource(watching: [device], reader: reader)

        source.seedDisconnectBaseline()
        source.pollTick()

        XCTAssertTrue(delegate.events.isEmpty)
    }

    // -------------------------------------------------------------------------
    /// A true → false transition emits exactly one disconnect for the watched
    /// device; a following false → false tick emits nothing more.
    func testConnectedThenDisconnectedEmitsExactlyOneDisconnect() {
        let reader = ScriptedConnectionStateReader(states: [device: [true, false, false]])
        let (source, delegate) = makeSource(watching: [device], reader: reader)

        source.seedDisconnectBaseline()
        source.pollTick()
        source.pollTick()

        XCTAssertEqual(
            delegate.events,
            [.init(trigger: .disconnect, identifier: device)]
        )
    }

    // -------------------------------------------------------------------------
    /// A device that is disconnected at baseline and stays disconnected never
    /// emits; an unwatched identifier is never polled, so its own true → false
    /// transition is invisible.
    func testStaysDisconnectedAndUnwatchedDeviceEmitNothing() {
        let reader = ScriptedConnectionStateReader(states: [
            device: [false, false],
            otherDevice: [true, false],
        ])
        let (source, delegate) = makeSource(watching: [device], reader: reader)

        source.seedDisconnectBaseline()
        source.pollTick()

        XCTAssertTrue(delegate.events.isEmpty)
    }

    // -------------------------------------------------------------------------
    /// A connect re-arms the poll baseline for a watched device, so after a
    /// disconnect a later false tick fires a second disconnect: the delegate sees
    /// disconnect, connect, disconnect.
    func testConnectReArmsSoLaterDisconnectFiresAgain() {
        let reader = ScriptedConnectionStateReader(states: [device: [true, false, false]])
        let (source, delegate) = makeSource(watching: [device], reader: reader)

        source.seedDisconnectBaseline()
        source.pollTick()                                   // true → false: disconnect
        source.handleConnect(identifier: device, name: "Keyboard")  // re-arm to true
        source.pollTick()                                   // true → false: disconnect

        XCTAssertEqual(
            delegate.events,
            [
                .init(trigger: .disconnect, identifier: device),
                .init(trigger: .connect, identifier: device),
                .init(trigger: .disconnect, identifier: device),
            ]
        )
    }

    // -------------------------------------------------------------------------
    /// After `stop()`, a subsequent `pollTick()` emits nothing even on a
    /// true → false transition, and `stop()` is idempotent.
    func testStopSuppressesSubsequentPollTicks() {
        let reader = ScriptedConnectionStateReader(states: [device: [true, false]])
        let (source, delegate) = makeSource(watching: [device], reader: reader)

        source.seedDisconnectBaseline()
        source.stop()
        source.stop()      // idempotent: safe to call twice
        source.pollTick()

        XCTAssertTrue(delegate.events.isEmpty)
    }
}
