// Owner: P3. Task cards: Docs/tasks/P3-02.md, P3-03.md, P3-05.md, P3-06.md
// Pieces of the plan screen. Figma: Scene (53:302), Lights (53:447), Move (53:585),
// Ready (53:883), Item selected (53:722), Item removed (95:1319), Move playing (74:1527).

import SwiftUI

// MARK: - Sizes read from Figma that DS has no token for yet
// TODO(P3-03): ask P1 to add these to DS.Size; listed in the PR.

enum PlanLayout {
    /// 3D plan card, 345 x 220 in 53:302.
    static let cardHeight: CGFloat = 220
    /// Reference frame inset in the card's bottom-right corner, 52 x 92.
    static let referenceInset = CGSize(width: 52, height: 92)
    /// Shot switcher thumbnails, 62 x 52.
    static let switcherHeight: CGFloat = 52
    /// Play / pause button on the Move tab.
    static let playButton: CGFloat = 52
    /// Scrubber knob on the Move tab.
    static let knob: CGFloat = 18
    /// Keep / Remove sheet in 53:722.
    static let removeSheetHeight: CGFloat = 200
    /// Gear check sheet in 53:120, home indicator included.
    static let gearSheetHeight: CGFloat = 647
}

// MARK: - Labels

/// Plain functions rather than extensions, so the contract types stay untouched.
enum PlanFormat {
    static func role(_ role: LightRole) -> String {
        switch role {
        case .key: "Key"
        case .fill: "Fill"
        case .rim: "Rim"
        case .practical: "Practical"
        case .window: "Window"
        }
    }

    /// "Key · Softbox". Outdoors the key light is the sun.
    // DESIGN-GAP: "Sun" has no Figma frame; it follows the Lights row pattern.
    static func lightTitle(_ light: LightSpec, outdoors: Bool) -> String {
        let gear = outdoors && light.role == .key ? "Sun" : GearDisplay.title(light.gear)
        return "\(role(light.role)) · \(gear)"
    }

    /// "0.4 m · 3.0 s", or just the duration for a static shot.
    static func moveDetail(_ move: CameraMove) -> String {
        let seconds = String(format: "%.1f s", move.duration)
        guard move.type != .staticShot, move.distance > 0 else { return seconds }
        return String(format: "%.1f m · ", move.distance) + seconds
    }

    /// P3-04: without a slider, a camera move is done by hand, so ask for it slowly.
    /// "No slider · lower the arm slowly" in 53:585.
    static func handheldHint(_ plan: ShotPlan, gear: [GearKind]) -> String? {
        guard plan.move.type != .staticShot, !gear.contains(.slider) else { return nil }
        let overhead = plan.camera.tiltDeg < -60
        let action: String
        switch plan.move.type {
        case .pushIn: action = overhead ? "lower the arm slowly" : "move in slowly"
        case .pullOut: action = overhead ? "raise the arm slowly" : "move back slowly"
        case .pan: action = "turn slowly"
        case .orbit: action = "walk around slowly"
        case .tilt: action = "tilt slowly"
        case .staticShot: return nil
        }
        return "No slider · \(action)"
    }
}

// MARK: - View presets in the card (P3-02)

