# Contributing to Stand Reminder

Thanks for helping. Bug reports, ideas and pull requests are all welcome.

## Reporting a bug

Open an issue with the bug report form. It asks for:

- what you did, what you expected and what happened instead
- what the menu bar showed at the time (`Sit 12:34`, `Away`, `Off hours`, `… · mic in use`)
- your macOS version and whether your Mac has Apple silicon or Intel
- your settings, if they matter: sitting and walking time, work hours, call hold

## Setting up

You need macOS 14 or later and Xcode or the Command Line Tools (`xcode-select --install`). There are no other dependencies.

```sh
git clone https://github.com/mohamadadithya/stand-reminder.git
cd stand-reminder
./build.sh           # builds "Stand Reminder.app" here and runs the tests
./build.sh install   # also copies it to /Applications and opens it
```

## Making a change

1. Fork the repository and create a branch from `main`.
2. Make your change. Keep it focused: one fix or feature per pull request.
3. Add or update a test in `tests.swift` when you change how the timer behaves. Tests fake the clock, idle time, microphone, dialog and notifications through the closures on `AppDelegate` (`clock`, `idleSeconds`, `microphoneUserName`, `presentAlert`, `stopAlert`, `notify`), so they run in a moment and show nothing on screen.
4. Run `./build.sh`. It stops if a test fails.
5. For changes to the menu, dialogs or Settings window, try them in the app and describe what you checked in the pull request. A screenshot helps.
6. Open a pull request against `main`. CI builds the app and runs the tests on macOS.

## Code style

- Plain Swift and AppKit, with no third-party dependencies.
- Names say what a thing is or does, without abbreviations.
- Return early instead of nesting, and avoid nested ternaries.
- Comment only why something is done when the code cannot show it.
- User-facing text is in English and in sentence case.

## Commit messages

Releases are made by release-please from [Conventional Commits](https://www.conventionalcommits.org/), so the first line of each commit decides the next version:

| Prefix | Example | Release |
|---|---|---|
| `fix:` | `fix: keep the countdown running while the menu is open` | patch, 1.0.0 → 1.0.1 |
| `feat:` | `feat: add a weekly stats window` | minor, 1.0.0 → 1.1.0 |
| `feat!:` or a `BREAKING CHANGE:` footer | `feat!: drop macOS 14 support` | major, 1.0.0 → 2.0.0 |
| `docs:`, `test:`, `ci:`, `chore:`, `refactor:` | `docs: explain the call hold` | none |

When a pull request is squash-merged, its title becomes the commit message, so give the title one of these prefixes.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
