import XCTest
@testable import ScreenTransitCore

// =============================================================================
/// Seam-proving tests for the Switch Orchestrator: they exercise the Input
/// Switching and Delay Scheduler seams introduced in this item using a recording
/// fake and a manual scheduler, so a matching event's outcome is observable with
/// no DDC/CI hardware and no run-loop spinning. Extends `CoreTestCase` so the
/// orchestrator's log output is captured instead of written to ~/Library/Logs.
final class SwitchOrchestratorTests: CoreTestCase {

    private let device = "AA:BB:CC:DD:EE:FF"
    private let otherDevice = "11:22:33:44:55:66"

    // -------------------------------------------------------------------------
    /// Records every `setInput` invocation so tests can assert exactly which
    /// Input Switches executed. `nextResult` controls the boolean returned to the
    /// orchestrator, letting a test simulate a failed switch.
    private final class RecordingInputSwitcher: InputSwitching {
        struct Call: Equatable {
            let display: Int
            let inputCode: Int
        }

        private(set) var calls: [Call] = []
        var nextResult = true

        func setInput(display: Int, inputCode: Int) -> Bool {
            calls.append(Call(display: display, inputCode: inputCode))
            return nextResult
        }
    }

    // -------------------------------------------------------------------------
    /// A deterministic Delay Scheduler: records the Delay Window and work for
    /// each scheduled Input Switch instead of deferring it to a real queue, so a
    /// test drives the Delay Window by hand.
    private final class ManualDelayScheduler: DelayScheduler {
        private var scheduled: [(seconds: TimeInterval, work: DispatchWorkItem)] = []

        /// Delay Windows forwarded to the seam so far, in scheduling order.
        var scheduledDelays: [TimeInterval] { scheduled.map(\.seconds) }

        func schedule(after seconds: TimeInterval, execute work: DispatchWorkItem) {
            scheduled.append((seconds, work))
        }

        /// Fires the pending work item at `index`. Invoking a cancelled
        /// `DispatchWorkItem` is a no-op, so a superseded switch does nothing.
        func fire(at index: Int) {
            scheduled[index].work.perform()
        }

        /// Fires every pending work item in scheduling order, then clears the
        /// queue.
        func fireAll() {
            let pending = scheduled
            scheduled = []
            for item in pending {
                item.work.perform()
            }
        }
    }

    // -------------------------------------------------------------------------
    /// A minimal Event Source used only to carry a source type into the delegate.
    private final class FakeEventSource: EventSource {
        let sourceType: String
        weak var delegate: EventSourceDelegate?

        init(sourceType: String) {
            self.sourceType = sourceType
        }

        func start() {}
        func stop() {}
    }

    // -------------------------------------------------------------------------
    /// Builds a bluetooth rule for the shared test device.
    private func rule(
        name: String,
        device: String? = nil,
        display: Int,
        input: Int,
        trigger: SwitchRule.Trigger
    ) -> SwitchRule {
        SwitchRule(
            name: name,
            source: EventSourceType.bluetooth,
            deviceIdentifier: device ?? self.device,
            display: display,
            input: input,
            trigger: trigger
        )
    }

    // -------------------------------------------------------------------------
    /// Delivers an event to the orchestrator exactly as an event source would.
    private func fire(
        _ orchestrator: SwitchOrchestrator,
        _ trigger: SwitchRule.Trigger,
        device: String,
        sourceType: String = EventSourceType.bluetooth
    ) {
        orchestrator.eventSource(
            FakeEventSource(sourceType: sourceType),
            didDetect: trigger,
            forDevice: device
        )
    }

    // -------------------------------------------------------------------------
    /// A single matching event runs exactly one Input Switch with the rule's
    /// display and input, and forwards the configured Delay Window to the
    /// scheduler seam.
    func testMatchingEventExecutesOneSwitch() {
        let switcher = RecordingInputSwitcher()
        let scheduler = ManualDelayScheduler()
        let config = ScreenTransitConfig(
            delay: 1.0,
            rules: [rule(name: "Connect", display: 1, input: 15, trigger: .connect)]
        )
        let orchestrator = SwitchOrchestrator(
            config: config,
            inputSwitcher: switcher,
            scheduler: scheduler
        )

        fire(orchestrator, .connect, device: device)
        XCTAssertEqual(scheduler.scheduledDelays, [1.0])

        scheduler.fireAll()
        XCTAssertEqual(switcher.calls, [.init(display: 1, inputCode: 15)])
    }

    // -------------------------------------------------------------------------
    /// An event for a device no rule watches schedules nothing and executes
    /// nothing.
    func testNonMatchingDeviceExecutesNothing() {
        let switcher = RecordingInputSwitcher()
        let scheduler = ManualDelayScheduler()
        let config = ScreenTransitConfig(
            delay: 1.0,
            rules: [rule(name: "Connect", display: 1, input: 15, trigger: .connect)]
        )
        let orchestrator = SwitchOrchestrator(
            config: config,
            inputSwitcher: switcher,
            scheduler: scheduler
        )

        fire(orchestrator, .connect, device: otherDevice)
        scheduler.fireAll()

        XCTAssertTrue(scheduler.scheduledDelays.isEmpty)
        XCTAssertTrue(switcher.calls.isEmpty)
    }

