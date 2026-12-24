//
//  MonthView.swift
//  ItsycalPlus
//

import SwiftUI

struct MonthView: View {
    let model: CalendarModel
    let controller: PanelController
    let metrics: Metrics
    @State private var preferences = Preferences.shared
    @State private var hovered: MoDate?

    var body: some View {
        let rows = model.rows
        let first = model.firstDate
        let showsWeeks = preferences.bool(kShowWeeks)

        HStack(alignment: .top, spacing: 0) {
            if showsWeeks {
                VStack(spacing: 0) {
                    Color.clear.frame(height: headerHeight)
                    ForEach(0..<rows, id: \.self) { row in
                        Text("\(week(ofRow: row, first: first))")
                            .font(.system(size: metrics.fontSize - 2).monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .frame(height: metrics.cellHeight)
                    }
                }
                .frame(width: metrics.weekWidth)
            }
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    let symbols = model.weekdaySymbols
                    ForEach(0..<7, id: \.self) { column in
                        Text(symbols[column])
                            .font(.system(size: metrics.fontSize - 2, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: metrics.cellWidth)
                    }
                }
                .frame(height: headerHeight)
                .accessibilityHidden(true)
                grid(rows: rows, first: first)
            }
        }
    }

    private var headerHeight: CGFloat { metrics.fontSize + 8 }

    /// ISO 8601 weeks start on Monday, so use the date in Monday's column.
    private func week(ofRow row: Int, first: MoDate) -> Int {
        let monday = first.adding(days: row * 7 + (1 - preferences.weekStart + 7) % 7)
        return WeekOfYear(monday.year, monday.month, monday.day)
    }

    private func grid(rows: Int, first: MoDate) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        let date = first.adding(days: row * 7 + column)
                        DayCell(date: date,
                                isToday: date == model.today,
                                isSelected: date == model.selected,
                                isHovered: date == hovered,
                                isInMonth: date.month == model.month.month && date.year == model.month.year,
                                dots: model.dotColors(on: date),
                                metrics: metrics,
                                revision: model.eventsRevision + model.localeRevision,
                                model: model)
                            .equatable()
                    }
                }
            }
        }
        .background { backgrounds(rows: rows, first: first) }
        .contentShape(.rect)
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): hovered = self.date(at: point, rows: rows, first: first)
            case .ended: hovered = nil
            }
        }
        .gesture(SpatialTapGesture(count: 1).onEnded { tap in
            guard let date = self.date(at: tap.location, rows: rows, first: first) else { return }
            // Double-clicking a day makes an event on it. Look at the click
            // count instead of using a double-tap gesture, which would
            // delay selecting the day.
            let clicks = NSApp.currentEvent?.clickCount ?? 1
            if clicks < 2 { return model.click(date) }
            model.select(date)
            model.showDetails(true)
            if clicks == 2 { controller.newEvent(reopen: true) }
        })
    }

    private func date(at point: CGPoint, rows: Int, first: MoDate) -> MoDate? {
        let column = Int(point.x / metrics.cellWidth), row = Int(point.y / metrics.cellHeight)
        guard point.x >= 0, point.y >= 0, column < 7, row < rows else { return nil }
        return first.adding(days: row * 7 + column)
    }

    @ViewBuilder
    private func backgrounds(rows: Int, first: MoDate) -> some View {
        let size = CGSize(width: metrics.cellWidth, height: metrics.cellHeight)
        // Highlighted days of the week, joining columns that are together.
        ForEach(highlightedColumns, id: \.lowerBound) { columns in
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(.primary.opacity(0.06))
                .frame(width: size.width * CGFloat(columns.count), height: size.height * CGFloat(rows))
                .position(x: size.width * (CGFloat(columns.lowerBound) + CGFloat(columns.count) / 2), y: size.height * CGFloat(rows) / 2)
        }
        // The dates of the event under the pointer in the agenda.
        if let highlight = model.highlight, highlight.end >= first, highlight.start <= model.lastDate {
            let start = max(highlight.start.julian - first.julian, 0)
            let end = min(highlight.end.julian - first.julian, rows * 7 - 1)
            DayRange(start: start, end: end, cell: size, radius: 7, inset: 2, joinsRows: false)
                .fill(Color(nsColor: highlight.color).opacity(0.3))
        }
        if !preferences.bool(kDoNotDrawOutlineAroundCurrentMonth) {
            let start = model.month.julian - first.julian
            DayRange(start: start, end: start + DaysInMonth(model.month.year, model.month.month) - 1, cell: size, radius: 9)
                .stroke(.primary.opacity(0.2), lineWidth: 1)
        }
    }

    private var highlightedColumns: [Range<Int>] {
        var ranges: [Range<Int>] = []
        for column in 0..<7 where preferences.isHighlighted(weekday: (preferences.weekStart + column) % 7) {
            if let last = ranges.last, last.upperBound == column {
                ranges[ranges.count - 1] = last.lowerBound..<column + 1
            } else {
                ranges.append(column..<column + 1)
            }
        }
        return ranges
    }
}

