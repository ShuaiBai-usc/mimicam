// Owner: P3. Task cards: Docs/tasks/P3-03.md (screen), P3-02 (views), P3-05 (long-press), P3-06 (move)
// Figma: Plan · Scene (53:302), Lights (53:447), Move (53:585), Ready (53:883),
// Item selected (53:722), Item removed (95:1319), Move playing (74:1527).
// Keep the type name: the router uses it.

import SwiftUI

enum PlanTab: Hashable {
    case scene, lights, move
}

struct PlanView: View {
    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router

    /// From the route. Nil only in previews or if the router has not been updated:
    /// then the newest project and its first shot are shown.
    var projectID: UUID? = nil
    var shotID: UUID? = nil
    /// True when Gear check shows this screen behind its sheet: no interaction.
    var isBehindSheet = false

    @State private var project: Project?
    @State private var currentShotID: UUID?
    @State private var tab: PlanTab = .scene
    @State private var preset: PlanViewPreset = .free
    /// Checked rows per shot: "s<index>" for setup steps, "l<light id>" for lights.
    @State private var checked: [UUID: Set<String>] = [:]
    @State private var moveProgress: Double = 0
    @State private var isPlaying = false
    @State private var selectedSubject: Subject?
    @State private var lastRemoval: Removal?

    private struct Removal: Equatable {
        let shotID: UUID
        let subject: Subject
        let index: Int
    }

    private var shot: Shot? {
        guard let project else { return nil }
        return project.analysis.shots.first { $0.id == currentShotID } ?? project.analysis.shots.first
    }

    private var isOutdoors: Bool { PlanSceneBuilder.isOutdoors(project?.room) }

