// Owner: P1. Task card: Docs/tasks/P1-06.md
// Figma: Shot detail (55:664) and Shot detail · playing (74:1455).
// Reached from My shots and its search. Pushed on the app's NavigationStack
// with its own value type, so the shared Route enum stays as it is.

import SwiftUI
import AVFoundation

/// Navigation value for Shot detail.
struct ShotDetailRoute: Hashable {
    let projectID: UUID
    let shotID: UUID

    /// One shot with its project, as listed in the shot grid and search.
    struct Item: Identifiable {
        let project: Project
        let shot: Shot
        var id: String { "\(project.id)-\(shot.id)" }
        var takeCount: Int { LibraryFormat.takes(in: project, for: shot).count }
    }
}

struct ShotDetailView: View {
    let route: ShotDetailRoute

    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    @State private var project: Project?

    private var shot: Shot? { project?.analysis.shots.first { $0.id == route.shotID } }

    var body: some View {
        VStack(spacing: 0) {
            navBar
            if let project, let shot {
                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Spacing.home) {
                        ReferencePlayer(shot: shot, videoPath: project.referenceVideoPath)
                        setup(shot.plan)
                        takes(project: project, shot: shot)
                    }
                    .padding(.top, DS.Spacing.row)
                    .padding(.horizontal, DS.Spacing.screen)
                }
                .scrollIndicators(.hidden)
                footer
            } else {
                // DESIGN-GAP: no loading state in Figma; the store answers at once.
                Spacer()
            }
        }
        .background(DS.Palette.paper)
        .toolbar(.hidden, for: .navigationBar)
        .task { project = await services.store.loadAll().first { $0.id == route.projectID } }
    }

    // MARK: Nav bar

    private var navBar: some View {
        HStack {
            IconButton(icon: "icon-back", label: "Back") { router.path.removeLast() }
            Spacer()
            // DESIGN-GAP: Figma shows the "more" button but no menu for it yet. Left out.
            Color.clear.frame(width: DS.Size.navButton, height: DS.Size.navButton)
        }
        .overlay {
            // DESIGN-GAP: Figma shows a short name ("Lid lift"); the contract has only the summary.
            Text(shot?.summary ?? "")
                .font(DS.Typography.navTitle)
                .foregroundStyle(DS.Palette.ink)
                .lineLimit(1)
                .padding(.horizontal, DS.Size.navButton + DS.Spacing.s)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, DS.Spacing.m)
        .frame(height: DS.Size.navBarHeight)
    }

    // MARK: Plan summary

    /// Lens, camera move and light count. Tapping opens the plan.
    private func setup(_ plan: ShotPlan) -> some View {
        Button {
            router.open(.plan(projectID: route.projectID, shotID: route.shotID))
        } label: {
            HStack(spacing: DS.Spacing.s) {
                SetupChip(icon: "icon-cube", label: "\(plan.lensMM)mm")
                SetupChip(icon: "icon-route", label: LibraryFormat.move(plan.move.type))
                SetupChip(icon: "icon-sun", label: plan.lights.count == 1 ? "1 light" : "\(plan.lights.count) lights")
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the plan")
    }

    // MARK: Takes

    private func takes(project: Project, shot: Shot) -> some View {
        let takes = LibraryFormat.takes(in: project, for: shot)
        return VStack(alignment: .leading, spacing: DS.Spacing.home) {
            HStack {
                Text("Takes")
                    .font(DS.Typography.section)
                    .tracking(DS.Tracking.section)
                    .foregroundStyle(DS.Palette.ink)
                Spacer()
                Text("\(takes.count)")
                    .font(DS.Typography.rowTitle)
                    .foregroundStyle(DS.Palette.mute)
            }
            .accessibilityElement(children: .combine)
            // DESIGN-GAP: no empty state in Figma. With no takes only the header shows, with 0.
            // Newest first, numbered in the order they were shot.
            ForEach(Array(takes.enumerated()).reversed(), id: \.element.id) { index, take in
                Button {
                    router.open(.takeReview(projectID: project.id, takeID: take.id))
                } label: {
                    TakeRow(number: index + 1, take: take)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: DS.Spacing.sPlus) {
            // Scans the room only if this video has no room and gear yet (ShotSetup, P2).
            Button("Shoot again") {
                Task { router.open(await ShotSetup.route(for: route.shotID, in: route.projectID, services: services)) }
            }
            .buttonStyle(MimicamButtonStyle(kind: .primary))
            Button("Open plan") {
                router.open(.plan(projectID: route.projectID, shotID: route.shotID))
            }
            .buttonStyle(MimicamButtonStyle(kind: .secondary))
        }
        .padding(.top, DS.Spacing.s)
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.s)
    }
}

// MARK: - Reference

/// The shot's thumbnail with a "Shot 3 · 3.0s" pill and a play button.
/// Play shows the reference video from the shot's start to its end, then returns to the start.
struct ReferencePlayer: View {
    let shot: Shot
    let videoPath: String?

    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var endObserver: Any?

    private var videoURL: URL? {
        guard let videoPath, FileManager.default.fileExists(atPath: videoPath) else { return nil }
        return URL(fileURLWithPath: videoPath)
    }

    var body: some View {
        ZStack {
            ShotThumbnail(path: shot.thumbnailPath)
            if let player, isPlaying {
                PlayerLayerView(player: player)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: DS.Size.referenceHeight)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.reference))
        .overlay(alignment: .topLeading) {
            Text("Shot \(shot.index) · \(shot.duration.formatted(.number.precision(.fractionLength(1))))s")
                .font(DS.Typography.meta)
                .foregroundStyle(DS.Palette.paper)
                .padding(.horizontal, DS.Spacing.sPlus)
                .padding(.vertical, DS.Spacing.xsPlus)
                .background(DS.Palette.scrim, in: RoundedRectangle(cornerRadius: DS.Radius.pill))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: DS.Radius.pill))
                .padding(DS.Spacing.sm)
        }
        .overlay {
            // DESIGN-GAP: without a reference video file there is nothing to play, so no button.
            if videoURL != nil {
                Button(action: toggle) {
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
                .accessibilityLabel(isPlaying ? "Pause" : "Play reference")
            }
        }
        .onDisappear(perform: stop)
    }

    private func toggle() {
        guard let videoURL else { return }
        if isPlaying {
            player?.pause()
            isPlaying = false
            return
        }
        let player = self.player ?? AVPlayer(url: videoURL)
        if self.player == nil {
            self.player = player
            let end = CMTime(seconds: shot.end, preferredTimescale: 600)
            endObserver = player.addBoundaryTimeObserver(forTimes: [NSValue(time: end)], queue: .main) {
                player.pause()
                player.seek(to: CMTime(seconds: shot.start, preferredTimescale: 600))
                isPlaying = false
            }
            player.seek(to: CMTime(seconds: shot.start, preferredTimescale: 600))
        }
        player.play()
        isPlaying = true
    }

    private func stop() {
        player?.pause()
        if let endObserver { player?.removeTimeObserver(endObserver) }
        endObserver = nil
        player = nil
        isPlaying = false
    }
}

