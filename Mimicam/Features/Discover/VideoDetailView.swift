// Owner: P1. Task card: Docs/tasks/P1-07.md
// Figma: Video detail (74:1818) and Video detail · playing (75:1322).

import SwiftUI
import AVFoundation

struct VideoDetailView: View {
    let video: DiscoverVideo
    let onMimic: () -> Void

    @Environment(AppRouter.self) private var router
    @State private var player: AVPlayer?
    @State private var isPlaying = false

    private var videoURL: URL? {
        guard let path = video.referenceVideoPath, FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                IconButton(icon: "icon-back", label: "Back") { router.path.removeLast() }
                Spacer()
                // DESIGN-GAP: Figma shows a "more" button with no menu designed. Left out.
            }
            .padding(.horizontal, DS.Spacing.m)
            .frame(height: DS.Size.navBarHeight)

            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.m) {
                    preview
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text(video.analysis.title)
                            .font(DS.Typography.hero)
                            .tracking(DS.Tracking.sora * 24)
                            .foregroundStyle(DS.Palette.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text(byline)
                            .font(DS.Typography.subtitle)
                            .foregroundStyle(DS.Palette.mute)
                    }
                    filmstrip
                }
                .padding(.top, DS.Spacing.row)
                .padding(.horizontal, DS.Spacing.screen)
            }
            .scrollIndicators(.hidden)

            Button("Mimic this", action: onMimic)
                .buttonStyle(MimicamButtonStyle(kind: .signal))
                .padding(.top, DS.Spacing.s)
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.s)
        }
        .background(DS.Palette.paper)
        .toolbar(.hidden, for: .navigationBar)
        .onDisappear {
            player?.pause()
            isPlaying = false
        }
    }

    /// "@ember.home · 3.2k mimicked", or just the count when the creator is unknown.
    private var byline: String {
        [video.creator, "\(video.count) mimicked"].compactMap { $0 }.joined(separator: " · ")
    }

    /// "0:12 · 5 shots"
    private var meta: String {
        let seconds = Int(video.analysis.duration.rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60) + " · \(video.analysis.shots.count) shots"
    }

    private var preview: some View {
        ZStack {
            DiscoverImage(name: video.cover)
            if let player, isPlaying {
                PlayerLayerView(player: player)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: DS.Size.videoHeight)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.reference))
        .overlay(alignment: .topLeading) {
            Text(meta)
                .font(DS.Typography.meta)
                .foregroundStyle(DS.Palette.paper)
                .padding(.horizontal, DS.Spacing.sPlus)
                .padding(.vertical, DS.Spacing.xsPlus)
                .background(DS.Palette.scrim, in: RoundedRectangle(cornerRadius: DS.Radius.pill))
                .padding(DS.Spacing.sm)
        }
        .overlay {
            // DESIGN-GAP: no play button when the video file is not in the bundle.
            if videoURL != nil {
                Button(action: togglePlay) {
                    Image(isPlaying ? "icon-pause" : "icon-play")
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: DS.Size.iconTile, height: DS.Size.iconTile)
                        .foregroundStyle(DS.Palette.paper)
                        .frame(width: DS.Size.heroCTA, height: DS.Size.heroCTA)
                        .background(DS.Palette.scrimSoft, in: Circle())
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Pause" : "Play")
            }
        }
    }

    /// Up to five shot thumbnails filling the row.
    private var filmstrip: some View {
        GeometryReader { proxy in
            let side = (proxy.size.width - DS.Spacing.xs * 4) / 5
            HStack(spacing: DS.Spacing.xs) {
                ForEach(video.analysis.shots.prefix(5)) { shot in
                    ShotThumbnail(path: shot.thumbnailPath)
                        .frame(width: side, height: DS.Size.filmstripHeight)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb))
                }
            }
        }
        .frame(height: DS.Size.filmstripHeight)
        .accessibilityHidden(true)
    }

    private func togglePlay() {
        guard let videoURL else { return }
        if isPlaying {
            player?.pause()
            isPlaying = false
        } else {
            let player = self.player ?? AVPlayer(url: videoURL)
            self.player = player
            player.play()
            isPlaying = true
        }
    }
}

#Preview("Video detail") {
    NavigationStack {
        VideoDetailView(video: DiscoverCatalog.videos[0]) {}
    }
    .environment(AppRouter())
    .environment(\.services, .mock)
}
