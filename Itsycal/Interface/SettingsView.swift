//
//  SettingsView.swift
//  Petit Cal
//

import SwiftUI
import EventKit
import MASShortcut
import ServiceManagement

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, menuBar, calendar, events, about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: L("General")
        case .menuBar: L("Menu Bar")
        case .calendar: L("Calendar")
        case .events: L("Events")
        case .about: L("About")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .menuBar: "menubar.rectangle"
        case .calendar: "calendar"
        case .events: "list.bullet"
        case .about: "info"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .menuBar: .blue
        case .calendar: .red
        case .events: .orange
        case .about: .gray
        }
    }
}

@MainActor @Observable
final class SettingsModel {
    var pane = SettingsPane.general
    @ObservationIgnored let eventCenter: EventCenter
    @ObservationIgnored weak var window: NSWindow?
    /// Account names and CalendarInfos, from the event center.
    var sources: [Any] = []
    /// Identifiers of the calendars that are hidden in Calendar.app.
    var hiddenCalendars: Set<String> = []
    var remindersStatus = EKAuthorizationStatus.notDetermined

    init(eventCenter: EventCenter) {
        self.eventCenter = eventCenter
    }

    func reload() {
        sources = eventCenter.sourcesAndCalendars() ?? []
        #if DEBUG
        if SampleData.isEnabled { sources = SampleData.sources }
        #endif
        hiddenCalendars = eventCenter.calendarsHiddenInCalendarApp()
        eventCenter.updateCalendarsHiddenInCalendarApp()
        remindersStatus = eventCenter.remindersAuthorizationStatus
    }
}

@MainActor
final class SettingsWindowController: NSObject {
    private let model: SettingsModel
    private var window: NSWindow?

    init(eventCenter: EventCenter) {
        model = SettingsModel(eventCenter: eventCenter)
    }

    var isVisible: Bool { window?.isVisible ?? false }

    func show(_ pane: SettingsPane?) {
        if let pane { model.pane = pane }
        model.reload()
        let window = window ?? Self.makeWindow(model)
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    static func makeWindow(_ model: SettingsModel) -> NSWindow {
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 680, height: 520))
        window.center()
        window.title = model.pane.title
        model.window = window
        return window
    }
}

/// Settings, laid out like System Settings.
struct SettingsView: View {
    @Bindable var model: SettingsModel

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(selection: Binding(get: { model.pane }, set: { if let pane = $0 { model.pane = pane } })) {
                ForEach(SettingsPane.allCases) { pane in
                    Label {
                        Text(pane.title)
                    } icon: {
                        Image(systemName: pane.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 21, height: 21)
                            .background(pane.color.gradient, in: .rect(cornerRadius: 6, style: .continuous))
                    }
                    .tag(pane)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 200, max: 200)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch model.pane {
                case .general: GeneralPane()
                case .menuBar: MenuBarPane()
                case .calendar: CalendarPane()
                case .events: EventsPane(model: model)
                case .about: AboutPane()
                }
            }
            .formStyle(.grouped)
        }
        .onChange(of: model.pane) { model.window?.title = model.pane.title }
        .frame(width: 680, height: 520)
    }
}

/// Existing translations of labels end with a colon.
private func label(_ key: String) -> String {
    L(key).trimmingCharacters(in: CharacterSet(charactersIn: ":： \u{a0}\u{202f}"))
}

// MARK: - General

private struct GeneralPane: View {
    @State private var preferences = Preferences.shared
    #if !APP_STORE
    @State private var updater = Updater.shared
    #endif
    @State private var launchesAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                Toggle(L("Launch at login"), isOn: Binding(get: { launchesAtLogin }, set: setLaunchesAtLogin))
                HStack {
                    Text(L("Keyboard shortcut"))
                    Spacer()
                    ShortcutField().frame(width: 170, height: 22)
                }
                Picker(label("Window position:"), selection: preferences.binding(int: kWindowPosition)) {
                    Text(L("Below menu bar icon")).tag(WindowPosition.belowMenuBarIcon.rawValue)
                    Text(L("Top right of screen")).tag(WindowPosition.topRightOfScreen.rawValue)
                }
            }
            Section {
                Picker(L("Appearance"), selection: preferences.binding(int: kThemePreference)) {
                    Text(L("System Theme")).tag(0)
                    Text(L("Light Theme")).tag(1)
                    Text(L("Dark Theme")).tag(2)
                }
                Picker(L("Size"), selection: preferences.binding(int: kSizePreference)) {
                    Text(L("Small")).tag(0)
                    Text(L("Medium")).tag(1)
                    Text(L("Large")).tag(2)
                }
                .pickerStyle(.segmented)
            }
            Section {
                Toggle(L("Beep beep on the hour"), isOn: preferences.binding(bool: kBeepBeepOnTheHour))
            }
            #if !APP_STORE
            Section {
                Toggle(L("Check for updates every day"), isOn: Binding(get: { updater.checksAutomatically }, set: updater.setChecksAutomatically))
                Toggle(L("Install updates without asking"), isOn: Binding(get: { updater.installsAutomatically }, set: updater.setInstallsAutomatically))
                    .disabled(!updater.checksAutomatically)
                LabeledContent(L("Updates")) {
                    if let version = updater.newVersion {
                        Button(String(format: L("Update to %@"), version)) { updater.check() }
                    } else {
                        Button(L("Check Now")) { updater.check() }.disabled(!updater.canCheck)
                    }
                }
            } footer: {
                Text(L("Updates come from GitHub. Petit Cal doesn't connect to anything else.")).font(.callout).foregroundStyle(.secondary)
            }
            #endif
        }
        // It can also be changed in System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            launchesAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func setLaunchesAtLogin(_ launches: Bool) {
        do {
            if launches { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSAlert(error: error).runModal()
        }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
        if launches, SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}

