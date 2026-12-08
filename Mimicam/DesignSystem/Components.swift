// Shared components. Owner: P1 (P1-02). Built from the Figma "Design system" page
// and checked against the v4 frames; where they differ, v4 wins (see Docs/design-map.md).
// Feature screens use these instead of drawing their own buttons, chips or sheets.

import SwiftUI

// MARK: - Button (51:295)

/// Figma component "Button": type = Primary / Secondary / Signal / Disabled.
/// 54 pt high, fully rounded, Inter SemiBold 16. Disabled is `.disabled(true)`.
struct MimicamButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, signal }
    var kind: Kind = .primary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DS.Typography.button)
            .frame(maxWidth: .infinity, minHeight: DS.Size.buttonHeight)
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
    }

    private var foreground: Color {
        guard isEnabled else { return DS.Palette.mute }
        return kind == .secondary ? DS.Palette.ink : DS.Palette.paper
    }

    private var background: Color {
        guard isEnabled else { return DS.Palette.mist }
        switch kind {
        case .primary: return DS.Palette.ink
        case .secondary: return DS.Palette.mist
        case .signal: return DS.Palette.signal
        }
    }
}

// MARK: - Icon button

/// Round Mist button holding one icon from the asset catalog.
/// `.sheet` is the 34 pt close button in sheet headers, `.nav` the 40 pt back / more / share button.
struct IconButton: View {
    enum Size { case sheet, nav }
    let icon: String
    let label: String
    var size: Size = .nav
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(icon)
                .renderingMode(.template)
                .resizable()
                .frame(width: iconSide, height: iconSide)
                .foregroundStyle(DS.Palette.ink)
                .frame(width: side, height: side)
                .background(DS.Palette.mist, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var side: CGFloat { size == .sheet ? DS.Size.iconButton : DS.Size.navButton }
    private var iconSide: CGFloat { size == .sheet ? DS.Size.iconSmall : DS.Size.iconNav }
}

// MARK: - Chip (51:300)

/// Filter and option chip. On: Ink with white text. Off: Mist with Graphite text.
struct Chip: View {
    let label: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(DS.Typography.chip)
                .foregroundStyle(isOn ? DS.Palette.paper : DS.Palette.graphite)
                .padding(.horizontal, DS.Spacing.row)
                .frame(height: DS.Size.chipHeight)
                .background(isOn ? DS.Palette.ink : DS.Palette.mist, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Toggle (102:1090)

/// 46 x 28 switch: Signal track when on, Track gray when off, white knob.
/// Use it as `Toggle("Label", isOn: $on).toggleStyle(.mimicam)`.
struct MimicamToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 0)
            Capsule()
                .fill(configuration.isOn ? DS.Palette.signal : DS.Palette.track)
                .frame(width: Self.width, height: Self.height)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(DS.Palette.paper)
                        .shadow(color: DS.Shadow.segment.color, radius: DS.Shadow.segment.radius, y: DS.Shadow.segment.y)
                        .padding(Self.inset)
                }
                .onTapGesture {
                    withAnimation(.smooth(duration: 0.35)) { configuration.isOn.toggle() }
                }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAction { configuration.isOn.toggle() }
    }

    // Read from the Toggle component: 46 x 28 track, 24 knob.
    private static let width: CGFloat = 46
    private static let height: CGFloat = 28
    private static let inset: CGFloat = 2
}

extension ToggleStyle where Self == MimicamToggleStyle {
    static var mimicam: MimicamToggleStyle { MimicamToggleStyle() }
}

// MARK: - Segmented control

/// Mist track with a white selected segment, as in "By project / By shot" on My shots.
struct SegmentedControl<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String)]
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            ForEach(options, id: \.value) { option in
                let selected = option.value == selection
                Button {
                    withAnimation(.smooth(duration: 0.35)) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(selected ? DS.Typography.segment : DS.Typography.segmentOff)
                        .foregroundStyle(selected ? DS.Palette.ink : DS.Palette.mute)
                        .frame(maxWidth: .infinity, minHeight: DS.Size.segmentHeight)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: DS.Radius.segment)
                                    .fill(DS.Palette.paper)
                                    .shadow(color: DS.Shadow.segment.color, radius: DS.Shadow.segment.radius, y: DS.Shadow.segment.y)
                                    .matchedGeometryEffect(id: "selected", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(DS.Spacing.xs)
        .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.field))
    }
}

// MARK: - Checklist row (51:318)

