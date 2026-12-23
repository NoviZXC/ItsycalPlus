//
//  StatusItemController.swift
//  ItsycalPlus
//

import AppKit

/// The menu bar item: the calendar icon with the day, an optional clock,
/// and the context menu.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var onClick: () -> Void = {}
    var onSettings: () -> Void = {}
    /// The status item's window moved or resized.
    var onMove: () -> Void = {}
    /// The clock has a time, so it needs to update each minute (or second).
    private(set) var clockUsesTime = false
    private(set) var clockUsesSeconds = false

    private let model: CalendarModel
    private let preferences = Preferences.shared
    private let menuTimer = MenuTimer()
    private var rightClickMonitor: Any?
    private var clockFormat: String?
    private var normalFont: NSFont?
    private var showsMeeting = false

    init(model: CalendarModel) {
        self.model = model
        super.init()
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: .leftMouseDown)
        (button.cell as? NSButtonCell)?.highlightsBy = []
        normalFont = button.font
        // Remember the item's position in the menu bar. The item must not
        // be removed when the app quits, because that forgets the position.
        item.autosaveName = "ItsycalStatusItem"

        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(moved), name: name, object: button.window)
        }

        // Show the context menu on right-click. Use an event monitor so the
        // system shows item.menu with the correct appearance. The menu is
        // cleared when it closes so left-click shows the panel.
        rightClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] event in
            MainActor.assumeIsolated {
                if let self, event.window == self.item.button?.window {
                    self.item.menu = self.contextMenu()
                }
            }
            return event
        }
        clockFormatChanged()
    }

    @objc private func clicked() { onClick() }
    @objc private func moved() { onMove() }

    // MARK: Icon and clock

    func update() {
        guard let button = item.button else { return }
        showsMeeting = preferences.bool(kShowMeetingIndicator) && model.hasMeetingNow
        let hidesIcon = preferences.bool(kHideIcon) && clockFormat != nil
        var accessibilityTitle = "ItsycalPlus"

        if hidesIcon {
            button.image = showsMeeting ? NSImage(named: "meetSolid") : nil
            button.image?.isTemplate = true
            button.imagePosition = showsMeeting ? .imageLeft : .noImage
        } else {
            let text = iconText()
            accessibilityTitle += ", \(text)"
            button.image = MenuBarIcon.image(day: model.today.day, text: text, isPlainDay: !showsMonth && !showsWeekday,
                                             style: preferences.iconStyle, meeting: showsMeeting)
            button.imagePosition = clockFormat == nil ? .imageOnly : .imageLeft
        }

        if let clockFormat {
            let formatter = DateFormatter()
            formatter.formattingContext = .standalone
            formatter.calendar = Calendar(identifier: .iso8601)
            formatter.dateFormat = clockFormat
            let clock = formatter.string(from: Date())
            accessibilityTitle += ", \(clock)"
            let offset = min(max(preferences.defaults.double(forKey: kBaselineOffset), -2), 2)
            button.attributedTitle = NSAttributedString(string: hidesIcon ? clock : " " + clock, attributes: [.baselineOffset: offset])
        }
        button.setAccessibilityTitle(accessibilityTitle)
        updateLength()
    }

    private var showsMonth: Bool { preferences.bool(kShowMonthInIcon) }
    private var showsWeekday: Bool { preferences.bool(kShowDayOfWeekInIcon) }

    private func iconText() -> String {
        guard showsMonth || showsWeekday else { return "\(model.today.day)" }
        // Since macOS 15, DateFormatter omits EEE if the current locale's
        // calendar is ISO 8601. Use a locale with the user's language and
        // region and the Gregorian calendar.
        let current = Locale.current
        let language = current.language.languageCode?.identifier ?? "en"
        let region = current.region.map { "_\($0.identifier)" } ?? ""
        let locale = Locale(identifier: "\(language)\(region)@calendar=gregorian")
        let template = "d" + (showsMonth ? "MMM" : "") + (showsWeekday ? "EEE" : "")
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.formattingContext = .standalone
        formatter.dateFormat = DateFormatter.dateFormat(fromTemplate: template, options: 0, locale: locale)
        return formatter.string(from: Date())
    }

    /// Keep the item from shifting as the time changes, because digits have
    /// different widths: set the width it has with monospaced digits. (With
    /// seconds, the clock itself has monospaced digits.)
    private func updateLength() {
        guard let button = item.button, clockFormat != nil, !clockUsesSeconds, let normalFont else {
            item.length = NSStatusItem.variableLength
            return
        }
        let dummy = NSStatusBarButton()
        dummy.font = Self.monospacedDigits(normalFont)
        dummy.image = button.image
        dummy.imagePosition = button.imagePosition
        dummy.title = button.title
        dummy.sizeToFit()
        item.length = dummy.frame.width - 8
    }

    private static func monospacedDigits(_ font: NSFont) -> NSFont {
        // A font descriptor, because the digits of monospacedDigitSystemFont
        // have slightly darker looking ':' characters.
        let descriptor = font.fontDescriptor.addingAttributes([.featureSettings: [[
            NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
            NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
        ]]])
        return NSFont(descriptor: descriptor, size: 0) ?? font
    }

    func clockFormatChanged() {
        let format = preferences.string(kClockFormat)
        guard format != clockFormat ?? "" || item.button?.image == nil else { return }
        clockFormat = format.isEmpty ? nil : format
        (clockUsesTime, clockUsesSeconds) = Self.timeSpecifiers(in: format)
        if format.isEmpty { item.button?.title = "" }
        if let normalFont {
            item.button?.font = clockUsesSeconds ? Self.monospacedDigits(normalFont) : normalFont
        }
        update()
    }

    /// Does a date format show the time, and seconds? Text in single quotes
    /// is literal, and '' is a quote.
    static func timeSpecifiers(in format: String) -> (time: Bool, seconds: Bool) {
        var time = false, seconds = false, quoted = false
        for character in format.replacingOccurrences(of: "''", with: "") {
            if character == "'" {
                quoted.toggle()
            } else if !quoted, "aHhKkjms".contains(character) {
                time = true
                if character == "s" { seconds = true }
            }
        }
        return (time, seconds)
    }

    // MARK: Context menu

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        for item in menuTimer.menuItems() { menu.addItem(item) }
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Settings…"), action: #selector(showSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("Date & Time…"), action: #selector(showDateAndTime), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Quit ItsycalPlus"), action: #selector(NSApplication.terminate), keyEquivalent: "").target = NSApp
        for item in menu.items { item.preferredImageVisibility = .hidden }
        return menu
    }

    @objc private func showSettings() { onSettings() }
    @objc private func showDateAndTime() { Links.openDateAndTimeSettings() }

    func menuDidClose(_ menu: NSMenu) {
        guard item.menu === menu else { return }
        item.menu = nil
        menuTimer.menuDidClose()
    }
}

