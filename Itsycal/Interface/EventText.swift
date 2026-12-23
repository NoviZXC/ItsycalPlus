//
//  EventText.swift
//  ItsycalPlus
//

import AppKit
import EventKit

/// The text the agenda, tooltips and event details show for an event or a
/// reminder.
@MainActor
enum EventText {
    /// The title in one line.
    static func title(_ info: EventInfo) -> String {
        (info.item?.title ?? "").components(separatedBy: .whitespacesAndNewlines).joined(separator: " ")
    }

    /// Slow to make, so it's reused.
    private static var intervalFormatter = makeIntervalFormatter()

    private static func makeIntervalFormatter() -> DateIntervalFormatter {
        let formatter = DateIntervalFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        formatter.locale = DateIntervalFormatterLocale()
        return formatter
    }

    static func localeChanged() {
        intervalFormatter = makeIntervalFormatter()
    }

    /// When an event is on the day it's listed under, or when a reminder is
    /// due. Empty for all-day events, except in the Overdue section, which
    /// isn't under a day, so it shows the date.
    static func time(_ info: EventInfo, calendar: Calendar) -> String {
        if info.isInOverdueSection { return dueDate(info, calendar: calendar) }
        guard !info.isAllDay else { return "" }
        let text: String
        if info.reminder != nil {
            text = time(info.dueDate)
        } else if info.isStartDate {
            text = time(info.event?.startDate)
        } else if info.isEndDate {
            text = "\(L("ends")) \(time(info.event?.endDate))"
        } else if let start = info.event?.startDate, let end = info.event?.endDate {
            text = intervalFormatter.string(from: start, to: end)
        } else {
            text = ""
        }
        return StringByStrippingZeroMinutes(text)
    }

    private static func time(_ date: Date?) -> String {
        guard let date else { return "" }
        return DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .short)
    }

    private static func dueDate(_ info: EventInfo, calendar: Calendar) -> String {
        guard let date = info.dueDate else { return "" }
        let thisYear = calendar.isDate(date, equalTo: Date(), toGranularity: .year)
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate((thisYear ? "MMMd" : "yMMMd") + (info.isAllDay ? "" : "jmm"))
        return StringByStrippingZeroMinutes(formatter.string(from: date))
    }

    /// Today, Tomorrow or the day of the week.
    static func weekday(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        if calendar.isDateInToday(date) || calendar.isDateInTomorrow(date) {
            formatter.doesRelativeDateFormatting = true
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
        } else {
            formatter.setLocalizedDateFormatFromTemplate("EEEE")
        }
        return formatter.string(from: date).capitalizedFirst
    }

    static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("dMMM")
        return formatter.string(from: date)
    }

    /// The title, dates and location, for the pasteboard.
    static func summary(_ info: EventInfo) -> String {
        var lines = [title(info), DateRangeString(info.startDate, info.endDate, info.isRealAllDay) ?? ""]
        if let location = info.location { lines.append(location) }
        return lines.joined(separator: "\n") + "\n"
    }

    /// How an event repeats and until when, or nil if it doesn't.
    static func recurrence(_ item: EKCalendarItem) -> String? {
        guard let rule = item.recurrenceRules?.first else { return nil }
        func text(_ one: String, _ many: String) -> String {
            rule.interval == 1 ? L(one) : String(format: L(many), rule.interval)
        }
        let frequency = switch rule.frequency {
        case .daily: text("Every Day", "Every %zd Days")
        case .weekly: text("Every Week", "Every %zd Weeks")
        case .monthly: text("Every Month", "Every %zd Months")
        case .yearly: text("Every Year", "Every %zd Years")
        @unknown default: "✓"
        }
        var lines = ["\(L("Repeat:")) \(frequency)"]
        if let end = rule.recurrenceEnd {
            if let date = end.endDate {
                lines.append("\(L("End Repeat:")) \(DateRangeString(date, date, true) ?? "")")
            } else if end.occurrenceCount > 0 {
                lines.append("\(L("End Repeat:")) ×\(end.occurrenceCount)")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Links

    private static let linkDetector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static let hiddenLinks = try! NSRegularExpression(pattern: "<((https?|rdar):\\/\\/[^\\s]+)>", options: .caseInsensitive)
    private static let messageLinks = try! NSRegularExpression(pattern: "message:%3\\S+", options: .caseInsensitive)
    private static let htmlTags = try! NSRegularExpression(pattern: "</?(a|b|i|u|s|em|strong|br|p|div|span|ul|ol|li|font|h[1-6]|table|thead|tbody|tr|th|td|hr|img|blockquote|pre|code|sup|sub|strike|center|html|html-blob|body)(\\s[^<>]*)?/?>", options: .caseInsensitive)

    /// The item's notes, or nil if there's nothing to show. Notes are plain
    /// text, except those made in a rich text editor (like Google
    /// Calendar's), which are HTML. Call this before showing a view, not
    /// from one's body: reading HTML can run the run loop.
    static func notes(_ item: EKCalendarItem) -> AttributedString? {
        let notes = (item.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !notes.isEmpty else { return nil }
        let isHTML = htmlTags.firstMatch(in: notes, range: notes.nsRange) != nil
        let text = linked(isHTML ? plainText(html: notes) : NSAttributedString(string: notes))
        // HTML can show nothing, like the <br> Google Calendar can leave.
        return String(text.characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    private static func plainText(html: String) -> NSAttributedString {
        // Microsoft puts links in angle brackets, which HTML hides.
        var html = hiddenLinks.stringByReplacingMatches(in: html, range: html.nsRange, withTemplate: "&lt;$1&gt;")
        html = html.replacingOccurrences(of: "\n", with: "<br>")
        return NSAttributedString(html: Data(html.utf16.flatMap { [UInt8($0 & 0xff), UInt8($0 >> 8)] }),
                                  options: [.characterEncoding: String.Encoding.utf16LittleEndian.rawValue],
                                  documentAttributes: nil) ?? NSAttributedString(string: html)
    }

    static func linked(_ text: String) -> AttributedString {
        linked(NSAttributedString(string: text))
    }

    /// Text with links, keeping the links it has and no other formatting.
    private static func linked(_ source: NSAttributedString) -> AttributedString {
        let string = source.string
        let result = NSMutableAttributedString(string: string)
        source.enumerateAttribute(.link, in: string.nsRange) { link, range, _ in
            if let link { result.addAttribute(.link, value: link, range: range) }
        }
        // Mail message URLs can contain what looks like other URLs.
        var messageRanges: [NSRange] = []
        for match in messageLinks.matches(in: string, range: string.nsRange) {
            if let url = URL(string: (string as NSString).substring(with: match.range)) {
                result.addAttribute(.link, value: url, range: match.range)
                messageRanges.append(match.range)
            }
        }
        for match in linkDetector.matches(in: string, range: string.nsRange) {
            guard let url = match.url, !messageRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) else { continue }
            result.addAttribute(.link, value: url, range: match.range)
        }
        return (try? AttributedString(result, including: \.foundation)) ?? AttributedString(string)
    }
}

private extension String {
    var nsRange: NSRange { NSRange(location: 0, length: utf16.count) }
}
