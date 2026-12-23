//
//  AgendaView.swift
//  ItsycalPlus
//

import SwiftUI
import EventKit

/// The events of the selected day and the days after it.
struct AgendaView: View {
    let model: CalendarModel
    let controller: PanelController
    let metrics: Metrics
    @State private var preferences = Preferences.shared
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        let agenda = model.agenda
        let overdue = model.visibleOverdue
        if !agenda.isEmpty || !overdue.isEmpty {
            Divider().padding(.horizontal, metrics.padding).opacity(0.6)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id("top")
                        if !overdue.isEmpty { overdueSection(overdue) }
                        ForEach(agenda) { day in
                            DayHeading(title: EventText.weekday(day.date, calendar: model.calendar),
                                       detail: EventText.day(day.date), metrics: metrics)
                                .opacity(day.events.isEmpty ? 0.5 : 1)
                            if day.events.isEmpty {
                                Text(L("No events"))
                                    .font(metrics.smallFont())
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, metrics.padding + 6)
                                    .padding(.bottom, 4)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(.rect)
                                    .onTapGesture(count: 2) { controller.openCalendar(at: day.date) }
                            }
                            rows(day.events)
                        }
                    }
                    .padding(.top, 2)
                    .padding(.bottom, 12)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(contentHeight > model.maxAgendaHeight ? .automatic : .never)
                .frame(height: min(contentHeight, model.maxAgendaHeight))
                .onChange(of: model.scrollToTopRequest) { scroll.scrollTo("top", anchor: .top) }
            }
        }
    }

    @ViewBuilder
    private func overdueSection(_ overdue: [EventInfo]) -> some View {
        let isExpanded = preferences.bool(kOverdueSectionExpanded)
        Button { preferences.toggle(kOverdueSectionExpanded) } label: {
            HStack(spacing: 5) {
                Text(L("Overdue")).font(metrics.font(.semibold))
                Spacer()
                Text(overdue.count.formatted())
                    .font(metrics.smallFont(.semibold).monospacedDigit())
                    .foregroundStyle(.red)
                Image(systemName: "chevron.right")
                    .font(.system(size: metrics.fontSize - 3, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .padding(.horizontal, metrics.padding + 6)
            .padding(.top, 8)
            .padding(.bottom, 3)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .tracksKeyboardFocus()
        .accessibilityLabel(String(format: L("%@, %@"), L("Overdue"), overdue.count.formatted()))
        .accessibilityValue(isExpanded ? "1" : "0")
        if isExpanded { rows(overdue) }
    }

    private func rows(_ events: [EventInfo]) -> some View {
        ForEach(events.indices, id: \.self) { i in
            AgendaRow(info: events[i], revision: model.eventsRevision + model.localeRevision, model: model, controller: controller, metrics: metrics)
        }
    }
}

private struct DayHeading: View {
    let title: String
    let detail: String
    let metrics: Metrics

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(metrics.font(.semibold))
            Spacer()
            Text(detail).font(metrics.smallFont(.medium)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, metrics.padding + 6)
        .padding(.top, 8)
        .padding(.bottom, 3)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct AgendaRow: View {
    let info: EventInfo
    let revision: Int
    let model: CalendarModel
    let controller: PanelController
    let metrics: Metrics
    @State private var preferences = Preferences.shared
    @State private var isHovered = false
    @State private var frame = CGRect.zero

    private var color: Color { Color(nsColor: info.item?.calendar?.color ?? .secondaryLabelColor) }

    /// Past events today, and later occurrences of repeating reminders.
    private var isDimmed: Bool {
        if info.isFutureOccurrence { return true }
        guard let end = info.event?.endDate, !info.isStartDate, !info.isAllDay else { return false }
        return model.calendar.isDate(end, inSameDayAs: model.now) && end < model.now
    }

    /// An incomplete reminder is overdue once its due time has passed or,
    /// if it has no time, once its day has.
    private var isOverdue: Bool {
        guard let reminder = info.reminder, !reminder.isCompleted, !info.isFutureOccurrence, let due = info.dueDate else { return false }
        return due < (info.isAllDay ? model.calendar.startOfDay(for: model.now) : model.now)
    }

    private var participation: EKParticipantStatus? {
        guard let event = info.event, event.hasAttendees, let status = event.value(forKey: "participationStatus") as? Int else { return nil }
        return EKParticipantStatus(rawValue: status)
    }

    var body: some View {
        let isDimmed = isDimmed
        let time = EventText.time(info, calendar: model.calendar)
        HStack(alignment: .top, spacing: 8) {
            marker.opacity(isDimmed ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(EventText.title(info))
                    .font(metrics.font(.medium))
                    .foregroundStyle(isOverdue ? AnyShapeStyle(.red) : isDimmed ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    .strikethrough(info.reminder?.isCompleted == true, color: .secondary)
                    .lineLimit(3)
                if preferences.bool(kShowLocation), let location = info.location {
                    Text(location).font(metrics.smallFont()).foregroundStyle(.secondary).lineLimit(3)
                }
                if !time.isEmpty {
                    Text(time).font(metrics.smallFont()).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if info.meetingURL != nil { meetingButton }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.primary.opacity(isHovered ? 0.08 : 0))
            // Invitations waiting for an answer have stripes, like in Calendar.
            if participation == .pending {
                Stripes().stroke(.primary.opacity(0.07), lineWidth: 3)
                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
            }
        }
        .contentShape(.rect)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        .padding(.horizontal, metrics.padding)
        .onHover { hovering in
            isHovered = hovering
            model.highlight(hovering ? info : nil)
            if hovering, preferences.bool(kShowEventPopoverOnHover) { controller.showDetail(info, at: frame, isHover: true) }
        }
        .onTapGesture {
            if NSApp.currentEvent?.clickCount == 2 {
                controller.closePopovers()
                controller.openCalendar(at: info.date ?? info.startDate ?? Date())
            } else {
                controller.showDetail(info, at: frame)
            }
        }
        .contextMenu { menu }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { controller.showDetail(info, at: frame) }
    }

    @ViewBuilder
    private var marker: some View {
        if let reminder = info.reminder {
            let canComplete = reminder.calendar?.allowsContentModifications == true && !info.isFutureOccurrence
            let isCompleted = reminder.isCompleted
            Button { controller.setReminder(info, completed: !isCompleted) } label: {
                Image(systemName: isCompleted ? "inset.filled.circle" : "circle")
                    .font(.system(size: metrics.fontSize))
                    .foregroundStyle(color)
                    .frame(width: metrics.fontSize + 1, height: metrics.fontSize + 3)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .tracksKeyboardFocus()
            .disabled(!canComplete)
            .accessibilityLabel(L("Completed"))
            .accessibilityValue(isCompleted ? "1" : "0")
        } else {
            // A bar in the calendar's color, only outlined for events that
            // are tentative or not answered.
            let isOpen = participation == .tentative || participation == .pending
            Group {
                if isOpen {
                    Capsule().strokeBorder(color, lineWidth: 1.25)
                } else {
                    Capsule().fill(color)
                }
            }
            .frame(width: 4)
            .frame(maxHeight: .infinity)
            .padding(.vertical, 1)
            .padding(.leading, 2)
        }
    }

    private var meetingButton: some View {
        let canJoin = model.canJoin(info)
        return Button { model.join(info) } label: {
            Image(systemName: "video.fill")
                .font(.system(size: metrics.fontSize - 2))
                .foregroundStyle(canJoin ? AnyShapeStyle(.white) : AnyShapeStyle(.tertiary))
                .frame(width: metrics.fontSize + 15, height: metrics.fontSize + 7)
                .background(canJoin ? AnyShapeStyle(.green) : AnyShapeStyle(.primary.opacity(0.06)), in: .capsule)
        }
        .buttonStyle(.plain)
        .tracksKeyboardFocus()
        .disabled(!canJoin)
        .help(canJoin ? "\(L("Join"))  ⌘J" : "")
        .accessibilityLabel(L("Join"))
    }

    @ViewBuilder
    private var menu: some View {
        if let reminder = info.reminder, reminder.calendar?.allowsContentModifications == true, !info.isFutureOccurrence {
            let isCompleted = reminder.isCompleted
            Button(L(isCompleted ? "Mark as Incomplete" : "Mark as Completed")) {
                controller.setReminder(info, completed: !isCompleted)
            }
        }
        Button(L("Open Calendar")) { controller.openCalendar(at: info.date ?? info.startDate ?? Date()) }
        Button(L("Copy")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(EventText.summary(info), forType: .string)
        }
        // Only links that can be shared, not app links like zoommtg://.
        if let url = info.meetingURL, ["http", "https"].contains(url.scheme?.lowercased()) {
            Button(L("Copy Meeting Link")) {
                // Both types, so it also pastes into plain text fields.
                let item = NSPasteboardItem()
                item.setString(url.absoluteString, forType: .URL)
                item.setString(url.absoluteString, forType: .string)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([item])
            }
        }
        if info.event?.calendar?.allowsContentModifications == true {
            Divider()
            Button(L("Delete…"), role: .destructive) { controller.delete(info) }
        }
    }
}

private struct Stripes: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for x in stride(from: -rect.height, to: rect.width, by: 9) {
            path.move(to: CGPoint(x: x, y: rect.height))
            path.addLine(to: CGPoint(x: x + rect.height, y: 0))
        }
        return path
    }
}