/// Equatable, so moving the pointer or the selection only updates the days
/// that change: listing a day's events for its tooltip is slow.
private struct DayCell: View, Equatable {
    let date: MoDate
    let isToday: Bool
    let isSelected: Bool
    let isHovered: Bool
    let isInMonth: Bool
    let dots: [NSColor]?
    let metrics: Metrics
    let revision: Int
    let model: CalendarModel

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.date == b.date && a.isToday == b.isToday && a.isSelected == b.isSelected && a.isHovered == b.isHovered
            && a.isInMonth == b.isInMonth && a.dots == b.dots && a.metrics == b.metrics && a.revision == b.revision
    }

    var body: some View {
        VStack(spacing: 1.5) {
            Text("\(date.day)")
                .font(.system(size: metrics.fontSize, weight: isToday ? .semibold : .medium).monospacedDigit())
                .foregroundStyle(isToday ? AnyShapeStyle(.white) : isInMonth ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                .frame(width: metrics.daySize, height: metrics.daySize)
                .background {
                    if isToday { Circle().fill(Color.accentColor) }
                    else if isSelected { Circle().fill(.primary.opacity(0.22)) }
                    else if isHovered { Circle().fill(.primary.opacity(0.07)) }
                }
            HStack(spacing: 2) {
                if let dots {
                    if dots.isEmpty {
                        Circle().fill(.secondary).frame(width: metrics.dotSize, height: metrics.dotSize)
                    }
                    ForEach(dots.indices, id: \.self) { i in
                        Circle().fill(Color(nsColor: dots[i])).frame(width: metrics.dotSize, height: metrics.dotSize)
                    }
                }
            }
            .frame(height: metrics.dotSize)
            .opacity(isInMonth ? 1 : 0.5)
        }
        // The space that's left goes under the dots, so they're closer to
        // their day than to the one below.
        .padding(.top, 1)
        .frame(width: metrics.cellWidth, height: metrics.cellHeight, alignment: .top)
        .help(tooltip(for: date))
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel(for: date))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.click(date) }
    }

    private func tooltip(for date: MoDate) -> String {
        let events = model.events(on: date)
        let limit = 12
        var lines = events.prefix(events.count > limit ? limit - 1 : limit).map { info in
            let time = EventText.time(info, calendar: model.calendar)
            return "• " + (time.isEmpty ? "" : "\(time)  ") + EventText.title(info)
        }
        if events.count > limit {
            lines.append(String(format: L("%@ more events"), (events.count - limit + 1).formatted()))
        }
        return lines.joined(separator: "\n")
    }

    private func accessibilityLabel(for date: MoDate) -> String {
        let day = model.nsDate(date).formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        let events = model.events(on: date)
        return events.isEmpty ? day : "\(day). \(events.map(EventText.title).joined(separator: ", "))"
    }
}

/// The region that the days from `start` to `end` take in the grid, with
/// rounded corners.
struct DayRange: Shape {
    var start: Int
    var end: Int
    var cell: CGSize
    var radius: CGFloat
    var inset: CGFloat = 0
    /// One region, or a rounded rect for each row?
    var joinsRows = true

    func path(in _: CGRect) -> Path {
        let (firstRow, firstColumn) = start.quotientAndRemainder(dividingBy: 7)
        let (lastRow, lastColumn) = end.quotientAndRemainder(dividingBy: 7)
        func rect(row: Int, columns: ClosedRange<Int>) -> CGRect {
            CGRect(x: CGFloat(columns.lowerBound) * cell.width, y: CGFloat(row) * cell.height,
                   width: CGFloat(columns.count) * cell.width, height: cell.height).insetBy(dx: inset, dy: inset)
        }
        var path = Path()
        // Separate rects, also when the first and last rows don't touch.
        if !joinsRows || firstRow == lastRow || (lastRow == firstRow + 1 && firstColumn > lastColumn) {
            for row in firstRow...max(firstRow, lastRow) {
                let columns = (row == firstRow ? firstColumn : 0)...(row == lastRow ? lastColumn : 6)
                path.addRoundedRect(in: rect(row: row, columns: columns), cornerSize: CGSize(width: radius, height: radius), style: .continuous)
            }
            return path
        }
        func point(_ column: Int, _ row: Int) -> CGPoint {
            CGPoint(x: CGFloat(column) * cell.width, y: CGFloat(row) * cell.height)
        }
        var corners = [point(firstColumn, firstRow), point(7, firstRow)]
        if lastColumn < 6 { corners += [point(7, lastRow), point(lastColumn + 1, lastRow)] }
        corners += [point(lastColumn + 1, lastRow + 1), point(0, lastRow + 1)]
        if firstColumn > 0 { corners += [point(0, firstRow + 1), point(firstColumn, firstRow + 1)] }

        // Start in the middle of the top edge, then round every corner.
        path.move(to: CGPoint(x: (corners[0].x + corners[1].x) / 2, y: corners[0].y))
        for i in 1...corners.count {
            path.addArc(tangent1End: corners[i % corners.count], tangent2End: corners[(i + 1) % corners.count], radius: radius)
        }
        path.closeSubpath()
        return path
    }
}
