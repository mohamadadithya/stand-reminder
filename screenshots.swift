// Renders the README screenshots with `StandReminder --screenshots docs`. Windows draw themselves
// into images, so no screen recording permission is needed. The menu bar menu cannot be drawn this way.
import AppKit

func saveSnapshot(of window: NSWindow, to url: URL) {
    // The frame view includes the title bar and the window's rounded corners.
    let view = window.contentView!.superview!
    let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: image)
    try! image.representation(using: .png, properties: [:])!.write(to: url)
}

func renderScreenshots(to folder: URL) {
    _ = NSApplication.shared
    for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        NSApp.appearance = NSAppearance(named: appearance)

        let alert = makeAlert(
            title: "Time to stand up",
            text: "You have been sitting for 45 minutes. Move for 5 minutes.\n\nTry this: \(movementIdeas[1])",
            buttons: ["OK, I am walking", "Snooze 5 minutes"])
        alert.layout()
        saveSnapshot(of: alert.window, to: folder.appendingPathComponent("reminder-\(suffix).png"))

        let suite = "stand-reminder-screenshots"
        UserDefaults().removePersistentDomain(forName: suite)
        let delegate = AppDelegate(defaults: UserDefaults(suiteName: suite)!)
        delegate.workHoursOnly = true
        delegate.workStartMinute = 9 * 60
        delegate.workEndMinute = 17 * 60 + 30
        delegate.openSettings()
        let settings = delegate.settingsWindow!
        settings.makeFirstResponder(nil)
        settings.displayIfNeeded()
        saveSnapshot(of: settings, to: folder.appendingPathComponent("settings-\(suffix).png"))
        settings.close()
        UserDefaults().removePersistentDomain(forName: suite)
    }
}
