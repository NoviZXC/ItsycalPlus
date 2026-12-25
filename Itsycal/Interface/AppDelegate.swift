//
//  AppDelegate.swift
//  Petit Cal
//

import AppKit
import CoreAudio
import MASShortcut

@main
enum Main {
    // NSApplication's delegate is weak, so keep a strong reference.
    @MainActor static let delegate = AppDelegate()

    @MainActor static func main() {
        #if !APP_STORE
        Migration.run()
        #endif
        NSApplication.shared.delegate = delegate
        NSApplication.shared.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences.shared
    private var model: CalendarModel!
    private var statusItem: StatusItemController!
    private var panel: PanelController!
    private var settings: SettingsWindowController!
    private var timer: Timer?
    private var lastMinute: TimeInterval = 0
    private var launchURLs: [URL] = []
    private var observedDefaults: [DefaultsObserver] = []

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = mainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if !APP_STORE
        // The user can put their own beep.mp3 in this folder.
        if let folder = supportFolder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        #endif
        NSApp.appearance = preferences.appearance

        model = CalendarModel()
        statusItem = StatusItemController(model: model)
        panel = PanelController(model: model, statusItem: statusItem.item)
        settings = SettingsWindowController(eventCenter: model.eventCenter)

        statusItem.onClick = { [weak self] in self?.panel.toggle() }
        statusItem.onMove = { [weak self] in self?.panel.statusItemMoved() }
        statusItem.onSettings = { [weak self] in self?.showSettings(nil) }
        panel.onSettings = { [weak self] in self?.showSettings($0) }
        model.onEventsChanged = { [weak self] in
            self?.statusItem.update()
            self?.panel.closeDetail()
        }
        model.onAgendaChanged = { [weak self] in self?.panel.closeDetail() }

        MASShortcutBinder.shared().bindingOptions = [NSBindingOption.valueTransformerName: MASDictionaryTransformerName]
        MASShortcutBinder.shared().bindShortcut(withDefaultsKey: kKeyboardShortcut) { [weak self] in
            self?.panel.toggle()
        }

        observeNotifications()
        observeDefaults()
        tick()
        if !launchURLs.isEmpty { application(NSApp, open: launchURLs) }
        #if DEBUG
        if SampleData.isEnabled { SampleData.showScreen(model: model, showPanel: panel.showBehind) }
        if SampleData.showsScreen { return }
        #endif
        #if !APP_STORE
        Updater.shared.isIdle = { [weak self] in
            guard let self else { return false }
            return !panel.panel.isVisible && !settings.isVisible && !statusItem.isBusy
        }
        Updater.shared.start()
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Don't remove the status item: that forgets its position.
        MASShortcutMonitor.shared().unregisterAllShortcuts()
    }

    private func showSettings(_ pane: SettingsPane?) {
        panel.closePopovers()
        settings.show(pane)
    }

