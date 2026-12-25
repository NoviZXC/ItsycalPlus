//
//  NewEventView.swift
//  Petit Cal
//

import SwiftUI
import EventKit

/// A new event before it's saved. Its rules for dates and alerts are
/// Calendar's.
@MainActor @Observable
final class NewEvent {
    enum Frequency: Int, CaseIterable {
        case none, day, week, twoWeeks, month, year

        var title: String {
            switch self {
            case .none: L("None")
            case .day: L("Every Day")
            case .week: L("Every Week")
            case .twoWeeks: String(format: L("Every %zd Weeks"), 2)
            case .month: L("Every Month")
            case .year: L("Every Year")
            }
        }

        func rule(end: Date?) -> EKRecurrenceRule? {
            let frequency: EKRecurrenceFrequency
            switch self {
            case .none: return nil
            case .day: frequency = .daily
            case .week, .twoWeeks: frequency = .weekly
            case .month: frequency = .monthly
            case .year: frequency = .yearly
            }
            return EKRecurrenceRule(recurrenceWith: frequency, interval: self == .twoWeeks ? 2 : 1, end: end.map(EKRecurrenceEnd.init(end:)))
        }
    }

    /// An alert's title and its offset from the event's start. The first of
    /// each list is no alert.
    struct Alert {
        let title: String
        let offset: TimeInterval?

        static let regular = [
            Alert(title: "None", offset: nil),
            Alert(title: "At time of event", offset: 0),
            Alert(title: "5 minutes before", offset: -300),
            Alert(title: "10 minutes before", offset: -600),
            Alert(title: "15 minutes before", offset: -900),
            Alert(title: "30 minutes before", offset: -1800),
            Alert(title: "1 hour before", offset: -3600),
            Alert(title: "2 hours before", offset: -7200),
            Alert(title: "1 day before", offset: -86400),
            Alert(title: "2 days before", offset: -172800),
        ]
        static let allDay = [
            Alert(title: "None", offset: nil),
            Alert(title: "On day of event (9 AM)", offset: 32400),
            Alert(title: "1 day before (9 AM)", offset: -54000),
            Alert(title: "2 days before (9 AM)", offset: -140400),
            Alert(title: "1 week before", offset: -572400),
        ]
        /// Changing All-day converts the alerts, like Calendar does.
        static let allDayForRegular = [0, 1, 1, 1, 1, 1, 1, 1, 2, 3]
        static let regularForAllDay = [0, 1, 8, 9, 0]
        static let maxCount = 3
    }

    @ObservationIgnored private let eventCenter: EventCenter
    @ObservationIgnored private let calendar: Calendar
    /// The calendars events can be added to, by account.
    let accounts: [(name: String, calendars: [EKCalendar])]

    var title = ""
    var location = ""
    var url = ""
    var notes = ""
    private(set) var isAllDay = false
    private(set) var start: Date
    var end: Date
    var frequency = Frequency.none
    var repeatsForever = true
    var repeatEnd: Date
    private(set) var calendarID: String?
    /// Indexes in `alertOptions`, with at most one 0 (none), at the end.
    private(set) var alerts = [0]
    /// The calendar's default alert, and whether the user kept it.
    @ObservationIgnored private var defaultAlert = 0
    @ObservationIgnored private var keepsDefaultAlert = true

