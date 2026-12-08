// Overlays drawn over the camera on the Mimic screen: edge glow, target ring,
// instruction pill, shot strip, record button.
// Owner: P4. Task cards: Docs/tasks/P4-03.md, P4-05.md
// Figma: AR sequence 54:387, 169:1376 … 169:1636, countdown 169:1711.

import SwiftUI

/// Sizes read from the AR frames that DS does not have yet.
/// TOKEN-REQUEST for P1: move these into DS.Size / DS.Radius.
enum CaptureLayout {
    static let ring: CGFloat = 116            // target and current rings
    static let ringOffsetLimit: CGFloat = 70  // how far the current ring drifts from the target
    static let levelLine = CGSize(width: 44, height: 2)
    static let glowDepth: CGFloat = 130       // how far an edge glow reaches into the screen
    static let lockBorder: CGFloat = 7
    static let screenCorner: CGFloat = 52
    static let bottomWarmth: CGFloat = 220
    static let pillHeight: CGFloat = 28
    static let stripThumb = CGSize(width: 34, height: 28)
    static let stripRadius: CGFloat = 6
    static let closeButton: CGFloat = 30
    static let recordOuter: CGFloat = 66
    static let recordInner: CGFloat = 54
    static let recordStop: CGFloat = 22
    static let insetSize = CGSize(width: 46, height: 62)
    /// "3" on the countdown (169:1711): Sora Bold, the display face at countdown size.
    static let countdownFont = Font.custom("Sora-Bold", size: 120, relativeTo: .largeTitle)
}

// MARK: - Edge glow

/// Directional Signal glow on the edge to move toward; a full border once locked
/// (169:1480). A soft warmth stays at the bottom behind the controls in every frame.
struct EdgeGlow: View {
    var edge: GlowEdge?
    var strength: Double
    var isLocked: Bool

