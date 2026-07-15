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
    /// Pending work items keyed by rule name for reconnection storm debouncing.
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
    /// Schedules a DDC input switch after the configured delay, cancelling any pending switch for the same rule.
    private func scheduleSwitch(rule: SwitchRule) {
        pendingWork[rule.name]?.cancel()

        var work: DispatchWorkItem!
        work = DispatchWorkItem { [weak self] in
            guard let self = self, !work.isCancelled else { return }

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

            self.pendingWork.removeValue(forKey: rule.name)
        }

        pendingWork[rule.name] = work

        scheduler.schedule(after: config.delay, execute: work)
    }
}
