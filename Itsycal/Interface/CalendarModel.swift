//
//  CalendarModel.swift
//  ItsycalPlus
//

import SwiftUI
import EventKit

extension MoDate: @retroactive Equatable, @retroactive Hashable, @retroactive Comparable {
    public static func == (a: MoDate, b: MoDate) -> Bool { a.julian == b.julian }
    public static func < (a: MoDate, b: MoDate) -> Bool { a.julian < b.julian }
    public func hash(into hasher: inout Hasher) { hasher.combine(julian) }

    /// 0 = Sunday...6 = Saturday.
    var weekday: Int { (julian + 1) % 7 }
    var firstOfMonth: MoDate { MakeDate(year, month, 1) }
    func adding(days: Int) -> MoDate { AddDaysToDate(days, self) }
    func adding(months: Int) -> MoDate { AddMonthsToMonth(months, self) }
}

/// A day in the agenda and its events.
struct AgendaDay: Identifiable {
    let date: Date
    let events: [EventInfo]
    var id: Date { date }
}

/// The dates an agenda row covers, to highlight them in the month.
struct DateRangeHighlight: Equatable {
    var start: MoDate
    var end: MoDate
    var color: NSColor
}

/// What the panel shows: the month, the selected day, and the events
/// from the event center.
@MainActor @Observable
final class CalendarModel: NSObject, @preconcurrency EventCenterDelegate {
    /// Handles time zone changes. Use it only for things that are the same
    /// in every calendar: start of the day, adding days, and hours,
    /// minutes and seconds. MoDates are always Gregorian.
    @ObservationIgnored let calendar = Calendar.autoupdatingCurrent
    @ObservationIgnored let preferences = Preferences.shared
    @ObservationIgnored private(set) var eventCenter: EventCenter!

    private(set) var today: MoDate
    private(set) var selected: MoDate
    private(set) var month: MoDate

    private(set) var events: [Date: [EventInfo]] = [:]
    private(set) var overdue: [EventInfo] = []
    /// Changes when events do. EKEvents and EKReminders can change in
    /// place, so views that show them compare this too.
    private(set) var eventsRevision = 0
    /// Changes when the agenda should go back to the top.
    private(set) var scrollToTopRequest = 0
    /// The time used to dim past events and enable meeting buttons.
    private(set) var now = Date()
    /// Shown instead of the month's name for a moment. See showDateInfo().
    private(set) var dateInfo: String?
    /// Changes when the user's language, region or calendar does.
    private(set) var localeRevision = 0
    var highlight: DateRangeHighlight?
    /// Did the user ask for the day's details since the panel opened? It
    /// matters when the panel opens with only the month.
    private(set) var showsDetails = false
    @ObservationIgnored private var hideDetailsTask: Task<Void, Never>?
    /// The most height the agenda can have on the current screen.
    var maxAgendaHeight: CGFloat = 500

    @ObservationIgnored private var repeatCount = 0
    @ObservationIgnored private var repeatCountTask: Task<Void, Never>?
    @ObservationIgnored private var dateInfoTask: Task<Void, Never>?

    override init() {
        let today = MakeDateWithNSDate(Date(), Calendar.autoupdatingCurrent)
        self.today = today
        selected = today
        month = today.firstOfMonth
        super.init()
        #if DEBUG
        if SampleData.isEnabled {
            events = SampleData.events(calendar: calendar)
            overdue = SampleData.overdue(calendar: calendar)
        }
        #endif
        eventCenter = EventCenter(calendar: calendar, delegate: self)
    }

    // MARK: Dates

    var rows: Int { preferences.rows }

    var firstDate: MoDate {
        let first = month.firstOfMonth
        return first.adding(days: -((first.weekday - preferences.weekStart + 7) % 7))
    }

    var lastDate: MoDate { firstDate.adding(days: rows * 7 - 1) }

    func nsDate(_ date: MoDate) -> Date { MakeNSDateWithDate(date, calendar) }
    func moDate(_ date: Date) -> MoDate { MakeDateWithNSDate(date, calendar) }

