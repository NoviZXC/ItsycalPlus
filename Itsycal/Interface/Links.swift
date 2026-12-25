//
//  Links.swift
//  Petit Cal
//

import AppKit
import UniformTypeIdentifiers

/// Opens things in other apps.
@MainActor
enum Links {
    static let project = URL(string: "https://github.com/NoviZXC/PetitCal")!
    static let privacy = URL(string: "https://github.com/NoviZXC/PetitCal/blob/master/PRIVACY.md")!
#if APP_STORE
    // The README is about the version from GitHub.
    static let help = URL(string: "https://github.com/NoviZXC/PetitCal/blob/master/HELP.md")!
#else
    static let help = project
#endif
    static let itsycal = URL(string: "https://www.mowglii.com/itsycal/")!
    static let datePatterns = URL(string: "https://www.unicode.org/reports/tr35/tr35-dates.html#Date_Field_Symbol_Table")!

    static func openHelp() {
        NSWorkspace.shared.open(help)
    }

    static func openDateAndTimeSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Date-Time-Settings.extension")!)
    }

    static func openPrivacySettings(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)")!)
    }

    /// Open the user's calendar app on a date.
    static func openCalendarApp(at date: Date, dayView: Bool, calendar: Calendar) {
        let app = UTType(filenameExtension: "ics")
            .flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
            .flatMap { Bundle(url: $0)?.bundleIdentifier }
        // BusyCal and Fantastical open a Gregorian yyyy-MM-dd date.
        let day = MakeDateWithNSDate(date, calendar)
        let path = String(format: "%04d-%02d-%02d", day.year, day.month + 1, day.day)
        switch app {
        case "com.busymac.busycal2", "com.busymac.busycal3":
            NSWorkspace.shared.open(URL(string: "busycalevent://date/\(path)")!)
        case "com.flexibits.fantastical2.mac":
            NSWorkspace.shared.open(URL(string: "x-fantastical2://show/calendar/\(path)")!)
        default:
            if !OpenCalendarAppAtDate(date, dayView) {
                let alert = NSAlert()
                alert.messageText = L("The Calendar application could not be found.")
                alert.alertStyle = .critical
                alert.runModal()
            }
        }
    }
}
