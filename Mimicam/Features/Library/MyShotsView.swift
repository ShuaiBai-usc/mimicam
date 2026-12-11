// Owner: P1. Task card: Docs/tasks/P1-06.md
// Figma: 04 My shots & discover (55:478): by project (55:484), by shot (55:564).
// Keep the type name: the router uses it.

import SwiftUI

struct MyShotsView: View {
    enum Mode: Hashable { case projects, shots }

    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    @State private var projects: [Project] = []
    @State private var mode: Mode = .projects
    @State private var projectFilter: ProjectFilter = .all
    @State private var shotFilter: ShotFilter?
    @State private var projectRequest: ProjectRequest?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.m) {
                header
                SegmentedControl(selection: $mode, options: [(.projects, "Projects"), (.shots, "Shots")])
                switch mode {
                case .projects: projectList
                case .shots: shotGrid
                }
            }
            .padding(.top, DS.Spacing.s)
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.bottom, DS.Spacing.l)
        }
        .scrollIndicators(.hidden)
        .background(DS.Palette.paper)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: ShotDetailRoute.self) { ShotDetailView(route: $0) }
        .navigationDestination(for: LibrarySearchRoute.self) { _ in LibrarySearchView() }
        // Runs each time the tab appears, so projects made during this run show up.
        .task { await reload() }
        .projectRequests($projectRequest) { Task { await reload() } }
    }

    private func reload() async {
        projects = await services.store.loadAll()
    }

    private var header: some View {
        HStack {
            Text("My shots")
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

    // MARK: By project (55:484)

    private var projectList: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            HStack(spacing: DS.Spacing.s) {
                ForEach(ProjectFilter.allCases, id: \.self) { filter in
                    Chip(label: filter.title, isOn: projectFilter == filter) {
                        withAnimation(.smooth(duration: 0.35)) { projectFilter = filter }
                    }
                }
            }
            // DESIGN-GAP: no empty state in Figma. With no projects the list is just empty.
            ForEach(projects.filter(projectFilter.matches)) { project in
                ProjectRow(project: project) {
                    router.open(.shotList(projectID: project.id))
                }
                // Long-press: Rename, Delete project.
                .projectContextMenu(project, request: $projectRequest)
            }
        }
    }

    // MARK: By shot (55:564)

    private var allShots: [ShotDetailRoute.Item] {
        projects.flatMap { project in
            project.analysis.shots.map { ShotDetailRoute.Item(project: project, shot: $0) }
        }
    }

    private var shotGrid: some View {
        let items = allShots
        let filters = ShotFilter.options(for: items)
        return VStack(alignment: .leading, spacing: DS.Spacing.m) {
            // Has takes, then each camera move and shot type found in the user's shots.
            ScrollView(.horizontal) {
                HStack(spacing: DS.Spacing.s) {
                    ForEach(filters, id: \.self) { filter in
                        Chip(label: filter.title, isOn: shotFilter == filter) {
                            withAnimation(.smooth(duration: 0.35)) {
                                shotFilter = shotFilter == filter ? nil : filter
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            // Chips scroll out to the screen edge instead of stopping at the margin.
            .scrollClipDisabled()
            ShotGrid(items: items.filter { shotFilter?.matches($0) ?? true }) { item in
                router.path.append(ShotDetailRoute(projectID: item.project.id, shotID: item.shot.id))
            }
        }
    }
}

// MARK: - Filters

enum ProjectFilter: CaseIterable {
    case all, inProgress, edited

    var title: String {
        switch self {
        case .all: "All"
        case .inProgress: "In progress"
        case .edited: "Edited"
        }
    }

    func matches(_ project: Project) -> Bool {
        switch self {
        case .all: true
        case .inProgress: !LibraryFormat.isEditReady(project)
        case .edited: LibraryFormat.isEditReady(project)
        }
    }
}

enum ShotFilter: Hashable {
    case hasTakes
    case move(MoveType)
    case shotType(String)

    var title: String {
        switch self {
        case .hasTakes: "Has takes"
        case .move(let move): LibraryFormat.move(move)
        case .shotType(let type): LibraryFormat.shotType(type)
        }
    }

    func matches(_ item: ShotDetailRoute.Item) -> Bool {
        switch self {
        case .hasTakes: item.takeCount > 0
        case .move(let move): item.shot.plan.move.type == move
        case .shotType(let type): item.shot.plan.shotType == type
        }
    }

    static func options(for items: [ShotDetailRoute.Item]) -> [ShotFilter] {
        var moves: [MoveType] = []
        var types: [String] = []
        for item in items {
            if !moves.contains(item.shot.plan.move.type) { moves.append(item.shot.plan.move.type) }
            if !types.contains(item.shot.plan.shotType) { types.append(item.shot.plan.shotType) }
        }
        return [.hasTakes] + moves.map(ShotFilter.move) + types.map(ShotFilter.shotType)
    }
}

// MARK: - Project row

/// Filmstrip of the project's shots (unfilmed ones faded), then the title and "3/5 · Dec 3".
struct ProjectRow: View {
    let project: Project
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: DS.Spacing.sPlus) {
                filmstrip
                HStack(spacing: DS.Spacing.s) {
                    Text(project.analysis.title)
                        .font(DS.Typography.projectTitle)
                        .foregroundStyle(DS.Palette.ink)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(LibraryFormat.progressLine(project))
                        .font(DS.Typography.detail)
                        .foregroundStyle(DS.Palette.mute)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// Five 80 pt thumbnails fill the row; fewer keep the same width, aligned left.
    private var filmstrip: some View {
        GeometryReader { proxy in
            let side = (proxy.size.width - DS.Spacing.xs * 4) / 5
            HStack(spacing: DS.Spacing.xs) {
                ForEach(project.analysis.shots.prefix(5)) { shot in
                    ShotThumbnail(path: shot.thumbnailPath)
                        .frame(width: side, height: DS.Size.filmstripHeight)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb))
                        .opacity(LibraryFormat.isFilmed(shot, in: project) ? 1 : DS.Opacity.unfilmed)
                }
            }
        }
        .frame(height: DS.Size.filmstripHeight)
    }
}

// MARK: - Shot grid

/// Two columns of 196 pt tiles: move pill, take count, and the shot's line below.
struct ShotGrid: View {
    let items: [ShotDetailRoute.Item]
    let onSelect: (ShotDetailRoute.Item) -> Void

    private let columns = [GridItem(.flexible(), spacing: DS.Spacing.gridGap, alignment: .top),
                           GridItem(.flexible(), spacing: DS.Spacing.gridGap, alignment: .top)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: DS.Spacing.row) {
            ForEach(items) { item in
                Button { onSelect(item) } label: { ShotTile(item: item) }
                    .buttonStyle(.plain)
            }
        }
    }
}

struct ShotTile: View {
    let item: ShotDetailRoute.Item

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            ShotThumbnail(path: item.shot.thumbnailPath)
                .frame(maxWidth: .infinity)
                .frame(height: DS.Size.shotTileHeight)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.card))
                .overlay(alignment: .topLeading) {
                    MovePill(move: item.shot.plan.move.type).padding(DS.Spacing.sPlus)
                }
                .overlay(alignment: .bottomTrailing) {
                    if item.takeCount > 0 {
                        Text("\(item.takeCount)")
                            .font(DS.Typography.marker)
                            .foregroundStyle(DS.Palette.ink)
                            .frame(width: DS.Size.marker, height: DS.Size.marker)
                            .background(DS.Palette.paper, in: Circle())
                            .padding(DS.Spacing.sPlus)
                    }
                }
            // DESIGN-GAP: Figma shows short names ("Lid lift"); the contract only has the one-line summary.
            Text(item.shot.summary)
                .font(DS.Typography.action)
                .foregroundStyle(DS.Palette.ink)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(item.takeCount == 1 ? "1 take" : "\(item.takeCount) takes")
    }
}