    var body: some View {
        ZStack {
            LinearGradient(colors: [DS.Palette.signal.opacity(0.35), DS.Palette.signal.opacity(0)],
                           startPoint: .bottom, endPoint: .top)
                .frame(height: CaptureLayout.bottomWarmth)
                .frame(maxHeight: .infinity, alignment: .bottom)

            if isLocked {
                RoundedRectangle(cornerRadius: CaptureLayout.screenCorner)
                    .strokeBorder(DS.Palette.signal, lineWidth: CaptureLayout.lockBorder)
                    .blur(radius: 5)
                    .transition(.opacity)
            } else if let edge {
                glow(edge)
                    .opacity(strength)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.smooth(duration: 0.35), value: isLocked)
        .animation(.smooth(duration: 0.35), value: edge)
    }

    @ViewBuilder
    private func glow(_ edge: GlowEdge) -> some View {
        let colors = [DS.Palette.signal.opacity(0.85), DS.Palette.signal.opacity(0)]
        switch edge {
        case .top:
            LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
                .frame(height: CaptureLayout.glowDepth)
                .frame(maxHeight: .infinity, alignment: .top)
        case .bottom:
            LinearGradient(colors: colors, startPoint: .bottom, endPoint: .top)
                .frame(height: CaptureLayout.glowDepth)
                .frame(maxHeight: .infinity, alignment: .bottom)
        case .leading:
            LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
                .frame(width: CaptureLayout.glowDepth)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .trailing:
            LinearGradient(colors: colors, startPoint: .trailing, endPoint: .leading)
                .frame(width: CaptureLayout.glowDepth)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

// MARK: - Target ring

/// Dashed ring = where the subject should sit; solid ring = where it is now,
/// pushed off by the height and tilt error. Locked: one Signal ring with a dot.
struct TargetRing: View {
    var guidance: Guidance?
    var isLocked: Bool

    var body: some View {
        ZStack {
            if !isLocked {
                Circle()
                    .stroke(DS.Palette.paper, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                    .frame(width: CaptureLayout.ring, height: CaptureLayout.ring)
            }
            Circle()
                .stroke(isLocked ? DS.Palette.signal : DS.Palette.paper, lineWidth: isLocked ? 4 : 2.5)
                .frame(width: CaptureLayout.ring, height: CaptureLayout.ring)
                .overlay {
                    if isLocked {
                        Circle().fill(DS.Palette.paper).frame(width: 6, height: 6)
                    } else {
                        Capsule().fill(DS.Palette.paper)
                            .frame(width: CaptureLayout.levelLine.width, height: CaptureLayout.levelLine.height)
                    }
                }
                .offset(offset)
        }
        .animation(.smooth(duration: 0.2), value: offset)
        .animation(.smooth(duration: 0.35), value: isLocked)
    }

    private var offset: CGSize {
        guard let guidance, !isLocked else { return .zero }
        let limit = CaptureLayout.ringOffsetLimit
        // Phone too low (raise needed) shows the current ring below the target, so the
        // user moves the phone to bring the two together.
        let y = guidance.heightDelta * 600 + guidance.tiltDelta * 4
        let x = guidance.lateralDelta * 600
        return CGSize(width: min(limit, max(-limit, x)), height: min(limit, max(-limit, y)))
    }
}

// MARK: - Pill

struct InstructionPill: View {
    enum Style {
        case dark, signal
    }

    var text: String
    var arrow: GuidanceState.Arrow? = nil
    var systemImage: String? = nil
    var style: Style = .dark

    var body: some View {
        HStack(spacing: DS.Spacing.xsPlus) {
            if let symbol = systemImage ?? arrow.map(Self.symbol) {
                Image(systemName: symbol).font(.system(size: 11, weight: .bold))
            }
            Text(text).font(DS.Typography.label)
        }
        .foregroundStyle(DS.Palette.paper)
        .padding(.horizontal, DS.Spacing.sm)
        .frame(height: CaptureLayout.pillHeight)
        .background(style == .dark ? DS.Palette.scrim : DS.Palette.signal, in: Capsule())
        .animation(.smooth(duration: 0.2), value: text)
    }

    static func symbol(_ arrow: GuidanceState.Arrow) -> String {
        switch arrow {
        case .up: "arrow.up"
        case .down: "arrow.down"
        case .left: "arrow.left"
        case .right: "arrow.right"
        }
    }
}

// MARK: - Shot strip

/// Every shot of the project; filmed shots carry a check, the current one a white border.
struct ShotStrip: View {
    let shots: [Shot]
    let currentID: UUID?
    let filmedIDs: Set<UUID>
    var onSelect: (UUID) -> Void

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            ForEach(shots) { shot in
                Button { onSelect(shot.id) } label: {
                    ShotThumbnail(path: shot.thumbnailPath)
                        .frame(width: CaptureLayout.stripThumb.width, height: CaptureLayout.stripThumb.height)
                        .clipShape(RoundedRectangle(cornerRadius: CaptureLayout.stripRadius))
                        .overlay(alignment: .bottomTrailing) {
                            if filmedIDs.contains(shot.id) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(DS.Palette.paper)
                                    .padding(2)
                            }
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: CaptureLayout.stripRadius)
                                .strokeBorder(DS.Palette.paper, lineWidth: shot.id == currentID ? 2 : 0)
                        }
                        .opacity(shot.id == currentID || filmedIDs.contains(shot.id) ? 1 : 0.6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Shot \(shot.index)")
            }
        }
    }
}

// MARK: - Record button

struct RecordButton: View {
    var isRecording: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(DS.Palette.paper, lineWidth: 4)
                    .frame(width: CaptureLayout.recordOuter, height: CaptureLayout.recordOuter)
                if isRecording {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(DS.Palette.signal)
                        .frame(width: CaptureLayout.recordStop, height: CaptureLayout.recordStop)
                } else {
                    Circle()
                        .fill(DS.Palette.signal)
                        .frame(width: CaptureLayout.recordInner, height: CaptureLayout.recordInner)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRecording ? "Recording" : "Record")
    }
}

#Preview("Overlays") {
    ZStack {
        DS.Palette.night.ignoresSafeArea()
        EdgeGlow(edge: .top, strength: 0.8, isLocked: false)
        VStack(spacing: 24) {
            InstructionPill(text: "Raise 12 cm", arrow: .up)
            InstructionPill(text: "Locked", systemImage: "checkmark", style: .signal)
            TargetRing(guidance: Guidance(heightDelta: 0.06, tiltDelta: 2, lateralDelta: 0, match: 0.6), isLocked: false)
            RecordButton(isRecording: false) {}
        }
    }
}
