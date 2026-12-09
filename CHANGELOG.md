# Changelog

All notable changes to screen-transit are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/). Releases before 0.5.0 are described
only in the [GitHub releases](https://github.com/airiclenz/screen-transit/releases).

## [Unreleased]

## [0.5.3] - 2026-12-09

### Fixed

- `screen-transit --doctor` now finds the Homebrew service under the launchd label `sh.brew.screen-transit`, which Homebrew 7 uses, as well as the older `homebrew.mxcl.screen-transit`. Before, it warned that no service was loaded and missed a conflict with a `./deploy.sh` install. The README restart steps now name both labels.

## [0.5.2] - 2026-12-09

### Fixed

- `screen-transit --version`, `--help` and the daemon's start log line show the version number again. In 0.5.1 the version was empty.

## [0.5.1] - 2026-12-09

### Fixed

- `screen-transit --init` and `--init --reset` now work on a `./deploy.sh` install: `deploy.sh` installs the signing script next to the binary in `/usr/local/bin`, re-signing there asks for your sudo password, and `uninstall.sh` removes the script again. The "Next steps" text after `--init` now shows the restart command for both install kinds.

## [0.5.0] - 2026-07-17

### Changed

- Display numbering now matches `m1ddc` on docked MacBooks: only external displays are counted, so the built-in panel no longer shifts every external display index by one. If your config was written against the old numbering, check your display indices with `screen-transit --list-displays`.
- The config is checked more strictly: an invalid rule fails the load instead of being dropped silently, and unknown `source:` values, duplicate rule names and tab indentation are rejected. Zero-indent lists and single-quoted YAML values are now accepted.
- Source installs with `./deploy.sh` refuse to run next to a Homebrew install, because both would register a launchd agent.

### Fixed

- A quick Bluetooth disconnect and reconnect within the delay window now collapses into one input switch, and each Bluetooth event no longer leaks memory.
- An invalid config no longer makes the daemon crash and restart in a loop under launchd: it logs the error and waits. Command-line subcommands still exit with an error.
- `--test` no longer crashes on negative or out-of-range numbers.

### Security

- The keychain password is passed to `security` on standard input, so it never shows in `ps`, and a signing failure now stops the install with an error.
- Bluetooth device names are cleaned before they are logged, so control characters and terminal escape codes in a name have no effect.
