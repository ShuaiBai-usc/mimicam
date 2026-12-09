// Share a take: Copy link, Post, Save, More.
// Owner: P5. Task card: Docs/tasks/P5-04.md
// Figma: Share take (74:1084)

import SwiftUI

struct ShareTakeSheet: View {
    let title: String
    let take: Take
    let shot: Shot
    let score: TakeScore?
    let onClose: () -> Void

    private var takeURL: URL { URL(fileURLWithPath: take.videoPath) }
    private var detail: String {
        let length = String(format: "%.1fs", shot.duration)
        guard let score else { return length }
        return "\(score.total)% match · \(length)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            SheetHeader(title: "Share", onClose: onClose)
            HStack(spacing: DS.Spacing.sm) {
                ShotThumbnail(path: shot.thumbnailPath)
                    .frame(width: Layout.thumb, height: Layout.thumb)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(DS.Typography.projectTitle).foregroundStyle(DS.Palette.ink)
                    Text(detail).font(DS.Typography.detail).foregroundStyle(DS.Palette.mute)
                }
            }
            HStack {
                // DESIGN-GAP: there is no server to host a link or post to; shown disabled.
                action(icon: "icon-link", title: "Copy link").disabled(true)
                Spacer()
                action(icon: "icon-video", title: "Post").disabled(true)
                Spacer()
                // TODO(P5-06): Save writes the take to Photos with the export work.
                action(icon: "icon-download", title: "Save").disabled(true)
                Spacer()
                ShareLink(item: takeURL) { label(icon: "icon-more", title: "More") }
                    .buttonStyle(.plain)
            }
        }
    }

    private func action(icon: String, title: String) -> some View {
        Button {} label: { label(icon: icon, title: title) }
            .buttonStyle(.plain)
    }

    private func label(icon: String, title: String) -> some View {
        VStack(spacing: DS.Spacing.s) {
            Image(icon)
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.icon, height: DS.Size.icon)
                .foregroundStyle(DS.Palette.ink)
                .frame(width: Layout.circle, height: Layout.circle)
                .background(DS.Palette.mist, in: Circle())
            Text(title).font(DS.Typography.micro).foregroundStyle(DS.Palette.graphite)
        }
    }

    // TOKEN-REQUEST (P1): read from 74:1084.
    private enum Layout {
        static let thumb: CGFloat = 56
        static let circle: CGFloat = 56
    }
}
