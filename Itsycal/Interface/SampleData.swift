//
//  SampleData.swift
//  Petit Cal
//

#if DEBUG
import AppKit
import EventKit
import SwiftUI

/// Made-up events to look at the interface without access to calendars, for
/// debug builds run with `-SampleData YES`. Nothing is saved.
@MainActor
enum SampleData {
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "SampleData") }

    static var showsScreen: Bool { isEnabled && UserDefaults.standard.string(forKey: "SampleScreen") != nil }

    private static let store = EKEventStore()

    private static func calendar(_ title: String, _ color: NSColor, _ type: EKEntityType = .event) -> EKCalendar {
        let calendar = EKCalendar(for: type, eventStore: store)
        calendar.title = title
        calendar.color = color
        return calendar
    }

    private static let work = calendar("Work", .systemBlue)
    private static let home = calendar("Home", .systemGreen)
    private static let family = calendar("Family", .systemPurple)
    private static let list = calendar("To Do", .systemOrange, .reminder)

    /// Account names and CalendarInfos, like the event center's.
    static let sources: [Any] = ["iCloud", info(home), info(family), "Example", info(work), info(list)]

    private static func info(_ calendar: EKCalendar) -> CalendarInfo {
        let info = CalendarInfo()
        info.calendar = calendar
        info.selected = true
        return info
    }

    // MARK: Screens

    private static var window: NSWindow?

    /// Show one of the screens in a window behind the others, without
    /// making the app active: `-SampleScreen new`, `detail`, `date`, `panel` or the
    /// name of a settings pane. `panel-new` and `panel-detail` also show the
    /// popover, the second one next to the point at `-SampleY` in the panel.
    static func showScreen(model: CalendarModel, panel: PanelController) {
        guard let name = UserDefaults.standard.string(forKey: "SampleScreen") else { return }
        if name.hasPrefix("panel") {
            panel.showBehind()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                if name == "panel-new" { panel.newEvent() }
                if name == "panel-detail", let info = model.events(on: model.today).first(where: { $0.meetingURL != nil }) {
                    panel.showDetail(info, at: CGRect(x: 14, y: UserDefaults.standard.double(forKey: "SampleY"), width: 200, height: 1))
                }
            }
            return
        }
        let content: NSViewController
        if name == "new" {
            let event = NewEvent(eventCenter: model.eventCenter, calendar: model.calendar, day: Date())
            content = NSHostingController(rootView: NewEventView(event: event, onSave: {}, onCancel: {}))
        } else if name == "detail" {
            let info = model.events(on: model.today).first { $0.meetingURL != nil }!
            content = NSHostingController(rootView: EventDetailView(detail: EventDetail(info), metrics: Preferences.shared.metrics, onJoin: {}, onDelete: {}))
        } else if name == "date" {
            content = NSHostingController(rootView: GoToDateView(date: Date()) { _ in })
        } else if let pane = SettingsPane(rawValue: name) {
            let settings = SettingsModel(eventCenter: model.eventCenter)
            settings.pane = pane
            settings.reload()
            let window = SettingsWindowController.makeWindow(settings)
            self.window = window
            return window.orderBack(nil)
        } else {
            return
        }
        let window = NSWindow(contentViewController: content)
        window.isReleasedWhenClosed = false
        self.window = window
        window.orderBack(nil)
    }

    static func events(calendar: Calendar) -> [Date: [EventInfo]] {
        let today = calendar.startOfDay(for: Date())
        var result: [Date: [EventInfo]] = [:]

        func add(_ day: Int, _ title: String, _ ekCalendar: EKCalendar, hour: Int? = nil, minutes: Int = 60, days: Int = 1,
                 location: String? = nil, notes: String? = nil, repeats: Bool = false, meeting: String? = nil) {
            let event = EKEvent(eventStore: store)
            event.calendar = ekCalendar
            event.title = title
            event.location = location
            event.notes = notes
            event.isAllDay = hour == nil
            let first = calendar.date(byAdding: .day, value: day, to: today)!
            event.startDate = hour.map { calendar.date(byAdding: .hour, value: $0, to: first)! } ?? first
            event.endDate = hour == nil ? calendar.date(byAdding: .day, value: days - 1, to: first)! : event.startDate.addingTimeInterval(Double(minutes) * 60)
            if repeats { event.recurrenceRules = [EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: nil)] }
            for offset in 0..<days {
                let date = calendar.date(byAdding: .day, value: day + offset, to: today)!
                let info = EventInfo()
                info.event = event
                info.date = date
                info.isAllDay = hour == nil
                if let meeting { info.setValue(URL(string: meeting), forKey: "meetingURL") }
                result[date, default: []].append(info)
            }
        }
        func remind(_ day: Int, _ title: String, hour: Int? = nil, completed: Bool = false) {
            let info = reminder(day, title, hour: hour, completed: completed, calendar: calendar)
            result[info.date, default: []].append(info)
        }

        let hour = calendar.component(.hour, from: Date())
        add(0, "Design week", family, days: 3)
        add(0, "Breakfast with Ana", home, hour: max(hour - 2, 0), minutes: 30, location: "Corner Café")
        add(0, "Weekly planning", work, hour: hour, minutes: 90, notes: "Agenda: https://example.com/agenda\nBring the numbers.", repeats: true, meeting: "https://meet.example.com/abc-defg-hij")
        remind(0, "Water the plants", completed: true)
        remind(0, "Send the invoice", hour: 23)
        add(1, "Dentist", home, hour: 10, minutes: 45, location: "12 Main Street")
        add(2, "Product review", work, hour: 15, repeats: true, meeting: "https://meet.example.com/xyz")
        add(4, "Hike", family, hour: 8, minutes: 240)
        add(-3, "Lunch", home, hour: 13)
        add(-6, "Workshop", work, hour: 9, minutes: 300)
        for day in -28..<28 where day != 0 {
            let weekday = calendar.component(.weekday, from: calendar.date(byAdding: .day, value: day, to: today)!)
            if (2...6).contains(weekday) { add(day, "Stand-up", work, hour: 9, minutes: 15) }
            if weekday % 3 == 0 { add(day, "Gym", home, hour: 7) }
        }
        add(9, "Trip", family, days: 5)
        add(11, "Call", work, hour: 11)
        return result
    }

    static func overdue(calendar: Calendar) -> [EventInfo] {
        [reminder(-1, "Renew the library card", calendar: calendar), reminder(-4, "Back up photos", hour: 18, calendar: calendar)].map {
            $0.isInOverdueSection = true
            return $0
        }
    }

    private static func reminder(_ day: Int, _ title: String, hour: Int? = nil, completed: Bool = false, calendar: Calendar) -> EventInfo {
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = list
        reminder.title = title
        reminder.isCompleted = completed
        let date = calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: Date()))!
        let info = EventInfo()
        info.reminder = reminder
        info.date = date
        info.dueDate = hour.map { calendar.date(byAdding: .hour, value: $0, to: date)! } ?? date
        info.isAllDay = hour == nil
        return info
    }
}
#endif
