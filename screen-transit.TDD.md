
# screen-transit — Technical Design

**Bluetooth-triggered monitor input switcher for macOS (Apple Silicon)**

A lightweight Swift CLI daemon that watches Bluetooth device connect/disconnect events via `IOBluetooth` and sends DDC/CI input-switch commands directly to external displays via IOKit. Runs as a launchd user agent with no GUI and no external runtime dependencies.

This document is the architecture overview. The source under `sources/screen-transit-core/` (library) and `sources/screen-transit/` (executable) is the authoritative reference for implementation detail. The non-obvious decisions, traps and rules behind the code are capcom Knowledge Notes: run `capcom know tree` and `capcom know show <id>`. Install, configuration and usage are in `README.md`; domain terms are in the `domain-language` Note.

## Architecture

```
┌──────────────────────────────────────────────────────────────┐
│  main.swift                                                  │
│  • parses flags (--init, --doctor, --debug, --test, ...)     │
│  • loads config, wires the orchestrator, runs RunLoop.main   │
└──────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌──────────────────────────────────────────────────────────────┐
│  SwitchOrchestrator                                          │
│  • EventSourceDelegate — accepts (source, device, trigger)   │
│  • matches event against config rules                        │
│  • debounces (per switch target, DispatchWorkItem cancel)    │
│  • dispatches to DDCService after config.delay               │
└──────────────────────────────────────────────────────────────┘
        ▲                                            │
        │                                            ▼
┌──────────────────────────┐         ┌──────────────────────────┐
│  BluetoothEventSource    │         │  DDCService              │
│  (EventSource impl)      │         │  • DCPAVServiceProxy     │
│  • connect notification  │         │    enumeration           │
│    (IOBluetooth)         │         │  • IOAVServiceCreate     │
│  • disconnect via 1 s    │         │  • IOAVServiceWriteI2C   │
│    isConnected() poll    │         │    (retried, m1ddc-style)│
│  • MAC normalisation     │         │  • VCP 0x60 set/get      │
└──────────────────────────┘         └──────────────────────────┘

┌──────────────────────────────────────────────────────────────┐
│  ConfigLoader  →  ScreenTransitConfig { delay, [SwitchRule]} │
│  • reads ~/.config/screen-transit/config.yaml                │
│  • hand-rolled YAML parser (no SPM dependencies)             │
│  • validates fields; daemon idles, CLI aborts on error       │
└──────────────────────────────────────────────────────────────┘

┌──────────────────────────────────────────────────────────────┐
│  Out-of-band utilities (not part of the run loop)            │
│  • InitService     — --init / --init --reset                 │
│  • DoctorService   — --doctor install-conflict report        │
│  • MACAddress      — normalisation + validation              │
│  • Logger          — timestamped stderr/dated file logging   │
└──────────────────────────────────────────────────────────────┘
```

### Runtime flow (daemon mode)

1. Load and validate config. On an invalid config the daemon logs the error and runs idle with zero rules.
2. Construct a `DDCService` and a `SwitchOrchestrator`.
3. Construct a `BluetoothEventSource` seeded with the set of MACs that any `trigger: disconnect` rule references; attach it to the orchestrator.
4. The event source:
   - Registers a class-level `IOBluetoothDevice` connect notification.
   - If at least one disconnect rule exists, seeds the connection baseline and schedules a 1 s `Timer` that detects `true → false` transitions of each watched device's connection state.
5. On every connect or synthesised disconnect, the orchestrator filters config rules by `(source, device, trigger)` and schedules each matching rule after `config.delay`. Pending work is keyed by switch *target* (`source|device|display`), so a later event for the same target within the delay window replaces the pending switch.
6. `DDCService.setInput` reads VCP 0x60 first; if the low byte already matches the requested input, it skips the write. Otherwise it writes the VCP Set Feature packet over I2C, twice with a 10 ms gap (m1ddc-style).
7. `RunLoop.main.run()` keeps the process alive.

## Package layout

```
screen-transit/
├── Package.swift                     # library + thin executable + build plugin + tests
├── VERSION                           # single source of the version
├── build.sh / deploy.sh / uninstall.sh
├── screen-transit-signing.sh         # create the local cert and codesign the binary
├── launchd/                          # plist template for deploy.sh installs
├── plugins/generate-version/         # build-tool plugin: VERSION → Version.swift
├── scripts/                          # release.sh and its tests
├── sources/
│   ├── screen-transit-core/          # library target ScreenTransitCore — all logic
│   └── screen-transit/               # executable target — main.swift (CLI dispatch)
└── tests/
    └── screen-transit-core-tests/    # XCTest suite ScreenTransitCoreTests
```

Folder names are kebab-case; target and module names stay CamelCase (`ScreenTransitCore`), because a Swift module name cannot contain `-`. Each target in `Package.swift` names its folder with `path:`.

No SPM dependencies. YAML parsing is in-tree. DDC/CI is native via IOKit.

## Operating notes

**Inactive inputs.** Monitors with DDC/CI usually process commands on all physically connected ports, not only the active input. So a Mac can switch a monitor *to* itself while the monitor shows another source, and a disconnect trigger on Mac A can switch the monitor to Mac B. Some monitors with buggy DDC/CI answer only on the active input: test with `m1ddc set input <code>` while viewing a different input. If m1ddc can do it, screen-transit can too.

**Display hot-plug.** After a display is unplugged and plugged back, its number in `m1ddc display list` may change. With several external displays, check the numbering after any cable change.

**Logs.** Every install writes dated logs to `~/Library/Logs/screen-transit/YYYY-MM-DD.log`. A Homebrew install also writes launchd stderr to `/opt/homebrew/var/log/screen-transit/stderr.log`.
