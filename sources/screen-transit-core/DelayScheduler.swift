import Foundation

// -----------------------------------------------------------------------------
/// The Delay Scheduler: the interface through which the Switch Orchestrator
/// defers an Input Switch by the Delay Window. Adapters: `MainQueueDelayScheduler`
/// in production, a manual scheduler in tests so debounce behaviour can be
/// exercised deterministically without spinning a run loop.
public protocol DelayScheduler {

    // -------------------------------------------------------------------------
    /// Schedules the given work to run after the requested number of seconds.
    func schedule(after seconds: TimeInterval, execute work: DispatchWorkItem)
}

// -----------------------------------------------------------------------------
/// Production Delay Scheduler: defers work on the main dispatch queue, keeping
/// Input Switches main-queue-confined.
public struct MainQueueDelayScheduler: DelayScheduler {

    // -------------------------------------------------------------------------
    /// Creates a main-queue Delay Scheduler.
    public init() {}

    // -------------------------------------------------------------------------
    /// Schedules `work` on the main queue after `seconds` have elapsed.
    public func schedule(
        after seconds: TimeInterval,
        execute work: DispatchWorkItem
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}
