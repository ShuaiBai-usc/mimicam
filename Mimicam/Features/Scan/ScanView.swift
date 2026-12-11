// Scan your space: every route into shooting passes through here (PRD SC-1).
// Indoors: RoomPlan scan on LiDAR iPhones, plane detection on others, or one of the
// user's saved spaces (SavedSpaces.swift). Outdoors: no room to scan, so it checks the
// light and finds the sun.
// Owner: P4. Task cards: Docs/tasks/P4-01.md, P4-06.md, P4-07.md
// Figma: 01b Scan your space (193:2333): intro 193:2196, scanning 193:2459,
//        Your space 193:2966.
//
// DESIGN-GAPs (P1 to add frames):
// - Indoors / Outdoors switch on the intro card (existing SegmentedControl).
// - Done button while scanning: RoomPlan does not end a scan by itself.
// - Plane-detection fallback and the outdoor light check reuse the camera with one pill.
// - Intro background is Night: the camera cannot run under the card before RoomPlan starts.
// - Saved spaces list on the intro card (pick one to skip the scan; rename / delete from
//   its menu), and the name prompt when saving a space. No frames for either.

import SwiftUI

struct ScanView: View {
    let projectID: UUID
    let shotID: UUID

    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    private let outdoor = OutdoorSession.shared

    enum Place: Hashable {
        case indoors, outdoors
    }

    enum Stage: Equatable {
        case intro
        case roomPlan
        case planeFallback
        case checkingLight
        case processing
        case summary
    }

    @State private var place: Place = .indoors
    @State private var stage: Stage = .intro
    @State private var project: Project?
    @State private var room: RoomScan?
    @State private var light: LightReading?
    @State private var planChanged = false
    @State private var roomCapture: RoomCaptureController?
    /// What a scan in this visit left for saving it: the guide link and a photo.
    @State private var scanned: ScannedSpace?
    /// The saved space in use: picked on the intro card, or just saved from the summary.
    @State private var savedSpace: SavedSpace?
    @State private var naming = false
    @State private var nameText = ""
    @State private var isSaving = false
    @State private var renaming: SavedSpace?
    @State private var deleting: SavedSpace?

    private let spaces = SavedSpaceStore.shared

    private struct ScannedSpace {
        var link: SceneLink?
        var photo: UIImage?
    }

    init(projectID: UUID = MockData.project.id, shotID: UUID = MockData.analysis.shots.first?.id ?? UUID()) {
        self.projectID = projectID
        self.shotID = shotID
    }

    private var live: ARCaptureService? { services.capture as? ARCaptureService }

    private var shot: Shot? {
        project?.analysis.shots.first { $0.id == shotID } ?? project?.analysis.shots.first
    }

