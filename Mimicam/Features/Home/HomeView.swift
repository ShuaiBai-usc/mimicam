// Owner: P1. Task card: Docs/tasks/P1-04.md
// Figma: Home (52:35)
// Keep the type name: the router uses it.

import SwiftUI
import UIKit

struct HomeView: View {
    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    @State private var projects: [Project] = []
    @State private var projectRequest: ProjectRequest?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.home) {
                header
                HeroCard { router.isMimicSheetPresented = true }
                // DESIGN-GAP: Figma shows Home only with projects. With none, the
                // Continue section is left out rather than designing an empty state.
                if !projects.isEmpty {
                    continueHeader
                    recent
                }
            }
            .padding(.top, DS.Spacing.s)
            .padding(.horizontal, DS.Spacing.screen)
        }
        .scrollIndicators(.hidden)
        .background(DS.Palette.paper)
        .toolbar(.hidden, for: .navigationBar)
        .task { await reload() }
        .projectRequests($projectRequest) { Task { await reload() } }
    }

    private func reload() async {
        projects = await services.store.loadAll()
    }

    /// The Figma frame also has a "C" avatar on the right. It is left out on
    /// purpose (P1 decision, 7 Dec): it only repeated the Profile tab. The header
    /// keeps the avatar's 40 pt height so the layout below does not move.
    private var header: some View {
        Wordmark()
            .frame(maxWidth: .infinity, minHeight: DS.Size.navButton, alignment: .leading)
    }

    private var continueHeader: some View {
        Button { router.tab = .myShots } label: {
            HStack {
                Text("Continue")
                    .font(DS.Typography.section)
                    .tracking(DS.Tracking.section)
                    .foregroundStyle(DS.Palette.ink)
                Spacer()
                Image("icon-chevron")
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: DS.Size.iconLink, height: DS.Size.iconLink)
                    .foregroundStyle(DS.Palette.graphite)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
    }

    /// The two most recent projects, side by side as in the frame.
    private var recent: some View {
        HStack(alignment: .top, spacing: DS.Spacing.cardGap) {
            ForEach(projects.prefix(2)) { project in
                RecentProjectCard(project: project) {
                    router.open(.shotList(projectID: project.id))
                }
                .projectContextMenu(project, request: $projectRequest)
            }
            if projects.count == 1 {
                Color.clear.frame(maxWidth: .infinity)
            }
        }
    }
}

/// "mimicam" in Sora ExtraBold: ink "mi", faded "mi", Signal "cam".
struct Wordmark: View {
    var body: some View {
        (Text("mi").foregroundColor(DS.Palette.ink)
         + Text("mi").foregroundColor(DS.Palette.inkFaded)
         + Text("cam").foregroundColor(DS.Palette.signal))
            .font(DS.Typography.wordmark)
            .tracking(DS.Tracking.wordmark)
            .accessibilityLabel("mimicam")
            .accessibilityAddTraits(.isHeader)
    }
}

/// Night card with the 3D scene illustration, a scrim, the title and the Signal +.
struct HeroCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                DS.Palette.night
                Image("home-hero-scene")
                    .resizable()
                    .frame(width: DS.Size.heroScene.width, height: DS.Size.heroScene.height)
                    .offset(x: DS.Size.heroScene.minX, y: DS.Size.heroScene.minY)
                    .accessibilityHidden(true)
                LinearGradient(stops: [.init(color: DS.Palette.night.opacity(0), location: 0.4),
                                       .init(color: DS.Palette.nightScrim, location: 0.78)],
                               startPoint: .top, endPoint: .bottom)
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs / 2) {
                        Text("Mimic a shot")
                            .font(DS.Typography.hero)
                            .tracking(DS.Tracking.sora * 24)
                            .foregroundStyle(DS.Palette.paper)
                        Text("Turn any video into a shot plan")
                            .font(DS.Typography.subtitle)
                            .foregroundStyle(DS.Palette.paperMuted)
                    }
                    Spacer()
                    Image("icon-plus")
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: DS.Size.heroCTAIcon, height: DS.Size.heroCTAIcon)
                        .foregroundStyle(DS.Palette.paper)
                        .frame(width: DS.Size.heroCTA, height: DS.Size.heroCTA)
                        .background(DS.Palette.signal, in: Circle())
                }
                .padding(DS.Spacing.card)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(height: DS.Size.heroHeight)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.hero))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Mimic a shot. Turn any video into a shot plan")
    }
}

/// Thumbnail with a progress badge, title and progress bar.
/// In progress: white "filmed/total" badge, Signal bar. Every shot filmed: ink "Edit ready", full ink bar.
struct RecentProjectCard: View {
    let project: Project
    let action: () -> Void

    private var total: Int { project.analysis.shots.count }
    private var filmed: Int {
        Set(project.takes.filter(\.isKept).map(\.shotID)).count
    }
    private var isReady: Bool { total > 0 && filmed >= total }
    private var fraction: Double { total == 0 ? 0 : min(Double(filmed) / Double(total), 1) }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: DS.Spacing.s) {
                thumbnail
                    .frame(maxWidth: .infinity)
                    .frame(height: DS.Size.recentThumbHeight)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.card))
                    .overlay(alignment: .topLeading) { badge.padding(DS.Spacing.sPlus) }
                Text(project.analysis.title)
                    .font(DS.Typography.cardTitle)
                    .foregroundStyle(DS.Palette.ink)
                    .lineLimit(1)
                Capsule()
                    .fill(DS.Palette.line)
                    .frame(height: DS.Size.progressHeight)
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: DS.Radius.progress)
                                .fill(isReady ? DS.Palette.ink : DS.Palette.signal)
                                .frame(width: proxy.size.width * fraction)
                        }
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isReady ? "Edit ready" : "\(filmed) of \(total) shots")
    }

    @ViewBuilder private var thumbnail: some View {
        if let path = project.analysis.shots.first?.thumbnailPath,
           let image = UIImage(contentsOfFile: path) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            // DESIGN-GAP: no thumbnail yet. Plain Mist fill.
            DS.Palette.mist
        }
    }

    private var badge: some View {
        Text(isReady ? "Edit ready" : "\(filmed)/\(total)")
            .font(DS.Typography.caption)
            .foregroundStyle(isReady ? DS.Palette.paper : DS.Palette.ink)
            .padding(.horizontal, DS.Spacing.badgeX)
            .padding(.vertical, DS.Spacing.badgeY)
            .background(isReady ? DS.Palette.ink : DS.Palette.paper,
                        in: RoundedRectangle(cornerRadius: DS.Radius.badge))
    }
}

#Preview("Home with projects") {
    let services = Services.mock
    var inProgress = MockData.project
    inProgress.takes = inProgress.analysis.shots.prefix(3).map {
        Take(id: UUID(), shotID: $0.id, videoPath: "", score: nil, isKept: true)
    }
    var ready = MockData.project
    ready = Project(id: UUID(), analysis: ready.analysis, room: nil, gear: [],
                    takes: ready.analysis.shots.map { Take(id: UUID(), shotID: $0.id, videoPath: "", isKept: true) },
                    referenceVideoPath: nil, updatedAt: .distantPast)
    let store = services.store
    Task { await store.save(inProgress); await store.save(ready) }
    return NavigationStack { HomeView() }
        .environment(AppRouter())
        .environment(\.services, services)
}

#Preview("Home, no projects") {
    NavigationStack { HomeView() }
        .environment(AppRouter())
        .environment(\.services, .mock)
}