    func select(_ date: MoDate, month newMonth: MoDate? = nil) {
        let newMonth = (newMonth ?? month).firstOfMonth
        guard Int(MIN_MODATE_YEAR)...Int(MAX_MODATE_YEAR) ~= newMonth.year else { return NSSound.beep() }
        let monthChanged = newMonth != month
        guard monthChanged || date != selected else { return }
        month = newMonth
        selected = date
        highlight = nil
        clearDateInfo()
        agendaChanged()
        if monthChanged { eventCenter.fetchEvents() }
    }

    /// Show only the month, without the buttons and the agenda?
    var isCompact: Bool { preferences.bool(kShowOnlyMonth) && !showsDetails }

    func showDetails(_ shows: Bool) {
        hideDetailsTask?.cancel()
        guard shows != showsDetails else { return }
        showsDetails = shows
        if isCompact {
            // The agenda is gone, so nothing in it is under the pointer.
            highlight = nil
            onAgendaChanged()
        }
    }

    /// Clicking a day shows its details, and clicking it again hides them.
    func click(_ date: MoDate) {
        guard date == selected, showsDetails else {
            select(date)
            return showDetails(true)
        }
        // Wait a moment, in case it's the first click of a double-click.
        hideDetailsTask?.cancel()
        hideDetailsTask = Task {
            try? await Task.sleep(for: .seconds(min(NSEvent.doubleClickInterval, 0.25)))
            if !Task.isCancelled { showDetails(false) }
        }
    }

    /// Show a date, going to its month.
    func go(to date: MoDate) {
        select(date, month: date)
    }

    func showMonth(offset: Int) {
        // Select today in its month, or else the first of the month.
        let newMonth = month.adding(months: offset)
        select(newMonth == today.firstOfMonth ? today : newMonth, month: newMonth)
    }

    func showToday() {
        updateToday()
        go(to: today)
    }

    func updateToday() {
        let newToday = moDate(Date())
        if newToday != today { today = newToday }
    }

    func moveSelection(days: Int) {
        let date = selected.adding(days: days)
        select(date, month: (firstDate...lastDate).contains(date) ? month : date)
    }

    func setRows(_ rows: Int) {
        let rows = min(max(rows, Preferences.minRows), Preferences.maxRows)
        guard rows != self.rows else { return }
        preferences.set(rows, kNumRows)
        // Keep the selected day visible if its row was removed.
        if selected > lastDate, selected <= lastDate.adding(days: 7 * (Preferences.maxRows - rows)) {
            var date = selected
            while date > lastDate { date = date.adding(days: -7) }
            select(date)
        }
        eventCenter.fetchEvents()
    }

    // MARK: Titles

    var monthTitle: String {
        _ = localeRevision
        let identifier = Calendar.current.identifier
        if [.buddhist, .japanese, .republicOfChina].contains(identifier) {
            // These calendars have Gregorian months and days; only the year
            // (and era) is written differently. Let the system write it.
            // The Japanese era can change mid-month, so this shows the era
            // of the 1st, like Calendar.app.
            let formatter = DateFormatter()
            formatter.timeZone = .gmt
            formatter.formattingContext = .standalone
            formatter.setLocalizedDateFormatFromTemplate("MMMMy")
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = .gmt
            let first = gregorian.date(from: DateComponents(year: month.year, month: month.month + 1, day: 1, hour: 12))!
            return formatter.string(from: first)
        }
        // Gregorian, ISO 8601, or a calendar whose months don't line up
        // with the grid (Hebrew, Islamic, ...): Gregorian month and year.
        return "\(Self.gregorianFormatter().standaloneMonthSymbols[month.month].capitalizedFirst) \(month.year)"
    }

    /// The weekdays' initials, in the order of the columns.
    var weekdaySymbols: [String] {
        _ = localeRevision
        var symbols = Self.gregorianFormatter().veryShortStandaloneWeekdaySymbols ?? []
        let locale = Locale.current.identifier
        // French initials are lowercase by convention.
        if locale.hasPrefix("fr") {
            symbols = ["d", "l", "m", "m", "j", "v", "s"]
        }
        // macOS gives the English initials for Esperanto.
        else if locale.hasPrefix("eo") {
            symbols = ["D", "L", "M", "M", "Ĵ", "V", "S"]
        }
        return (0..<7).map { symbols[($0 + preferences.weekStart) % 7] }
    }