/// Dark blurred pill over a photo with the route icon and the camera move.
struct MovePill: View {
    let move: MoveType

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            Image("icon-route")
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.tileBadgeIcon, height: DS.Size.tileBadgeIcon)
            Text(LibraryFormat.move(move)).font(DS.Typography.caption)
        }
        .foregroundStyle(DS.Palette.paper)
        .padding(.horizontal, DS.Spacing.sPlus)
        .padding(.vertical, DS.Spacing.xsPlus)
        .background(DS.Palette.scrim, in: RoundedRectangle(cornerRadius: DS.Radius.pill))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: DS.Radius.pill))
    }
}

/// A shot's thumbnail from disk, or a plain Mist fill.
struct ShotThumbnail: View {
    let path: String?

    var body: some View {
        if let path, let image = UIImage(contentsOfFile: path) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            // DESIGN-GAP: no thumbnail yet. Plain Mist fill.
            DS.Palette.mist
        }
    }
}

// MARK: - Labels and progress

/// Labels and progress for projects and shots. Plain functions rather than extensions,
/// so the shared contract types stay untouched (AGENTS.md).
enum LibraryFormat {
    static func move(_ move: MoveType) -> String {
        switch move {
        case .staticShot: "Static"
        case .pushIn: "Push in"
        case .pullOut: "Pull out"
        case .pan: "Pan"
        case .orbit: "Orbit"
        case .tilt: "Tilt"
        }
    }

