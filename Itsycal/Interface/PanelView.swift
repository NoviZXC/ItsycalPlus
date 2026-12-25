//
//  PanelView.swift
//  Petit Cal
//

import SwiftUI

/// Everything in the panel: the month, the buttons and the agenda, on glass.
struct PanelView: View {
    let model: CalendarModel
    let controller: PanelController
    @State private var preferences = Preferences.shared
    #if !APP_STORE
    @State private var updater = Updater.shared
    #endif

    var body: some View {
        let metrics = preferences.metrics
        VStack(spacing: 0) {
            MonthHeader(model: model, controller: controller, metrics: metrics)
                .padding(.horizontal, metrics.padding)
                .padding(.top, metrics.padding)
                .padding(.bottom, 4)
            MonthView(model: model, controller: controller, metrics: metrics)
                .padding(.horizontal, metrics.padding)
            RowsHandle(model: model, metrics: metrics)
            #if !APP_STORE
            if let version = updater.newVersion {
                UpdateButton(version: version, metrics: metrics) { updater.check() }
                    .padding(.horizontal, metrics.padding)
                    .padding(.bottom, 6)
            }
            #endif
            if model.isCompact {
                Color.clear.frame(height: 4)
            } else {
                Toolbar(model: model, controller: controller, metrics: metrics)
                    .padding(.horizontal, metrics.padding)
                    .padding(.bottom, 6)
                AgendaView(model: model, controller: controller, metrics: metrics)
            }
        }
        .frame(width: metrics.panelWidth(weeks: preferences.bool(kShowWeeks)))
        .fixedSize()
        .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
        .clipShape(.rect(cornerRadius: 24, style: .continuous))
    }
}

#if !APP_STORE
/// Says that there's a new version. Clicking it shows what's new.
private struct UpdateButton: View {
    let version: String
    let metrics: Metrics
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(String(format: L("Update to %@"), version), systemImage: "arrow.down.circle.fill")
                .font(.system(size: metrics.fontSize, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(Color.accentColor, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .tracksKeyboardFocus()
    }
}
#endif

// MARK: - Header

private struct MonthHeader: View {
    let model: CalendarModel
    let controller: PanelController
    let metrics: Metrics

    var body: some View {
        HStack(spacing: 2) {
            Text(model.dateInfo ?? model.monthTitle)
                .font(.system(size: metrics.titleSize, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.leading, 6)
                .onTapGesture { controller.showGoToDate() }
                .help("\(L("Go to Date…"))  ⇧⌘T")
                .accessibilityAddTraits(.isHeader)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { controller.titleAnchor = $0 }
            Spacer(minLength: 4)
            GlyphButton("chevron.left", L("Previous Month"), "←", metrics) { model.showMonth(offset: -1) }
            GlyphButton("circle.fill", L("Today"), L("Space"), metrics, scale: 0.55) { model.showToday() }
            GlyphButton("chevron.right", L("Next Month"), "→", metrics) { model.showMonth(offset: 1) }
        }
    }
}

/// Which button has the keyboard focus, when the user navigates with Tab.
@MainActor
enum KeyboardFocus {
    fileprivate static var button: UUID?
    static var isOnButton: Bool { button != nil }
}

private struct TrackKeyboardFocus: ViewModifier {
    @State private var id = UUID()
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .onChange(of: isFocused) { update(isFocused) }
            .onDisappear { update(false) }
    }

    private func update(_ focused: Bool) {
        if focused {
            KeyboardFocus.button = id
        } else if KeyboardFocus.button == id {
            KeyboardFocus.button = nil
        }
    }
}

extension View {
    func tracksKeyboardFocus() -> some View { modifier(TrackKeyboardFocus()) }
}

/// A borderless button with a symbol that gets a round background on hover.
struct GlyphButton: View {
    let symbol: String
    let title: String
    let shortcut: String
    let metrics: Metrics
    var scale: CGFloat = 1
    var isOn = false
    let action: () -> Void
    @State private var isHovered = false

    init(_ symbol: String, _ title: String, _ shortcut: String, _ metrics: Metrics, scale: CGFloat = 1, isOn: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol
        self.title = title
        self.shortcut = shortcut
        self.metrics = metrics
        self.scale = scale
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            GlyphLabel(symbol: symbol, metrics: metrics, scale: scale, isOn: isOn, isHovered: isHovered)
        }
        .buttonStyle(.plain)
        .tracksKeyboardFocus()
        .onHover { isHovered = $0 }
        .help(shortcut.isEmpty ? title : "\(title)  \(shortcut)")
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct GlyphLabel: View {
    let symbol: String
    let metrics: Metrics
    var scale: CGFloat = 1
    var isOn = false
    var isHovered = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: metrics.fontSize * scale, weight: .semibold))
            .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(isHovered ? .primary : .secondary))
            .frame(width: metrics.fontSize + 13, height: metrics.fontSize + 13)
            .background {
                if isOn {
                    Circle().fill(Color.accentColor)
                } else {
                    Circle().fill(.primary.opacity(isHovered ? 0.1 : 0))
                }
            }
            .contentShape(.circle)
    }
}