    var body: some View {
        Group {
            switch stage {
            case .intro:
                intro
            case .roomPlan:
                roomPlanStage
            case .planeFallback:
                cameraStage(pill: fallbackPill, canFinish: live?.pose != nil) { finishPlaneFallback() }
            case .checkingLight:
                cameraStage(pill: "Hold the phone up where you'll shoot", canFinish: false) {}
            case .processing:
                // DESIGN-GAP: no frame while RoomPlan builds the model. The capture view
                // stays on screen underneath so RoomPlan can finish.
                ZStack {
                    if let roomCapture {
                        RoomCaptureContainer(controller: roomCapture).ignoresSafeArea()
                    }
                    DS.Palette.night.opacity(0.6).ignoresSafeArea()
                    ProgressView().tint(DS.Palette.paper)
                }
            case .summary:
                if let room {
                    YourSpaceView(room: room, plan: shot?.plan, light: light, isOutdoor: place == .outdoors,
                                  sun: outdoor.sun, goldenHour: outdoor.goldenHour, planChanged: planChanged,
                                  savedName: savedSpace?.name,
                                  onSave: place == .indoors && savedSpace == nil && !isSaving ? { askName() } : nil,
                                  onBack: { stage = .intro },
                                  onContinue: { router.open(.gearCheck(projectID: projectID, shotID: shot?.id ?? shotID)) })
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        .alert("Name this space", isPresented: $naming) {
            TextField("Living room", text: $nameText)
            Button("Save") { saveSpace(named: nameText) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Next time you shoot here, pick it instead of scanning again.")
        }
        .alert("Rename space", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $nameText)
            Button("Save") {
                if let renaming { spaces.rename(renaming.id, to: nameText) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(deleting.map { "Delete \"\($0.name)\"?" } ?? "",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let deleting { spaces.delete(deleting.id) }
            }
        }
        .task {
            let stored = await services.store.loadAll().first(where: { $0.id == projectID })
            project = stored ?? MockData.project
        }
        .onDisappear {
            roomCapture?.cancel()
            // Only stop the shared AR session if this screen is using it. Pushing Capture
            // runs Capture's onAppear (which starts the session) before this onDisappear,
            // so an unconditional stop froze the capture preview.
            if stage == .planeFallback || stage == .checkingLight {
                live?.stop()
            }
        }
    }

    // MARK: Intro (193:2196)

    private var intro: some View {
        ZStack(alignment: .bottom) {
            DS.Palette.night.ignoresSafeArea()
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                SegmentedControl(selection: $place, options: [(Place.indoors, "Indoors"), (Place.outdoors, "Outdoors")])
                Text(place == .indoors ? "Scan your space" : "Check your light")
                    .font(DS.Typography.title)
                    .foregroundStyle(DS.Palette.ink)
                Text(place == .indoors ? "One slow pan, so the plan fits your room, not theirs."
                                       : "Stand where you'll shoot. mimicam finds the sun so the plan fits it.")
                    .font(DS.Typography.subtitle)
                    .foregroundStyle(DS.Palette.mute)
                Button(place == .indoors ? "Start scan" : "Check light") { start() }
                    .buttonStyle(MimicamButtonStyle(kind: .primary))
                    .padding(.top, DS.Spacing.xs)
                if place == .indoors, !spaces.spaces.isEmpty {
                    savedSpaceList
                } else if place == .indoors, AppConfig.isDemoMode {
                    // Demo builds with nothing saved yet: the demo room stands in.
                    Button("Use saved space") { useDemoRoom() }
                        .font(DS.Typography.action)
                        .foregroundStyle(DS.Palette.ink)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(DS.Spacing.card)
            .background(DS.Palette.paper, in: RoundedRectangle(cornerRadius: DS.Radius.panel))
            .padding(.horizontal, DS.Spacing.m)
            .padding(.bottom, DS.Spacing.s)
        }
        .overlay(alignment: .topLeading) { closeButton }
    }

    // MARK: Saved spaces (DESIGN-GAP: no frame)

    private var savedSpaceList: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.s) {
            Text("OR SHOOT IN A SAVED SPACE")
                .font(DS.Typography.caption)
                .tracking(DS.Tracking.caption)
                .foregroundStyle(DS.Palette.mute)
                .padding(.top, DS.Spacing.s)
            ScrollView {
                VStack(spacing: DS.Spacing.s) {
                    ForEach(spaces.spaces) { space in
                        savedSpaceRow(space)
                    }
                }
            }
            .frame(maxHeight: DS.Size.recentThumbHeight + DS.Spacing.l)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func savedSpaceRow(_ space: SavedSpace) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            Button { useSaved(space) } label: {
                HStack(spacing: DS.Spacing.sm) {
                    SavedSpaceThumb(image: spaces.photo(for: space))
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        Text(space.name)
                            .font(DS.Typography.rowTitle)
                            .foregroundStyle(DS.Palette.ink)
                            .lineLimit(1)
                        Text(detail(for: space))
                            .font(DS.Typography.detail)
                            .foregroundStyle(DS.Palette.mute)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                Button("Rename", systemImage: "pencil") {
                    nameText = space.name
                    renaming = space
                }
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = space }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(DS.Palette.graphite)
                    .frame(width: DS.Size.iconButton, height: DS.Size.iconButton)
            }
            .accessibilityLabel("More for \(space.name)")
        }
        .padding(DS.Spacing.s)
        .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.field))
    }

    private func detail(for space: SavedSpace) -> String {
        let date = space.createdAt.formatted(.dateTime.month(.abbreviated).day())
        return space.hasWorldMap ? "Scanned \(date) · finds itself in AR" : "Scanned \(date)"
    }

    private var closeButton: some View {
        Button {
            if !router.path.isEmpty { router.path.removeLast() }
        } label: {
            Image("icon-x")
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.iconSmall, height: DS.Size.iconSmall)
                .foregroundStyle(DS.Palette.paper)
                .frame(width: CaptureLayout.closeButton, height: CaptureLayout.closeButton)
                .background(DS.Palette.scrim, in: Circle())
        }
        .accessibilityLabel("Close")
        .padding(DS.Spacing.m)
    }

    // MARK: Scanning (193:2459)

    @ViewBuilder
    private var roomPlanStage: some View {
        if let roomCapture {
            RoomCaptureContainer(controller: roomCapture)
                .ignoresSafeArea()
                .onAppear { roomCapture.start() }
                .overlay(alignment: .topLeading) { closeButton }
                .overlay(alignment: .bottom) {
                    Button("Done") {
                        stage = .processing
                        roomCapture.finish()
                    }
                    .buttonStyle(MimicamButtonStyle(kind: .signal))
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.bottom, DS.Spacing.l)
                }
        }
    }

    private func cameraStage(pill: String, canFinish: Bool, onDone: @escaping () -> Void) -> some View {
        ZStack {
            if let live {
                ARPreview(session: live.session).ignoresSafeArea()
            } else {
                DS.Palette.night.ignoresSafeArea()
            }
            VStack {
                InstructionPill(text: pill, systemImage: canFinish ? "checkmark" : "viewfinder",
                                style: canFinish ? .signal : .dark)
                    .padding(.top, DS.Spacing.xs)
                Spacer()
                if canFinish {
                    Button("Done", action: onDone)
                        .buttonStyle(MimicamButtonStyle(kind: .signal))
                        .padding(.horizontal, DS.Spacing.screen)
                        .padding(.bottom, DS.Spacing.l)
                }
            }
        }
        .overlay(alignment: .topLeading) { closeButton }
    }