/// The Top / Front / Side / Free pill at the card's top-left: dark track, white
/// selected segment. DS's SegmentedControl is the light version, so this one is local.
struct PlanViewPicker: View {
    @Binding var selection: PlanViewPreset
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PlanViewPreset.allCases, id: \.self) { preset in
                let selected = preset == selection
                Button {
                    selection = preset
                } label: {
                    Text(preset.title)
                        .font(selected ? DS.Typography.meta : DS.Typography.micro)
                        .foregroundStyle(selected ? DS.Palette.ink : DS.Palette.paperMuted)
                        .padding(.horizontal, DS.Spacing.sPlus)
                        .padding(.vertical, DS.Spacing.xsPlus)
                        .background {
                            if selected {
                                Capsule().fill(DS.Palette.paper)
                                    .matchedGeometryEffect(id: "view", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(DS.Spacing.xs)
        .background(DS.Palette.scrim, in: Capsule())
        .animation(.smooth(duration: 0.35), value: selection)
    }
}

// MARK: - Shot switcher

/// Thumbnails of the project's shots; the current one has a Signal border.
/// The line under them shows how many shots are filmed.
struct ShotSwitcher: View {
    let project: Project
    let currentID: UUID
    let onSelect: (UUID) -> Void

    var body: some View {
        VStack(spacing: DS.Spacing.s) {
            HStack(spacing: DS.Spacing.s) {
                ForEach(project.analysis.shots) { shot in
                    Button { onSelect(shot.id) } label: {
                        ShotThumbnail(path: shot.thumbnailPath)
                            .frame(maxWidth: .infinity)
                            .frame(height: PlanLayout.switcherHeight)
                            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb))
                            .overlay {
                                if shot.id == currentID {
                                    RoundedRectangle(cornerRadius: DS.Radius.thumb)
                                        .strokeBorder(DS.Palette.signal, lineWidth: DS.Size.tileBorder)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Shot \(shot.index)")
                    .accessibilityAddTraits(shot.id == currentID ? .isSelected : [])
                }
            }
            GeometryReader { geo in
                let total = max(project.analysis.shots.count, 1)
                let filmed = LibraryFormat.filmedCount(project)
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.Palette.line)
                    Capsule().fill(DS.Palette.signal)
                        .frame(width: geo.size.width * CGFloat(filmed) / CGFloat(total))
                }
            }
            .frame(height: DS.Size.progressHeight)
        }
    }
}

// MARK: - Move tab (P3-06)

struct MovePanel: View {
    let plan: ShotPlan
    let gear: [GearKind]
    @Binding var progress: Double
    @Binding var isPlaying: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.home) {
            HStack(spacing: DS.Spacing.m) {
                Button { isPlaying.toggle() } label: {
                    Image(isPlaying ? "icon-pause" : "icon-play")
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: DS.Size.icon, height: DS.Size.icon)
                        .foregroundStyle(DS.Palette.paper)
                        .frame(width: PlanLayout.playButton, height: PlanLayout.playButton)
                        .background(DS.Palette.ink, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")

                VStack(alignment: .leading, spacing: DS.Spacing.xs / 2) {
                    Text(LibraryFormat.move(plan.move.type))
                        .font(DS.Typography.hero)
                        .tracking(DS.Tracking.sora * 24)
                        .foregroundStyle(DS.Palette.ink)
                    Text(PlanFormat.moveDetail(plan.move))
                        .font(DS.Typography.label)
                        .foregroundStyle(DS.Palette.mute)
                }
            }

            Scrubber(progress: $progress, isPlaying: $isPlaying)

            if let hint = PlanFormat.handheldHint(plan, gear: gear) {
                HStack(spacing: DS.Spacing.sm) {
                    Image("icon-tripod")
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: DS.Size.iconLink, height: DS.Size.iconLink)
                        .foregroundStyle(DS.Palette.signal)
                    Text(hint)
                        .font(DS.Typography.rowTitle)
                        .foregroundStyle(DS.Palette.ink)
                    Spacer(minLength: 0)
                }
                .padding(DS.Spacing.row)
                .background(DS.Palette.signalSoft, in: RoundedRectangle(cornerRadius: DS.Radius.suggestion))
            }
        }
    }
}

/// Signal-filled track with a white knob. Dragging pauses playback.
private struct Scrubber: View {
    @Binding var progress: Double
    @Binding var isPlaying: Bool

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let x = width * CGFloat(progress)
            ZStack(alignment: .leading) {
                Capsule().fill(DS.Palette.line).frame(height: DS.Size.progressHeight)
                Capsule().fill(DS.Palette.signal).frame(width: x, height: DS.Size.progressHeight)
                Circle()
                    .fill(DS.Palette.paper)
                    .overlay(Circle().strokeBorder(DS.Palette.ink, lineWidth: DS.Size.fieldBorder))
                    .frame(width: PlanLayout.knob, height: PlanLayout.knob)
                    .offset(x: min(max(x - PlanLayout.knob / 2, 0), width - PlanLayout.knob))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                isPlaying = false
                progress = min(max(Double(value.location.x / max(width, 1)), 0), 1)
            })
        }
        .frame(height: DS.Size.iconButton)
        .accessibilityElement()
        .accessibilityLabel("Move position")
        .accessibilityValue("\(Int(progress * 100)) percent")
        .accessibilityAdjustableAction { direction in
            isPlaying = false
            progress = min(max(progress + (direction == .increment ? 0.1 : -0.1), 0), 1)
        }
    }
}