/// Records the keyboard shortcut that shows the panel.
private struct ShortcutField: NSViewRepresentable {
    func makeNSView(context: Context) -> MASShortcutView {
        let view = MASShortcutView()
        view.setAssociatedUserDefaultsKey(kKeyboardShortcut, withTransformerName: MASDictionaryTransformerName)
        return view
    }

    func updateNSView(_ view: MASShortcutView, context: Context) {}
}

// MARK: - Menu bar

private struct MenuBarPane: View {
    @State private var preferences = Preferences.shared

    var body: some View {
        let pattern = preferences.string(kClockFormat)
        let hidesIcon = preferences.bool(kHideIcon) && !pattern.isEmpty
        Form {
            Section {
                Picker(L("Menu bar icon"), selection: preferences.binding(int: kMenuBarIconType)) {
                    ForEach(IconStyle.allCases, id: \.self) { style in
                        Label {
                            Text(title(style))
                        } icon: {
                            if let image = MenuBarIcon.image(day: 23, text: "23", textWithoutDay: nil, style: style, meeting: false) {
                                Image(nsImage: image).frame(width: 26)
                            }
                        }
                        .tag(style.rawValue)
                    }
                }
                .pickerStyle(.inline)
                .disabled(hidesIcon)
            }
            Section {
                Toggle(L("Show month in icon"), isOn: preferences.binding(bool: kShowMonthInIcon)).disabled(hidesIcon)
                Toggle(L("Show day of week in icon"), isOn: preferences.binding(bool: kShowDayOfWeekInIcon)).disabled(hidesIcon)
            }
            Section {
                TextField(L("Datetime pattern"), text: preferences.binding(string: kClockFormat), prompt: Text(verbatim: "E d MMM HH:mm"))
                if !pattern.isEmpty {
                    LabeledContent("") {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(preview(pattern, context.date)).monospacedDigit()
                        }
                    }
                }
                Toggle(L("Hide icon"), isOn: preferences.binding(bool: kHideIcon)).disabled(pattern.isEmpty)
            } footer: {
                Link(L("Help"), destination: Links.datePatterns).font(.callout)
            }
        }
    }

    private func title(_ style: IconStyle) -> String {
        switch style {
        case .calendar: L("Calendar")
        case .filled: L("Filled date")
        case .outlined: L("Outlined date")
        }
    }

    private func preview(_ pattern: String, _ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.formattingContext = .standalone
        formatter.calendar = Calendar(identifier: .iso8601)
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}

// MARK: - Calendar

private struct CalendarPane: View {
    @State private var preferences = Preferences.shared

    var body: some View {
        Form {
            Section {
                Toggle(L("Show only the month until I click a day"), isOn: preferences.binding(bool: kShowOnlyMonth))
            }
            Section {
                Picker(label("First day of week:"), selection: preferences.binding(int: kWeekStartDOW)) {
                    ForEach(0..<7, id: \.self) { Text(L(Self.weekdays[$0])).tag($0) }
                }
                LabeledContent(label("Highlight:")) {
                    HStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { column in
                            weekdayButton((preferences.weekStart + column) % 7)
                        }
                    }
                }
                Toggle(L("Show calendar weeks"), isOn: preferences.binding(bool: kShowWeeks))
                Toggle(L("Outline current month"), isOn: preferences.binding(bool: kDoNotDrawOutlineAroundCurrentMonth, inverted: true))
            }
            Section {
                Toggle(L("Show event dots"), isOn: preferences.binding(bool: kShowEventDots))
                Toggle(L("Use colored dots"), isOn: preferences.binding(bool: kUseColoredDots))
                    .disabled(!preferences.bool(kShowEventDots))
            }
        }
    }

    private static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    private func weekdayButton(_ weekday: Int) -> some View {
        let isOn = preferences.isHighlighted(weekday: weekday)
        return Button {
            preferences.set(preferences.int(kHighlightedDOWs) ^ (1 << weekday), kHighlightedDOWs)
        } label: {
            Text(DateFormatter().veryShortStandaloneWeekdaySymbols[weekday].uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(width: 22, height: 22)
                .background(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.08)), in: .circle)
        }
        .buttonStyle(.plain)
        .help(L(Self.weekdays[weekday]))
        .accessibilityLabel(L(Self.weekdays[weekday]))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Events

