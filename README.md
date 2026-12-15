<p align="center"><img src="docs/icon.png" width="128" alt="Stand Reminder icon: a figure walking away from a chair"></p>

# Stand Reminder

[![CI](https://github.com/mohamadadithya/stand-reminder/actions/workflows/ci.yml/badge.svg)](https://github.com/mohamadadithya/stand-reminder/actions/workflows/ci.yml)

A small macOS menu bar app that tells you to stand up and walk after sitting too long, then tells you when to get back to work.

The menu bar shows what you are doing and how long is left: `Sit 29:59`, `Walk 02:30`, `Away`, `Paused until 14:30`, `Off hours`.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/reminder-dark.png">
    <img src="docs/reminder-light.png" width="260" alt="Reminder dialog: Time to stand up, with a movement idea and the buttons OK, I am walking and Snooze 5 minutes">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
    <img src="docs/settings-light.png" width="490" alt="Settings window: sitting and walking time, work days and hours, call hold and launch at login">
  </picture>
</p>

## Features

- **Sit and walk cycle.** When sitting time is up, a dialog with a chime asks you to stand, with a different movement idea each time. Choose *OK, I am walking* to start the walking timer, or *Snooze 5 minutes*. When walking time is up, *Back to work* starts the next sitting timer.
- **Notifications.** Each reminder is also a macOS notification, plus a "Stand up in 1 minute" warning so you can finish your sentence.
- **Away detection.** Locking the screen, putting the Mac to sleep or leaving the keyboard and mouse alone for at least 5 minutes (or your walking time, if longer) counts as a break and restarts the sitting timer. Shorter gaps do not. A reminder dialog left open while you were away closes itself when you come back.
- **Holds during calls.** While an app records from the microphone, the reminder waits and the menu names the app, with *Remind me now* to show it anyway.
- **Work hours.** Optionally remind only on the days and between the times you choose, including overnight shifts.
- **Pauses.** Pause, resume, or pause for 30 minutes, 1 hour or 2 hours.
- **Stats.** Breaks today, and a bar chart of the last 7 days under it.
- **Launch at login**, from Settings.

Settings (`⌘,` from the menu) hold the sitting and walking times, work hours, the call hold and launch at login. They are kept in `UserDefaults` under `com.mohamadadithya.stand-reminder`.

## Requirements

- macOS 14 (Sonoma) or later.
- Xcode or the Command Line Tools, for `swiftc`. No Xcode project and no dependencies.

## Download

Get `Stand-Reminder-<version>.zip` from [Releases](https://github.com/mohamadadithya/stand-reminder/releases), unzip it and move **Stand Reminder.app** to Applications. It runs on Apple silicon and Intel Macs.

The app is not notarized, so macOS blocks it the first time. Open it once, then choose **Open Anyway** in System Settings → Privacy & Security. Or run:

```sh
xattr -dr com.apple.quarantine "/Applications/Stand Reminder.app"
```

## Releasing

Releases are made by [release-please](https://github.com/googleapis/release-please-action) from [Conventional Commits](https://www.conventionalcommits.org/):

- `fix: …` bumps the patch version, `feat: …` the minor version, and `feat!: …` or a `BREAKING CHANGE:` footer the major version. Other types such as `docs:`, `ci:` or `chore:` make no release.
- Each push to `main` opens or updates a release PR with the next version and its `CHANGELOG.md` entry.
- Merging that PR tags the version and creates the GitHub release; the workflow then builds the app, runs the tests and attaches the zip.

## Build and install

```sh
./build.sh           # renders the icon, compiles, runs the tests, builds "Stand Reminder.app" here
./build.sh install   # the same, then copies it to /Applications and opens it
```

The app is a universal binary for macOS 14 and later, signed ad hoc. `VERSION=1.2.0 ./build.sh` sets its version.

On first launch, allow notifications when macOS asks. If you missed it, turn them on in System Settings → Notifications → Stand Reminder. After moving or reinstalling the app, switch *Launch at login* off and on again in Settings.

## Tests

`build.sh` runs the tests on every build and stops if one fails. To run them alone:

```sh
swiftc main.swift tests.swift -o /tmp/stand-reminder && /tmp/stand-reminder --self-test
```

`tests.swift` replaces the clock, idle time, microphone, dialog and notifications with fakes, so a full sit and walk cycle runs in a moment without anything appearing on screen. It covers the countdown, pause and restart, snooze, the dialog and restarting while it is open, the microphone hold, away detection, stale dialogs, work hours and timed pauses. CI runs the same build on every push and pull request.

Not covered by tests: how the dialog, notifications, menu and Settings window look, the sound, and launch at login.

## Privacy

Everything stays on your Mac. The app makes no network requests.

- **Microphone:** it never records or listens. It only asks Core Audio which app, if any, is recording right now.
- **Keyboard and mouse:** it only reads how many seconds have passed since the last input, never what you typed or clicked.

## Project layout

| File | What it is |
|---|---|
| `main.swift` | The app: timer, menu, dialogs, notifications, Settings window |
| `tests.swift` | Self-tests, run with `--self-test` |
| `icon.swift` | Draws the app icon; `build.sh` turns it into `AppIcon.icns` |
| `screenshots.swift` | Renders the README screenshots in `docs/`: `"Stand Reminder.app/Contents/MacOS/StandReminder" --screenshots docs` |
| `build.sh` | Builds, tests, signs and optionally installs the app |

## Known limits

- An app that keeps the microphone open all day (a voice assistant, a browser tab with mic access) holds reminders all day. Use *Remind me now*, close it, or turn off *Hold reminders while the microphone is in use*.
- Reading or watching something for 5 minutes without touching the keyboard or mouse counts as being away.
- Work days of an overnight shift are checked against the current day: a Friday 22:00–06:00 shift is off on Saturday morning unless Saturday is ticked.
- Stats count breaks, not minutes walked.

## License

[MIT](LICENSE). Contributions are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md).