    init(eventCenter: EventCenter, calendar: Calendar, day: Date) {
        self.eventCenter = eventCenter
        self.calendar = calendar

        var accounts: [(name: String, calendars: [EKCalendar])] = []
        var lastSource: EKSource?
        var sources = eventCenter.sourcesAndCalendars() ?? []
        #if DEBUG
        if SampleData.isEnabled { sources = SampleData.sources }
        #endif
        for case let info as CalendarInfo in sources {
            guard let ekCalendar = info.calendar, ekCalendar.allowsContentModifications,
                  ekCalendar.allowedEntityTypes.contains(.event) else { continue }
            if accounts.isEmpty || ekCalendar.source != lastSource {
                accounts.append((ekCalendar.source?.title ?? "???", []))
                lastSource = ekCalendar.source
            }
            accounts[accounts.count - 1].calendars.append(ekCalendar)
        }
        self.accounts = accounts

        // Start at the next hour today, or else at 8 AM.
        let now = Date()
        let start: Date
        if calendar.isDate(day, inSameDayAs: now) {
            start = calendar.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) ?? now
        } else {
            start = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day) ?? day
        }
        self.start = start
        end = start
        repeatEnd = start
        end = defaultEnd
        repeatEnd = end

        let calendars = accounts.flatMap(\.calendars)
        let defaultID = eventCenter.defaultCalendarIdentifier
        calendarID = (calendars.first { $0.calendarIdentifier == defaultID } ?? calendars.first)?.calendarIdentifier
        resetAlerts()
    }

    /// The end for the default duration in Calendar's settings. The sandbox
    /// of the App Store version can't read them.
    private var defaultEnd: Date {
        #if APP_STORE
        let minutes: Int? = nil
        #else
        let minutes = UserDefaults(suiteName: "com.apple.iCal")?.object(forKey: "Default duration in minutes for new event") as? Int
        #endif
        return calendar.date(byAdding: .minute, value: minutes ?? 60, to: start) ?? start
    }

    var selectedCalendar: EKCalendar? {
        accounts.lazy.flatMap(\.calendars).first { $0.calendarIdentifier == calendarID }
    }

    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var canSave: Bool { !trimmedTitle.isEmpty && end >= start }

    func setStart(_ date: Date) {
        start = date
        end = defaultEnd
        repeatEnd = max(repeatEnd, date)
    }

    // MARK: Alerts

    var alertOptions: [Alert] { isAllDay ? Alert.allDay : Alert.regular }

    func setAllDay(_ allDay: Bool) {
        guard allDay != isAllDay else { return }
        let table = allDay ? Alert.allDayForRegular : Alert.regularForAllDay
        let converted = Set(alertsWithoutDefault.map { table[$0] }).subtracting([0])
        isAllDay = allDay
        resetAlerts()
        showAlertsWithDefault(Array(converted))
    }

    func setCalendar(_ id: String?) {
        let kept = alertsWithoutDefault
        calendarID = id
        resetAlerts()
        showAlertsWithDefault(kept)
    }

    func setAlert(_ option: Int, at row: Int) {
        alerts[row] = option
        var selected = Set(alerts).subtracting([0]).sorted()
        // If there were more rows, one was set to none; keep it at the end.
        if selected.count < alerts.count { selected.append(0) }
        if defaultAlert > 0, !selected.contains(defaultAlert) { keepsDefaultAlert = false }
        show(selected)
    }

    var canAddAlert: Bool { alerts.count < Alert.maxCount && alerts.last != 0 }

    func addAlert() {
        if canAddAlert { alerts.append(0) }
    }

    /// Another row already has this alert.
    func isAlertTaken(_ option: Int, by row: Int) -> Bool {
        option != 0 && alerts.indices.contains { $0 != row && alerts[$0] == option }
    }

    private func show(_ selected: [Int]) {
        alerts = selected.isEmpty ? [0] : Array(selected.prefix(Alert.maxCount))
    }

    private var alertsWithoutDefault: [Int] {
        alerts.filter { $0 != 0 && !(keepsDefaultAlert && $0 == defaultAlert) }
    }

    /// Show only the calendar's default alert, found with a dummy event.
    private func resetAlerts() {
        defaultAlert = 0
        #if DEBUG
        // Sample calendars aren't in the event center's store.
        if SampleData.isEnabled { return show([0]) }
        #endif
        if let ekCalendar = selectedCalendar, let dummy = eventCenter.newEvent() {
            dummy.calendar = ekCalendar
            dummy.isAllDay = isAllDay
            if let offset = dummy.alarms?.first?.relativeOffset {
                defaultAlert = alertOptions.firstIndex { $0.offset == offset } ?? 0
            }
        }
        show([defaultAlert])
    }

    private func showAlertsWithDefault(_ selected: [Int]) {
        var selected = selected
        if keepsDefaultAlert, defaultAlert > 0 {
            if selected.count < Alert.maxCount, !selected.contains(defaultAlert) {
                selected.append(defaultAlert)
            } else {
                // Don't treat an alert the user selected as the default
                // just because it's the same.
                defaultAlert = 0
            }
        }
        show(selected.sorted())
    }

    // MARK: Save

    /// The end of the day the user chose, or an event later in the day than
    /// `repeatEnd` wouldn't repeat on it. All-day events have no time.
    private var lastRepeat: Date {
        guard !isAllDay else { return repeatEnd }
        return calendar.dateInterval(of: .day, for: repeatEnd).map { $0.end - 1 } ?? repeatEnd
    }

    func save(undoManager: UndoManager?) throws {
        guard let event = eventCenter.newEvent() else { return }
        event.title = trimmedTitle
        event.location = location.trimmingCharacters(in: .whitespacesAndNewlines)
        event.url = URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines))
        event.isAllDay = isAllDay
        event.startDate = start
        event.endDate = end
        event.calendar = selectedCalendar
        let notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty { event.notes = notes }
        // The time zone must be nil for all-day events. Setting it would
        // make the dates wrong and the event not all-day.
        event.timeZone = isAllDay ? nil : .current
        if let rule = frequency.rule(end: repeatsForever ? nil : lastRepeat) {
            event.recurrenceRules = [rule]
        }
        // Setting the calendar added its default alert. Use only the
        // alerts in the form.
        for alarm in event.alarms ?? [] { event.removeAlarm(alarm) }
        for alert in Set(alerts) {
            if let offset = alertOptions[alert].offset { event.addAlarm(EKAlarm(relativeOffset: offset)) }
        }
        try eventCenter.saveNewEvent(event, undoManager: undoManager)
    }
}