    private static func gregorianFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        return formatter
    }

    func localeChanged() {
        localeRevision += 1
        EventText.localeChanged()
    }

    /// Show the selected day's distance from today and day of the year
    /// instead of the month's name for 2 seconds.
    func showDateInfo() {
        let distance = selected.julian - today.julian
        let dayOfYear = selected.julian - MakeDate(selected.year, 0, 1).julian + 1
        dateInfo = "\(distance >= 0 ? "+" : "−")\(abs(distance).formatted()) ∕ \(dayOfYear)"
        dateInfoTask?.cancel()
        dateInfoTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { dateInfo = nil }
        }
    }

    private func clearDateInfo() {
        dateInfoTask?.cancel()
        dateInfo = nil
    }

    // MARK: Repeat count

    /// Digits typed before a key repeat its action, e.g. 3 → moves
    /// 3 months. The count is forgotten after 3 seconds.
    func typeRepeatCount(_ digit: Int) {
        guard repeatCount < 100 else { return } // at most 999
        repeatCount = repeatCount * 10 + digit
        repeatCountTask?.cancel()
        repeatCountTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { repeatCount = 0 }
        }
    }

    func repeated(_ n: Int) -> Int {
        defer {
            repeatCountTask?.cancel()
            repeatCount = 0
        }
        return n * max(repeatCount, 1)
    }

    // MARK: Events

    func events(on date: MoDate) -> [EventInfo] {
        events[nsDate(date)] ?? []
    }

    var agenda: [AgendaDay] {
        let showEmptyDays = preferences.bool(kShowDaysWithNoEventsInAgenda)
        return (0..<preferences.agendaDays).compactMap { offset in
            let date = nsDate(selected.adding(days: offset))
            let events = events[date] ?? []
            return events.isEmpty && !showEmptyDays ? nil : AgendaDay(date: date, events: events)
        }
    }

    /// The reminders due before today. They're listed only for today
    /// (they're about now) and if the agenda shows any days.
    var visibleOverdue: [EventInfo] {
        guard selected == today, preferences.agendaDays > 0, preferences.bool(kShowOverdueReminders) else { return [] }
        return overdue
    }

    private static func sortKey(_ color: NSColor) -> (CGFloat, CGFloat, CGFloat) {
        guard let color = color.usingColorSpace(.sRGB) else { return (0, 0, 0) }
        return (color.hueComponent, color.saturationComponent, color.brightnessComponent)
    }

    /// The colors of a day's dots: nil for no dots, or empty for a plain dot.
    func dotColors(on date: MoDate) -> [NSColor]? {
        guard preferences.bool(kShowEventDots) else { return nil }
        let events = events(on: date)
        guard !events.isEmpty else { return nil }
        guard preferences.bool(kUseColoredDots) else { return [] }

        // A dot for each color, up to 3; calendars with the same color share
        // a dot. When there are more than 3 colors, a color ranks by its best
        // item: first an open item in a writable calendar, so read-only ones
        // (holidays, birthdays, other subscriptions) can't crowd out the
        // user's own; then an open item in a read-only calendar or a later
        // occurrence of a repeating reminder; last a completed reminder.
        // Then colors with more items, then the earlier in the agenda.
        struct Dot { var color: NSColor; var index: Int; var rank: Int; var count: Int }
        var dots: [Dot] = []
        for info in events {
            guard let calendar = info.item?.calendar, let color = calendar.color else { continue }
            let rank = info.reminder?.isCompleted == true ? 0
                : (calendar.allowsContentModifications && !info.isFutureOccurrence) ? 2 : 1
            if let i = dots.firstIndex(where: { $0.color == color }) {
                dots[i].count += 1
                dots[i].rank = max(dots[i].rank, rank)
            } else {
                dots.append(Dot(color: color, index: dots.count, rank: rank, count: 1))
            }
        }
        if dots.count > 3 {
            dots.sort { ($1.rank, $1.count, $0.index) < ($0.rank, $0.count, $1.index) }
            dots = Array(dots.prefix(3))
        }
        // In the same order every day, whatever the order of the events.
        return dots.map(\.color).sorted { Self.sortKey($0) < Self.sortKey($1) }
    }

    func highlight(_ info: EventInfo?) {
        guard let info, let item = info.item, let start = info.startDate, let end = info.endDate else {
            highlight = nil
            return
        }
        let first = moDate(start)
        var last = moDate(end)
        // An event that ends at midnight ends the day before.
        if info.event != nil, end > start, end == calendar.startOfDay(for: end) {
            last = last.adding(days: -1)
        }
        highlight = DateRangeHighlight(start: first, end: max(first, last), color: item.calendar?.color ?? .controlAccentColor)
    }

    /// Meetings can be joined from 15 minutes before they start until
    /// they end (or, if the user prefers, any time after).
    func canJoin(_ info: EventInfo) -> Bool {
        guard let (start, end) = joinableTimes(info), start < now else { return false }
        return now < end || preferences.bool(kEnableMeetingButtonIndefinitely)
    }

    func join(_ info: EventInfo) {
        guard let url = info.meetingURL else { return }
        NSWorkspace.shared.open(AppLinkForMeetingURL(url))
    }

    /// Join the first meeting in the agenda that can be joined.
    func joinFirstMeeting() -> Bool {
        now = Date()
        guard let info = agenda.lazy.flatMap(\.events).first(where: canJoin) else { return false }
        join(info)
        return true
    }

    /// Is there a meeting now, or in the next 15 minutes?
    var hasMeetingNow: Bool {
        let now = Date()
        return events(on: moDate(now)).contains { info in
            guard let (start, end) = joinableTimes(info) else { return false }
            return start < now && now < end
        }
    }

    /// Nil if it has no meeting, or for an event that was just deleted,
    /// which has no dates.
    private func joinableTimes(_ info: EventInfo) -> (start: Date, end: Date)? {
        guard info.meetingURL != nil, let event = info.event, !event.isAllDay,
              event.startDate as Date? != nil, let end = event.endDate as Date?,
              let start = MeetingJoinableThreshold(event, calendar) as Date? else { return nil }
        return (start, end)
    }

    func tick() {
        now = Date()
    }

    /// The agenda shows something else, so start from the top.
    func agendaChanged() {
        scrollToTopRequest += 1
        onAgendaChanged()
    }

    func updateOverdue() {
        #if DEBUG
        if SampleData.isEnabled { return }
        #endif
        overdue = (eventCenter?.remindersDue(before: calendar.startOfDay(for: Date())) as? [EventInfo]) ?? []
    }

    // MARK: EventCenterDelegate

    @ObservationIgnored var onEventsChanged: () -> Void = {}
    @ObservationIgnored var onAgendaChanged: () -> Void = {}

    func eventCenterEventsChanged() {
        #if DEBUG
        if SampleData.isEnabled { return }
        #endif
        selectCalendarsOnFirstLaunch()
        events = (eventCenter.filteredEventsForDate() as? [Date: [EventInfo]]) ?? [:]
        updateOverdue()
        now = Date()
        eventsRevision += 1
        onEventsChanged()
    }

    /// Show every calendar until the user selects some in Settings, or the
    /// agenda would start empty.
    private func selectCalendarsOnFirstLaunch() {
        let key = "SelectedCalendars"
        guard UserDefaults.standard.object(forKey: key) == nil, eventCenter.calendarAccessGranted else { return }
        let calendars = (eventCenter.sourcesAndCalendars() ?? []).compactMap { ($0 as? CalendarInfo)?.calendar.calendarIdentifier }
        guard !calendars.isEmpty else { return }
        UserDefaults.standard.set(calendars, forKey: key)
        eventCenter.refetchAll()
    }

    func fetchStartDate() -> MoDate { firstDate }

    /// Exclusive. Cover the month's last date and an agenda that starts on it.
    func fetchEndDate() -> MoDate { lastDate.adding(days: max(preferences.agendaDays, 1)) }

    func todayDate() -> MoDate { moDate(Date()) }
}

extension String {
    var capitalizedFirst: String { prefix(1).localizedUppercase + dropFirst() }
}
