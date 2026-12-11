// Owner: P2. Task card: Docs/tasks/P2-04.md
// Figma: Project · shots (52:110)
//
// Project hub: filmstrip of every shot, one row per shot with its time range,
// line and status, and "Plan shot N" for the selected shot.
//
// Also (history-projects PR): the filmstrip keeps one card size and scrolls
// sideways, the selected card plays its shot from the reference video and opens
// a bigger preview, and the more menu renames, deletes or makes a new project
// from chosen shots. Straight after Reading, every shot starts ticked and the
// user keeps only the ones they want before the project is used.

import SwiftUI

struct ShotListView: View {
    let projectID: UUID

    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    @State private var project: Project?
    @State private var selectedID: UUID?
    @State private var isMorePresented = false
    @State private var isRenaming = false
    @State private var renameText = ""
    @State private var isDeleteConfirmPresented = false
    /// Non-nil while picking shots for a new project.
    @State private var chosen: Set<UUID>?
    /// True when this is a just-analyzed project: picking trims it in place instead of
    /// making a second project.
    @State private var isPickingNewProject = false
    @State private var previewShot: Shot?

    private var isChoosing: Bool { chosen != nil }
    private var referenceURL: URL? {
        guard let path = project?.referenceVideoPath, FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    private var shots: [Shot] { project?.analysis.shots ?? [] }
    private var selected: Shot? { shots.first { $0.id == selectedID } ?? shots.first }

    var body: some View {
        VStack(spacing: 0) {
            navBar
            if let project {
                filmstrip
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.top, Layout.filmstripTop)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(shots) { shot in
                            row(shot, status: ShotStatus.of(shot, in: project))
                        }
                    }
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.top, Layout.listTop)
                }
                .scrollIndicators(.hidden)
                if isPickingNewProject { useShotsButton } else if isChoosing { makeProjectButton } else { planButton }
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
                // DESIGN-GAP: Figma has no rename screen; same form as Project progress.
                RenameProjectForm(text: $renameText,
                                  onCancel: { isMorePresented = false },
                                  onSave: { rename() })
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
                    },
                    onChooseShots: {
                        isMorePresented = false
                        withAnimation(.smooth(duration: 0.35)) { chosen = Set(shots.map(\.id)) }
                    })
            }
        }
        .onChange(of: isMorePresented) { _, isPresented in
            if !isPresented { isRenaming = false }
        }
        .sheet(item: $previewShot) { shot in
            ShotPreviewSheet(shot: shot, referenceURL: referenceURL)
                .presentationDetents([.large])
                .presentationCornerRadius(DS.Radius.sheet)
                .presentationBackground(DS.Palette.paper)
        }
        .overlay {
            if isDeleteConfirmPresented {
                DeleteProjectConfirm(onCancel: { isDeleteConfirmPresented = false },
                                     onDelete: { deleteProject() })
            }
        }
        .animation(.smooth(duration: 0.35), value: isDeleteConfirmPresented)
    }

    private func load() async {
        project = await services.store.loadAll().first { $0.id == projectID }
        guard let project, selectedID == nil else { return }
        // Straight from Reading: every shot starts chosen and the user unticks the ones
        // they don't want before the project is used.
        if ShotPick.consume(projectID), project.analysis.shots.count > 1 {
            isPickingNewProject = true
            chosen = Set(project.analysis.shots.map(\.id))
        }
        // Start on the first shot that has not been filmed yet.
        selectedID = (project.analysis.shots.first { ShotStatus.of($0, in: project) == .notPlanned }
                      ?? project.analysis.shots.first)?.id
    }

    // MARK: Nav bar

    private var navBar: some View {
        HStack {
            if isChoosing && !isPickingNewProject {
                IconButton(icon: "icon-x", label: "Cancel") {
                    withAnimation(.smooth(duration: 0.35)) { chosen = nil }
                }
            } else {
                IconButton(icon: "icon-back", label: "Back") { router.path.removeLast() }
            }
            Spacer()
            if isChoosing {
                Color.clear.frame(width: DS.Size.navButton, height: DS.Size.navButton)
            } else {
                // The more button from 52:110 opens P5's Project more menu (74:893),
                // plus "New project from shots".
                IconButton(icon: "icon-more", label: "More") { isMorePresented = true }
                    .disabled(project == nil)
            }
        }
        .overlay {
            // DESIGN-GAP: "Choose shots" title while picking; no frame for this mode.
            Text(isChoosing ? "Choose shots" : (project?.analysis.title ?? ""))
                .font(DS.Typography.navTitle)
                .foregroundStyle(DS.Palette.ink)
                .lineLimit(1)
                .padding(.horizontal, DS.Size.navButton + DS.Spacing.s)
        }
        .frame(height: DS.Size.navBarHeight)
        .padding(.horizontal, DS.Spacing.screen)
    }

    // MARK: Filmstrip

    /// One card size whatever the shot count; more than five scroll sideways.
    /// The selected card plays its shot; tapping it again opens the big preview.
    private var filmstrip: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                LazyHStack(spacing: DS.Spacing.xs) {
                    ForEach(shots) { shot in
                        filmstripCard(shot).id(shot.id)
                    }
                }
            }
            .scrollIndicators(.hidden)
            // Cards scroll out to the screen edge instead of stopping at the margin.
            .scrollClipDisabled()
            .frame(height: Layout.filmstripHeight)
            .onChange(of: selectedID) { _, id in
                guard let id else { return }
                withAnimation(.smooth(duration: 0.35)) { reader.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func filmstripCard(_ shot: Shot) -> some View {
        let isSelected = !isChoosing && shot.id == selected?.id
        let isOn = chosen?.contains(shot.id) ?? true
        return Button {
            if isChoosing {
                toggle(shot)
            } else if isSelected {
                previewShot = shot
            } else {
                selectedID = shot.id
            }
        } label: {
            Color.clear
                .frame(width: Layout.filmstripCardWidth, height: Layout.filmstripHeight)
                .overlay { ShotThumbnail(path: shot.thumbnailPath) }
                .overlay {
                    // DESIGN-GAP: Figma shows still frames. The selected shot plays its
                    // part of the reference video so shots can be told apart.
                    if isSelected, let referenceURL {
                        LoopingVideo(url: referenceURL, range: shot.start...shot.end)
                            .id(shot.id)
                            .allowsHitTesting(false)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    Text("\(shot.index)")
                        .font(DS.Typography.marker)
                        .foregroundStyle(DS.Palette.paper)
                        .shadow(color: DS.Palette.ink.opacity(0.6), radius: 2)
                        .padding(DS.Spacing.xs)
                }
                .overlay {
                    if isSelected || (isChoosing && isOn) {
                        RoundedRectangle(cornerRadius: DS.Radius.thumb, style: .continuous)
                            .strokeBorder(DS.Palette.signal, lineWidth: Layout.selectedBorder)
                    }
                }
                .opacity(isOn ? 1 : DS.Opacity.unfilmed)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Shot \(shot.index)")
        .accessibilityHint(isSelected ? "Opens a preview" : "")
        .accessibilityAddTraits(isSelected || (isChoosing && isOn) ? .isSelected : [])
    }

    // MARK: Rows

    private func row(_ shot: Shot, status: ShotStatus) -> some View {
        Button {
            if isChoosing { toggle(shot) } else { selectedID = shot.id }
        } label: {
            HStack(alignment: .top, spacing: DS.Spacing.row) {
                ShotThumbnail(path: shot.thumbnailPath)
                    .frame(width: DS.Size.detectedThumb.width, height: DS.Size.detectedThumb.height)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb / 2, style: .continuous))
                    .onTapGesture {
                        // Tapping the small frame previews that shot.
                        if isChoosing { toggle(shot) } else { previewShot = shot }
                    }

                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.s) {
                        Text("Shot \(shot.index)")
                            .font(DS.Typography.projectTitle)
                            .foregroundStyle(DS.Palette.ink)
                        Text(meta(shot, status: status))
                            .font(DS.Typography.detail)
                            .foregroundStyle(DS.Palette.mute)
                    }
                    Text(shot.summary)
                        .font(DS.Typography.subtitle)
                        .foregroundStyle(DS.Palette.graphite)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                indicator(for: shot, status: status)
                    .frame(maxHeight: DS.Size.detectedThumb.height)
            }
            .padding(.vertical, DS.Spacing.row)
            .overlay(alignment: .bottom) {
                Rectangle().fill(DS.Palette.line).frame(height: DS.Size.hairline)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(shot.id == selected?.id ? .isSelected : [])
    }

    /// "0:04 · 3.0s"; filmed shots add the take count.
    private func meta(_ shot: Shot, status: ShotStatus) -> String {
        let start = Int(shot.start.rounded(.down))
        var text = String(format: "%d:%02d · %.1fs", start / 60, start % 60, shot.duration)
        if case .filmed(let takes) = status {
            // DESIGN-GAP: Figma shows only the check for a filmed shot; the take count
            // (P2-04 acceptance) is added to this line.
            text += takes == 1 ? " · 1 take" : " · \(takes) takes"
        }
        return text
    }

    @ViewBuilder
    private func indicator(for shot: Shot, status: ShotStatus) -> some View {
        if let chosen {
            // DESIGN-GAP: picking shots. Signal disc with a check when chosen, empty ring when not.
            if chosen.contains(shot.id) {
                Image("icon-check")
                    .renderingMode(.template)
                    .resizable()
                    .padding(Layout.ringDotInset / 1.5)
                    .foregroundStyle(DS.Palette.paper)
                    .frame(width: DS.Size.icon, height: DS.Size.icon)
                    .background(DS.Palette.signal, in: Circle())
                    .accessibilityLabel("Chosen")
            } else {
                Circle()
                    .strokeBorder(DS.Palette.mute.opacity(0.6), lineWidth: Layout.ringWidth / 2)
                    .frame(width: DS.Size.icon, height: DS.Size.icon)
                    .accessibilityLabel("Not chosen")
            }
        } else if shot.id == selected?.id {
            // Selected: Signal ring with a dot (Shot 3 in 52:110).
            Circle()
                .strokeBorder(DS.Palette.signal, lineWidth: Layout.ringWidth)
                .overlay { Circle().fill(DS.Palette.signal).padding(Layout.ringDotInset) }
                .frame(width: DS.Size.icon, height: DS.Size.icon)
        } else if case .filmed = status {
            Image("icon-check")
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.icon, height: DS.Size.icon)
                .foregroundStyle(DS.Palette.ink)
                .accessibilityLabel("Filmed")
        } else if status == .planReady {
            // DESIGN-GAP: Figma has no "plan ready" state. A Mute check in the empty ring.
            Circle()
                .strokeBorder(DS.Palette.line, lineWidth: Layout.ringWidth / 2)
                .overlay {
                    Image("icon-check")
                        .renderingMode(.template)
                        .resizable()
                        .padding(Layout.ringDotInset)
                        .foregroundStyle(DS.Palette.mute)
                }
                .frame(width: DS.Size.icon, height: DS.Size.icon)
                .accessibilityLabel("Plan ready")
        } else {
            Circle()
                .strokeBorder(DS.Palette.mute.opacity(0.6), lineWidth: Layout.ringWidth / 2)
                .frame(width: DS.Size.icon, height: DS.Size.icon)
                .accessibilityLabel("Not planned")
        }
    }

    // MARK: Plan button

    private var planButton: some View {
        Button("Plan shot \(selected?.index ?? 1)") {
            guard let selected else { return }
            router.open(.analyzing(projectID: projectID, shotID: selected.id))
        }
        .buttonStyle(MimicamButtonStyle(kind: .primary))
        .disabled(selected == nil)
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.sm)
        .padding(.bottom, DS.Spacing.s)
    }

    // MARK: Pick shots for a just-analyzed project

    private var useShotsButton: some View {
        let count = chosen?.count ?? 0
        let title = count == shots.count ? "Use all \(count) shots"
            : (count == 1 ? "Use 1 shot" : "Use \(count) shots")
        return Button(title) { useChosenShots() }
            .buttonStyle(MimicamButtonStyle(kind: .primary))
            .disabled(count == 0)
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.sm)
            .padding(.bottom, DS.Spacing.s)
    }

    /// Keeps only the chosen shots in this project, so progress, "Edit ready" and the
    /// auto edit count just them. Shot numbers stay as in the original video.
    private func useChosenShots() {
        guard var updated = project, let chosen, !chosen.isEmpty else { return }
        let dropped = updated.analysis.shots.filter { !chosen.contains($0.id) }
        updated.analysis.shots.removeAll { !chosen.contains($0.id) }
        updated.takes.removeAll { !chosen.contains($0.shotID) }
        updated.updatedAt = Date()
        // A new project's thumbnails are its own files; drop the unused ones.
        for path in dropped.compactMap(\.thumbnailPath) where !path.hasPrefix(Bundle.main.bundlePath) {
            try? FileManager.default.removeItem(atPath: path)
        }
        withAnimation(.smooth(duration: 0.35)) {
            project = updated
            self.chosen = nil
            isPickingNewProject = false
            if let selectedID, !chosen.contains(selectedID) { self.selectedID = updated.analysis.shots.first?.id }
        }
        Task { await services.store.save(updated) }
    }

    // MARK: New project from chosen shots

    private var makeProjectButton: some View {
        let count = chosen?.count ?? 0
        return Button(count == 1 ? "Make project with 1 shot" : "Make project with \(count) shots") {
            makeProject()
        }
        .buttonStyle(MimicamButtonStyle(kind: .primary))
        .disabled(count == 0)
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.sm)
        .padding(.bottom, DS.Spacing.s)
    }

    private func toggle(_ shot: Shot) {
        guard var current = chosen else { return }
        if current.contains(shot.id) { current.remove(shot.id) } else { current.insert(shot.id) }
        chosen = current
    }

    /// Saves the chosen shots as a new project and swaps this screen for its shot list,
    /// so Back still goes where it went before. The original project stays as it is.
    private func makeProject() {
        guard let project, let chosen, !chosen.isEmpty else { return }
        let new = ProjectActions.project(from: project, keeping: chosen)
        Task {
            await services.store.save(new)
            self.chosen = nil
            var path = router.path
            if !path.isEmpty { path.removeLast() }
            path.append(Route.shotList(projectID: new.id))
            router.path = path
        }
    }

    // MARK: Rename and delete

    private var keptTakeURLs: [URL] {
        guard let project else { return [] }
        return project.analysis.shots.compactMap { LiveEditService.keptTake(for: $0, in: project) }
            .map { URL(fileURLWithPath: $0.videoPath) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func rename() {
        guard let current = project else { return }
        let title = renameText
        isMorePresented = false
        Task {
            if let updated = await ProjectActions.rename(current, to: title, store: services.store) {
                project = updated
            }
        }
    }

    private func deleteProject() {
        guard let project else { return }
        Task {
            await ProjectActions.delete(project, store: services.store)
            isDeleteConfirmPresented = false
            router.popToRoot()
        }
    }

    // TOKEN-REQUEST (P1): read from 52:110, not in DS yet.
    private enum Layout {
        static let filmstripTop: CGFloat = 18
        static let filmstripHeight: CGFloat = 92
        /// Five cards fill the 345 pt row in 52:110 ((345 - 4 x 4) / 5); every count keeps this width.
        static let filmstripCardWidth: CGFloat = 65.8
        static let moreSheetHeight: CGFloat = 460
        static let listTop: CGFloat = 8
        static let selectedBorder: CGFloat = 3
        static let ringWidth: CGFloat = 3
        static let ringDotInset: CGFloat = 6
    }
}

// MARK: - Pick request from Reading

/// Projects that Reading just made, so their shot list opens in pick mode once.
/// In memory only, touched from views on the main thread: a project left without
/// picking keeps every shot.
enum ShotPick {
    private static var pending: Set<UUID> = []

    static func request(_ projectID: UUID) { pending.insert(projectID) }

    static func consume(_ projectID: UUID) -> Bool { pending.remove(projectID) != nil }
}

// MARK: - Shot preview (DESIGN-GAP: no frame; plain sheet)

/// The shot's part of the reference video, big and looping, with its time and line.
/// Without the reference video on disk the still frame is shown instead.
private struct ShotPreviewSheet: View {
    let shot: Shot
    let referenceURL: URL?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.m) {
            SheetHeader(title: "Shot \(shot.index)") { dismiss() }
            Color.clear
                .aspectRatio(9 / 16, contentMode: .fit)
                .frame(maxHeight: Self.playerMaxHeight)
                .overlay {
                    if let referenceURL {
                        LoopingVideo(url: referenceURL, range: shot.start...shot.end)
                    } else {
                        ShotThumbnail(path: shot.thumbnailPath)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous))
                .frame(maxWidth: .infinity)
            Text(Self.timeLine(shot))
                .font(DS.Typography.detail)
                .foregroundStyle(DS.Palette.mute)
            Text(shot.summary)
                .font(DS.Typography.body)
                .foregroundStyle(DS.Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.top, DS.Spacing.l)
        .padding(.horizontal, DS.Spacing.screen)
    }

    // TOKEN-REQUEST (P1): no frame for this sheet.
    private static let playerMaxHeight: CGFloat = 520

    /// "0:04 – 0:07 · 3.0s · Push in · Close-up"
    static func timeLine(_ shot: Shot) -> String {
        func clock(_ seconds: Double) -> String {
            let whole = Int(seconds.rounded(.down))
            return String(format: "%d:%02d", whole / 60, whole % 60)
        }
        return "\(clock(shot.start)) – \(clock(shot.end)) · " + String(format: "%.1fs", shot.duration)
            + " · \(LibraryFormat.move(shot.plan.move.type)) · \(LibraryFormat.shotType(shot.plan.shotType))"
    }
}

#Preview {
    let services = Services.mock
    var project = MockData.project
    for index in project.analysis.shots.indices {
        project.analysis.shots[index].thumbnailPath = DiscoverCatalog.imagePath("discover-candle-\(min(index + 1, 4))")
    }
    let id = project.id
    Task { await services.store.save(project) }
    return NavigationStack { ShotListView(projectID: id) }
        .environment(AppRouter())
        .environment(\.services, services)
}