    // MARK: Flow

    private var fallbackPill: String {
        guard let pose = live?.pose else { return "Point the camera at the table" }
        return pose.tableFound ? "Table found" : "No table yet: point at it, or tap Done"
    }

    private func start() {
        savedSpace = nil
        scanned = nil
        if place == .outdoors {
            live?.forgetScan()
            checkLight()
            return
        }
        outdoor.reset()
        if services.roomScanner.supportsLiDAR {
            let controller = RoomCaptureController(session: live?.newScanSession())
            controller.onResult = { captured, endLight in
                if let captured, let live {
                    // The capture guide reuses this scan's world (SceneLink).
                    let link = RoomScanConverter.link(captured)
                    live.linkScan(planFrame: RoomScanConverter.planFrame(captured), link: link)
                    scanned = ScannedSpace(link: link, photo: live.snapshot())
                } else {
                    live?.stop()
                }
                let scan = captured.map(RoomScanConverter.convert)
                if scan == nil { scanned = nil }
                Task { await finish(room: scan ?? spaces.mostRecent?.room ?? MockData.room, light: endLight) }
            }
            roomCapture = controller
            stage = .roomPlan
        } else if let live {
            live.forgetScan()
            live.start(outdoor: false)
            stage = .planeFallback
        } else {
            // Simulator and previews: no camera, so the demo room stands in.
            Task { await finish(room: MockData.room, light: nil) }
        }
    }

    /// Skip the scan: the plan uses the saved room, and Capture looks for it in the
    /// camera view with its world map (see ARCaptureService.useSavedSpace).
    private func useSaved(_ space: SavedSpace) {
        outdoor.reset()
        scanned = nil
        roomCapture?.cancel()
        roomCapture = nil
        live?.useSavedSpace(name: space.name, worldMap: spaces.worldMap(for: space), link: space.link,
                            photo: spaces.photo(for: space))
        spaces.markUsed(space.id)
        savedSpace = space
        Task { await finish(room: space.room, light: nil) }
    }

    private func useDemoRoom() {
        outdoor.reset()
        live?.forgetScan()
        Task { await finish(room: MockData.room, light: nil) }
    }

    private func askName() {
        nameText = spaces.suggestedName()
        naming = true
    }

    /// Saves the room on screen as a named space. After a LiDAR scan the AR session is
    /// still running in the scan's world, so its world map (with the plan's origin
    /// anchor) goes in too and a later shoot can find the room again.
    private func saveSpace(named name: String) {
        guard let room, !isSaving else { return }
        isSaving = true
        let scan = scanned
        Task { @MainActor in
            let map = scan?.link != nil ? await live?.currentWorldMap() : nil
            savedSpace = spaces.add(name: name, room: room, link: scan?.link, worldMap: map, photo: scan?.photo)
            isSaving = false
        }
    }

    /// Non-LiDAR fallback (PRD SC-3): table plane only, default room size.
    private func finishPlaneFallback() {
        let table = live?.pose?.tableSize.map { Plane(center: Vec3(x: 0, y: 0, z: 0), size: $0) }
        let scan = RoomScan(size: Vec3(x: 3.6, y: 2.6, z: 4.2), windows: [], walls: [], table: table)
        let endLight = live?.light
        scanned = ScannedSpace(link: nil, photo: live?.snapshot())
        live?.stop()
        Task { await finish(room: scan, light: endLight) }
    }

    /// Outdoors (P4-07): camera for the light reading, location for the sun.
    private func checkLight() {
        outdoor.reset()
        live?.start(outdoor: true)
        stage = .checkingLight
        Task { @MainActor in
            await outdoor.measure()
            // Give the light estimate a moment to settle.
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            let endLight = live?.light
            live?.stop()
            outdoor.isOutdoor = true
            await finish(room: OutdoorSession.openAir, light: endLight)
        }
    }

    @MainActor
    private func finish(room scan: RoomScan, light endLight: LightReading?) async {
        room = scan
        light = endLight
        if var updated = project {
            updated.room = scan
            updated.updatedAt = Date()
            await services.store.save(updated)
            project = updated
        }
        // Show whether the room changes the plan. Gear check (P3) adapts it for real
        // with the gear chosen there.
        if let plan = shot?.plan,
           let adapted = try? await services.planAdapter.adapt(plan: plan, room: scan, gear: MyGear.load()) {
            planChanged = adapted != plan
        } else {
            planChanged = false
        }
        stage = .summary
    }
}

/// A saved space's photo, or a plain tile without one.
private struct SavedSpaceThumb: View {
    let image: UIImage?

    var body: some View {
        ZStack {
            DS.Palette.night
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "cube.transparent").foregroundStyle(DS.Palette.paperMuted)
            }
        }
        .frame(width: DS.Size.chipHeight + DS.Spacing.s, height: DS.Size.chipHeight + DS.Spacing.s)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb))
    }
}

#Preview {
    NavigationStack {
        ScanView()
    }
    .environment(AppRouter())
    .environment(\.services, .mock)
}
