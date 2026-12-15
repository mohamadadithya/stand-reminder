import AppKit
import CoreAudio
import ServiceManagement
import UserNotifications

func formatRemaining(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds.rounded(.up)))
    return String(format: "%02d:%02d", total / 60, total % 60)
}

// Days are Calendar weekdays (1 = Sunday). An end before the start means an overnight shift,
// checked against the day of the given date.
func isWorkTime(_ date: Date, days: Set<Int>, startMinute: Int, endMinute: Int, calendar: Calendar = .current) -> Bool {
    let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
    let minute = parts.hour! * 60 + parts.minute!
    guard days.contains(parts.weekday!) else { return false }
    if startMinute <= endMinute { return minute >= startMinute && minute < endMinute }
    return minute >= startMinute || minute < endMinute
}

// A text bar scaled so the busiest day fills the width; any break shows at least one block.
func weekBar(_ count: Int, most: Int, width: Int) -> String {
    guard count > 0, most > 0 else { return "" }
    return String(repeating: "▇", count: max(1, Int((Double(count) / Double(most) * Double(width)).rounded())))
}

// Lets a closure be a control's target, so each settings control needs no selector of its own.
final class ControlAction: NSObject {
    let run: (NSControl) -> Void
    init(_ run: @escaping (NSControl) -> Void) { self.run = run }
    @objc func fire(_ sender: NSControl) { run(sender) }
}

// True while any app records from the default input device, which is how calls show up.
func microphoneInUse() -> Bool {
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                             mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMain)
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
          device != 0 else { return false }
    address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
    var running = UInt32(0)
    size = UInt32(MemoryLayout<UInt32>.size)
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr else { return false }
    return running != 0
}

func secondsSinceLastInput() -> TimeInterval {
    CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
}

let movementIdeas = [
    "Roll your shoulders back 10 times, then walk to refill your water.",
    "Walk to a window and look at something far away for 20 seconds.",
    "Do 10 calf raises, then take a slow lap around the room.",
    "Stretch your arms overhead and take five deep breaths while walking.",
    "Take the stairs one floor and come back.",
    "Tilt your head gently to each side, then walk for a bit.",
    "Do a standing hamstring stretch and a few hip circles.",
]