/// Numbered step with a check on the right. Todo: Signal number, open check.
/// Done: Mist number, struck-through Mute title, filled Ink check.
struct ChecklistRow: View {
    let number: Int
    let title: String
    var detail: String? = nil
    let isDone: Bool
    var onToggle: () -> Void = {}

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: DS.Spacing.row) {
                Text("\(number)")
                    .font(DS.Typography.marker)
                    .foregroundStyle(isDone ? DS.Palette.mute : DS.Palette.paper)
                    .frame(width: DS.Size.marker, height: DS.Size.marker)
                    .background(isDone ? DS.Palette.mist : DS.Palette.signal, in: Circle())

                VStack(alignment: .leading, spacing: DS.Spacing.xs / 2) {
                    Text(title)
                        .font(DS.Typography.rowTitle)
                        .strikethrough(isDone)
                        .foregroundStyle(isDone ? DS.Palette.mute : DS.Palette.ink)
                    if let detail {
                        Text(detail)
                            .font(DS.Typography.detail)
                            .foregroundStyle(DS.Palette.mute)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                check
            }
            .padding(.vertical, DS.Spacing.sm)
            .overlay(alignment: .bottom) {
                Rectangle().fill(DS.Palette.line).frame(height: DS.Size.hairline)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isDone ? .isSelected : [])
    }

    @ViewBuilder private var check: some View {
        if isDone {
            Image("icon-check")
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.iconSmall, height: DS.Size.iconSmall)
                .foregroundStyle(DS.Palette.paper)
                .frame(width: DS.Size.marker, height: DS.Size.marker)
                .background(DS.Palette.ink, in: Circle())
        } else {
            Circle()
                .strokeBorder(DS.Palette.line, lineWidth: DS.Size.tileBorder)
                .frame(width: DS.Size.marker, height: DS.Size.marker)
        }
    }
}

// MARK: - Gear tile (177:2989, as used in the v4 My gear sheet 177:3090)

/// 108 x 92 gear tile for "My gear" and Gear check: icon and label top-left.
/// On: white with an Ink border and a Signal check badge. Off: Mist with Mute icon and text.
struct GearTile: View {
    let icon: String
    let label: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: DS.Spacing.sPlus) {
                Image(icon)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: DS.Size.gearIcon, height: DS.Size.gearIcon)
                Text(label)
                    .font(DS.Typography.chip)
                    .lineLimit(1)
            }
            .foregroundStyle(isOn ? DS.Palette.ink : DS.Palette.mute)
            .padding(DS.Spacing.row)
            // Fills its grid column, so a row of tiles spans the screen on every iPhone size.
            .frame(maxWidth: .infinity, minHeight: DS.Size.tileHeight, maxHeight: DS.Size.tileHeight, alignment: .topLeading)
            .background(isOn ? DS.Palette.paper : DS.Palette.mist,
                        in: RoundedRectangle(cornerRadius: DS.Radius.row))
            .overlay {
                if isOn {
                    RoundedRectangle(cornerRadius: DS.Radius.row)
                        .strokeBorder(DS.Palette.ink, lineWidth: DS.Size.fieldBorder)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isOn {
                    Image("icon-check")
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: DS.Size.iconCheckSmall, height: DS.Size.iconCheckSmall)
                        .foregroundStyle(DS.Palette.paper)
                        .frame(width: DS.Size.tileBadge, height: DS.Size.tileBadge)
                        .background(DS.Palette.signal, in: Circle())
                        .padding(DS.Spacing.xsPlus)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Name and icon for each kind of gear, for My gear and Gear check.
/// A plain enum rather than an extension, so the contract type stays untouched.
enum GearDisplay {
    /// The gear a person can own, in the order of the My gear sheet.
    /// Phone only and Window describe the shoot, not owned gear, so they are not listed.
    static let ownable: [GearKind] = [.softbox, .ledPanel, .reflector, .tripod, .gimbal, .lamp, .ringLight, .slider]

    static func title(_ gear: GearKind) -> String {
        switch gear {
        case .softbox: "Softbox"
        case .ledPanel: "LED panel"
        case .reflector: "Reflector"
        case .tripod: "Tripod"
        case .gimbal: "Gimbal"
        case .lamp: "Lamp"
        case .ringLight: "Ring light"
        case .slider: "Slider"
        case .phoneOnly: "Phone only"
        case .window: "Window"
        }
    }

    static func icon(_ gear: GearKind) -> String {
        switch gear {
        case .softbox: "icon-softbox"
        case .ledPanel: "icon-panel"
        case .reflector: "icon-reflector"
        case .tripod: "icon-tripod"
        case .gimbal: "icon-gimbal"
        case .lamp: "icon-lamp"
        case .ringLight: "icon-sun"
        case .slider: "icon-route"
        case .phoneOnly: "icon-phone"
        case .window: "icon-window"
        }
    }
}

// MARK: - Bottom sheet

extension View {
    /// Bottom sheet as in the v4 frames: white, 34 pt top corners, D4D4D8 grabber,
    /// 24 pt side padding. Put a `SheetHeader` first in `content`.
    func mimicamSheet<Content: View>(isPresented: Binding<Bool>, height: CGFloat,
                                     @ViewBuilder content: @escaping () -> Content) -> some View {
        sheet(isPresented: isPresented) {
            SheetContainer(content: content)
                .presentationDetents([.height(height)])
                .presentationCornerRadius(DS.Radius.sheet)
                .presentationDragIndicator(.hidden)
                .presentationBackground(DS.Palette.paper)
        }
    }
}

/// Grabber plus padded content. Used by `mimicamSheet`; use it directly when a
/// screen presents its sheet in another way.
struct SheetContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: DS.Spacing.m) {
            Capsule()
                .fill(DS.Palette.grabber)
                .frame(width: DS.Size.grabber.width, height: DS.Size.grabber.height)
            content()
        }
        .padding(.top, DS.Spacing.sPlus)
        .padding(.horizontal, DS.Spacing.screen)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Sheet title (Sora Bold 22) with the 34 pt close button.
struct SheetHeader: View {
    let title: String
    let onClose: () -> Void

    var body: some View {
        HStack {
            Text(title)
                .font(DS.Typography.title)
                .tracking(DS.Tracking.sora * 22)
                .foregroundStyle(DS.Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            IconButton(icon: "icon-x", label: "Close", size: .sheet, action: onClose)
        }
    }
}

// MARK: - Placeholder

/// Stand-in for a screen that its owner has not built yet. Shows which task
/// card and Figma frame the screen comes from, so nobody guesses.
struct PlaceholderScreen: View {
    let title: String
    let task: String
    let figmaFrame: String

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            Text(title)
                .font(DS.Typography.title)
                .foregroundStyle(DS.Palette.ink)
            Text("\(task) · Figma: \(figmaFrame)")
                .font(DS.Typography.label)
                .foregroundStyle(DS.Palette.mute)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(DS.Spacing.screen)
        .background(DS.Palette.paper)
    }
}

// MARK: - Previews (every variant)

#Preview("Buttons") {
    VStack(spacing: DS.Spacing.sm) {
        Button("Primary") {}.buttonStyle(MimicamButtonStyle(kind: .primary))
        Button("Secondary") {}.buttonStyle(MimicamButtonStyle(kind: .secondary))
        Button("Signal") {}.buttonStyle(MimicamButtonStyle(kind: .signal))
        Button("Disabled") {}.buttonStyle(MimicamButtonStyle()).disabled(true)
    }
    .padding(DS.Spacing.screen)
    .environment(\.services, .mock)
}

