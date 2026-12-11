// Project progress: how many shots are filmed, one row per shot, and the way on.
// Owner: P5. Task card: Docs/tasks/P5-03.md
// Figma: Project progress (54:586), Project more (74:893), Project delete confirm (95:1433)

import SwiftUI

struct ProjectProgressView: View {
    let projectID: UUID
    /// Build my version: EditView switches to the auto edit.
    let onBuild: () -> Void

    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    @State private var project: Project?
    @State private var isMorePresented = false
    @State private var isDeleteConfirmPresented = false
    @State private var isRenaming = false
    @State private var renameText = ""

    private var shots: [Shot] { project?.analysis.shots ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            navBar
            if let project {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header(project)
                        ForEach(shots) { shot in
                            row(shot, in: project)
                        }
                    }
                    .padding(.horizontal, DS.Spacing.screen)
                }
                .scrollIndicators(.hidden)
                buttons(project)
            } else {
                // DESIGN-GAP: no loading state in Figma; the store answers at once.
                Spacer()
            }
        }
        .background(DS.Palette.paper)
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .mimicamSheet(isPresented: $isMorePresented, height: Layout.moreSheetHeight) {
            if isRenaming {
                // DESIGN-GAP: Figma shows Rename in the menu but no rename screen. The menu sheet
                // turns into a name field with Save, built from the sheet header, field and button.
                RenameProjectForm(text: $renameText,
                                  onCancel: { isMorePresented = false },
                                  onSave: {
                                      rename(to: renameText)
                                      isMorePresented = false
                                  })
            } else {
                ProjectMoreSheet(
                    keptTakeURLs: keptTakeURLs,
                    onRename: {
                        renameText = project?.analysis.title ?? ""
                        isRenaming = true
                    },
                    onDelete: {
                        isMorePresented = false
                        isDeleteConfirmPresented = true
                    })
            }
        }
        .onChange(of: isMorePresented) { _, isPresented in
            if !isPresented { isRenaming = false }
        }
        .overlay {
            if isDeleteConfirmPresented {
                DeleteProjectConfirm(onCancel: { isDeleteConfirmPresented = false },
                                     onDelete: { deleteProject() })
            }
        }
        .animation(.smooth(duration: 0.35), value: isDeleteConfirmPresented)
    }

    // MARK: Nav bar

    private var navBar: some View {
        HStack {
            IconButton(icon: "icon-back", label: "Back") { router.path.removeLast() }
            Spacer()
            IconButton(icon: "icon-more", label: "More") { isMorePresented = true }
                .disabled(project == nil)
        }
        .overlay {
            Text(project?.analysis.title ?? "")
                .font(DS.Typography.navTitle)
                .foregroundStyle(DS.Palette.ink)
                .lineLimit(1)
                .padding(.horizontal, DS.Size.navButton + DS.Spacing.s)
        }
        .frame(height: DS.Size.navBarHeight)
        .padding(.horizontal, DS.Spacing.screen)
    }

    // MARK: 3/5 filmed

    private func header(_ project: Project) -> some View {
        let filmed = LibraryFormat.filmedCount(project)
        return VStack(alignment: .leading, spacing: Layout.countToBar) {
            HStack(alignment: .lastTextBaseline, spacing: Layout.countToLabel) {
                Text("\(filmed)/\(shots.count)")
                    .font(Layout.countFont)
                    .tracking(DS.Tracking.sora * Layout.countSize)
                    .foregroundStyle(DS.Palette.ink)
                Text("filmed")
                    .font(DS.Typography.body)
                    .foregroundStyle(DS.Palette.mute)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: Layout.segmentGap) {
                ForEach(shots) { shot in
                    RoundedRectangle(cornerRadius: DS.Radius.progress)
                        .fill(LibraryFormat.isFilmed(shot, in: project) ? DS.Palette.ink : DS.Palette.line)
                        .frame(height: Layout.segmentHeight)
                }
            }
            .accessibilityHidden(true)
        }
        .padding(.top, Layout.headerTop)
        .padding(.bottom, Layout.headerBottom)
    }

    // MARK: Rows

    private func row(_ shot: Shot, in project: Project) -> some View {
        HStack(spacing: DS.Spacing.row) {
            ShotThumbnail(path: shot.thumbnailPath)
                .frame(width: Layout.thumb.width, height: Layout.thumb.height)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb / 2, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("Shot \(shot.index)")
                    .font(DS.Typography.projectTitle)
                    .foregroundStyle(DS.Palette.ink)
                if let detail = ProgressFormat.detail(for: shot, in: project) {
                    Text(detail)
                        .font(DS.Typography.detail)
                        .foregroundStyle(DS.Palette.mute)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing(for: shot, in: project)
        }
        .padding(.vertical, DS.Spacing.row)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Palette.line).frame(height: DS.Size.hairline)
        }
    }

    @ViewBuilder
    private func trailing(for shot: Shot, in project: Project) -> some View {
        switch ProgressFormat.state(of: shot, in: project) {
        case .filmed:
            Image("icon-check")
                .renderingMode(.template)
                .resizable()
                .padding(Layout.checkInset)
                .foregroundStyle(DS.Palette.paper)
                .frame(width: DS.Size.marker, height: DS.Size.marker)
                .background(DS.Palette.ink, in: Circle())
                .accessibilityLabel("Filmed")
        case .readyToShoot:
            ProgressPill(title: "Shoot", icon: "icon-video", isSignal: true) { shoot(shot) }
        case .notPlanned:
            ProgressPill(title: "Analyze", icon: nil, isSignal: false) { analyze(shot) }
        }
    }

    // MARK: Buttons

    private func buttons(_ project: Project) -> some View {
        VStack(spacing: DS.Spacing.sm) {
            Button("Build my version", action: onBuild)
                .buttonStyle(MimicamButtonStyle(kind: .primary))
                // DESIGN-GAP: Figma shows no state with nothing filmed; the button is disabled then.
                .disabled(LibraryFormat.filmedCount(project) == 0)
            Button("Shoot next") { shootNext(project) }
                .buttonStyle(MimicamButtonStyle(kind: .secondary))
                // DESIGN-GAP: disabled once every shot is filmed.
                .disabled(ProgressFormat.nextShot(in: project) == nil)
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.sm)
        .padding(.bottom, DS.Spacing.s)
    }

    // MARK: Actions

    private func load() async {
        project = await services.store.loadAll().first { $0.id == projectID }
    }

    /// Next shot to film: the first one without a kept take, in shot order.
    /// A planned shot goes to Scan and Gear check the first time, then straight to
    /// its plan (ShotSetup, P2); an unplanned one goes to Analyzing first.
    private func shootNext(_ project: Project) {
        guard let next = ProgressFormat.nextShot(in: project) else { return }
        if ProgressFormat.state(of: next, in: project) == .readyToShoot {
            shoot(next)
        } else {
            analyze(next)
        }
    }

    private func shoot(_ shot: Shot) {
        Task { router.open(await ShotSetup.route(for: shot.id, in: projectID, services: services)) }
    }

    private func analyze(_ shot: Shot) {
        router.open(.analyzing(projectID: projectID, shotID: shot.id))
    }

    private var keptTakeURLs: [URL] {
        guard let project else { return [] }
        return project.analysis.shots.compactMap { shot in
            project.takes.last { $0.shotID == shot.id && $0.isKept }
        }
        .map { URL(fileURLWithPath: $0.videoPath) }
        .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func rename(to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var updated = project, !trimmed.isEmpty else { return }
        updated.analysis.title = trimmed
        updated.updatedAt = Date()
        project = updated
        Task { await services.store.save(updated) }
    }

    private func deleteProject() {
        guard let project else { return }
        for take in project.takes {
            try? FileManager.default.removeItem(atPath: take.videoPath)
        }
        Task {
            await services.store.delete(id: project.id)
            isDeleteConfirmPresented = false
            router.popToRoot()
        }
    }

    // TOKEN-REQUEST (P1): read from 54:586, not in DS yet.
    private enum Layout {
        static let countSize: CGFloat = 44
        static let countFont = Font.custom("Sora-Bold", size: countSize, relativeTo: .largeTitle)
        static let countToLabel: CGFloat = 10
        static let countToBar: CGFloat = 14
        static let segmentGap: CGFloat = 4
        static let segmentHeight: CGFloat = 4
        static let headerTop: CGFloat = 20
        static let headerBottom: CGFloat = 12
        static let thumb = CGSize(width: 46, height: 60)
        static let checkInset: CGFloat = 6
        static let moreSheetHeight: CGFloat = 380
    }
}