enum Phase { case sitting, walking }

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let defaults = UserDefaults.standard
    var phase = Phase.sitting
    var endAt: Date?
    var pausedRemaining: TimeInterval = 0
    var pausedUntil: Date?
    var awaySince: Date?
    var screenLocked = false
    var offHours = false
    var heldForCall = false
    var warned = false
    var ticker: Timer?
    var settingsWindow: NSWindow?
    var settingsActions: [ControlAction] = []

    var sitMinutes: Int {
        get { defaults.object(forKey: "sitMinutes") as? Int ?? 45 }
        set { defaults.set(newValue, forKey: "sitMinutes") }
    }
    var walkMinutes: Int {
        get { defaults.object(forKey: "walkMinutes") as? Int ?? 5 }
        set { defaults.set(newValue, forKey: "walkMinutes") }
    }
    var workHoursOnly: Bool {
        get { defaults.bool(forKey: "workHoursOnly") }
        set { defaults.set(newValue, forKey: "workHoursOnly") }
    }
    // Falls back to the hour-only keys of the previous version, so saved hours carry over.
    var workStartMinute: Int {
        get { defaults.object(forKey: "workStartMinute") as? Int ?? (defaults.object(forKey: "workStartHour") as? Int ?? 9) * 60 }
        set { defaults.set(newValue, forKey: "workStartMinute") }
    }
    var workEndMinute: Int {
        get { defaults.object(forKey: "workEndMinute") as? Int ?? (defaults.object(forKey: "workEndHour") as? Int ?? 17) * 60 }
        set { defaults.set(newValue, forKey: "workEndMinute") }
    }
    var workDays: Set<Int> {
        get { Set(defaults.array(forKey: "workDays") as? [Int] ?? [2, 3, 4, 5, 6]) }
        set { defaults.set(newValue.sorted(), forKey: "workDays") }
    }
    var holdDuringCalls: Bool {
        get { defaults.object(forKey: "holdDuringCalls") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "holdDuringCalls") }
    }
    // Being away this long counts as a break; short gaps (coffee, reading) do not.
    var awayThreshold: TimeInterval { TimeInterval(max(walkMinutes, 5) * 60) }
    func breaksKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return "breaks-" + formatter.string(from: date)
    }
    var breaksToday: Int {
        get { defaults.integer(forKey: breaksKey(for: Date())) }
        set { defaults.set(newValue, forKey: breaksKey(for: Date())) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert]) { _, _ in }

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.imagePosition = .imageLeading

        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.screenLocked = true
            self?.markAway(since: Date())
        }
        distributed.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.screenLocked = false
            self?.markBack()
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.markAway(since: Date())
        }
        workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard self?.screenLocked == false else { return }
            self?.markBack()
        }

        start(.sitting, minutes: sitMinutes)
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        ticker?.tolerance = 0.2
    }

    func start(_ newPhase: Phase, minutes: Int) {
        phase = newPhase
        endAt = Date().addingTimeInterval(TimeInterval(minutes * 60))
        pausedRemaining = 0
        warned = false
        heldForCall = false
        refresh()
    }

    func tick() {
        let now = Date()
        if workHoursOnly && !isWorkTime(now, days: workDays, startMinute: workStartMinute, endMinute: workEndMinute) {
            offHours = true
            return refresh()
        }
        if offHours {
            offHours = false
            return restart()
        }
        if let pausedUntil {
            if now < pausedUntil { return refresh() }
            self.pausedUntil = nil
            return restart()
        }
        checkIdle(now)
        guard awaySince == nil, let endAt else { return refresh() }

        let remaining = endAt.timeIntervalSince(now)
        if phase == .sitting && remaining <= 60 && !warned {
            warned = true
            sendNotification(title: "Stand up in 1 minute", text: "Wrap up what you are doing.")
        }
        if remaining > 0 { return refresh() }
        if phase == .sitting && holdDuringCalls && microphoneInUse() {
            heldForCall = true
            return refresh()
        }
        self.endAt = nil
        if phase == .sitting { return remindToStand() }
        breaksToday += 1
        remindToWork()
    }

    func checkIdle(_ now: Date) {
        let idle = secondsSinceLastInput()
        if awaySince == nil && idle >= awayThreshold { return markAway(since: now.addingTimeInterval(-idle)) }
        if awaySince != nil && idle < 5 && !screenLocked { markBack() }
    }

    func markAway(since: Date) {
        // A manual pause stays paused; off hours and timed pauses already stop the timer.
        guard awaySince == nil, endAt != nil, !offHours, pausedUntil == nil else { return }
        awaySince = since
        refresh()
    }

    func markBack() {
        guard let awaySince else { return }
        self.awaySince = nil
        if Date().timeIntervalSince(awaySince) < awayThreshold { return refresh() }
        breaksToday += 1
        restart()
    }

    func remindToStand() {
        let idea = movementIdeas.randomElement()!
        let choice = showAlert(
            title: "Time to stand up",
            text: "You have been sitting for \(sitMinutes) minutes. Move for \(walkMinutes) minutes.\n\nTry this: \(idea)",
            buttons: ["OK, I am walking", "Snooze 5 minutes"])
        if choice == .alertFirstButtonReturn { return start(.walking, minutes: walkMinutes) }
        if choice == .abort {
            breaksToday += 1
            return restart()
        }
        start(.sitting, minutes: 5)
    }

    func remindToWork() {
        _ = showAlert(
            title: "Back to work",
            text: "Break is over. Sit back down with good posture.",
            buttons: ["Start working again"])
        start(.sitting, minutes: sitMinutes)
    }

    func showAlert(title: String, text: String, buttons: [String]) -> NSApplication.ModalResponse {
        refresh()
        sendNotification(title: title, text: text)
        NSSound(named: "Glass")?.play()
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        buttons.forEach { alert.addButton(withTitle: $0) }
        alert.window.level = .floating

        // The main timer does not run while the dialog is open, so watch for an absence here.
        // Coming back after being away long enough closes the dialog with .abort: that was the break.
        var lastCheck = Date()
        var leftAt: Date?
        let watcher = Timer(timeInterval: 1, repeats: true) { [unowned self] _ in
            let now = Date()
            let idle = secondsSinceLastInput()
            // A long gap between checks means the Mac slept.
            if now.timeIntervalSince(lastCheck) >= awayThreshold { leftAt = leftAt ?? lastCheck }
            if idle >= awayThreshold { leftAt = leftAt ?? now.addingTimeInterval(-idle) }
            lastCheck = now
            if leftAt != nil && idle < 5 && !screenLocked { NSApp.stopModal(withCode: .abort) }
        }
        RunLoop.main.add(watcher, forMode: .modalPanel)
        defer { watcher.invalidate() }
        return alert.runModal()
    }

    func sendNotification(title: String, text: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = text
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // The reminder dialog brings the app to the front, where macOS hides banners unless asked to show them.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    func refresh() {
        let (symbol, title) = statusText()
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        statusItem.button?.title = title
    }

    func statusText() -> (String, String) {
        if offHours { return ("moon.zzz", "Off hours") }
        if let pausedUntil { return ("pause.circle", "Paused until \(clockTime(pausedUntil))") }
        if awaySince != nil { return ("figure.walk", "Away") }
        let symbol = phase == .sitting ? "figure.seated.side.right" : "figure.walk"
        let label = phase == .sitting ? "Sit" : "Walk"
        let remaining = endAt.map { $0.timeIntervalSinceNow } ?? pausedRemaining
        if heldForCall { return (symbol, "\(label) 00:00 · on a call") }
        if endAt == nil { return (symbol, "\(label) \(formatRemaining(remaining)) (paused)") }
        return (symbol, "\(label) \(formatRemaining(remaining))")
    }

    func clockTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let isTimedPause = pausedUntil != nil
        menu.addItem(item(endAt == nil || isTimedPause ? "Resume" : "Pause", #selector(togglePause)))
        menu.addItem(choiceMenu("Pause for", options: [30, 60, 120], current: nil,
                                label: { $0 < 60 ? "\($0) min" : "\($0 / 60) hour\($0 > 60 ? "s" : "")" },
                                action: #selector(pauseFor)))
        menu.addItem(item("Restart sitting timer", #selector(restart)))
        menu.addItem(item("Stand up now", #selector(standNow)))
        menu.addItem(.separator())
        let stats = NSMenuItem(title: "Breaks today: \(breaksToday)", action: nil, keyEquivalent: "")
        stats.submenu = weekMenu()
        menu.addItem(stats)
        menu.addItem(.separator())
        let settings = item("Settings…", #selector(openSettings))
        settings.keyEquivalent = ","
        menu.addItem(settings)
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    func weekMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let row = { (text: String) in
            let menuItem = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            menuItem.attributedTitle = NSAttributedString(string: text, attributes: [.font: font])
            menu.addItem(menuItem)
        }
        let days = (0..<7).reversed().map { Calendar.current.date(byAdding: .day, value: -$0, to: Date())! }
        let counts = days.map { defaults.integer(forKey: breaksKey(for: $0)) }
        let most = counts.max()!
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM"
        row("Last 7 days")
        for (day, count) in zip(days, counts) {
            let name = formatter.string(from: day).padding(toLength: 11, withPad: " ", startingAt: 0)
            let bar = weekBar(count, most: most, width: 12).padding(toLength: 12, withPad: " ", startingAt: 0)
            row("\(name) \(bar) \(count)")
        }
        menu.addItem(.separator())
        let total = counts.reduce(0, +)
        row("Total: \(total) breaks")
        row(String(format: "Daily average: %.1f", Double(total) / 7))
        return menu
    }

    func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
        menuItem.target = self
        return menuItem
    }

    func choiceMenu(_ title: String, options: [Int], current: Int?, label: (Int) -> String, action: Selector) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for value in options {
            let option = item(label(value), action)
            option.tag = value
            option.state = value == current ? .on : .off
            submenu.addItem(option)
        }
        parent.submenu = submenu
        return parent
    }

    @objc func togglePause() {
        if pausedUntil != nil {
            pausedUntil = nil
            return restart()
        }
        if let endAt {
            pausedRemaining = endAt.timeIntervalSinceNow
            self.endAt = nil
        } else {
            endAt = Date().addingTimeInterval(pausedRemaining)
            pausedRemaining = 0
        }
        refresh()
    }

    @objc func pauseFor(_ sender: NSMenuItem) {
        pausedUntil = Date().addingTimeInterval(TimeInterval(sender.tag * 60))
        awaySince = nil
        refresh()
    }

    @objc func restart() {
        pausedUntil = nil
        awaySince = nil
        start(.sitting, minutes: sitMinutes)
    }

    @objc func standNow() {
        pausedUntil = nil
        awaySince = nil
        start(.walking, minutes: walkMinutes)
    }

    // MARK: Settings window

    @objc func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        if let settingsWindow, settingsWindow.isVisible { return settingsWindow.makeKeyAndOrderFront(nil) }
        settingsActions = []

        let sitting = numberField(sitMinutes, range: 1...180) { [unowned self] in
            sitMinutes = $0
            if phase == .sitting && endAt != nil { restart() }
        }
        let walking = numberField(walkMinutes, range: 1...60) { [unowned self] in walkMinutes = $0 }

        let dayOrder = [(2, "Mon"), (3, "Tue"), (4, "Wed"), (5, "Thu"), (6, "Fri"), (7, "Sat"), (1, "Sun")]
        let dayBoxes = dayOrder.map { day, name in
            let box = NSButton(checkboxWithTitle: name, target: nil, action: nil)
            box.state = workDays.contains(day) ? .on : .off
            bind(box) { [unowned self] control in
                if (control as! NSButton).state == .on { workDays.insert(day) } else { workDays.remove(day) }
                tick()
            }
            return box
        }
        let start = timePicker(workStartMinute) { [unowned self] in workStartMinute = $0; tick() }
        let end = timePicker(workEndMinute) { [unowned self] in workEndMinute = $0; tick() }
        let workControls: [NSControl] = dayBoxes + [start, end]
        workControls.forEach { $0.isEnabled = workHoursOnly }

        let workToggle = checkbox("Only remind me during work hours", workHoursOnly) { [unowned self] isOn in
            workHoursOnly = isOn
            workControls.forEach { $0.isEnabled = isOn }
            tick()
        }
        let callToggle = checkbox("Hold reminders while the microphone is in use", holdDuringCalls) { [unowned self] in
            holdDuringCalls = $0
        }
        let loginToggle = checkbox("Launch at login", SMAppService.mainApp.status == .enabled) { [unowned self] _ in
            setLaunchAtLogin()
        }

        let label = { (text: String) in NSTextField(labelWithString: text) }
        let grid = NSGridView(views: [
            [label("Sitting time:"), sitting],
            [label("Walking time:"), walking],
            [label("Work hours:"), workToggle],
            [NSGridCell.emptyContentView, NSStackView(views: dayBoxes)],
            [NSGridCell.emptyContentView, NSStackView(views: [start, label("to"), end])],
            [label("Calls:"), callToggle],
            [label("Startup:"), loginToggle],
        ])
        grid.rowSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.translatesAutoresizingMaskIntoConstraints = false

        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Stand Reminder Settings"
        window.isReleasedWhenClosed = false
        let content = NSView()
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            grid.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
        ])
        window.contentView = content
        window.center()
        window.makeKeyAndOrderFront(nil)
        settingsWindow = window
    }

    func bind(_ control: NSControl, _ run: @escaping (NSControl) -> Void) {
        let action = ControlAction(run)
        settingsActions.append(action)
        control.target = action
        control.action = #selector(ControlAction.fire(_:))
    }

    func checkbox(_ title: String, _ isOn: Bool, _ onChange: @escaping (Bool) -> Void) -> NSButton {
        let box = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        box.state = isOn ? .on : .off
        bind(box) { onChange(($0 as! NSButton).state == .on) }
        return box
    }

    func numberField(_ value: Int, range: ClosedRange<Int>, _ onChange: @escaping (Int) -> Void) -> NSView {
        let formatter = NumberFormatter()
        formatter.minimum = range.lowerBound as NSNumber
        formatter.maximum = range.upperBound as NSNumber
        formatter.allowsFloats = false
        let field = NSTextField(string: "\(value)")
        field.formatter = formatter
        field.alignment = .right
        field.cell?.sendsActionOnEndEditing = true
        field.widthAnchor.constraint(equalToConstant: 48).isActive = true
        let stepper = NSStepper()
        stepper.minValue = Double(range.lowerBound)
        stepper.maxValue = Double(range.upperBound)
        stepper.integerValue = value
        bind(stepper) { field.integerValue = $0.integerValue; onChange($0.integerValue) }
        bind(field) { stepper.integerValue = $0.integerValue; onChange($0.integerValue) }
        return NSStackView(views: [field, stepper, NSTextField(labelWithString: "min")])
    }

    func timePicker(_ minuteOfDay: Int, _ onChange: @escaping (Int) -> Void) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = .hourMinute
        picker.dateValue = Calendar.current.date(bySettingHour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0, of: Date())!
        bind(picker) {
            let time = Calendar.current.dateComponents([.hour, .minute], from: ($0 as! NSDatePicker).dateValue)
            onChange(time.hour! * 60 + time.minute!)
        }
        return picker
    }

    func setLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not change Launch at login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}

func runSelfTest() {
    precondition(formatRemaining(0) == "00:00" && formatRemaining(45 * 60) == "45:00" && formatRemaining(61.5) == "01:02")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let mondayTen = Date(timeIntervalSince1970: 1_765_792_800) // 2025-12-15 10:00 UTC, a Monday
    let weekdays: Set<Int> = [2, 3, 4, 5, 6]
    precondition(isWorkTime(mondayTen, days: weekdays, startMinute: 540, endMinute: 1020, calendar: calendar))
    precondition(isWorkTime(mondayTen, days: weekdays, startMinute: 570, endMinute: 601, calendar: calendar))
    precondition(!isWorkTime(mondayTen, days: weekdays, startMinute: 601, endMinute: 1020, calendar: calendar))
    precondition(!isWorkTime(mondayTen, days: weekdays, startMinute: 540, endMinute: 600, calendar: calendar))
    precondition(!isWorkTime(mondayTen, days: [1, 7], startMinute: 540, endMinute: 1020, calendar: calendar))
    precondition(isWorkTime(mondayTen, days: weekdays, startMinute: 1320, endMinute: 660, calendar: calendar)) // overnight shift
    precondition(!isWorkTime(mondayTen, days: weekdays, startMinute: 1320, endMinute: 540, calendar: calendar))
    precondition(weekBar(0, most: 0, width: 12) == "" && weekBar(4, most: 8, width: 12).count == 6)
    precondition(weekBar(1, most: 100, width: 12).count == 1 && weekBar(8, most: 8, width: 12).count == 12)
    print("self-test ok")
}

if CommandLine.arguments.contains("--self-test") {
    runSelfTest()
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