    // -------------------------------------------------------------------------
    /// An event whose trigger is the opposite of the only rule matches nothing.
    func testNonMatchingTriggerExecutesNothing() {
        let switcher = RecordingInputSwitcher()
        let scheduler = ManualDelayScheduler()
        let config = ScreenTransitConfig(
            delay: 1.0,
            rules: [rule(name: "Connect", display: 1, input: 15, trigger: .connect)]
        )
        let orchestrator = SwitchOrchestrator(
            config: config,
            inputSwitcher: switcher,
            scheduler: scheduler
        )

        fire(orchestrator, .disconnect, device: device)
        scheduler.fireAll()

        XCTAssertTrue(scheduler.scheduledDelays.isEmpty)
        XCTAssertTrue(switcher.calls.isEmpty)
    }

    // -------------------------------------------------------------------------
    /// An event whose source type differs from the rule's source matches no
    /// rule, so nothing is scheduled and nothing executes.
    func testNonMatchingSourceExecutesNothing() {
        let switcher = RecordingInputSwitcher()
        let scheduler = ManualDelayScheduler()
        let config = ScreenTransitConfig(
            delay: 1.0,
            rules: [rule(name: "Connect", display: 1, input: 15, trigger: .connect)]
        )
        let orchestrator = SwitchOrchestrator(
            config: config,
            inputSwitcher: switcher,
            scheduler: scheduler
        )

        fire(orchestrator, .connect, device: device, sourceType: "usb")
        scheduler.fireAll()

        XCTAssertTrue(scheduler.scheduledDelays.isEmpty)
        XCTAssertTrue(switcher.calls.isEmpty)
    }

    // -------------------------------------------------------------------------
    /// Reconnection Storm collapse: a disconnect immediately followed by a
    /// reconnect for the same device and display within the Delay Window
    /// supersedes the pending switch, so exactly one net Input Switch runs — the
    /// newer (connect) one. Proves debounce is keyed by switch target, not rule
    /// name (a connect/disconnect pair carries different names).
    func testInverseTriggerWithinWindowCollapsesToNewerSwitch() {
        let switcher = RecordingInputSwitcher()
        let scheduler = ManualDelayScheduler()
        let config = ScreenTransitConfig(
            delay: 1.0,
            rules: [
                rule(name: "Away", display: 1, input: 15, trigger: .disconnect),
                rule(name: "Back", display: 1, input: 17, trigger: .connect),
            ]
        )
        let orchestrator = SwitchOrchestrator(
            config: config,
            inputSwitcher: switcher,
            scheduler: scheduler
        )

        fire(orchestrator, .disconnect, device: device)
        fire(orchestrator, .connect, device: device)
        scheduler.fireAll()

        XCTAssertEqual(switcher.calls, [.init(display: 1, inputCode: 17)])
    }

    // -------------------------------------------------------------------------
    /// The same Rule re-firing within the Delay Window debounces to a single
    /// Input Switch: the first pending switch is superseded by the second.
    func testSameRuleRefiredCollapsesToOneSwitch() {
        let switcher = RecordingInputSwitcher()
        let scheduler = ManualDelayScheduler()
        let config = ScreenTransitConfig(
            delay: 1.0,
            rules: [rule(name: "Connect", display: 1, input: 15, trigger: .connect)]
        )
        let orchestrator = SwitchOrchestrator(
            config: config,
            inputSwitcher: switcher,
            scheduler: scheduler
        )

        fire(orchestrator, .connect, device: device)
        fire(orchestrator, .connect, device: device)
        scheduler.fireAll()

        XCTAssertEqual(switcher.calls, [.init(display: 1, inputCode: 15)])
    }

    // -------------------------------------------------------------------------
    /// Two Rules for the same device targeting different displays are
    /// independent targets, so a single matching event fires both Input Switches.
    func testDistinctDisplaysForSameDeviceBothFire() {
        let switcher = RecordingInputSwitcher()
        let scheduler = ManualDelayScheduler()
        let config = ScreenTransitConfig(
            delay: 1.0,
            rules: [
                rule(name: "First", display: 1, input: 15, trigger: .connect),
                rule(name: "Second", display: 2, input: 16, trigger: .connect),
            ]
        )
        let orchestrator = SwitchOrchestrator(
            config: config,
            inputSwitcher: switcher,
            scheduler: scheduler
        )

        fire(orchestrator, .connect, device: device)
        scheduler.fireAll()

        XCTAssertEqual(
            switcher.calls,
            [.init(display: 1, inputCode: 15), .init(display: 2, inputCode: 16)]
        )
    }

    // -------------------------------------------------------------------------
    /// Two Rules that share a name but target different displays both fire — the
    /// target key no longer collides on name, so neither cancels the other. The
    /// config is built in code because item 5's loader rejects duplicate names.
    func testSameNamedRulesOnDifferentDisplaysBothFire() {
        let switcher = RecordingInputSwitcher()
        let scheduler = ManualDelayScheduler()
        let config = ScreenTransitConfig(
            delay: 1.0,
            rules: [
                rule(name: "Dock", display: 1, input: 15, trigger: .connect),
                rule(name: "Dock", display: 2, input: 16, trigger: .connect),
            ]
        )
        let orchestrator = SwitchOrchestrator(
            config: config,
            inputSwitcher: switcher,
            scheduler: scheduler
        )

        fire(orchestrator, .connect, device: device)
        scheduler.fireAll()

        XCTAssertEqual(
            switcher.calls,
            [.init(display: 1, inputCode: 15), .init(display: 2, inputCode: 16)]
        )
    }
}
