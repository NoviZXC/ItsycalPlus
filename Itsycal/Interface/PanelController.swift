//
//  PanelController.swift
//  Petit Cal
//

import SwiftUI
import EventKit
import Carbon.HIToolbox

/// The window that holds the month and the agenda. SwiftUI draws the glass.
final class CalendarPanel: NSPanel {
    /// Handle a key or swipe. Returns true if it was handled.
    var onKeyDown: (NSEvent) -> Bool = { _ in false }
    var onScroll: (NSEvent) -> Bool = { _ in false }
    var onCancel: () -> Void = {}

    init() {
        super.init(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        level = .mainMenu
        isMovableByWindowBackground = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        animationBehavior = .utilityWindow // fade out when ordered out
        allowsToolTipsWhenApplicationIsInactive = true
        acceptsMouseMovedEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
    }

    override var canBecomeMain: Bool { false }
    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown where !isKeyWindow:
            // When the panel is pinned and the user clicks in another app,
            // the panel resigns key. Become key first so the next click
            // here isn't swallowed.
            makeKey()
        case .keyDown where onKeyDown(event):
            return
        case .scrollWheel where onScroll(event):
            return
        default:
            break
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onKeyDown(event) || super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { onCancel() }
    override func performClose(_ sender: Any?) { onCancel() }
}

/// Shows and hides the panel, puts it under the status item, handles its
/// keyboard shortcuts, and shows its popovers.
@MainActor
final class PanelController: NSObject, NSWindowDelegate, NSPopoverDelegate {
    let model: CalendarModel
    let panel = CalendarPanel()
    var onSettings: (SettingsPane?) -> Void = { _ in }

    private let preferences = Preferences.shared
    private let statusItem: NSStatusItem
    private var screenFrame = NSRect.zero
    private var fallbackAnchor = NSRect.zero
    private var usesFallbackPosition = false
    private(set) var hiddenSince: TimeInterval?

    private var detailPopover: NSPopover?
    private var detailInfo: EventInfo?
    private var newEventPopover: NSPopover?
    private var datePopover: NSPopover?

    init(model: CalendarModel, statusItem: NSStatusItem) {
        self.model = model
        self.statusItem = statusItem
        super.init()
        let hosting = NSHostingController(rootView: PanelView(model: model, controller: self))
        hosting.sizingOptions = .preferredContentSize
        panel.contentViewController = hosting
        panel.delegate = self
        panel.onKeyDown = { [weak self] in self?.handleKey($0) ?? false }
        panel.onScroll = { [weak self] in self?.handleScroll($0) ?? false }
        panel.onCancel = { [weak self] in self?.hide() }
    }

    // MARK: Show and hide

    private var isShowing: Bool { panel.isVisible && panel.occlusionState.contains(.visible) }

    func toggle() {
        // If the panel shows on one screen and the user clicks the status
        // item on another, move the panel there instead of hiding it.
        if isShowing, let screen = panel.screen, let main = NSScreen.main, screen.frame != main.frame {
            panel.orderOut(nil)
            // Let windowDidResignKey happen first so it doesn't hide the
            // panel again.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.show() }
            return
        }
        if isShowing { hide() } else { show() }
    }

    func show() {
        NSApp.unhideWithoutActivation()
        model.tick()
        model.updateToday()
        model.eventCenter.updateCalendarsHiddenInCalendarApp()
        model.showDetails(false)
        model.agendaChanged()
        // Get the size right before showing it.
        panel.contentView?.layoutSubtreeIfNeeded()
        position(initial: true)
        panel.makeKeyAndOrderFront(nil)
        hiddenSince = nil
    }

    #if DEBUG
    /// Show the panel below other windows without making it key, in the
    /// middle of the screen, where there's room around it for a screenshot.
    func showBehind() {
        position(initial: true)
        panel.level = .normal
        panel.orderBack(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
            let x = (screenFrame.midX + 200).rounded(), y = (screenFrame.midY + panel.frame.height / 2).rounded()
            panel.setFrameTopLeftPoint(NSPoint(x: x, y: y))
        }
    }
    #endif

    func hide() {
        closePopovers()
        model.highlight = nil
        panel.orderOut(nil)
        hiddenSince = MonotonicClockTime()
    }

    func resetInactivity() {
        hiddenSince = nil
    }

    func windowDidResize(_ notification: Notification) {
        position(initial: false)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // When it's pinned, the user may come back to it from Calendar.
        model.eventCenter.updateCalendarsHiddenInCalendarApp()
    }

    func windowDidResignKey(_ notification: Notification) {
        hideIfInactive()
    }