// MARK: - Ready banner (53:883)

struct ReadyBanner: View {
    let done: Int
    let total: Int

    var body: some View {
        HStack(spacing: DS.Spacing.sm) {
            Image("icon-check")
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.iconSmall, height: DS.Size.iconSmall)
                .foregroundStyle(DS.Palette.signal)
            Text("All set · \(done) of \(total)")
                .font(DS.Typography.cardTitle)
                .foregroundStyle(DS.Palette.ink)
            Spacer(minLength: 0)
        }
        .padding(DS.Spacing.row)
        .background(DS.Palette.signalSoft, in: RoundedRectangle(cornerRadius: DS.Radius.suggestion))
    }
}

// MARK: - Keep / Remove (P3-05, 53:722)

struct RemoveSubjectSheet: View {
    let label: String
    let onKeep: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            HStack(spacing: DS.Spacing.s) {
                Circle().fill(DS.Palette.signal).frame(width: DS.Size.activeDot * 2, height: DS.Size.activeDot * 2)
                Text(label)
                    .font(DS.Typography.section)
                    .tracking(DS.Tracking.section)
                    .foregroundStyle(DS.Palette.ink)
            }
            Text("Not in your shoot? Remove it and the plan adapts.")
                .font(DS.Typography.subtitle)
                .foregroundStyle(DS.Palette.mute)
            HStack(spacing: DS.Spacing.sm) {
                Button("Keep", action: onKeep).buttonStyle(MimicamButtonStyle(kind: .secondary))
                Button("Remove", action: onRemove).buttonStyle(MimicamButtonStyle(kind: .signal))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Person 2 removed · Undo" toast above Start shooting (95:1319).
struct UndoToast: View {
    let text: String
    let onUndo: () -> Void

    var body: some View {
        HStack {
            Text(text)
                .font(DS.Typography.rowTitle)
                .foregroundStyle(DS.Palette.paper)
            Spacer()
            Button("Undo", action: onUndo)
                .font(DS.Typography.button)
                .foregroundStyle(DS.Palette.signal)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, DS.Spacing.m)
        .padding(.vertical, DS.Spacing.row)
        .background(DS.Palette.night, in: RoundedRectangle(cornerRadius: DS.Radius.suggestion))
    }
}

#Preview("Move panel") {
    @Previewable @State var progress = 0.4
    @Previewable @State var playing = false
    MovePanel(plan: PlanPreviewData.pushIn, gear: [.tripod], progress: $progress, isPlaying: $playing)
        .padding(DS.Spacing.screen)
}

enum PlanPreviewData {
    /// The candle's first shot with a 40 cm push-in, so the Move tab has something to play.
    static var pushIn: ShotPlan {
        var plan = MockData.analysis.shots[0].plan
        var end = plan.camera
        end.position.y -= 0.4
        plan.move = CameraMove(type: .pushIn, distance: 0.4, duration: 3, end: end)
        return plan
    }

    /// The candle's first shot lit by the scanned window instead of the softbox.
    static var windowKey: ShotPlan {
        var plan = MockData.analysis.shots[0].plan
        plan.lights[0].gear = .window
        plan.lights[0].position = Vec3(x: -1.2, y: 0.65, z: 0.1)
        plan.lights[0].note = "No softbox today: use the window as this light."
        return plan
    }
}

#Preview("Banners") {
    VStack(spacing: DS.Spacing.m) {
        ReadyBanner(done: 6, total: 6)
        UndoToast(text: "Person 2 removed") {}
        RemoveSubjectSheet(label: "Person 2", onKeep: {}, onRemove: {})
    }
    .padding(DS.Spacing.screen)
}
