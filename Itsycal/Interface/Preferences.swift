//
//  Preferences.swift
//  ItsycalPlus
//

import SwiftUI

/// Look up a string in Localizable.strings.
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

/// Keys the Objective-C code doesn't declare.
let kThemePreference = "ThemePreference"
let kSizePreference = "SizePreference"
let kNumRows = "MoCalendarNumRows"
let kShowOnlyMonth = "ShowOnlyMonth"

enum IconStyle: Int, CaseIterable {
    case calendar = 0, filled, outlined
}

/// The app's settings, stored in UserDefaults. Reading a setting in a
/// SwiftUI view makes the view update when any setting changes.
@MainActor @Observable
final class Preferences {
    static let shared = Preferences()

    @ObservationIgnored let defaults = UserDefaults.standard
    @ObservationIgnored private var token: NSObjectProtocol?
    private var revision = 0

    private init() {
        // Get the default first day of the week for the user's locale.
        let weekStart = min(max(Calendar.autoupdatingCurrent.firstWeekday - 1, 0), 6)
        defaults.register(defaults: [
            kPinItsycal: false,
            kShowWeeks: false,
            kHighlightedDOWs: 0,
            kShowEventDays: 7,
            kWeekStartDOW: weekStart,
            kShowMonthInIcon: false,
            kShowDayOfWeekInIcon: false,
            kShowEventDots: true,
            kUseColoredDots: true,
            kThemePreference: 0,
            kHideIcon: false,
            kShowLocation: false,
            kSizePreference: 1,
            kNumRows: 6,
            kShowDaysWithNoEventsInAgenda: false,
            kShowOnlyMonth: false,
            kFollowCalendarApp: true,
            kShowCompletedReminders: true,
            kShowOverdueReminders: true,
            kOverdueSectionExpanded: false,
            // Days outside the month are dimmed, so the outline is off.
            kDoNotDrawOutlineAroundCurrentMonth: true,
            kShowMeetingIndicator: false,
            kBaselineOffset: 0,
            kEnableMeetingButtonIndefinitely: false,
            kShowEventPopoverOnHover: false,
            kWindowPosition: WindowPosition.belowMenuBarIcon.rawValue,
        ])
        token = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: defaults, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.revision += 1 }
        }
    }

    func bool(_ key: String) -> Bool {
        _ = revision
        return defaults.bool(forKey: key)
    }

    func int(_ key: String) -> Int {
        _ = revision
        return defaults.integer(forKey: key)
    }

    func string(_ key: String) -> String {
        _ = revision
        return defaults.string(forKey: key) ?? ""
    }

    func set(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
    }

    func toggle(_ key: String) {
        defaults.set(!defaults.bool(forKey: key), forKey: key)
    }

    func binding(bool key: String, inverted: Bool = false) -> Binding<Bool> {
        Binding(get: { self.bool(key) != inverted }, set: { self.set($0 != inverted, key) })
    }

    func binding(int key: String) -> Binding<Int> {
        Binding(get: { self.int(key) }, set: { self.set($0, key) })
    }

    func binding(string key: String) -> Binding<String> {
        Binding(get: { self.string(key) }, set: { self.set($0, key) })
    }

    // MARK: Settings with limits

    var weekStart: Int { min(max(int(kWeekStartDOW), 0), 6) }

    var rows: Int { min(max(int(kNumRows), Self.minRows), Self.maxRows) }
    static let minRows = 6
    static let maxRows = 10

    /// The number of days in the agenda. The setting is 0...9, where 8
    /// means 14 days and 9 means 31.
    var agendaDays: Int {
        switch min(max(int(kShowEventDays), 0), 9) {
        case 8: 14
        case 9: 31
        case let days: days
        }
    }

    var iconStyle: IconStyle { IconStyle(rawValue: int(kMenuBarIconType)) ?? .calendar }

    var windowPosition: WindowPosition { WindowPosition(rawValue: int(kWindowPosition)) ?? .belowMenuBarIcon }

    var appearance: NSAppearance? {
        switch int(kThemePreference) {
        case 1: NSAppearance(named: .aqua)
        case 2: NSAppearance(named: .darkAqua)
        default: nil
        }
    }

    var metrics: Metrics { Metrics(size: int(kSizePreference)) }

    func isHighlighted(weekday: Int) -> Bool {
        int(kHighlightedDOWs) & (1 << weekday) != 0
    }
}

/// Sizes for each of the text sizes: small, medium and large.
struct Metrics: Equatable {
    var fontSize: CGFloat = 13
    var titleSize: CGFloat = 17
    var cellWidth: CGFloat = 37
    var cellHeight: CGFloat = 31
    var daySize: CGFloat = 22
    var dotSize: CGFloat = 3.5
    var weekWidth: CGFloat = 24
    /// The most height the panel has with six weeks. The agenda scrolls.
    var maxPanelHeight: CGFloat = 485
    let padding: CGFloat = 14

    init(size: Int) {
        switch size {
        case 0:
            fontSize = 11; titleSize = 15; cellWidth = 32; cellHeight = 27; daySize = 19; dotSize = 3; weekWidth = 20; maxPanelHeight = 425
        case 2:
            fontSize = 15; titleSize = 20; cellWidth = 43; cellHeight = 36; daySize = 26; dotSize = 4; weekWidth = 28; maxPanelHeight = 565
        default:
            break
        }
    }

    var gridWidth: CGFloat { cellWidth * 7 }

    func panelWidth(weeks: Bool) -> CGFloat {
        gridWidth + (weeks ? weekWidth : 0) + padding * 2
    }

    /// The height of everything above the agenda: the month's title, days
    /// of the week, weeks, resize handle and buttons.
    func monthHeight(rows: Int) -> CGFloat {
        cellHeight * CGFloat(rows) + fontSize * 3 + padding + 58
    }

    func font(_ weight: Font.Weight = .regular) -> Font { .system(size: fontSize, weight: weight) }
    func smallFont(_ weight: Font.Weight = .regular) -> Font { .system(size: fontSize - 1, weight: weight) }
}