/// AVPlayerLayer filling its frame, cropped like the thumbnail. Also used by Video detail.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) {
        view.playerLayer.player = player
    }

    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

// MARK: - Setup chip

/// Mist capsule with an icon and a short plan fact: "35mm", "Push in", "3 lights".
struct SetupChip: View {
    let icon: String
    let label: String

    var body: some View {
        HStack(spacing: DS.Spacing.xsPlus) {
            Image(icon)
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.iconSmall, height: DS.Size.iconSmall)
            Text(label).font(DS.Typography.chip)
        }
        .foregroundStyle(DS.Palette.graphite)
        .padding(.leading, DS.Spacing.sm)
        .padding(.trailing, DS.Spacing.row)
        .padding(.vertical, DS.Spacing.s)
        .background(DS.Palette.mist, in: Capsule())
    }
}

// MARK: - Take row

/// Frame from the take, "Take 2" and a status line, and the score.
/// Kept take: "In edit" with an Ink score. Others: the weakest part of the score, Mist score.
struct TakeRow: View {
    let number: Int
    let take: Take

    @State private var frame: UIImage?

    var body: some View {
        HStack(spacing: DS.Spacing.row) {
            Group {
                if let frame {
                    Image(uiImage: frame).resizable().scaledToFill()
                } else {
                    DS.Palette.mist
                }
            }
            .frame(width: DS.Size.detectedThumb.width, height: DS.Size.detectedThumb.height)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.segment))

            VStack(alignment: .leading, spacing: DS.Spacing.xs / 2) {
                Text("Take \(number)")
                    .font(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.ink)
                if let status {
                    Text(status)
                        .font(DS.Typography.detail)
                        .foregroundStyle(DS.Palette.mute)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let score = take.score {
                Text("\(score.total)")
                    .font(DS.Typography.score)
                    .foregroundStyle(take.isKept ? DS.Palette.paper : DS.Palette.graphite)
                    .padding(.horizontal, DS.Spacing.sm)
                    .padding(.vertical, DS.Spacing.scoreY)
                    .background(take.isKept ? DS.Palette.ink : DS.Palette.mist,
                                in: RoundedRectangle(cornerRadius: DS.Radius.field))
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .task(id: take.videoPath) { frame = await Self.firstFrame(of: take.videoPath) }
    }

    /// "In edit" for the kept take. Otherwise the weakest part of the score:
    /// "Late" (timing) as in Figma.
    /// DESIGN-GAP: Figma only shows "Late"; framing and move use their Take review labels.
    private var status: String? {
        if take.isKept { return "In edit" }
        guard let score = take.score else { return nil }
        let weakest = min(score.framing, score.move, score.timing)
        if score.timing == weakest { return "Late" }
        return score.framing == weakest ? "Framing" : "Move"
    }

    private static func firstFrame(of path: String) async -> UIImage? {
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return nil }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: path)))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 200, height: 200)
        guard let image = try? await generator.image(at: .zero).image else { return nil }
        return UIImage(cgImage: image)
    }
}

#Preview("Shot detail") {
    let projects = LibraryPreviewData.projects
    let candle = projects[0]
    let shot = candle.analysis.shots.count > 1 ? candle.analysis.shots[1] : candle.analysis.shots.first
    return NavigationStack {
        ShotDetailView(route: ShotDetailRoute(projectID: candle.id, shotID: shot?.id ?? UUID()))
    }
    .environment(AppRouter())
    .environment(\.services, LibraryPreviewData.services)
}