// MARK: - Rename (DESIGN-GAP, inside the Project more sheet)

private struct RenameProjectForm: View {
    @Binding var text: String
    let onCancel: () -> Void
    let onSave: () -> Void
    @FocusState private var isFocused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            SheetHeader(title: "Rename", onClose: onCancel)
            TextField("Name", text: $text)
                .font(DS.Typography.searchField)
                .foregroundStyle(DS.Palette.ink)
                .focused($isFocused)
                .submitLabel(.done)
                .onSubmit { if !trimmed.isEmpty { onSave() } }
                .padding(.horizontal, DS.Spacing.row)
                .frame(height: DS.Size.buttonHeight)
                .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.field, style: .continuous))
            Button("Save", action: onSave)
                .buttonStyle(MimicamButtonStyle(kind: .primary))
                .disabled(trimmed.isEmpty)
        }
        .onAppear { isFocused = true }
    }
}

// MARK: - Row state and labels

enum ProgressFormat {
    enum State: Equatable { case filmed, readyToShoot, notPlanned }

    static func state(of shot: Shot, in project: Project) -> State {
        if LibraryFormat.isFilmed(shot, in: project) { return .filmed }
        return PlanProgress.isPlanReady(shot.id) ? .readyToShoot : .notPlanned
    }

    static func nextShot(in project: Project) -> Shot? {
        project.analysis.shots.first { !LibraryFormat.isFilmed($0, in: project) }
    }