    var body: some View {
        VStack(spacing: 0) {
            navBar
            if let project, let shot {
                content(project: project, shot: shot)
            } else {
                // DESIGN-GAP: no loading state in Figma; the store answers at once.
                Spacer()
            }
        }
        .background(DS.Palette.paper)
        .toolbar(.hidden, for: .navigationBar)
        .allowsHitTesting(!isBehindSheet)
        .task { await load() }
        .task(id: isPlaying) { await play() }
        .task(id: lastRemoval) {
            // The Undo toast stays for 4 s (not in the task card; long enough to reach Undo).
            guard lastRemoval != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.35)) { lastRemoval = nil } }
        }
        .mimicamSheet(isPresented: removeSheetShown, height: PlanLayout.removeSheetHeight) {
            if let subject = selectedSubject {
                RemoveSubjectSheet(label: subject.label,
                                   onKeep: { selectedSubject = nil },
                                   onRemove: { remove(subject) })
            }
        }
    }

    // MARK: Nav bar

    private var navBar: some View {
        HStack {
            IconButton(icon: "icon-back", label: "Back") { goBack() }
            Spacer()
            // DESIGN-GAP: Figma shows the more button but no menu. It holds the one
            // action the plan needs that has no other way in: back to Gear check.
            Menu {
                Button("Change gear") { openGearCheck() }
            } label: {
                Image("icon-more")
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: DS.Size.iconNav, height: DS.Size.iconNav)
                    .foregroundStyle(DS.Palette.ink)
                    .frame(width: DS.Size.navButton, height: DS.Size.navButton)
                    .background(DS.Palette.mist, in: Circle())
            }
            .accessibilityLabel("More")
        }
        .overlay {
            Text(shot.map { "Shot \($0.index)" } ?? "")
                .font(DS.Typography.navTitle)
                .foregroundStyle(DS.Palette.ink)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, DS.Spacing.m)
        .frame(height: DS.Size.navBarHeight)
    }

    // MARK: Content

    private func content(project: Project, shot: Shot) -> some View {
        let done = doneCount(shot)
        let total = totalCount(shot)
        let isReady = total > 0 && done == total
        return VStack(spacing: 0) {
            VStack(spacing: DS.Spacing.m) {
                ShotSwitcher(project: project, currentID: shot.id) { switchShot(to: $0) }
                card(project: project, shot: shot)
                SegmentedControl(selection: $tab, options: [(.scene, "Scene"), (.lights, "Lights"), (.move, "Move")])
                // DESIGN-GAP: Figma's tabs carry cube / sun / route icons; DS SegmentedControl is text only.
            }
            .padding(.top, DS.Spacing.s)
            .padding(.horizontal, DS.Spacing.screen)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if isReady && tab != .move {
                        ReadyBanner(done: done, total: total)
                            .padding(.bottom, DS.Spacing.s)
                    }
                    switch tab {
                    case .scene: sceneRows(shot)
                    case .lights: lightRows(shot)
                    case .move:
                        MovePanel(plan: shot.plan, gear: project.gear, progress: $moveProgress, isPlaying: $isPlaying)
                            .padding(.top, DS.Spacing.s)
                    }
                }
                .padding(.top, DS.Spacing.m)
                .padding(.horizontal, DS.Spacing.screen)
            }
            .scrollIndicators(.hidden)

            footer(project: project, shot: shot, isReady: isReady)
        }
    }

    private func card(project: Project, shot: Shot) -> some View {
        PlanSceneView(plan: shot.plan, room: project.room, preset: preset,
                      markers: markers(for: shot, room: project.room),
                      highlightedSubject: selectedSubject?.id,
                      showsMovePath: tab == .move,
                      moveProgress: tab == .move ? moveProgress : nil,
                      onLongPressSubject: { id in longPressed(id, in: shot) })
            .frame(height: PlanLayout.cardHeight)
            .overlay(alignment: .topLeading) {
                PlanViewPicker(selection: $preset)
                    .padding(DS.Spacing.sm)
            }
            .overlay(alignment: .bottomTrailing) {
                ShotThumbnail(path: shot.thumbnailPath)
                    .frame(width: PlanLayout.referenceInset.width, height: PlanLayout.referenceInset.height)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb))
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.thumb)
                        .strokeBorder(DS.Palette.paperMuted, lineWidth: DS.Size.hairline))
                    .padding(DS.Spacing.sm)
                    .allowsHitTesting(false)
            }
    }

    // MARK: Checklists

    private func sceneRows(_ shot: Shot) -> some View {
        ForEach(Array(shot.plan.setupSteps.enumerated()), id: \.offset) { index, step in
            let key = "s\(index)"
            ChecklistRow(number: index + 1, title: step, isDone: isChecked(key, shot)) { toggle(key, shot) }
        }
    }

    private func lightRows(_ shot: Shot) -> some View {
        ForEach(Array(shot.plan.lights.enumerated()), id: \.element.id) { index, light in
            let key = "l\(light.id.uuidString)"
            ChecklistRow(number: index + 1, title: PlanFormat.lightTitle(light, outdoors: isOutdoors),
                         detail: light.note, isDone: isChecked(key, shot)) { toggle(key, shot) }
        }
    }

    private func isChecked(_ key: String, _ shot: Shot) -> Bool { checked[shot.id]?.contains(key) == true }

    private func toggle(_ key: String, _ shot: Shot) {
        withAnimation(.smooth(duration: 0.35)) {
            var set = checked[shot.id] ?? []
            if set.contains(key) { set.remove(key) } else { set.insert(key) }
            checked[shot.id] = set
        }
    }

    private func totalCount(_ shot: Shot) -> Int { shot.plan.setupSteps.count + shot.plan.lights.count }

    private func doneCount(_ shot: Shot) -> Int {
        let set = checked[shot.id] ?? []
        let steps = shot.plan.setupSteps.indices.filter { set.contains("s\($0)") }.count
        let lights = shot.plan.lights.filter { set.contains("l\($0.id.uuidString)") }.count
        return steps + lights
    }

    // MARK: Markers

    /// Numbers in the 3D view that match the checklist rows of the current tab.
    private func markers(for shot: Shot, room: RoomScan?) -> [PlanMarker] {
        let plan = shot.plan
        switch tab {
        case .move:
            return []
        case .lights:
            let space = PlanSceneBuilder.space(for: plan, room: room)
            return plan.lights.enumerated().map { index, light in
                let p = PlanSceneBuilder.drawnPosition(of: light, space: space)
                return PlanMarker(number: index + 1, position: Vec3(x: Double(p.x), y: Double(p.y), z: Double(p.z)))
            }
        case .scene:
            return plan.setupSteps.enumerated().compactMap { index, step in
                anchor(for: step, in: plan).map { PlanMarker(number: index + 1, position: $0) }
            }
        }
    }

    /// Where a setup step happens, read from its words: the phone, a named subject or
    /// the table. Steps that name none of these get no marker.
    private func anchor(for step: String, in plan: ShotPlan) -> Vec3? {
        let text = step.lowercased()
        if ["phone", "tripod", "camera", "overhead"].contains(where: { text.contains($0) }) {
            return plan.camera.position
        }
        for subject in plan.subjects {
            let label = subject.label.lowercased()
            let lastWord = label.split(separator: " ").last.map(String.init) ?? label
            if text.contains(label) || text.contains(lastWord) {
                var p = subject.position
                if subject.kind == .person { p.y = Double(PlanSceneBuilder.defaultFloorY) + 1.7 }
                return p
            }
        }
        if text.contains("table") { return Vec3(x: 0, y: 0, z: 0) }
        return nil
    }

    // MARK: Footer

    private func footer(project: Project, shot: Shot, isReady: Bool) -> some View {
        VStack(spacing: DS.Spacing.sm) {
            if let removal = lastRemoval, removal.shotID == shot.id {
                UndoToast(text: "\(removal.subject.label) removed") { undo(removal) }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            // Start shooting works before Ready too (P3-03); Ready turns it Signal.
            Button("Start shooting") {
                router.open(.capture(projectID: project.id, shotID: shot.id))
            }
            .buttonStyle(MimicamButtonStyle(kind: isReady ? .signal : .primary))

            HStack(spacing: DS.Spacing.s) {
                Button("Later") { goBack() }
                if isReady {
                    Text("·").foregroundStyle(DS.Palette.mute)
                    // TODO(P3-03): Capture has no outline-only mode in the contract yet;
                    // this opens the normal capture. Ask P4.
                    Button("Outline only") { router.open(.capture(projectID: project.id, shotID: shot.id)) }
                }
            }
            .font(DS.Typography.button)
            .foregroundStyle(DS.Palette.graphite)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.s)
        .padding(.bottom, DS.Spacing.s)
    }

    // MARK: Long-press remove (P3-05)

    private var removeSheetShown: Binding<Bool> {
        Binding(get: { selectedSubject != nil }, set: { if !$0 { selectedSubject = nil } })
    }

    private func longPressed(_ id: UUID, in shot: Shot) {
        guard !isBehindSheet,
              let subject = shot.plan.subjects.first(where: { $0.id == id }), subject.removable else { return }
        isPlaying = false
        selectedSubject = subject
    }

    private func remove(_ subject: Subject) {
        selectedSubject = nil
        guard var project, let shotIndex = project.analysis.shots.firstIndex(where: { $0.id == shot?.id }),
              let index = project.analysis.shots[shotIndex].plan.subjects.firstIndex(where: { $0.id == subject.id })
        else { return }
        let shotID = project.analysis.shots[shotIndex].id
        project.analysis.shots[shotIndex].plan.subjects.remove(at: index)
        save(project)
        withAnimation(.smooth(duration: 0.35)) {
            lastRemoval = Removal(shotID: shotID, subject: subject, index: index)
        }
    }

    private func undo(_ removal: Removal) {
        guard var project, let shotIndex = project.analysis.shots.firstIndex(where: { $0.id == removal.shotID }) else { return }
        var subjects = project.analysis.shots[shotIndex].plan.subjects
        subjects.insert(removal.subject, at: min(removal.index, subjects.count))
        project.analysis.shots[shotIndex].plan.subjects = subjects
        save(project)
        withAnimation(.smooth(duration: 0.35)) { lastRemoval = nil }
    }

    private func save(_ updated: Project) {
        var updated = updated
        updated.updatedAt = Date()
        project = updated
        Task { await services.store.save(updated) }
    }

    // MARK: Move playback (P3-06)

    /// Plays the phone from the start to the end pose over the move's duration.
    @MainActor
    private func play() async {
        guard isPlaying, let duration = shot?.plan.move.duration, duration > 0 else { return }
        if moveProgress >= 1 { moveProgress = 0 }
        let start = Date()
        let from = moveProgress
        while isPlaying && !Task.isCancelled {
            let t = from + Date().timeIntervalSince(start) / duration
            if t >= 1 {
                moveProgress = 1
                isPlaying = false
                break
            }
            moveProgress = t
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    // MARK: Navigation and data

    private func switchShot(to id: UUID) {
        guard id != currentShotID else { return }
        isPlaying = false
        moveProgress = 0
        selectedSubject = nil
        currentShotID = id
    }

    private func goBack() {
        if !router.path.isEmpty { router.path.removeLast() }
    }

    private func openGearCheck() {
        guard let project, let shot else { return }
        router.open(.gearCheck(projectID: project.id, shotID: shot.id))
    }

    @MainActor
    private func load() async {
        let projects = await services.store.loadAll()
        let found = projects.first { $0.id == projectID } ?? projects.first
        // Previews and a store without projects fall back to the bundled demo project.
        let loaded = found ?? MockData.project
        project = loaded
        if currentShotID == nil {
            currentShotID = loaded.analysis.shots.first { $0.id == shotID }?.id ?? loaded.analysis.shots.first?.id
        }
    }
}

#Preview {
    PlanView()
        .environment(\.services, .mock)
        .environment(AppRouter())
}
