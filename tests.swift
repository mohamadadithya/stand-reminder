// Tests for the timer logic, run with `StandReminder --self-test` (build.sh runs them on every build).
// The clock, idle time, microphone, dialog and notifications are fakes, so nothing waits or shows on screen.
import AppKit

var failures: [String] = []

func expect(_ condition: Bool, _ message: @autoclosure () -> String, line: Int = #line) {
    if !condition { failures.append("tests.swift:\(line): \(message())") }
}

final class FakeWorld {
    // Monday 15 December 2025, 10:00 local time.
    var now = Calendar.current.date(from: DateComponents(year: 2025, month: 12, day: 15, hour: 10))!
    var idle: TimeInterval = 0
    var userAway = false
    var microphoneUser: String?
    var notifications: [String] = []
    var alerts: [String] = []
    var stops: [NSApplication.ModalResponse] = []
    var answer: (String) -> NSApplication.ModalResponse = { _ in .alertFirstButtonReturn }
}

func makeApp() -> (AppDelegate, FakeWorld) {
    let suite = "stand-reminder-tests"
    UserDefaults().removePersistentDomain(forName: suite)
    let app = AppDelegate(defaults: UserDefaults(suiteName: suite)!)
    let world = FakeWorld()
    app.clock = { world.now }
    app.idleSeconds = { world.idle }
    app.microphoneUserName = { world.microphoneUser }
    app.notify = { title, _ in world.notifications.append(title) }
    app.presentAlert = { title, _, _ in
        world.alerts.append(title)
        return world.answer(title)
    }
    app.stopAlert = { world.stops.append($0) }
    app.sitMinutes = 30
    app.walkMinutes = 3
    app.workHoursOnly = false
    app.holdDuringCalls = true
    app.start(.sitting, minutes: 30)
    return (app, world)
}

// Moves the fake clock one second at a time, ticking like the real timer.
func run(_ app: AppDelegate, _ world: FakeWorld, seconds: Int) {
    for _ in 0..<seconds {
        world.now += 1
        world.idle = world.userAway ? world.idle + 1 : 0
        app.tick()
    }
}

func title(_ app: AppDelegate) -> String { app.statusText().1 }

func testCountdownPauseAndRestart() {
    let (app, world) = makeApp()
    run(app, world, seconds: 10)
    expect(title(app) == "Sit 29:50", "countdown runs: \(title(app))")
    app.togglePause()
    run(app, world, seconds: 5)
    expect(title(app) == "Sit 29:50 (paused)", "pause holds the time: \(title(app))")
    app.restart()
    run(app, world, seconds: 3)
    expect(title(app) == "Sit 29:57", "restart after pause counts down at once: \(title(app))")
    app.endAt = nil
    app.pausedRemaining = 0
    app.togglePause()
    expect(title(app) == "Sit 30:00", "resume with no time left starts a new sitting timer: \(title(app))")
}

func testFullCycle() {
    let (app, world) = makeApp()
    run(app, world, seconds: 30 * 60 - 61)
    expect(world.notifications.isEmpty, "no warning before the last minute")
    run(app, world, seconds: 1)
    expect(world.notifications == ["Stand up in 1 minute"], "1-minute warning: \(world.notifications)")
    run(app, world, seconds: 60)
    expect(world.alerts == ["Time to stand up"], "stand dialog: \(world.alerts)")
    expect(title(app) == "Walk 03:00", "walking timer starts: \(title(app))")
    run(app, world, seconds: 180)
    expect(world.alerts == ["Time to stand up", "Back to work"], "back to work dialog: \(world.alerts)")
    expect(app.breaksToday == 1, "break counted: \(app.breaksToday)")
    expect(title(app) == "Sit 30:00", "sitting timer starts again: \(title(app))")
}

func testSnooze() {
    let (app, world) = makeApp()
    world.answer = { _ in .alertSecondButtonReturn }
    run(app, world, seconds: 30 * 60)
    expect(title(app) == "Sit 05:00", "snooze gives 5 more minutes: \(title(app))")
    expect(app.breaksToday == 0, "snooze is no break")
}