    /// "close-up" → "Close-up", "top-down" → "Top-down".
    static func shotType(_ type: String) -> String {
        type.prefix(1).uppercased() + type.dropFirst()
    }

    static func takes(in project: Project, for shot: Shot) -> [Take] {
        project.takes.filter { $0.shotID == shot.id }
    }

    /// A shot counts as filmed once one of its takes is kept, as on Home.
    static func isFilmed(_ shot: Shot, in project: Project) -> Bool {
        project.takes.contains { $0.shotID == shot.id && $0.isKept }
    }

    static func filmedCount(_ project: Project) -> Int {
        project.analysis.shots.filter { isFilmed($0, in: project) }.count
    }

    static func isEditReady(_ project: Project) -> Bool {
        !project.analysis.shots.isEmpty && filmedCount(project) == project.analysis.shots.count
    }

    /// "3/5 · Dec 3" or "Edit ready · Nov 30".
    static func progressLine(_ project: Project) -> String {
        let date = project.updatedAt.formatted(.dateTime.month(.abbreviated).day())
        let progress = isEditReady(project) ? "Edit ready" : "\(filmedCount(project))/\(project.analysis.shots.count)"
        return "\(progress) · \(date)"
    }
}

// MARK: - Previews

enum LibraryPreviewData {
    /// The candle project with two takes of shot 2 (one kept) and one kept take of shots 1 and 3.
    static var projects: [Project] {
        var candle = MockData.project
        let shots = candle.analysis.shots
        if shots.count >= 3 {
            candle.takes = [
                Take(id: UUID(), shotID: shots[0].id, videoPath: "", score: TakeScore(framing: 80, move: 82, timing: 79, total: 80), isKept: true),
                Take(id: UUID(), shotID: shots[1].id, videoPath: "", score: TakeScore(framing: 70, move: 66, timing: 48, total: 61)),
                Take(id: UUID(), shotID: shots[1].id, videoPath: "", score: TakeScore(framing: 88, move: 84, timing: 86, total: 86), isKept: true),
                Take(id: UUID(), shotID: shots[2].id, videoPath: "", isKept: true),
            ]
        }
        var ready = MockData.project
        ready = Project(id: UUID(), analysis: VideoAnalysis(id: UUID(), title: "Morning routine",
                                                            duration: ready.analysis.duration,
                                                            shots: Array(ready.analysis.shots.prefix(4))),
                        room: nil, gear: [], takes: [], referenceVideoPath: nil,
                        updatedAt: .now.addingTimeInterval(-3 * 86_400))
        ready.takes = ready.analysis.shots.map { Take(id: UUID(), shotID: $0.id, videoPath: "", isKept: true) }
        return [candle, ready]
    }

    static var services: Services {
        let services = Services.mock
        let store = services.store
        Task { for project in projects { await store.save(project) } }
        return services
    }
}

#Preview("By project") {
    NavigationStack { MyShotsView() }
        .environment(AppRouter())
        .environment(\.services, LibraryPreviewData.services)
}

#Preview("No projects") {
    NavigationStack { MyShotsView() }
        .environment(AppRouter())
        .environment(\.services, .mock)
}