/// Draws the menu bar icon as a template image.
enum MenuBarIcon {
    static func image(day: Int, text: String, isPlainDay: Bool, style: IconStyle, meeting: Bool) -> NSImage? {
        var parts: [NSImage] = []
        if meeting, let camera = symbol("video.fill", size: 11) { parts.append(camera) }
        if style == .calendar {
            if let calendar = symbol("\(day).calendar", size: 14) { parts.append(calendar) }
            // The day is already in the calendar, so it's not repeated.
            if !isPlainDay { parts.append(label(textWithoutDay(text, day: day))) }
        } else {
            parts.append(badge(text, outlined: style == .outlined))
        }
        return joined(parts)
    }

    private static func symbol(_ name: String, size: CGFloat) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .regular))
    }

    /// "mié, 23 dic" → "mié dic"
    static func textWithoutDay(_ text: String, day: Int) -> String {
        text.replacingOccurrences(of: "\(day)", with: "")
            .components(separatedBy: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",")))
            .filter { !$0.isEmpty && $0 != "." && $0 != "de" }
            .joined(separator: " ")
    }

    private static func label(_ text: String) -> NSImage {
        let string = NSAttributedString(string: text, attributes: [.font: NSFont.menuBarFont(ofSize: 0)])
        let size = NSSize(width: ceil(string.size().width), height: ceil(string.size().height))
        return NSImage(size: size, flipped: false) { rect in
            string.draw(in: rect)
            return true
        }
    }

    /// Text in a rounded rect, filled (with the text cut out) or outlined.
    private static func badge(_ text: String, outlined: Bool) -> NSImage {
        let font = NSFont.systemFont(ofSize: 11.5, weight: outlined ? .semibold : .bold)
        let string = NSAttributedString(string: text, attributes: [.font: font])
        let textSize = string.size()
        let size = NSSize(width: max(ceil(textSize.width) + 8, 18), height: 16)
        return NSImage(size: size, flipped: false) { rect in
            let origin = NSPoint(x: (rect.width - textSize.width) / 2, y: (rect.height - textSize.height) / 2)
            if outlined {
                NSColor.black.setStroke()
                let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.6, dy: 0.6), xRadius: 4, yRadius: 4)
                path.lineWidth = 1.2
                path.stroke()
                string.draw(at: origin)
            } else {
                NSColor.black.setFill()
                NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                NSGraphicsContext.current?.cgContext.setBlendMode(.destinationOut)
                string.draw(at: origin)
            }
            return true
        }
    }

    private static func joined(_ parts: [NSImage]) -> NSImage? {
        guard parts.count > 1 else {
            parts.first?.isTemplate = true
            return parts.first
        }
        let spacing: CGFloat = 4
        let size = NSSize(width: parts.map(\.size.width).reduce(0, +) + spacing * CGFloat(parts.count - 1),
                          height: parts.map(\.size.height).max() ?? 0)
        let image = NSImage(size: size, flipped: false) { rect in
            var x: CGFloat = 0
            for part in parts {
                part.draw(in: NSRect(x: x, y: ((rect.height - part.size.height) / 2).rounded(), width: part.size.width, height: part.size.height))
                x += part.size.width + spacing
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