func testRestartWhileDialogOpen() {
    let (app, world) = makeApp()
    world.answer = { _ in
        app.tick()
        expect(world.alerts.count == 1, "a tick during the dialog opens no second dialog")
        app.restart()
        return .cancel // what stopModal(withCode: .cancel) makes runModal return
    }
    run(app, world, seconds: 30 * 60)
    expect(world.stops == [.cancel], "restart closes the dialog: \(world.stops)")
    expect(title(app) == "Sit 30:00", "restart wins over the dialog: \(title(app))")
    run(app, world, seconds: 2)
    expect(title(app) == "Sit 29:58", "and counts down: \(title(app))")
}

func testMicrophoneHold() {
    let (app, world) = makeApp()
    world.microphoneUser = "Brave Browser"
    run(app, world, seconds: 30 * 60 + 60)
    expect(world.alerts.isEmpty, "no dialog while the microphone is in use")
    expect(title(app) == "Sit 00:00 · mic in use", "status says why: \(title(app))")
    expect(app.heldBy == "Brave Browser", "names the app: \(String(describing: app.heldBy))")
    app.remindNow()
    expect(world.alerts == ["Time to stand up"], "Remind me now shows the dialog: \(world.alerts)")

    let (released, releasedWorld) = makeApp()
    releasedWorld.microphoneUser = "Zoom"
    run(released, releasedWorld, seconds: 30 * 60 + 10)
    releasedWorld.microphoneUser = nil
    run(released, releasedWorld, seconds: 1)
    expect(releasedWorld.alerts == ["Time to stand up"], "dialog comes once the call ends: \(releasedWorld.alerts)")

    let (off, offWorld) = makeApp()
    off.holdDuringCalls = false
    offWorld.microphoneUser = "Zoom"
    run(off, offWorld, seconds: 30 * 60)
    expect(offWorld.alerts == ["Time to stand up"], "hold switched off: \(offWorld.alerts)")
}

func testAwayFromDesk() {
    let (app, world) = makeApp()
    run(app, world, seconds: 600)
    world.userAway = true
    run(app, world, seconds: 300)
    expect(title(app) == "Away", "idle 5 minutes shows Away: \(title(app))")
    run(app, world, seconds: 900)
    expect(world.alerts.isEmpty, "no dialog while away")
    world.userAway = false
    run(app, world, seconds: 1)
    expect(app.breaksToday == 1, "long absence counts as a break: \(app.breaksToday)")
    expect(title(app) == "Sit 30:00", "sitting timer starts again: \(title(app))")

    let (short, shortWorld) = makeApp()
    run(short, shortWorld, seconds: 600)
    short.screenLocked = true
    short.markAway()
    shortWorld.userAway = true
    run(short, shortWorld, seconds: 120)
    short.screenLocked = false
    shortWorld.userAway = false
    short.markBack()
    expect(short.breaksToday == 0, "short absence is no break: \(short.breaksToday)")
    expect(title(short) == "Sit 18:00", "timer kept running: \(title(short))")
}

func testStaleDialog() {
    let (app, world) = makeApp()
    world.answer = { _ in
        world.userAway = true
        run(app, world, seconds: 400)
        world.userAway = false
        run(app, world, seconds: 1)
        return world.stops.last ?? .alertFirstButtonReturn
    }
    run(app, world, seconds: 30 * 60)
    expect(world.stops == [.abort], "coming back closes the dialog: \(world.stops)")
    expect(app.breaksToday == 1, "the absence counts as a break: \(app.breaksToday)")
    expect(title(app) == "Sit 30:00", "sitting timer starts again: \(title(app))")

    let (slept, sleptWorld) = makeApp()
    sleptWorld.answer = { _ in
        sleptWorld.now += 600 // the Mac slept: no ticks, and idle restarts at wake
        slept.tick()
        return sleptWorld.stops.last ?? .alertFirstButtonReturn
    }
    run(slept, sleptWorld, seconds: 30 * 60)
    expect(sleptWorld.stops == [.abort], "sleep during the dialog counts too: \(sleptWorld.stops)")

    let (brief, briefWorld) = makeApp()
    briefWorld.answer = { _ in
        briefWorld.userAway = true
        run(brief, briefWorld, seconds: 100)
        briefWorld.userAway = false
        run(brief, briefWorld, seconds: 1)
        return briefWorld.stops.last ?? .alertFirstButtonReturn
    }
    run(brief, briefWorld, seconds: 30 * 60)
    expect(briefWorld.stops.isEmpty, "a short absence leaves the dialog open: \(briefWorld.stops)")
}

