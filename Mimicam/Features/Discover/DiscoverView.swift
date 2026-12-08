// Owner: P1. Task card: Docs/tasks/P1-07.md
// Figma: Discover (55:739, layer still named "Community"), Video detail (74:1818, 75:1322).
// Keep the type name: the router uses it.

import SwiftUI

struct DiscoverView: View {
    enum Feed: Hashable { case forYou, trending }

    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    @State private var feed: Feed = .trending

    private let trending = DiscoverCatalog.trending
    private let videos = DiscoverCatalog.videos

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.m) {
                header
                SegmentedControl(selection: $feed, options: [(.forYou, "For you"), (.trending, "Trending")])
                // DESIGN-GAP: Figma shows only Trending. For you shows the same bundled content.
                sectionHeader(icon: "icon-flame", title: "Trending shots")
                carousel
                sectionHeader(icon: nil, title: "Mimic a video")
                ForEach(videos) { video in
                    VideoRow(video: video) {
                        router.path.append(VideoDetailRoute(videoID: video.id))
                    } onMimic: {
                        mimic(video)
                    }
                }
            }
            .padding(.top, DS.Spacing.s)
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.l)
        }
        .scrollIndicators(.hidden)
        .background(DS.Palette.paper)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: VideoDetailRoute.self) { route in
            if let video = videos.first(where: { $0.id == route.videoID }) {
                VideoDetailView(video: video) { mimic(video) }
            }
        }
        // Search covers the user's own shots, as on My shots.
        .navigationDestination(for: LibrarySearchRoute.self) { _ in LibrarySearchView() }
        .navigationDestination(for: ShotDetailRoute.self) { ShotDetailView(route: $0) }
    }

    private var header: some View {
        HStack {
            Text("Discover")
                .font(DS.Typography.display)
                .tracking(DS.Tracking.sora * 34)
                .foregroundStyle(DS.Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            IconButton(icon: "icon-search", label: "Search") {
                router.path.append(LibrarySearchRoute())
            }
        }
    }

    /// DESIGN-GAP: the chevron has no "see all" screen in Figma, so the header is not a button.
    private func sectionHeader(icon: String?, title: String) -> some View {
        HStack(spacing: DS.Spacing.xsPlus) {
            if let icon {
                Image(icon)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: DS.Size.iconNav, height: DS.Size.iconNav)
                    .foregroundStyle(DS.Palette.signal)
            }
            Text(title)
                .font(DS.Typography.section)
                .tracking(DS.Tracking.section)
                .foregroundStyle(DS.Palette.ink)
            Spacer()
            Image("icon-chevron")
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.iconLink, height: DS.Size.iconLink)
                .foregroundStyle(DS.Palette.graphite)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// 150 x 236 cards that run past the right margin, as in the frame.
    private var carousel: some View {
        ScrollView(.horizontal) {
            HStack(spacing: DS.Spacing.sm) {
                ForEach(trending) { shot in
                    TrendingCard(shot: shot) { shoot(shot) }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    // MARK: Actions

    /// Shoot this: every path into shooting scans the room first.
    private func shoot(_ trending: TrendingShot) {
        Task {
            let project = await DiscoverCatalog.project(for: trending.analysis, referenceVideoPath: nil,
                                                        store: services.store)
            guard let shot = project.analysis.shots.first else { return }
            router.open(.scan(projectID: project.id, shotID: shot.id))
        }
    }

    /// Mimic this: the video is already analyzed, so it opens the project's shot list.
    private func mimic(_ video: DiscoverVideo) {
        Task {
            let project = await DiscoverCatalog.project(for: video.analysis,
                                                        referenceVideoPath: video.referenceVideoPath,
                                                        store: services.store)
            router.open(.shotList(projectID: project.id))
        }
    }
}

/// Navigation value for Video detail.
struct VideoDetailRoute: Hashable {
    let videoID: UUID
}

// MARK: - Trending card

/// Photo with a dark scrim, the shot's name and count, and a Signal video button.
/// The whole card is the "Shoot this" action.
struct TrendingCard: View {
    let shot: TrendingShot
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            DiscoverImage(name: shot.image)
                .frame(width: DS.Size.trendingCard.width, height: DS.Size.trendingCard.height)
                .overlay {
                    LinearGradient(stops: [.init(color: .clear, location: 0.4),
                                           .init(color: DS.Palette.scrimDeep, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text(shot.title)
                            .font(DS.Typography.action)
                            .foregroundStyle(DS.Palette.paper)
                        Text(shot.count)
                            .font(DS.Typography.tile)
                            .foregroundStyle(DS.Palette.paperSoft)
                    }
                    .padding(DS.Spacing.row)
                }
                .overlay(alignment: .topTrailing) {
                    Image("icon-video")
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: DS.Size.iconShoot, height: DS.Size.iconShoot)
                        .foregroundStyle(DS.Palette.paper)
                        .frame(width: DS.Size.iconButton, height: DS.Size.iconButton)
                        .background(DS.Palette.signal, in: Circle())
                        .padding(DS.Spacing.sm)
                }
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(shot.title), \(shot.count)")
        .accessibilityHint("Shoot this")
    }
}

// MARK: - Video row

/// Cover, title, "5 shots · 3.2k", and an Ink + that mimics the video.
struct VideoRow: View {
    let video: DiscoverVideo
    let onOpen: () -> Void
    let onMimic: () -> Void

    var body: some View {
        HStack(spacing: DS.Spacing.row) {
            Button(action: onOpen) {
                HStack(spacing: DS.Spacing.row) {
                    DiscoverImage(name: video.cover)
                        .frame(width: DS.Size.videoThumb.width, height: DS.Size.videoThumb.height)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.segment))
                    VStack(alignment: .leading, spacing: DS.Spacing.xs / 2) {
                        Text(video.analysis.title)
                            .font(DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.ink)
                        Text("\(video.analysis.shots.count) shots · \(video.count)")
                            .font(DS.Typography.detail)
                            .foregroundStyle(DS.Palette.mute)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)

            Button(action: onMimic) {
                Image("icon-plus")
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: DS.Size.iconField, height: DS.Size.iconField)
                    .foregroundStyle(DS.Palette.paper)
                    .frame(width: DS.Size.rowAction, height: DS.Size.rowAction)
                    .background(DS.Palette.ink, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mimic \(video.analysis.title)")
        }
    }
}

/// A bundled Discover photo, cropped to fill, or Mist if it is missing.
struct DiscoverImage: View {
    let name: String

    var body: some View {
        if let path = DiscoverCatalog.imagePath(name), let image = UIImage(contentsOfFile: path) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            DS.Palette.mist
        }
    }
}

#Preview("Discover") {
    NavigationStack { DiscoverView() }
        .environment(AppRouter())
        .environment(\.services, .mock)
}