    #if !APP_STORE
    private var supportFolder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appending(path: Bundle.main.bundleIdentifier ?? "PetitCal", directoryHint: .isDirectory)
    }
    #endif

    // MARK: URLs

    /// petitcal://date/now or petitcal://date/yyyy-MM-dd. The version from
    /// GitHub also opens itsycalplus://, from before the app was renamed.
    func application(_ application: NSApplication, open urls: [URL]) {
        // A URL that launches the app arrives before it finishes launching.
        guard model != nil else { return launchURLs = urls }
        guard let url = urls.first, url.host() == "date", url.pathComponents.count == 2 else { return }
        let text = url.pathComponents[1]
        let date = text == "now" ? model.todayDate() : Self.date(from: text)
        guard let date else { return }
        model.go(to: date)
        if !panel.panel.isVisible { panel.show() }
        model.showDetails(true)
    }

    /// Read a Gregorian yyyy-MM-dd date. The numbers are read directly
    /// because DateFormatter would read them in the user's calendar.
    static func date(from text: String) -> MoDate? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, zip(parts, [4, 2, 2]).allSatisfy({ part, length in
            (1...length).contains(part.count) && part.allSatisfy { $0.isASCII && $0.isNumber }
        }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        let date = MakeDate(numbers[0], numbers[1] - 1, numbers[2])
        return IsValidDate(date) ? date : nil
    }

    // MARK: Time

    /// Runs at the start of every minute, or every second if the clock
    /// shows seconds.
    private func tick() {
        let now = Date()
        beepOnTheHour(now)

        let next: Date
        if statusItem.clockUsesSeconds {
            next = Date(timeIntervalSinceReferenceDate: now.timeIntervalSinceReferenceDate.rounded(.down) + 1)
        } else {
            next = Calendar.current.nextDate(after: now, matching: DateComponents(second: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(60)
        }
        timer?.invalidate()
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let time = MonotonicClockTime()
        let isNewMinute = time - lastMinute > 59.5
        if isNewMinute {
            lastMinute = time
            // Dim past events and enable meeting buttons.
            if panel.panel.isVisible { model.tick() }
            #if !APP_STORE
            Updater.shared.installIfIdle()
            #endif
        }
        // Go back to today 10 minutes after the panel was hidden.
        if let hidden = panel.hiddenSince, time - hidden > 599.5 {
            panel.resetInactivity()
            model.showToday()
        }
        if statusItem.clockUsesTime || isNewMinute { statusItem.update() }
    }

    private func beepOnTheHour(_ now: Date) {
        let time = Calendar.current.dateComponents([.minute, .second], from: now)
        guard preferences.bool(kBeepBeepOnTheHour), time.minute == 0, time.second == 0 else { return }
        var sound = NSSound(named: "beep")
        #if !APP_STORE
        if let custom = supportFolder?.appending(path: "beep.mp3"), FileManager.default.fileExists(atPath: custom.path) {
            sound = NSSound(contentsOf: custom, byReference: false)
        }
        #endif
        // Cap the volume so it's not too loud.
        let cap: Float = 0.12
        let volume = Self.systemVolume() ?? 1
        sound?.volume = volume >= cap ? cap / volume : 1
        sound?.play()
    }

    private static func systemVolume() -> Float? {
        var device = AudioDeviceID()
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else { return nil }
        address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeOutput, mElement: 1)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var volume: Float32 = 0
        size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr else { return nil }
        return volume
    }

    // MARK: Changes

    private func observeNotifications() {
        func on(_ name: Notification.Name, _ center: NotificationCenter = .default, _ action: @escaping @MainActor () -> Void) {
            _ = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated(action)
            }
        }
        on(.NSCalendarDayChanged) { [self] in
            model.showToday()
            model.updateOverdue()
            model.tick()
            statusItem.update()
            tick()
        }
        on(.NSSystemTimeZoneDidChange) { [self] in
            model.updateToday()
            statusItem.update()
            tick()
            model.eventCenter.refetchAll()
        }
        on(NSLocale.currentLocaleDidChangeNotification) { [self] in
            model.localeChanged()
            statusItem.update()
            tick()
        }
        on(.NSSystemClockDidChange) { [self] in
            model.updateToday()
            statusItem.update()
            tick()
            model.eventCenter.refetchAll()
        }
        on(NSWorkspace.didWakeNotification, NSWorkspace.shared.notificationCenter) { [self] in
            model.updateToday()
            statusItem.update()
            tick()
        }
    }

    private func observeDefaults() {
        func on(_ keys: [String], _ action: @escaping @MainActor () -> Void) {
            observedDefaults += keys.map { DefaultsObserver(key: $0, action: action) }
        }
        // More agenda days, or another first day of the week, can extend
        // the dates to fetch. Fetching does nothing if they're cached.
        on([kShowEventDays, kWeekStartDOW]) { [self] in model.eventCenter.fetchEvents() }
        #if !APP_STORE
        on([kFollowCalendarApp]) { [self] in model.eventCenter.updateCalendarsHiddenInCalendarApp() }
        #endif
        // Completed reminders are only fetched when shown.
        on([kShowCompletedReminders]) { [self] in model.eventCenter.refetchAll() }
        on([kMenuBarIconType, kShowMonthInIcon, kShowDayOfWeekInIcon, kShowMeetingIndicator, kHideIcon, kBaselineOffset]) { [self] in
            statusItem.update()
        }
        on([kClockFormat]) { [self] in
            statusItem.clockFormatChanged()
            tick()
        }
        on([kWindowPosition]) { [self] in panel.windowPositionChanged() }
        on([kThemePreference]) { [self] in NSApp.appearance = preferences.appearance }
    }

    // MARK: Main menu

    /// The app has no menu bar, but AppKit uses the main menu for standard
    /// keyboard shortcuts like ⌘C and ⌘Z. It's never shown, so the titles
    /// aren't localized.
    private func mainMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        menu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        menu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        menu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        menu.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        menu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        let mainMenu = NSMenu()
        mainMenu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = menu
        return mainMenu
    }
}

/// Runs an action on the main thread when a setting changes, including from
/// `defaults write`.
private final class DefaultsObserver: NSObject {
    private let key: String
    private let action: @MainActor () -> Void

    init(key: String, action: @escaping @MainActor () -> Void) {
        self.key = key
        self.action = action
        super.init()
        UserDefaults.standard.addObserver(self, forKeyPath: key, options: [], context: nil)
    }

    deinit {
        UserDefaults.standard.removeObserver(self, forKeyPath: key)
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        let action = action
        DispatchQueue.main.async { MainActor.assumeIsolated(action) }
    }
}
