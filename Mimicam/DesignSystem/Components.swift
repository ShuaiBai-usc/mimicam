// Starter components. Owner: P1 (P1-02 completes the set from the Figma
// "Design system" page: Button, Chip, Checklist row, Toggle, Gear tile, sheets).

import SwiftUI

/// Figma component "Button": type = Primary / Secondary / Signal / Disabled.
struct MimicamButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, signal }
    var kind: Kind = .primary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DS.Typography.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: DS.Size.buttonHeight)
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
            .overlay {
                if kind == .secondary {
                    Capsule().stroke(DS.Palette.line, lineWidth: 1)
                }
            }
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
        case .secondary: return DS.Palette.paper
        case .signal: return DS.Palette.signal
        }
    }
}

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

#Preview("Buttons") {
    VStack(spacing: 12) {
        Button("Plan shot 3") {}.buttonStyle(MimicamButtonStyle(kind: .primary))
        Button("Shoot later") {}.buttonStyle(MimicamButtonStyle(kind: .secondary))
        Button("Start shooting") {}.buttonStyle(MimicamButtonStyle(kind: .signal))
        Button("Disabled") {}.buttonStyle(MimicamButtonStyle()).disabled(true)
    }
    .padding(DS.Spacing.screen)
}
