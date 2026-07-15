import Foundation
import ScreenTransitCore

let arguments = CommandLine.arguments

if arguments.contains("--version") {
    print("screen-transit \(appVersion)")
    exit(0)
}

if arguments.contains("--help") {
    print("""
        screen-transit v\(appVersion)
        Bluetooth-triggered monitor input switcher for macOS

        Usage:
          screen-transit                Run as daemon (normal mode)
          screen-transit --debug        Run as daemon with verbose logging
          screen-transit --list-displays Show detected external displays
          screen-transit --test D I     Test DDC switch: display D, input I
          screen-transit --init         First-time setup: create default config
                                        and sign the binary (run once after
                                        brew install)
          screen-transit --init --reset Like --init but purges any existing
                                        signing cert first — use to recover
                                        from a stale cert that triggers a
                                        codesign popup on every brew upgrade
          screen-transit --doctor       Diagnose install conflicts
          screen-transit --version      Print version and exit
          screen-transit --help         Show this help
        """)
    exit(0)
}

if arguments.contains("--init") {
    InitService.run(reset: arguments.contains("--reset"))
}

// Install tooling (not in --help): deploy.sh delegates default-config
// creation to the freshly built binary so the InitService template is the
// only copy of the template in the repo. Writes it iff absent, prints the path.
if arguments.contains("--write-default-config") {
    InitService.writeDefaultConfigIfMissing()
}

if arguments.contains("--doctor") {
    DoctorService.run()
}

if arguments.contains("--debug") {
    Log.isDebugEnabled = true
    Log.debug("Debug logging enabled")
}

let ddcService = DDCService()

if arguments.contains("--list-displays") {
    let count = ddcService.getDisplayCount()

    if count == 0 {
        print("No external displays found (DCPAVServiceProxy)")
        print("Make sure a monitor is connected and powered on.")
    } else {
        print("Found \(count) external display(s):")
        for index in 1...count {
            print("  Display \(index)")
        }
        print("")
        print("Test a switch: screen-transit --test <display> <input>")
    }

    exit(0)
}

if arguments.contains("--test") {
    guard let test = CLIArguments.parseTest(arguments) else {
        print("Usage: screen-transit --test <display> <input>")
        print("Example: screen-transit --test 1 15")
        print("  display must be >= 1, input must be 0–255")
        exit(1)
    }

    let display = test.display
    let input = test.input

    print("Sending DDC/CI: display \(display) → input \(input)...")
    let isSuccessful = ddcService.setInput(
        display: display,
        inputCode: input
    )

    if isSuccessful {
        print("Success. Monitor should switch to input \(input).")
    } else {
        print("Failed. Run with --debug for details:")
        print("  screen-transit --debug --test \(display) \(input)")
    }

    exit(isSuccessful ? 0 : 1)
}

let configPath = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".config/screen-transit/config.yaml")

// Daemon failure posture: launchd runs this no-arg form under unconditional
// KeepAlive, so exiting on a bad config would spawn an infinite respawn loop
// that spams the log. Instead, log the loader's descriptive error (already
// emitted by ConfigLoader) plus a recovery hint and stay up idle with zero
// rules — diagnosable, and self-healing on the next restart once the user
// fixes the config. This mirrors the documented empty-rules idle path.
// Subcommand invocations (--test, --list-displays, --init, --doctor) above
// keep their exit(1)-on-failure semantics.
let config: ScreenTransitConfig
if let loadedConfig = ConfigLoader.load(from: configPath) {
    config = loadedConfig
} else {
    Log.error(
        "config invalid — running idle; fix "
            + "\(configPath.path) and restart the agent"
    )
    config = .empty
}

Log.info(
    "screen-transit v\(appVersion) started "
        + "with \(config.rules.count) rule(s)"
)

for rule in config.rules {
    Log.info(
        "  Rule: \(rule.name) — \(rule.trigger.rawValue) "
            + "\(rule.source):\(rule.deviceIdentifier) "
            + "→ display \(rule.display), input \(rule.input)"
    )
}

Log.debug("Display count: \(ddcService.getDisplayCount())")

let orchestrator = SwitchOrchestrator(
    config: config,
    inputSwitcher: ddcService
)

let bluetoothDisconnectIdentifiers = Set(
    config.rules
        .filter { $0.source == "bluetooth" && $0.trigger == .disconnect }
        .map(\.deviceIdentifier)
)

let bluetoothSource = BluetoothEventSource(
    disconnectIdentifiers: bluetoothDisconnectIdentifiers
)
orchestrator.addEventSource(bluetoothSource)

Log.info("Watching for events...")
RunLoop.main.run()