private struct EventsPane: View {
    let model: SettingsModel
    @State private var preferences = Preferences.shared

    private struct Account: Identifiable {
        let id: Int
        let name: String
        var calendars: [CalendarInfo]
    }

    /// The event center lists each account's name, then its calendars.
    private var accounts: [Account] {
        var accounts: [Account] = []
        for source in model.sources {
            if let name = source as? String {
                accounts.append(Account(id: accounts.count, name: name, calendars: []))
            } else if let info = source as? CalendarInfo, !accounts.isEmpty {
                accounts[accounts.count - 1].calendars.append(info)
            }
        }
        return accounts
    }

    var body: some View {
        let hasReminders = model.remindersStatus == .fullAccess
        let hasCalendars = model.eventCenter.calendarAccessGranted
        Form {
            Section {
                Picker(label("Show:"), selection: preferences.binding(int: kShowEventDays)) {
                    ForEach(Self.days.indices, id: \.self) { Text(L(Self.days[$0])).tag($0) }
                }
                Toggle(L("Show event location"), isOn: preferences.binding(bool: kShowLocation))
                Toggle(L("Show days with no events"), isOn: preferences.binding(bool: kShowDaysWithNoEventsInAgenda))
                Group {
                    Toggle(L("Show completed reminders"), isOn: preferences.binding(bool: kShowCompletedReminders))
                    Toggle(L("Show overdue reminders at the top"), isOn: preferences.binding(bool: kShowOverdueReminders))
                }
                .disabled(!hasReminders)
            } header: {
                Text(L("Event List"))
            }
            .disabled(!hasCalendars && !hasReminders)

            if !hasCalendars {
                Section {
                    denied("Calendar access denied.\n\nPetit Cal is more useful when it can display events from your calendars. You can change this setting in System Settings › Privacy & Security › Calendars", pane: "Calendars")
                }
            }
            #if !APP_STORE
            if hasCalendars {
                Section {
                    Toggle(L("Hide the calendars I hide in Calendar"), isOn: preferences.binding(bool: kFollowCalendarApp))
                        .onChange(of: preferences.bool(kFollowCalendarApp)) { model.reload() }
                }
            }
            #endif
            ForEach(accounts) { account in
                Section(account.name) {
                    ForEach(account.calendars, id: \.calendar.calendarIdentifier) { info in
                        let isHidden = model.hiddenCalendars.contains(info.calendar.calendarIdentifier)
                        Toggle(isOn: Binding(get: { info.selected && !isHidden }, set: { select(info, $0) })) {
                            Label {
                                Text(info.calendar.title)
                                if isHidden { Text(L("Hidden in Calendar")) }
                            } icon: {
                                Circle().fill(Color(nsColor: info.calendar.color)).frame(width: 10, height: 10)
                            }
                        }
                        .disabled(isHidden)
                    }
                }
            }
            if !hasReminders {
                Section(L("Reminders")) {
                    if model.remindersStatus == .notDetermined {
                        Button(L("Show Reminders…")) {
                            model.eventCenter.requestRemindersAccess { MainActor.assumeIsolated { model.reload() } }
                        }
                    } else {
                        denied("Reminders access denied. You can change this setting in System Settings › Privacy & Security › Reminders", pane: "Reminders")
                    }
                }
            }
        }
        .onAppear { model.reload() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.reload() }
    }

    private static let days = ["No events", "1 day", "2 days", "3 days", "4 days", "5 days", "6 days", "7 days", "14 days", "31 days"]

    private func select(_ info: CalendarInfo, _ selected: Bool) {
        model.eventCenter.updateSelectedCalendars(forIdentifier: info.calendar.calendarIdentifier, selected: selected)
        model.reload()
    }

    private func denied(_ message: String, pane: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L(message)).foregroundStyle(.secondary)
            Button(L("Open System Settings…")) { Links.openPrivacySettings(pane) }
        }
    }
}

// MARK: - About

private struct AboutPane: View {
    var body: some View {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        Form {
            Section {
                VStack(spacing: 6) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
                    Text(verbatim: "Petit Cal").font(.title2.weight(.semibold))
                    Text(version).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            Section {
                LabeledContent(L("Help")) {
                    Link("github.com/NoviZXC/PetitCal", destination: Links.help)
                }
                LabeledContent(L("Privacy")) {
                    Link(L("Privacy Policy"), destination: Links.privacy)
                }
                LabeledContent(L("Based on Itsycal by Sanjay Madan")) {
                    Link("mowglii.com", destination: Links.itsycal)
                }
            } footer: {
                Text(verbatim: "© 2026 Hans Quiroz · © 2012 – 2026 Sanjay Madan · MIT License").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}
