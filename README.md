# Agy Credits

A small macOS menu bar app that shows your remaining Google Antigravity (`agy`)
quota. It refreshes in the background by running `agy usage --json` and warns
you when your remaining quota drops below a threshold you choose.

![Agy Credits screenshot](screenshot.jpg)

Adapted from [openroutercredits](https://github.com/Blizarre/openroutercredits).

## Features

- Menu bar displays `sparkles` and both the 5-hour and weekly remaining quota
  percentages (for example `82% / 35%`, showing Gemini Models by default, or
  another group / lowest across groups in Settings)
- Popover with large percentage, per-group breakdown (Gemini Models, Claude and
  GPT models) with weekly and 5-hour progress bars and reset countdowns,
  last-updated time, stale/error state, refresh, Antigravity link, Settings,
  and Quit
- Refreshes immediately at launch and after sleep/wake. While quota is steady
  it polls slowly; a change switches it to a fast interval until quota has been
  unchanged for a configurable number of checks.
- Low-quota notification once per downward threshold crossing, with an in-app
  orange warning as a fallback
- Optional launch at login
- Uses your existing `agy` CLI login—no separate API key or Keychain setup

## Requirements

- macOS 14 or later
- Xcode 16 or later
- [Antigravity CLI (`agy`)](https://antigravity.google) installed and signed in
  (`agy login`)

## Build and run

Clone the repository and build with `make` (the Xcode project is checked in;
XcodeGen is not required):

```sh
git clone https://github.com/Blizarre/agycreditswidget.git
cd agycreditswidget
make run      # build, sign, and launch
```

All available `make` targets:

```sh
make build    # build into .build/Build/Products/Debug
make release  # build into .build/Build/Products/Release
make test     # run the unit tests
make run      # build, sign, and launch
make icon     # regenerate the app icon PNGs
```

### Signing builds

`scripts/build.sh` uses the identity `Agy Credits Local Signing` when present,
otherwise it falls back to ad-hoc signing. Override it with `CODESIGN_IDENTITY`:

```sh
CODESIGN_IDENTITY="My Self Signed Cert" ./scripts/build.sh Release
CODESIGN_IDENTITY="My Self Signed Cert" make release
```

## First run

1. Make sure `agy` is installed and signed in (`agy usage` works in Terminal).
2. Launch the app. A sparkles item appears in the menu bar and immediately
   fetches your quota.
3. Open the popover to see all model groups, weekly/5-hour remaining bars, and
   reset countdowns.
4. Open **Settings…** to optionally override the `agy` CLI path, choose which
   model group appears in the menu bar (defaults to **Gemini Models**), adjust
   the low-quota threshold (default `20%`), tune the slow and fast refresh
   intervals, or enable **Launch at login**.

## How it works

- `AgyCLIClient` locates the `agy` binary (checking `~/.local/bin/agy`,
  `/opt/homebrew/bin/agy`, `/usr/local/bin/agy`, `/usr/bin/agy`, and `PATH`, or
  a custom path from Settings) and executes `agy usage --json`.
- `CreditsStore` owns the quota snapshot, error, loading, last-updated, and
  refresh state.
- The background loop refreshes immediately, then uses the slow interval
  (default 5 minutes) while quota is steady. A change switches to the fast
  interval (default 1 minute). After a configurable number of consecutive
  unchanged checks (default 5) it returns to the slow interval.
- Opening the popover refreshes only when the data is missing, stale, errored,
  or older than the current tier's interval.
- Wake from sleep triggers a refresh. Overlapping requests are ignored.
- Retryable failures (timeouts, transient CLI errors) use exponential backoff
  (60 s → 120 s → … → 900 s, capped). Data older than twice the slow interval
  is marked stale.
- A notification is sent only when the monitored quota crosses from at/above
  the threshold to below it. Editing the threshold silently rebases the
  crossing state without firing a notification.

## Logs

CLI invocations and errors are logged with `OSLog` in both Debug and Release
builds. Stream them with:

```sh
/usr/bin/log stream --level info --predicate 'subsystem == "com.agy.credits" AND category == "AgyCLI"'
```

## Tests

`make test` runs the XCTest target and covers:

- Percentage & reset countdown formatting
- `agy usage --json` decoding and fraction clamping
- Quota snapshot selection (lowest vs specific bucket)
- `AgyCLIClient` CLI execution, auth error detection, non-zero exit codes, and
  malformed JSON handling
- Refresh behavior: no overlapping requests, stale-only popover refresh,
  slow/fast tier switching, returning to slow after unchanged checks, schedule
  clamping, and retrying after errors
- Low-quota crossings: notify once, stay quiet while below, re-arm after
  rising, persisted state, and threshold edits do not notify

## Project layout

```text
AgyCredits/
  AgyCreditsApp.swift          MenuBarExtra + Settings scenes
  AppDelegate.swift            accessory policy, wake refresh, lifecycle
  Models/                      agy usage JSON response, snapshot, percent formatter
  Services/                    agy CLI client, store, notifications, backoff,
                               launch at login, settings keys
  UI/                          menu bar label, popover, settings
  Resources/Assets.xcassets    app icon and accent color
  Info.plist                   LSUIElement = true
AgyCredits.xcodeproj           checked-in project and shared scheme
AgyCreditsTests/               XCTest target
scripts/                       build, test, run, icon generation
```