// MARK: - Buttons

private struct Toolbar: View {
    let model: CalendarModel
    let controller: PanelController
    let metrics: Metrics
    @State private var preferences = Preferences.shared
    @State private var isMenuHovered = false

    var body: some View {
        HStack(spacing: 4) {
            GlyphButton("plus", L("New Event"), "⌘N", metrics) { controller.newEvent() }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { controller.newEventAnchor = $0 }
            Spacer()
            let isPinned = preferences.bool(kPinItsycal)
            GlyphButton(isPinned ? "pin.fill" : "pin", isPinned ? L("Unpin Petit Cal") : L("Pin Petit Cal"), "P", metrics, isOn: isPinned) {
                preferences.toggle(kPinItsycal)
            }
            GlyphButton("calendar", L("Open Calendar"), "⌘O", metrics) { controller.openCalendar() }
            Menu {
                Button(L("About Petit Cal")) { controller.onSettings(.about) }
                Divider()
                Button(L("Go to Date…")) { controller.showGoToDate() }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                Divider()
                Button(L("Settings…")) { controller.onSettings(nil) }
                    .keyboardShortcut(",")
                Button(L("Date & Time…")) { Links.openDateAndTimeSettings() }
                Divider()
                Button(L("Help…")) { Links.openHelp() }
                Divider()
                Button(L("Quit Petit Cal")) { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            } label: {
                GlyphLabel(symbol: "ellipsis", metrics: metrics, isHovered: isMenuHovered)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .tracksKeyboardFocus()
            .onHover { isMenuHovered = $0 }
            .help(L("Options"))
            .accessibilityLabel(L("Options"))
        }
    }
}

/// A bar under the month. Dragging it shows more or fewer weeks.
private struct RowsHandle: View {
    let model: CalendarModel
    let metrics: Metrics
    @State private var isHovered = false
    @State private var start: (rows: Int, y: CGFloat)?

    var body: some View {
        Capsule()
            .fill(.primary.opacity(isHovered || start != nil ? 0.35 : 0.1))
            .frame(width: 32, height: 3)
            .frame(maxWidth: .infinity)
            .frame(height: 14)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
            .pointerStyle(.rowResize)
            .gesture(DragGesture(minimumDistance: 1).onChanged { _ in
                // The pointer's location on the screen doesn't change when
                // the panel resizes.
                let y = NSEvent.mouseLocation.y
                let start = start ?? (model.rows, y)
                self.start = start
                model.setRows(start.rows + Int(((start.y - y) / metrics.cellHeight).rounded()))
            }.onEnded { _ in start = nil })
            .accessibilityHidden(true)
    }
}

// MARK: - Go to date

struct GoToDateView: View {
    @State var date: Date
    let onGo: (Date) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(L("Go to date")).fontWeight(.semibold)
            DatePicker("", selection: $date, displayedComponents: .date)
                .datePickerStyle(.field)
                .labelsHidden()
            Button { onGo(date) } label: { Image(systemName: "arrow.right") }
                .keyboardShortcut(.defaultAction)
                .accessibilityLabel(L("Go to date"))
        }
        .padding(12)
        .fixedSize()
    }
}
