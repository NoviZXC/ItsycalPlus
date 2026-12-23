//
//  EventDetailView.swift
//  ItsycalPlus
//

import SwiftUI
import EventKit

/// What the detail popover shows. It's read once, before the popover shows.
@MainActor
struct EventDetail {
    struct Attendee: Identifiable {
        let id: Int
        let name: String
        let status: EKParticipantStatus
        let isOrganizer: Bool
    }

    var title = ""
    var dates = ""
    var recurrence: String?
    var calendarName: String?
    var calendarColor = Color.secondary
    var location: AttributedString?
    var meetingURL: URL?
    var meetingHost = ""
    var attendees: [Attendee] = []
    var moreAttendees = 0
    var notes: AttributedString?
    var url: AttributedString?
    var canDelete = false

    init(_ info: EventInfo) {
        guard let item = info.item else { return }
        title = item.title ?? ""
        if let start = info.startDate, let end = info.endDate {
            dates = DateRangeString(start, end, info.isRealAllDay) ?? ""
            // Put the start and end on different lines if they're on
            // different days. (An en dash and a thin space.)
            if !info.isRealAllDay, !Calendar.current.isDate(start, inSameDayAs: end) {
                dates = dates.replacingOccurrences(of: "–\u{2009}", with: "–\n").replacingOccurrences(of: "– ", with: "–\n")
            }
        }
        recurrence = EventText.recurrence(item)
        calendarName = item.calendar?.title
        if let color = item.calendar?.color { calendarColor = Color(nsColor: color) }
        location = info.location.map(EventText.linked)
        meetingURL = info.meetingURL
        if let url = info.meetingURL {
            let host = url.host()?.lowercased() ?? url.absoluteString
            meetingHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        if let event = info.event { readAttendees(event) }
        notes = EventText.notes(item)
        url = (item.url?.absoluteString).map(EventText.linked)
        canDelete = info.event?.calendar?.allowsContentModifications == true
    }

    /// The organizer first, then who accepted, who hasn't answered, and the
    /// rest. At most 50.
    private mutating func readAttendees(_ event: EKEvent) {
        guard event.hasAttendees else { return }
        let organizer = event.organizer
        func isOrganizer(_ participant: EKParticipant) -> Bool {
            guard let organizer else { return false }
            return (participant.url as NSURL).resourceSpecifier == (organizer.url as NSURL).resourceSpecifier
        }
        // The organizer isn't always one of the attendees.
        var participants = organizer.map { [$0] } ?? []
        participants += (event.attendees ?? []).filter { !isOrganizer($0) }
        func rank(_ participant: EKParticipant) -> Int {
            if isOrganizer(participant) { return 0 }
            return switch participant.participantStatus {
            case .accepted: 1
            case .pending: 2
            default: 3
            }
        }
        let sorted = participants.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        // Leave room for the line that says how many more there are.
        let limit = 50
        let shown = sorted.count > limit ? limit - 1 : sorted.count
        moreAttendees = sorted.count - shown
        attendees = sorted.prefix(shown).enumerated().map { i, participant in
            Attendee(id: i, name: participant.name ?? (participant.url as NSURL).resourceSpecifier ?? "***",
                     status: participant.participantStatus, isOrganizer: isOrganizer(participant))
        }
    }
}

struct EventDetailView: View {
    let detail: EventDetail
    let metrics: Metrics
    let onJoin: () -> Void
    let onDelete: () -> Void
    @State private var bodyHeight: CGFloat = 0

    private var hasBody: Bool {
        detail.location != nil || detail.meetingURL != nil || !detail.attendees.isEmpty || detail.notes != nil || detail.url != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(14)
            if hasBody {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) { details }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bodyHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(bodyHeight, 420))
            }
        }
        .font(metrics.font())
        .frame(width: 300 * metrics.fontSize / 13)
        .textSelection(.enabled)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Capsule().fill(detail.calendarColor).frame(width: 4)
            VStack(alignment: .leading, spacing: 3) {
                Text(detail.title).font(metrics.font(.semibold)).lineLimit(5)
                Text(detail.dates).foregroundStyle(.secondary)
                if let recurrence = detail.recurrence {
                    Label(recurrence, systemImage: "repeat").foregroundStyle(.secondary).font(metrics.smallFont())
                }
                if let calendar = detail.calendarName {
                    Text(calendar).foregroundStyle(detail.calendarColor).font(metrics.smallFont())
                }
            }
            Spacer(minLength: 0)
            if detail.canDelete {
                Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.red)
                    .keyboardShortcut(.delete, modifiers: [])
                    .help("\(L("Delete This Event"))  ⌫")
                    .accessibilityLabel(L("Delete This Event"))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var details: some View {
        if detail.meetingURL != nil {
            HStack {
                Label(detail.meetingHost, systemImage: "video").lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(L("Join"), action: onJoin).buttonStyle(.borderedProminent).tint(.green).controlSize(.small)
            }
        }
        if let location = detail.location {
            Label { Text(location) } icon: { Image(systemName: "mappin.and.ellipse") }
        }
        if !detail.attendees.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(detail.attendees) { attendee in
                    HStack(spacing: 6) {
                        switch attendee.status {
                        case .accepted: Image(systemName: "checkmark.circle").foregroundStyle(.green)
                        case .declined: Image(systemName: "xmark.circle").foregroundStyle(.red)
                        default: Image(systemName: "questionmark.circle").foregroundStyle(.secondary)
                        }
                        Text(attendee.name + (attendee.isOrganizer ? " •" : "")).lineLimit(1)
                    }
                }
                if detail.moreAttendees > 0 {
                    Text(String(format: L("%@ more"), detail.moreAttendees.formatted())).foregroundStyle(.secondary)
                }
            }
        }
        if let notes = detail.notes { Text(notes) }
        if let url = detail.url {
            Label { Text(url) } icon: { Image(systemName: "link") }
        }
    }
}