#Preview("Icon buttons, chips, toggle") {
    @Previewable @State var on = true
    @Previewable @State var off = false
    VStack(alignment: .leading, spacing: DS.Spacing.m) {
        HStack(spacing: DS.Spacing.s) {
            IconButton(icon: "icon-x", label: "Close", size: .sheet) {}
            IconButton(icon: "icon-back", label: "Back", size: .nav) {}
            IconButton(icon: "icon-more", label: "More", size: .nav) {}
        }
        HStack(spacing: DS.Spacing.s) {
            Chip(label: "Chip", isOn: true) {}
            Chip(label: "Chip", isOn: false) {}
        }
        Toggle("On", isOn: $on).toggleStyle(.mimicam)
        Toggle("Off", isOn: $off).toggleStyle(.mimicam)
    }
    .font(DS.Typography.body)
    .padding(DS.Spacing.screen)
    .environment(\.services, .mock)
}

#Preview("Segmented control") {
    @Previewable @State var mode = 0
    SegmentedControl(selection: $mode, options: [(0, "By project"), (1, "By shot")])
        .padding(DS.Spacing.screen)
        .environment(\.services, .mock)
}

#Preview("Checklist rows, gear tiles") {
    VStack(spacing: DS.Spacing.m) {
        VStack(spacing: 0) {
            ChecklistRow(number: 1, title: "Todo", detail: "Detail", isDone: false)
            ChecklistRow(number: 2, title: "Done", detail: "Detail", isDone: true)
        }
        HStack(spacing: DS.Spacing.s) {
            GearTile(icon: "icon-tripod", label: "Tripod", isOn: true) {}
                .frame(width: DS.Size.tileWidth)
            GearTile(icon: "icon-tripod", label: "Tripod", isOn: false) {}
                .frame(width: DS.Size.tileWidth)
        }
    }
    .padding(DS.Spacing.screen)
    .environment(\.services, .mock)
}

#Preview("Bottom sheet") {
    @Previewable @State var shown = true
    Color.clear
        .mimicamSheet(isPresented: $shown, height: 367) {
            SheetHeader(title: "Sheet title") { shown = false }
        }
        .environment(\.services, .mock)
}
