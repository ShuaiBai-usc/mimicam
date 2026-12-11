// Project more menu: Rename, Share, Export all takes, Delete project.
// Owner: P5. Task card: Docs/tasks/P5-03.md
// Figma: Project more (74:893)

import SwiftUI

struct ProjectMoreSheet: View {
    /// Kept take files, one per filmed shot, for Share.
    let keptTakeURLs: [URL]
    let onRename: () -> Void
    let onDelete: () -> Void
    /// Project · shots only: pick some shots and make them their own project.
    var onChooseShots: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: Layout.rowGap) {
            if let onChooseShots {
                // DESIGN-GAP: not in 74:893. Added so a project can be just the shots the user picks.
                row(icon: "icon-check", title: "New project from shots", action: onChooseShots)
            }
            row(icon: "icon-edit", title: "Rename", action: onRename)
            ShareLink(items: keptTakeURLs) {
                label(icon: "icon-share", title: "Share", isDestructive: false)
            }
            .buttonStyle(.plain)
            // DESIGN-GAP: disabled while no take is kept; Figma shows only the enabled row.
            .disabled(keptTakeURLs.isEmpty)
            // TODO(P5-06): Export all takes saves the kept takes to Photos with the export work.
            row(icon: "icon-download", title: "Export all takes") {}
                .disabled(true)
            row(icon: "icon-x", title: "Delete project", isDestructive: true, action: onDelete)
        }
        .padding(.top, DS.Spacing.sm)
    }

    private func row(icon: String, title: String, isDestructive: Bool = false,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label(icon: icon, title: title, isDestructive: isDestructive)
        }
        .buttonStyle(.plain)
    }

    private func label(icon: String, title: String, isDestructive: Bool) -> some View {
        HStack(spacing: DS.Spacing.row) {
            Image(icon)
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.iconSmall, height: DS.Size.iconSmall)
                .foregroundStyle(isDestructive ? DS.Palette.signal : DS.Palette.ink)
                .frame(width: Layout.iconBox, height: Layout.iconBox)
                .background(isDestructive ? DS.Palette.signalSoft : DS.Palette.mist,
                            in: RoundedRectangle(cornerRadius: DS.Radius.segment, style: .continuous))
            Text(title)
                .font(DS.Typography.rowLabel)
                .foregroundStyle(isDestructive ? DS.Palette.signal : DS.Palette.ink)
            Spacer()
        }
        .frame(height: Layout.rowHeight)
        .contentShape(Rectangle())
    }

    // TOKEN-REQUEST (P1): read from 74:893.
    private enum Layout {
        static let iconBox: CGFloat = 40
        static let rowHeight: CGFloat = 56
        static let rowGap: CGFloat = 24
    }
}

#Preview {
    Color.clear
        .mimicamSheet(isPresented: .constant(true), height: 380) {
            ProjectMoreSheet(keptTakeURLs: [], onRename: {}, onDelete: {})
        }
}