    /// Hide the panel once neither it nor one of its popovers is the key
    /// window, unless it's pinned.
    private func hideIfInactive() {
        DispatchQueue.main.async { [self] in
            // Don't lose a new event that isn't saved, for example when the
            // user goes to another app to copy something for it.
            guard panel.isVisible, !preferences.bool(kPinItsycal), newEventPopover == nil else { return }
            var window = NSApp.keyWindow
            while let current = window {
                if current === panel { return }
                window = current.parent
            }
            // An alert about one of the panel's events isn't leaving it.
            if NSApp.modalWindow != nil { return }
            hide()
        }
    }

    // MARK: Position

    func position(initial: Bool) {
        guard let button = statusItem.button, let itemWindow = button.window else { return }
        var anchor = itemWindow.convertToScreen(button.frame)

        // Which screen is the status item on? Its window's screen is nil
        // when a full screen app hides the menu bar, because then the item
        // is just above its screen. So look for the screen that has a point
        // a bit below the item.
        var screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: anchor.minX, y: anchor.minY - 100)) }

        // An item moved offscreen by a menu bar manager isn't a useful
        // anchor. Then, or if the user prefers, show the panel at the top
        // right of the screen.
        var useFallback = screen == nil || preferences.windowPosition == .topRightOfScreen

        // When the panel first shows, don't anchor it to an item that isn't
        // visible, like one covered by an app's menus. An auto-hiding menu
        // bar moves the item just above its screen; that x is still good.
        if initial, !useFallback, let screen, anchor.minY < screen.frame.maxY {
            useFallback = !itemWindow.occlusionState.contains(.visible)
        }

        // Once shown in the fallback position, stay there while open,
        // unless that screen went away or changed size.
        let fallbackScreen = !initial && usesFallbackPosition ? NSScreen.screens.first { $0.frame == screenFrame } : nil
        if let fallbackScreen {
            screen = fallbackScreen
            anchor = fallbackAnchor
        } else if useFallback {
            screen = screen ?? NSScreen.main
            if let screen {
                anchor = NSRect(x: screen.frame.maxX, y: screen.visibleFrame.maxY, width: 0, height: 0)
                fallbackAnchor = anchor
            }
        }
        guard let screen else { return }
        usesFallbackPosition = fallbackScreen != nil || useFallback
        screenFrame = screen.frame

        // The item can be above the screen when a full screen app hides
        // the menu bar.
        let top = min(anchor.minY, screen.frame.maxY) - 6
        let margin: CGFloat = 8
        let width = panel.frame.width
        let x = min(max((anchor.midX - width / 2).rounded(), screen.frame.minX + margin), screen.frame.maxX - width - margin)
        panel.setFrameTopLeftPoint(NSPoint(x: x, y: top))

        let metrics = preferences.metrics
        let height = min(metrics.maxPanelHeight, top - screen.visibleFrame.minY - margin)
        model.maxAgendaHeight = max(height - metrics.monthHeight(rows: preferences.rows), 120)
    }

    func statusItemMoved() {
        // After a delay, so a click on the status item of another screen,
        // which moves the item there, is handled first. See toggle().
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.position(initial: false) }
    }

    func windowPositionChanged() {
        if panel.isVisible { position(initial: true) }
    }

    // MARK: Keyboard

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let character = event.charactersIgnoringModifiers, character.count == 1 else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let code = Int(event.keyCode)

        switch modifiers {
        case .command:
            switch character {
            case ",": onSettings(nil)
            case "j":
                // Hide after joining, even when pinned.
                if model.joinFirstMeeting() { hide() } else { NSSound.beep() }
            case "n": newEvent()
            case "o": openCalendar()
            default: return false
            }
        case [.command, .shift]:
            guard character.lowercased() == "t" else { return false }
            showGoToDate()
        case [.command, .option]:
            guard character.lowercased() == "r" || code == kVK_ANSI_R else { return false }
            model.eventCenter.refresh()
        case .control:
            switch code {
            case kVK_ANSI_J: model.setRows(model.rows + 1)
            case kVK_ANSI_K: model.setRows(model.rows - 1)
            default: return false
            }
        case []:
            switch code {
            case kVK_LeftArrow: model.showMonth(offset: model.repeated(-1))
            case kVK_RightArrow: model.showMonth(offset: model.repeated(1))
            case kVK_UpArrow: model.showMonth(offset: model.repeated(-12))
            case kVK_DownArrow: model.showMonth(offset: model.repeated(12))
            default:
                switch character {
                case " ":
                    // Let it press the button that has the keyboard focus.
                    if KeyboardFocus.isOnButton { return false }
                    model.showToday()
                case "\r" where preferences.bool(kShowOnlyMonth):
                    if KeyboardFocus.isOnButton { return false }
                    model.showDetails(!model.showsDetails)
                case "w": preferences.toggle(kShowWeeks)
                case ".": preferences.toggle(kShowLocation)
                case "p": preferences.toggle(kPinItsycal)
                case "h": model.moveSelection(days: model.repeated(-1))
                case "l": model.moveSelection(days: model.repeated(1))
                case "j": model.moveSelection(days: model.repeated(7))
                case "k": model.moveSelection(days: model.repeated(-7))
                case "#": model.showDateInfo()
                case "0"..."9": model.typeRepeatCount(Int(character) ?? 0)
                default: return false
                }
            }
        case .shift:
            switch code {
            case kVK_LeftArrow: model.moveSelection(days: model.repeated(-1))
            case kVK_RightArrow: model.moveSelection(days: model.repeated(1))
            case kVK_UpArrow: model.moveSelection(days: model.repeated(-7))
            case kVK_DownArrow: model.moveSelection(days: model.repeated(7))
            default:
                switch event.characters ?? character {
                case "H": model.showMonth(offset: model.repeated(-1))
                case "L": model.showMonth(offset: model.repeated(1))
                case "K": model.showMonth(offset: model.repeated(-12))
                case "J": model.showMonth(offset: model.repeated(12))
                case "#": model.showDateInfo()
                default: return false
                }
            }
        default:
            // Some keyboard layouts type # with Option.
            guard event.characters == "#" else { return false }
            model.showDateInfo()
        }
        return true
    }

    /// A horizontal swipe over the month changes the month.
    private func handleScroll(_ event: NSEvent) -> Bool {
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        let isOverMonth = panel.frame.height - event.locationInWindow.y < preferences.metrics.monthHeight(rows: preferences.rows)
        guard event.phase == .began, isOverMonth, abs(dx) > abs(dy) else { return false }
        event.trackSwipeEvent(options: .lockDirection, dampenAmountThresholdMin: -1, max: 1) { [weak self] _, phase, _, _ in
            guard phase == .ended else { return }
            MainActor.assumeIsolated { self?.model.showMonth(offset: dx < 0 ? 1 : -1) }
        }
        return true
    }

    // MARK: Popovers

    private func popover<Content: View>(_ content: Content, behavior: NSPopover.Behavior) -> NSPopover {
        let popover = NSPopover()
        let hosting = NSHostingController(rootView: content)
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting
        popover.behavior = behavior
        popover.animates = false
        popover.delegate = self
        popover.appearance = preferences.appearance
        return popover
    }

    /// `frame` is in SwiftUI's global coordinates, which are the hosting
    /// view's.
    private func show(_ popover: NSPopover, at frame: CGRect, edge: NSRectEdge) {
        guard let view = panel.contentView else { return }
        popover.show(relativeTo: frame, of: view, preferredEdge: edge)
    }

    func closePopovers() {
        detailPopover?.close()
        newEventPopover?.close()
        datePopover?.close()
    }

    func popoverDidClose(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover else { return }
        if popover === detailPopover {
            detailPopover = nil
            detailInfo = nil
        }
        if popover === newEventPopover { newEventPopover = nil }
        if popover === datePopover { datePopover = nil }
        // The user may have closed it by clicking in another app.
        hideIfInactive()
    }

    /// Its event may have changed.
    func closeDetail() {
        detailPopover?.close()
    }

    func showDetail(_ info: EventInfo, at frame: CGRect, isHover: Bool = false) {
        // Clicking the event again closes its popover.
        let isSame = detailInfo === info
        if isSame && isHover { return }
        detailPopover?.close()
        if isSame { return }
        let view = EventDetailView(detail: EventDetail(info), metrics: preferences.metrics, onJoin: { [weak self] in
            self?.model.join(info)
        }, onDelete: { [weak self] in
            self?.detailPopover?.close()
            self?.delete(info)
        })
        let popover = popover(view, behavior: .transient)
        detailPopover = popover
        detailInfo = info
        show(popover, at: frame, edge: .minX)
    }

    /// The new event button's frame, where the form shows.
    var newEventAnchor = CGRect.zero

    /// Show the form for a new event on the selected day. If it's already
    /// showing, close it, or reopen it on the new day.
    func newEvent(reopen: Bool = false) {
        if let newEventPopover {
            newEventPopover.close()
            if !reopen { return }
        }
        NSApp.activate()
        #if DEBUG
        let canAdd = SampleData.isEnabled || model.eventCenter.calendarAccessGranted
        #else
        let canAdd = model.eventCenter.calendarAccessGranted
        #endif
        guard canAdd else {
            return alert(L("Calendar access was denied."), L("Petit Cal is more useful when you allow it to add events to your calendars. You can change this setting in System Settings › Privacy & Security › Calendars."))
        }
        let draft = NewEvent(eventCenter: model.eventCenter, calendar: model.calendar, day: model.nsDate(model.selected))
        guard draft.calendarID != nil else {
            return alert(L("There are no modifiable calendars."), L("Petit Cal cannot create a new event unless there is at least one calendar you have permission to modify."))
        }
        #if DEBUG
        if SampleData.showsScreen { (draft.title, draft.location) = ("Coffee with Leo", "Corner Café") }
        #endif
        detailPopover?.close()
        let view = NewEventView(event: draft, onSave: { [weak self] in
            guard let self else { return }
            do {
                try draft.save(undoManager: panel.undoManager)
                newEventPopover?.close()
            } catch {
                NSAlert(error: error).runModal()
            }
        }, onCancel: { [weak self] in self?.newEventPopover?.close() })
        let popover = popover(view, behavior: .applicationDefined)
        newEventPopover = popover
        // Its button is hidden when only the month shows, or may have just
        // appeared.
        panel.contentView?.layoutSubtreeIfNeeded()
        show(popover, at: model.isCompact ? titleAnchor : newEventAnchor, edge: .minX)
    }

    /// The month title's frame, where the date field shows.
    var titleAnchor = CGRect.zero

    func showGoToDate() {
        datePopover?.close()
        let view = GoToDateView(date: model.nsDate(model.selected)) { [weak self] date in
            guard let self else { return }
            datePopover?.close()
            model.go(to: model.moDate(date))
            model.showDetails(true)
        }
        let popover = popover(view, behavior: .transient)
        datePopover = popover
        show(popover, at: titleAnchor, edge: .maxY)
    }

    // MARK: Actions

    func openCalendar() {
        Links.openCalendarApp(at: model.nsDate(model.selected), dayView: false, calendar: model.calendar)
    }

    func openCalendar(at date: Date) {
        Links.openCalendarApp(at: date, dayView: true, calendar: model.calendar)
    }

    /// Check off or uncheck a reminder. `completed` is decided from what
    /// the user saw.
    func setReminder(_ info: EventInfo, completed: Bool) {
        guard let reminder = info.reminder, reminder.calendar?.allowsContentModifications == true, !info.isFutureOccurrence else { return }
        // The reminder may have changed or been deleted elsewhere. Refresh
        // it; false means it no longer exists.
        guard reminder.refresh() else { return }
        // Do nothing if it was already changed to what the user wants, or
        // it's no longer due on the date the user saw: checking off a
        // repeating reminder moves it to its next due date, so a quick
        // second click would check that one off too.
        guard reminder.isCompleted != completed, ReminderIsDue(reminder, info.dueDate) else { return }
        do {
            try model.eventCenter.setReminder(reminder, completed: completed, undoManager: panel.undoManager)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func delete(_ info: EventInfo) {
        // The event may have changed or been deleted elsewhere. Refresh
        // it; false means it no longer exists.
        guard let event = info.event, event.calendar?.allowsContentModifications == true, event.refresh() else { return }
        let isRecurring = event.hasRecurrenceRules // it can change while the alert shows
        NSApp.activate()
        let description = "\(event.title ?? "")\n\(DateRangeString(event.startDate, event.endDate, event.isAllDay) ?? "")"
        let alert = NSAlert()
        if isRecurring {
            alert.messageText = L("You're deleting an event.")
            alert.informativeText = description + "\n\n" + L("Do you want to delete this and all future occurrences of this event, or only the selected occurrence?")
            alert.addButton(withTitle: L("Delete Only This Event"))
            alert.addButton(withTitle: L("Delete All Future Events"))
        } else {
            alert.messageText = L("Are you sure you want to delete this event?")
            alert.informativeText = description
            alert.addButton(withTitle: L("Delete This Event"))
        }
        let cancel = alert.addButton(withTitle: L("Cancel"))
        cancel.keyEquivalent = "\u{1b}"
        let response = alert.runModal()
        defer { hideIfInactive() }
        let span: EKSpan
        switch response {
        case .alertFirstButtonReturn: span = .thisEvent
        case .alertSecondButtonReturn where isRecurring: span = .futureEvents
        default: return
        }
        do {
            try model.eventCenter.remove(event, span: span)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private func alert(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.runModal()
    }
}
