// The two sheets on the Edit screen: AI enhance (74:1254) and Exported (74:1176).
// Owner: P5. Task card: Docs/tasks/P5-06.md

import SwiftUI

struct EnhanceSheet: View {
    @Binding var options: EnhanceOptions
    /// False when there is no original video to match against.
    let canMatch: Bool
    let onClose: () -> Void
    let onApply: () -> Void

    var body: some View {
        VStack(spacing: DS.Spacing.m) {
            SheetHeader(title: "AI enhance", onClose: onClose)
            VStack(spacing: DS.Spacing.sm) {
                row(icon: "icon-image", title: "Match color", detail: "Grade like the original",
                    isOn: $options.matchColor, enabled: canMatch)
                // DESIGN-GAP: stabilizing is not built for the demo; the row is shown off and disabled.
                row(icon: "icon-tripod", title: "Stabilize", detail: "Smooth out handheld shake",
                    isOn: .constant(false), enabled: false)
                row(icon: "icon-sun", title: "Balance light", detail: "Even exposure across takes",
                    isOn: $options.balanceLight, enabled: canMatch)
                // The edit always cuts takes to the original's timing (P5-05), so this is on and fixed.
                row(icon: "icon-timer", title: "Match pacing", detail: "Trim takes to the original timing",
                    isOn: .constant(true), enabled: false)
            }
            Button("Apply", action: onApply)
                .buttonStyle(MimicamButtonStyle(kind: .primary))
        }
    }

    private func row(icon: String, title: String, detail: String, isOn: Binding<Bool>, enabled: Bool) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: DS.Spacing.row) {
                Image(icon)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: DS.Size.iconNav, height: DS.Size.iconNav)
                    .foregroundStyle(DS.Palette.ink)
                    .frame(width: Layout.iconBox, height: Layout.iconBox)
                    .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.segment, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(DS.Typography.rowTitle).foregroundStyle(DS.Palette.ink)
                    Text(detail).font(DS.Typography.detail).foregroundStyle(DS.Palette.mute)
                }
            }
        }
        .toggleStyle(.mimicam)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }

    // TOKEN-REQUEST (P1): read from 74:1254.
    private enum Layout { static let iconBox: CGFloat = 44 }
}

struct ExportedSheet: View {
    let url: URL
    let duration: Double
    /// "1080p": the edit's short side.
    let resolution: String
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: DS.Spacing.m) {
            Image("icon-check")
                .renderingMode(.template)
                .resizable()
                .frame(width: Layout.checkIcon, height: Layout.checkIcon)
                .foregroundStyle(DS.Palette.paper)
                .frame(width: Layout.checkCircle, height: Layout.checkCircle)
                .background(DS.Palette.signal, in: Circle())
                .accessibilityHidden(true)
            VStack(spacing: DS.Spacing.s) {
                Text("Saved to Photos")
                    .font(DS.Typography.title)
                    .tracking(DS.Tracking.sora * 22)
                    .foregroundStyle(DS.Palette.ink)
                Text("\(AutoEditView.clock(duration)) · \(resolution)")
                    .font(DS.Typography.subtitle)
                    .foregroundStyle(DS.Palette.mute)
            }
            HStack {
                // DESIGN-GAP: no server for a link or a post; shown disabled.
                action(icon: "icon-link", title: "Copy link")
                Spacer()
                action(icon: "icon-video", title: "Post")
                Spacer()
                // Already saved by Export.
                action(icon: "icon-download", title: "Save")
                Spacer()
                ShareLink(item: url) { label(icon: "icon-more", title: "More") }
                    .buttonStyle(.plain)
            }
            Button("Done", action: onDone)
                .buttonStyle(MimicamButtonStyle(kind: .primary))
        }
        .padding(.top, DS.Spacing.s)
    }

    private func action(icon: String, title: String) -> some View {
        Button {} label: { label(icon: icon, title: title) }
            .buttonStyle(.plain)
            .disabled(true)
    }

    private func label(icon: String, title: String) -> some View {
        VStack(spacing: DS.Spacing.s) {
            Image(icon)
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.icon, height: DS.Size.icon)
                .foregroundStyle(DS.Palette.ink)
                .frame(width: Layout.actionCircle, height: Layout.actionCircle)
                .background(DS.Palette.mist, in: Circle())
            Text(title).font(DS.Typography.micro).foregroundStyle(DS.Palette.graphite)
        }
    }

    // TOKEN-REQUEST (P1): read from 74:1176.
    private enum Layout {
        static let checkCircle: CGFloat = 64
        static let checkIcon: CGFloat = 28
        static let actionCircle: CGFloat = 56
    }
}