    /// "2 takes" for a filmed shot; the shot filmed last shows its match instead ("86% match"),
    /// as Shot 3 does in 54:586 right after its take review.
    static func detail(for shot: Shot, in project: Project) -> String? {
        guard LibraryFormat.isFilmed(shot, in: project) else { return nil }
        let takes = LibraryFormat.takes(in: project, for: shot)
        let latestShotID = project.takes.last(where: \.isKept)?.shotID
        if shot.id == latestShotID,
           let score = takes.last(where: \.isKept)?.score?.total {
            return "\(score)% match"
        }
        return takes.count == 1 ? "1 take" : "\(takes.count) takes"
    }
}

// MARK: - Shoot / Analyze pill (54:586)

private struct ProgressPill: View {
    let title: String
    let icon: String?
    let isSignal: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.xs) {
                if let icon {
                    Image(icon)
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: DS.Size.iconSmall, height: DS.Size.iconSmall)
                }
                Text(title).font(DS.Typography.chip)
            }
            .foregroundStyle(isSignal ? DS.Palette.signal : DS.Palette.graphite)
            .padding(.horizontal, DS.Spacing.sm)
            .frame(height: Layout.height)
            .background(isSignal ? DS.Palette.signalSoft : DS.Palette.mist, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // TOKEN-REQUEST (P1): pill height in 54:586.
    private enum Layout { static let height: CGFloat = 30 }
}

// MARK: - Delete confirm (95:1433)

private struct DeleteProjectConfirm: View {
    let onCancel: () -> Void
    let onDelete: () -> Void

    var body: some View {
        ZStack {
            DS.Palette.scrim.ignoresSafeArea()
                .onTapGesture(perform: onCancel)
            VStack(spacing: DS.Spacing.s) {
                Text("Delete project?")
                    .font(DS.Typography.navTitle)
                    .foregroundStyle(DS.Palette.ink)
                Text("All takes and edits will be removed.")
                    .font(DS.Typography.subtitle)
                    .foregroundStyle(DS.Palette.mute)
                    .multilineTextAlignment(.center)
                HStack(spacing: DS.Spacing.s) {
                    Button("Cancel", action: onCancel)
                        .buttonStyle(MimicamButtonStyle(kind: .secondary))
                    Button("Delete", action: onDelete)
                        .buttonStyle(MimicamButtonStyle(kind: .signal))
                }
                .padding(.top, DS.Spacing.sm)
            }
            .padding(Layout.padding)
            .background(DS.Palette.paper, in: RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous))
            .padding(.horizontal, Layout.margin)
            .accessibilityAddTraits(.isModal)
        }
        .transition(.opacity)
    }

    // TOKEN-REQUEST (P1): read from 95:1433.
    private enum Layout {
        static let padding: CGFloat = 24
        static let margin: CGFloat = 40
    }
}

// MARK: - Preview data

enum ProgressPreviewData {
    /// The candle project as in 54:586: shots 1–3 filmed, shot 4 planned, shot 5 not planned.
    static var project: Project {
        var project = MockData.project
        let shots = project.analysis.shots
        func take(_ shot: Int, kept: Bool, score: Int? = nil) -> Take {
            Take(id: UUID(), shotID: shots[shot].id, videoPath: "/dev/null",
                 score: score.map { TakeScore(framing: 92, move: 81, timing: 84, total: $0) }, isKept: kept)
        }
        project.takes = [take(0, kept: false), take(0, kept: true), take(1, kept: true), take(2, kept: true, score: 86)]
        if shots.count > 3 { PlanProgress.markPlanReady(shots[3].id) }
        return project
    }
}

#Preview {
    let services = Services.mock
    let project = ProgressPreviewData.project
    Task { await services.store.save(project) }
    return NavigationStack { ProjectProgressView(projectID: project.id) {} }
        .environment(AppRouter())
        .environment(\.services, services)
}