struct NewEventView: View {
    @Bindable var event: NewEvent
    let onSave: () -> Void
    let onCancel: () -> Void
    @FocusState private var isTitleFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("", text: $event.title, prompt: Text(L("New Event")).foregroundStyle(.tertiary))
                        .font(.title3.weight(.semibold))
                        .focused($isTitleFocused)
                    TextField("", text: $event.location, prompt: Text(L("Add Location or Video Call")).foregroundStyle(.tertiary))
                }
                .labelsHidden()
                Section {
                    Toggle(label("All-day:"), isOn: Binding(get: { event.isAllDay }, set: event.setAllDay))
                    DatePicker(label("Starts:"), selection: Binding(get: { event.start }, set: event.setStart), displayedComponents: components)
                    DatePicker(label("Ends:"), selection: $event.end, in: event.start..., displayedComponents: components)
                    Picker(label("Repeat:"), selection: $event.frequency) {
                        ForEach(NewEvent.Frequency.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if event.frequency != .none {
                        Picker(label("End Repeat:"), selection: $event.repeatsForever) {
                            Text(L("Never")).tag(true)
                            Text(L("On Date")).tag(false)
                        }
                        if !event.repeatsForever {
                            DatePicker(L("On Date"), selection: $event.repeatEnd, in: event.start..., displayedComponents: .date)
                        }
                    }
                }
                Section {
                    Picker(L("Calendar"), selection: Binding(get: { event.calendarID }, set: event.setCalendar)) {
                        ForEach(event.accounts.indices, id: \.self) { i in
                            Section(event.accounts[i].name) {
                                ForEach(event.accounts[i].calendars, id: \.calendarIdentifier) { calendar in
                                    Label { Text(calendar.title) } icon: { Image(nsImage: Self.dot(calendar.color)) }
                                        .tag(calendar.calendarIdentifier as String?)
                                }
                            }
                        }
                    }
                    ForEach(event.alerts.indices, id: \.self) { row in
                        Picker(label("Alert:"), selection: Binding(get: { event.alerts.indices.contains(row) ? event.alerts[row] : 0 }, set: { event.setAlert($0, at: row) })) {
                            ForEach(event.alertOptions.indices, id: \.self) { option in
                                Text(L(event.alertOptions[option].title)).tag(option)
                                    .selectionDisabled(event.isAlertTaken(option, by: row))
                            }
                        }
                    }
                    if event.canAddAlert {
                        Button(L("Add Alert"), systemImage: "plus") { event.addAlert() }
                            .buttonStyle(.borderless)
                    }
                }
                Section {
                    // Not a text field, where Return would save the event.
                    TextEditor(text: $event.notes)
                        .scrollContentBackground(.hidden)
                        .font(.body)
                        .frame(minHeight: 18, maxHeight: 120)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, -5)
                        .overlay(alignment: .topLeading) {
                            if event.notes.isEmpty {
                                Text(L("Add Notes")).foregroundStyle(.tertiary).allowsHitTesting(false).accessibilityHidden(true)
                            }
                        }
                        .accessibilityLabel(L("Add Notes"))
                    TextField("", text: $event.url, prompt: Text(L("Add URL")).foregroundStyle(.tertiary))
                }
                .labelsHidden()
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button(L("Cancel"), role: .cancel, action: onCancel).keyboardShortcut(.cancelAction)
                Button(L("Save Event"), action: onSave).keyboardShortcut(.defaultAction).disabled(!event.canSave)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 360)
        .onAppear { isTitleFocused = true }
    }

    private var components: DatePickerComponents { event.isAllDay ? .date : [.date, .hourAndMinute] }

    /// The existing translations end with a colon, which grouped forms
    /// don't use.
    private func label(_ key: String) -> String {
        L(key).trimmingCharacters(in: CharacterSet(charactersIn: ":： \u{a0}\u{202f}"))
    }

    /// Menus only show images, not views.
    private static func dot(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
    }
}
