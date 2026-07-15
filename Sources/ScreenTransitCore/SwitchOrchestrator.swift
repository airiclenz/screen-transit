import Foundation

// -----------------------------------------------------------------------------
/// Input Switching: the capability of switching a display to an input. Abstracts
/// the DDC/CI I2C traffic behind a protocol so the Switch Orchestrator can be
/// exercised with a recording fake instead of real hardware. `DDCService` is the
/// production conformer.
public protocol InputSwitching {

    // -------------------------------------------------------------------------
    /// Switches the given display to the requested input code. Returns true on
    /// success, false on failure.
    func setInput(display: Int, inputCode: Int) -> Bool
}

public class SwitchOrchestrator: EventSourceDelegate {

    // =========================================================================
    /// Loaded application configuration with delay and switch rules.
    private let config: ScreenTransitConfig

    // =========================================================================
    /// Input Switching seam used to switch a display's input.
    private let inputSwitcher: InputSwitching

    // =========================================================================
    /// Delay Scheduler seam through which a matching Input Switch is deferred by
    /// the Delay Window before it reaches Input Switching.
    private let scheduler: DelayScheduler

    // =========================================================================
    /// Active event sources being monitored.
    private var eventSources: [EventSource] = []

    // =========================================================================
    /// Pending Input Switches keyed by switch *target* (`source|device|display`),
    /// not by rule name. An inverse-Trigger Rule for the same device and display
    /// reuses the key and supersedes the pending switch, so a Reconnection Storm
    /// (a disconnect immediately followed by a reconnect within the Delay Window)
    /// collapses to a single net Input Switch. Keying by rule name instead would
    /// never collapse a connect/disconnect pair (different names) and would make
    /// two same-named Rules on different displays cancel each other.
    private var pendingWork: [String: DispatchWorkItem] = [:]

    // -------------------------------------------------------------------------
    /// Creates an orchestrator with the given configuration, Input Switching
    /// seam, and Delay Scheduler.
    public init(
        config: ScreenTransitConfig,
        inputSwitcher: InputSwitching,
        scheduler: DelayScheduler = MainQueueDelayScheduler()
    ) {
        self.config = config
        self.inputSwitcher = inputSwitcher
        self.scheduler = scheduler
    }

    // -------------------------------------------------------------------------
    /// Registers an event source and begins monitoring its events.
    public func addEventSource(_ source: EventSource) {
        source.delegate = self
        eventSources.append(source)
        source.start()
    }

    // -------------------------------------------------------------------------
    /// Matches an incoming event against configured rules and schedules DDC commands.
    public func eventSource(
        _ source: EventSource,
        didDetect trigger: SwitchRule.Trigger,
        forDevice identifier: String
    ) {
        Log.debug(
            "Event received: source=\(source.sourceType) "
                + "device=\(identifier) trigger=\(trigger.rawValue)"
        )

        let matchingRules = config.rules.filter { rule in
            let isMatch = rule.source == source.sourceType
                && rule.deviceIdentifier == identifier
                && rule.trigger == trigger

            Log.debug(
                "  Rule '\(rule.name)': "
                    + "source=\(rule.source == source.sourceType) "
                    + "device=\(rule.deviceIdentifier == identifier) "
                    + "trigger=\(rule.trigger == trigger) "
                    + "→ \(isMatch ? "MATCH" : "skip")"
            )

            return isMatch
        }

        if matchingRules.isEmpty {
            Log.debug("No rules matched")
        }

        for rule in matchingRules {
            scheduleSwitch(rule: rule)
        }
    }

    // -------------------------------------------------------------------------
    /// Schedules an Input Switch after the Delay Window, cancelling any pending
    /// switch for the same target so an inverse-Trigger event within the window
    /// supersedes it (Reconnection Storm collapse).
    private func scheduleSwitch(rule: SwitchRule) {
        let key = targetKey(for: rule)
        pendingWork[key]?.cancel()

        // The work item must not strongly reference itself: the old
        // `var work: DispatchWorkItem!` box captured inside its own closure
        // leaked one item per event forever. `box` holds a *weak* back-reference
        // so the completion can still compare identity (see below) without
        // re-forming that cycle. The `isCancelled` guard the old code carried is
        // dead on a serial queue — GCD skips items cancelled before they start.
        let box = WorkItemBox()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }

            Log.info(
                "Executing rule: \(rule.name) "
                    + "→ display \(rule.display), input \(rule.input)"
            )

            let isSuccessful = self.inputSwitcher.setInput(
                display: rule.display,
                inputCode: rule.input
            )

            if isSuccessful {
                Log.info("Input switch successful")
            } else {
                Log.error("Input switch failed for rule: \(rule.name)")
            }

            // Only clear the slot if it still holds *this* item; a switch
            // scheduled after us for the same target already replaced the entry
            // and must not be removed by our completion.
            if self.pendingWork[key] === box.item {
                self.pendingWork.removeValue(forKey: key)
            }
        }
        box.item = work

        pendingWork[key] = work

        scheduler.schedule(after: config.delay, execute: work)
    }

    // -------------------------------------------------------------------------
    /// Identity of a switch target: one device switching one display via one
    /// source. Connect and disconnect Rules for that pairing share this key so
    /// opposite events supersede each other, while different displays stay
    /// independent.
    private func targetKey(for rule: SwitchRule) -> String {
        "\(rule.source)|\(rule.deviceIdentifier)|\(rule.display)"
    }
}

// -----------------------------------------------------------------------------
/// A weak back-reference to a scheduled `DispatchWorkItem`. Lets a work item's
/// completion compare its own identity against the pending slot without the
/// closure strongly capturing the item (which would re-introduce the leak this
/// item fixes).
private final class WorkItemBox {

    // -------------------------------------------------------------------------
    /// The scheduled work item, held weakly.
    weak var item: DispatchWorkItem?
}
