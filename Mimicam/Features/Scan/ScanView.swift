// Scan your space: every route into shooting passes through here (PRD SC-1).
// Indoors: RoomPlan scan on LiDAR iPhones, plane detection on others, or the saved
// space. Outdoors: no room to scan, so it checks the light and finds the sun.
// Owner: P4. Task cards: Docs/tasks/P4-01.md, P4-06.md, P4-07.md
// Figma: 01b Scan your space (193:2333): intro 193:2196, scanning 193:2459,
//        Your space 193:2966.
//
// DESIGN-GAPs (P1 to add frames):
// - Indoors / Outdoors switch on the intro card (existing SegmentedControl).
// - Done button while scanning: RoomPlan does not end a scan by itself.
// - Plane-detection fallback and the outdoor light check reuse the camera with one pill.
// - Intro background is Night: the camera cannot run under the card before RoomPlan starts.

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
                                  onBack: { stage = .intro },
                                  onContinue: { router.open(.gearCheck(projectID: projectID, shotID: shot?.id ?? shotID)) })
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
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
                // Every visit to a room starts with a scan on LiDAR phones, so the AR
                // guide knows where the table and walls are (deviation from 193:2196).
                if place == .indoors, savedRoom != nil, !services.roomScanner.supportsLiDAR {
                    Button("Use saved space") { useSaved() }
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

    private var savedRoom: RoomScan? {
        services.roomScanner.savedScan() ?? (AppConfig.isDemoMode ? MockData.room : nil)
    }

    private func start() {
        if place == .outdoors {
            checkLight()
            return
        }
        outdoor.reset()
        if services.roomScanner.supportsLiDAR {
            let controller = RoomCaptureController(session: live?.newScanSession())
            controller.onResult = { captured, endLight in
                if let captured, let live {
                    // The capture guide reuses this scan's world (SceneLink).
                    live.linkScan(planFrame: RoomScanConverter.planFrame(captured), link: RoomScanConverter.link(captured))
                } else {
                    live?.stop()
                }
                let scan = captured.map(RoomScanConverter.convert)
                Task { await finish(room: scan ?? savedRoom ?? MockData.room, light: endLight, save: scan != nil) }
            }
            roomCapture = controller
            stage = .roomPlan
        } else if let live {
            live.forgetScan()
            live.start(outdoor: false, findsTable: true)
            stage = .planeFallback
        } else {
            // Simulator and previews: no camera, so the demo room stands in.
            Task { await finish(room: MockData.room, light: nil, save: false) }
        }
    }

    private func useSaved() {
        outdoor.reset()
        guard let saved = savedRoom else { return }
        Task { await finish(room: saved, light: nil, save: false) }
    }

    /// Non-LiDAR fallback (PRD SC-3): table plane only, default room size.
    private func finishPlaneFallback() {
        let table = live?.pose?.tableSize.map { Plane(center: Vec3(x: 0, y: 0, z: 0), size: $0) }
        let scan = RoomScan(size: Vec3(x: 3.6, y: 2.6, z: 4.2), windows: [], walls: [], table: table)
        let endLight = live?.light
        live?.stop()
        Task { await finish(room: scan, light: endLight, save: true) }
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
            await finish(room: OutdoorSession.openAir, light: endLight, save: false)
        }
    }

    @MainActor
    private func finish(room scan: RoomScan, light endLight: LightReading?, save: Bool) async {
        if save { services.roomScanner.save(scan) }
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

#Preview {
    NavigationStack {
        ScanView()
    }
    .environment(AppRouter())
    .environment(\.services, .mock)
}