func testWorkHours() {
    let (app, world) = makeApp()
    app.workHoursOnly = true
    app.workDays = [1, 2, 3, 4, 5, 6, 7]
    app.workStartMinute = 9 * 60
    app.workEndMinute = 10 * 60 + 1
    run(app, world, seconds: 30)
    expect(title(app) == "Sit 29:30", "runs inside work hours: \(title(app))")
    run(app, world, seconds: 60)
    expect(title(app) == "Off hours", "stops after the end time: \(title(app))")
    run(app, world, seconds: 3600)
    expect(world.alerts.isEmpty, "no dialog off hours")
    app.workEndMinute = 17 * 60
    run(app, world, seconds: 1)
    expect(title(app) == "Sit 30:00", "starts fresh when work hours begin: \(title(app))")
    app.workDays = [1, 7]
    run(app, world, seconds: 1)
    expect(title(app) == "Off hours", "a Monday off is off hours: \(title(app))")
}

func testPauseFor() {
    let (app, world) = makeApp()
    let thirtyMinutes = NSMenuItem()
    thirtyMinutes.tag = 30
    app.pauseFor(thirtyMinutes)
    expect(title(app) == "Paused until 10:30", "shows the end of the pause: \(title(app))")
    run(app, world, seconds: 30 * 60 - 1)
    expect(title(app) == "Paused until 10:30", "still paused: \(title(app))")
    run(app, world, seconds: 1)
    expect(title(app) == "Sit 30:00", "sitting timer starts after the pause: \(title(app))")
    app.pauseFor(thirtyMinutes)
    app.togglePause()
    expect(title(app) == "Sit 30:00", "Resume ends the pause: \(title(app))")
}

func testPureFunctions() {
    expect(formatRemaining(0) == "00:00" && formatRemaining(45 * 60) == "45:00" && formatRemaining(61.5) == "01:02", "formatRemaining")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let mondayTen = Date(timeIntervalSince1970: 1_765_792_800) // 2025-12-15 10:00 UTC, a Monday
    let weekdays: Set<Int> = [2, 3, 4, 5, 6]
    expect(isWorkTime(mondayTen, days: weekdays, startMinute: 540, endMinute: 1020, calendar: calendar), "inside hours")
    expect(isWorkTime(mondayTen, days: weekdays, startMinute: 570, endMinute: 601, calendar: calendar), "minute precision")
    expect(!isWorkTime(mondayTen, days: weekdays, startMinute: 601, endMinute: 1020, calendar: calendar), "before start")
    expect(!isWorkTime(mondayTen, days: weekdays, startMinute: 540, endMinute: 600, calendar: calendar), "end is exclusive")
    expect(!isWorkTime(mondayTen, days: [1, 7], startMinute: 540, endMinute: 1020, calendar: calendar), "day not chosen")
    expect(isWorkTime(mondayTen, days: weekdays, startMinute: 1320, endMinute: 660, calendar: calendar), "overnight shift")
    expect(!isWorkTime(mondayTen, days: weekdays, startMinute: 1320, endMinute: 540, calendar: calendar), "after overnight shift")
    expect(weekBar(0, most: 0, width: 12) == "" && weekBar(4, most: 8, width: 12).count == 6, "weekBar scales")
    expect(weekBar(1, most: 100, width: 12).count == 1 && weekBar(8, most: 8, width: 12).count == 12, "weekBar bounds")
}

func runTests() {
    let tests: [(String, () -> Void)] = [
        ("pure functions", testPureFunctions),
        ("countdown, pause and restart", testCountdownPauseAndRestart),
        ("full sit and walk cycle", testFullCycle),
        ("snooze", testSnooze),
        ("restart while the dialog is open", testRestartWhileDialogOpen),
        ("microphone hold", testMicrophoneHold),
        ("away from the desk", testAwayFromDesk),
        ("stale dialog", testStaleDialog),
        ("work hours", testWorkHours),
        ("pause for", testPauseFor),
    ]
    for (name, test) in tests {
        let before = failures.count
        test()
        print(failures.count == before ? "ok    \(name)" : "FAIL  \(name)")
    }
    UserDefaults().removePersistentDomain(forName: "stand-reminder-tests")
    failures.forEach { print($0) }
    print(failures.isEmpty ? "self-test ok" : "\(failures.count) failed")
    exit(failures.isEmpty ? 0 : 1)
}
