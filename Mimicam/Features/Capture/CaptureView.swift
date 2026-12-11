// Mimic: the AR guide. A ghost phone stands where the plan's camera is; the user
// moves the phone onto it until the frames line up. For a moving shot the ghost then
// plays the move (rehearsal), and during the take it travels the path at the plan's
// pace for the user to follow. The recording is the clean camera feed.
// Owner: P4. Task cards: Docs/tasks/P4-03.md, P4-04.md, P4-05.md, P4-06.md, P4-07.md
// Redesign: see the P4 capture-guide plan (CineCraft-style rehearsal and ghost overlay).
// Figma: AR sequence (54:387, 169:1376 … 169:1636).
//
// DESIGN-GAPs (not in Figma, listed in the PR):
// - Ghost phone, view frame, floor pin and move path replace the target ring and edge glow.
// - Screen-edge arrow toward the ghost when it is off screen.
// - Pill texts: "Find the orange phone", "Walk to the orange phone", "Line up the frames", "Watch the move".
// - Right toolbar button replays the rehearsal (replaces the 3/10 s timer); no countdown.
// - Tapping the reference thumbnail plays the reference shot in a sheet.
// - Scanned walls drawn as faint panels; "Look around your space" while the scanned
//   room is being found again; a second pill when the shot does not fit the room.
// - Digital zoom to the plan's lens (preview and take), no control for it.
// - Self-shoot mode, only on fixed shots with a person on camera: a see-through
//   stand-in at the person's spot, a height stepper for it, then once the phone is
//   locked and still on a stand the ghost hides, a voice coach places the person
//   ("Step onto the ring" …), and a spoken 3-2-1 countdown starts the take.
//
// In the simulator and in previews there is no AR: the mock guidance stream drives
// the pill and the shot's thumbnail stands in for the camera.

import SwiftUI
import UIKit

struct CaptureView: View {
    let projectID: UUID
    let shotID: UUID

    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    private let outdoor = OutdoorSession.shared

    @State private var project: Project?
    @State private var activeShotID: UUID?
    @State private var guidance: Guidance?
    @State private var phase: Phase = .aligning
    @State private var errorMessage: String?
    @State private var guide = GuideModel()
    @State private var isLocked = false
    @State private var rehearsedShotID: UUID?
    @State private var isRehearsing = false
    @State private var rehearsal: Task<Void, Never>?
    @State private var lockTimer: Task<Void, Never>?
    @State private var showReference = false
    /// The shot's plan with the camera path kept clear of the walls this session knows.
    @State private var fit: GuideFit.Result?
    @State private var fitShotID: UUID?
    // Self-shoot mode (see `soloEligible`).
    @AppStorage("mimicam.standInHeightCM") private var standInHeightCM = 170
    @State private var isPerforming = false
    @State private var cue: SoloCue?
    @State private var countdown: Int?
    @State private var performTimer: Task<Void, Never>?
    @State private var holdTimer: Task<Void, Never>?
    @State private var countdownTask: Task<Void, Never>?
    @State private var coach = VoiceCoach()

    enum Phase: Equatable {
        case aligning
        case recording(elapsed: Double)
        case saving
    }

    init(projectID: UUID = MockData.project.id, shotID: UUID = MockData.analysis.shots.first?.id ?? UUID()) {
        self.projectID = projectID
        self.shotID = shotID
    }

    private var live: ARCaptureService? { services.capture as? ARCaptureService }

    private var shot: Shot? {
        guard let shots = project?.analysis.shots else { return nil }
        return shots.first { $0.id == (activeShotID ?? shotID) } ?? shots.first
    }

    private var isMovingShot: Bool { shot.map { ShotPath.isMoving($0.plan) } ?? false }

    /// Self-shoot mode is for shots where someone is on camera and the camera does not
    /// move: the phone can stand on a tripod while the person (often the user) steps
    /// in. A moving shot needs a hand on the phone, and a shot of props needs no one
    /// placed, so both keep the normal guide.
    private var soloEligible: Bool {
        guard live != nil, let plan = shot?.plan else { return false }
        return plan.subjects.contains { $0.kind == .person } && !ShotPath.isMoving(plan)
    }

    /// The phone is lined up and resting: on a stand, not in a hand.
    private var performReady: Bool {
        soloEligible && isLocked && (live?.isStill ?? false) && phase == .aligning && !isRehearsing
    }

    var body: some View {
        ZStack {
            cameraLayer
            if live != nil, guide.hasFrame, !isPerforming {
                ScreenFrame(isLocked: isLocked || (isRecording && guide.isAligned))
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            if let countdown {
                // DESIGN-GAP: no frame for the self-shoot countdown.
                Text("\(countdown)")
                    .font(DS.Typography.hero)
                    .foregroundStyle(DS.Palette.paper)
                    .contentTransition(.numericText())
                    .allowsHitTesting(false)
            }
            if phase == .aligning, !isRehearsing, let angle = guide.offscreenAngle {
                EdgeArrow(angle: angle).ignoresSafeArea().allowsHitTesting(false)
            }
            VStack(spacing: 0) {
                topBar
                topPill.padding(.top, DS.Spacing.sm)
                if phase == .aligning, let fitText {
                    InstructionPill(text: fitText, systemImage: "exclamationmark.triangle.fill")
                        .padding(.top, DS.Spacing.xs)
                }
                if phase == .aligning, soloEligible, !isPerforming, guide.hasFrame {
                    heightStepper.padding(.top, DS.Spacing.xs)
                }
                Spacer()
                bottomBar
            }
            .padding(.horizontal, DS.Spacing.m)
        }
        .background(DS.Palette.night)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        .task { await load() }
        .task(id: guidanceKey) { await runGuidance() }
        .onAppear { live?.start(outdoor: outdoor.isOutdoor) }
        .onDisappear {
            rehearsal?.cancel()
            lockTimer?.cancel()
            endPerforming()
            coach.stop()
            live?.stop()
        }
        .onChange(of: shot?.id) { _, _ in
            endPerforming()
            refit(reset: true)
            live?.setLens(mm: shot?.plan.lensMM)
            stopRehearsal()
            updateSoloVisibility()
        }
        .onChange(of: performReady) { _, ready in updatePerformTimer(ready) }
        .onChange(of: live?.isStill) { _, still in
            // Picked up again: back to lining up.
            if still == false, isPerforming, phase == .aligning { endPerforming() }
        }
        .onChange(of: live?.people) { _, people in
            if isPerforming { guide.setPeople(people) }
        }
        .onChange(of: guide.personFit) { _, fit in
            if isPerforming { updateCue(fit) }
        }
        .onChange(of: standInHeightCM) { _, cm in guide.setStandInHeight(Double(cm) / 100) }
        .onChange(of: live?.sceneState) { _, state in
            guide.setScene(state == .linked ? live?.sceneLink : nil)
            // A new world (scan found, or fell back to planes): fit from scratch.
            refit(reset: true)
        }
        .onChange(of: live?.seenWalls) { _, _ in refit(reset: false) }
        .onChange(of: phase) { _, _ in refit(reset: false) }
        .onChange(of: live?.planFrame) { _, frame in
            guide.setFrame(frame, floor: live?.floorOffset ?? -0.75)
        }
        .onChange(of: guide.isAligned) { _, aligned in updateLock(aligned) }
        .sheet(isPresented: $showReference) {
            if let shot {
                ReferencePlayer(shot: shot, videoPath: project?.referenceVideoPath)
                    .padding(DS.Spacing.screen)
                    .presentationDetents([.medium])
            }
        }
        .alert("Couldn't save the take", isPresented: Binding(get: { errorMessage != nil },
                                                             set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Layers

    @ViewBuilder
    private var cameraLayer: some View {
        if let live {
            // Digital zoom only while a take records; lining up uses the full view.
            GuideARView(session: live.session, model: guide)
                .scaleEffect(previewZoom)
                .clipped()
                .ignoresSafeArea()
                .onChange(of: previewZoom) { _, zoom in guide.setZoom(zoom) }
                .overlay { GuideAdjustHint(visible: guide.hasFrame) }
        } else {
            ShotThumbnail(path: shot?.thumbnailPath)
                .ignoresSafeArea()
                .overlay(DS.Palette.scrimSoft.ignoresSafeArea())
        }
    }

    private var topBar: some View {
        HStack(spacing: DS.Spacing.s) {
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
            if let shots = project?.analysis.shots {
                ShotStrip(shots: shots, currentID: shot?.id, filmedIDs: filmedIDs) { id in
                    guard phase == .aligning else { return }
                    activeShotID = id
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, DS.Spacing.s)
    }

    @ViewBuilder
    private var topPill: some View {
        switch phase {
        case .aligning:
            if isPerforming {
                let current = cue ?? .stepIn
                InstructionPill(text: countdown != nil ? "Get ready" : current.text,
                                systemImage: current.systemImage,
                                style: current == .holdStill ? .signal : .dark)
            } else if isRehearsing {
                InstructionPill(text: "Watch the move", systemImage: "play.fill", style: .signal)
            } else if live != nil {
                livePill
            } else if let guidance {
                // Simulator and previews: the old one-line instruction from the mock stream.
                let state = GuidanceEngine.evaluate(guidance)
                InstructionPill(text: state.text, arrow: state.arrow, style: state.isLocked ? .signal : .dark)
            }
        case .recording(let elapsed):
            InstructionPill(text: String(format: "%.1f / %.1f", elapsed, shot?.duration ?? 0),
                            systemImage: "circle.fill", style: guide.isAligned ? .signal : .dark)
        case .saving:
            // DESIGN-GAP: no frame for saving; the plainest pill.
            InstructionPill(text: "Saving take…")
        }
    }

    @ViewBuilder
    private var livePill: some View {
        if let turn = sunTurn {
            // Outdoors (P4-07): turn the whole setup toward the sun before lining up.
            InstructionPill(text: turn.text, arrow: turn.arrow, style: .dark)
        } else if !guide.hasFrame, live?.sceneState == .relocalizing, let name = live?.savedSpaceName {
            // Saved space (DESIGN-GAP: no frame): ARKit is matching the camera view to
            // the saved world map. The photo shows the user where to look.
            VStack(spacing: DS.Spacing.s) {
                InstructionPill(text: "Finding \(name): look around slowly", systemImage: "viewfinder")
                if let photo = live?.savedSpacePhoto {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                        .frame(width: DS.Size.tileWidth, height: DS.Size.tileWidth * 4 / 3)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb))
                        .overlay(RoundedRectangle(cornerRadius: DS.Radius.thumb)
                            .stroke(DS.Palette.paper, lineWidth: DS.Size.tileBorder))
                        .accessibilityLabel("Where \(name) was scanned")
                }
            }
        } else if !guide.hasFrame, live?.sceneState == .relocalizing {
            InstructionPill(text: "Look around your space", systemImage: "viewfinder")
        } else if !guide.hasFrame, live?.savedSpaceMissed == true, let name = live?.savedSpaceName {
            // DESIGN-GAP: the saved space was not found; the guide uses plane detection.
            InstructionPill(text: "Couldn't find \(name). Point the camera at the table", systemImage: "viewfinder")
        } else if !guide.hasFrame {
            InstructionPill(text: "Point the camera at the table", systemImage: "viewfinder")
        } else if isLocked {
            if let hint = lightHint {
                InstructionPill(text: hint, systemImage: "sun.max.fill")
            } else {
                InstructionPill(text: "Locked", systemImage: "checkmark", style: .signal)
            }
        } else if guide.offscreenAngle != nil {
            InstructionPill(text: "Find the orange phone", systemImage: "viewfinder")
        } else if (guide.distance ?? 0) > 0.3 {
            InstructionPill(text: "Walk to the orange phone", systemImage: "figure.walk")
        } else {
            InstructionPill(text: "Line up the frames", systemImage: "rectangle.dashed")
        }
    }

    /// DESIGN-GAP: sets the stand-in's height to the person who will be on camera, so
    /// the coach's "closer / back" matches their real size in the frame.
    private var heightStepper: some View {
        HStack(spacing: DS.Spacing.s) {
            Image(systemName: "figure.stand")
            Text("Stand-in \(standInHeightCM) cm").font(DS.Typography.label)
            Stepper("Stand-in height", value: $standInHeightCM, in: 100...220, step: 5)
                .labelsHidden()
        }
        .foregroundStyle(DS.Palette.paper)
        .padding(.horizontal, DS.Spacing.m)
        .padding(.vertical, DS.Spacing.xs)
        .background(DS.Palette.scrim, in: Capsule())
    }

    /// With the ghost drawn, Match % is how close the phone is to the ghost's pose. The
    /// image comparison (feature prints against the reference thumbnail) stays the
    /// fallback: the user's room never looks like the reference, so it read 1 to 2%
    /// even when lined up.
    private var matchValue: Double {
        guide.hasFrame ? guide.poseMatch : (guidance?.match ?? 0)
    }

    private var bottomBar: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: DS.Spacing.s) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(Int((matchValue * 100).rounded()))")
                        .font(DS.Typography.hero)
                        .contentTransition(.numericText())
                    Text("%").font(DS.Typography.label)
                }
                .foregroundStyle(DS.Palette.paper)
                Button { showReference = true } label: {
                    ShotThumbnail(path: shot?.thumbnailPath)
                        .frame(width: CaptureLayout.insetSize.width, height: CaptureLayout.insetSize.height)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb))
                        .overlay(RoundedRectangle(cornerRadius: DS.Radius.thumb).strokeBorder(DS.Palette.paper, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .disabled(isRecording)
                .accessibilityLabel("Play the reference shot")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            RecordButton(isRecording: isRecording) { startTake() }
                .disabled(phase != .aligning || shot == nil)

            Group {
                if isMovingShot, live != nil {
                    Button { startRehearsal() } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(DS.Palette.paper)
                            .frame(width: DS.Size.navButton, height: DS.Size.navButton)
                            .background(DS.Palette.scrim, in: Circle())
                    }
                    .disabled(phase != .aligning || !guide.hasFrame)
                    .accessibilityLabel("Replay the move")
                } else {
                    Color.clear.frame(width: DS.Size.navButton, height: DS.Size.navButton)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.bottom, DS.Spacing.s)
    }

    // MARK: State

    private var previewZoom: Double {
        isRecording ? (live?.lensZoom ?? 1) : 1
    }

    private var isRecording: Bool {
        if case .recording = phase { return true }
        return false
    }

    private var filmedIDs: Set<UUID> {
        Set(project?.takes.map(\.shotID) ?? [])
    }

    private var guidanceKey: String {
        // The fitted camera height, so the height pill follows a height the room allows.
        let height = fit.map { String(format: "%.2f", $0.plan.camera.position.y) } ?? "-"
        return "\(project?.id.uuidString ?? "-") \(shot?.id.uuidString ?? "-") \(height)"
    }

    /// Fits the ghost's path to the walls the session knows: the scan's once it is
    /// found again, plus vertical planes found while capturing (see GuideFit). The fit
    /// only ever moves the camera closer, so the ghost does not jump back and forth as
    /// walls are found; `reset` starts over for a new shot or a new world. Held while a
    /// take records so the ghost's move does not change under the user.
    private func refit(reset: Bool) {
        guard let plan = shot?.plan else {
            fit = nil
            guide.configure(plan: nil)
            return
        }
        if case .aligning = phase {} else if !reset { return }
        let linked = live?.sceneState == .linked ? live?.sceneLink : nil
        let walls = (linked?.walls ?? []) + (live?.seenWalls ?? [])
        let floor = linked?.floorY ?? live?.floorOffset ?? -0.75
        let keep: Float = reset || fitShotID != shot?.id ? 1 : (fit?.scale ?? 1)
        fitShotID = shot?.id
        let result = GuideFit.fit(plan, walls: walls, floorY: floor, maxScale: keep)
        guard result != fit else { return }
        let pathChanged = result.plan != fit?.plan
        fit = result
        if pathChanged { guide.configure(plan: result.plan) }
    }

    /// Outdoors: the turn that puts the sun on the plan's key-light side, while it is
    /// more than the tolerance off.
    private var sunTurn: GuidanceState? {
        guard outdoor.isOutdoor, let plan = shot?.plan, let sun = outdoor.sun, sun.elevation > 0,
              let heading = live?.pose?.headingDeg,
              let turn = GuidanceEngine.turnDelta(plan: plan, sunAzimuth: sun.azimuth, cameraHeading: heading),
              abs(turn.turn) > GuidanceEngine.turnTolerance else { return nil }
        let still = Guidance(heightDelta: 0, tiltDelta: 0, lateralDelta: 0, match: guidance?.match ?? 0)
        return GuidanceEngine.evaluate(still, turnDelta: turn.turn, sunPhrase: turn.phrase)
    }

    /// Why the shot does not fit the room, when even moving the camera closer did not help.
    private var fitText: String? {
        guard let fit, !fit.fits else { return nil }
        guard live?.sceneState == .linked, let link = live?.sceneLink,
              let problem = SceneFit.check(fit.plan, in: link) else {
            // Walls found by plane detection only.
            return "This spot is too close to a wall. Try a bigger space."
        }
        switch problem {
        case .insideWall: return "This spot is outside your room. Try a bigger space."
        case .throughWall: return "The move goes through a wall. Try a bigger space."
        case .nearWall: return "This spot is too close to a wall. Try a bigger space."
        case .tooHigh: return "This spot is too high to reach."
        case .belowFloor: return "This spot is below the floor."
        }
    }

    private var lightHint: String? {
        guard let light = live?.light, let plan = shot?.plan else { return nil }
        return LightAdvisor.hint(light, daylightPlan: LightAdvisor.isDaylightPlan(plan, outdoor: outdoor.isOutdoor),
                                 outdoor: outdoor.isOutdoor)
    }

    // MARK: Lock and rehearsal

    /// Locked once the phone stays lined up for 0.5 s; a tap of haptics marks it.
    private func updateLock(_ aligned: Bool) {
        lockTimer?.cancel()
        guard phase == .aligning, !isRehearsing else { return }
        guard aligned else {
            isLocked = false
            return
        }
        lockTimer = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, guide.isAligned else { return }
            isLocked = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            // First lock on a moving shot: show the move once (twice round).
            if isMovingShot, !soloEligible, rehearsedShotID != shot?.id {
                rehearsedShotID = shot?.id
                startRehearsal()
            }
        }
    }

    private func startRehearsal() {
        guard let plan = shot?.plan, phase == .aligning else { return }
        rehearsal?.cancel()
        isRehearsing = true
        isLocked = false
        guide.setMode(.rehearse(start: CACurrentMediaTime()))
        let length = 2 * (max(1, plan.move.duration) + 0.5)
        rehearsal = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(length * 1_000_000_000))
            guard !Task.isCancelled else { return }
            stopRehearsal()
        }
    }

    private func stopRehearsal() {
        rehearsal?.cancel()
        isRehearsing = false
        guide.setMode(.align)
    }

    // MARK: Self-shoot

    private func updateSoloVisibility() {
        guide.setVisibility(standIn: soloEligible && !isPerforming, ghost: !isPerforming)
    }

    /// Ready for a full second (locked and resting) before switching to the coach, so
    /// a helper who holds the phone steady for a moment does not trigger it.
    private func updatePerformTimer(_ ready: Bool) {
        performTimer?.cancel()
        guard ready, !isPerforming else { return }
        performTimer = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled, performReady else { return }
            startPerforming()
        }
    }

    private func startPerforming() {
        isPerforming = true
        cue = .stepIn
        guide.setPeople([])
        live?.setDetectsPeople(true)
        updateSoloVisibility()
        coach.say("Phone is set. " + SoloCue.stepIn.text, now: true)
    }

    private func endPerforming() {
        performTimer?.cancel()
        holdTimer?.cancel()
        countdownTask?.cancel()
        countdown = nil
        cue = nil
        guard isPerforming else { return }
        isPerforming = false
        live?.setDetectsPeople(false)
        guide.setPeople(nil)
        updateSoloVisibility()
    }

    /// One cue at a time; holding the "Hold still" spot for 1 s starts the countdown.
    private func updateCue(_ fit: PersonFit?) {
        guard phase == .aligning, countdown == nil else { return }
        let next = SoloCue.from(fit)
        if next != cue {
            cue = next
            holdTimer?.cancel()
            if next == .holdStill {
                holdTimer = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled, cue == .holdStill else { return }
                    startCountdown()
                }
            }
        }
        coach.say(next.text)
    }

    private func startCountdown() {
        countdownTask?.cancel()
        countdownTask = Task { @MainActor in
            for n in stride(from: 3, through: 1, by: -1) {
                guard !Task.isCancelled else { return }
                countdown = n
                coach.say("\(n)", now: true)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            guard !Task.isCancelled else { return }
            countdown = nil
            startTake()
        }
    }

    // MARK: Work

    private func load() async {
        let stored = await services.store.loadAll().first { $0.id == projectID }
        // DESIGN-GAP: a project that is not in the store (previews, a fresh simulator)
        // falls back to the candle demo project.
        project = stored ?? MockData.project
        if activeShotID == nil { activeShotID = shotID }
        refit(reset: true)
        live?.setLens(mm: shot?.plan.lensMM)
        guide.setFrame(live?.planFrame, floor: live?.floorOffset ?? -0.75)
        guide.setScene(live?.sceneState == .linked ? live?.sceneLink : nil)
        guide.setStandInHeight(Double(standInHeightCM) / 100)
        updateSoloVisibility()
    }

    private func runGuidance() async {
        guard let shot else { return }
        guidance = nil
        let reference = shot.thumbnailPath.map { URL(fileURLWithPath: $0) }
        let target = fit?.plan.camera ?? shot.plan.camera
        for await next in services.capture.guidance(target: target, referenceFrame: reference) {
            guidance = next
        }
    }

    /// Records right away (no countdown); the ghost starts the move with the take.
    private func startTake() {
        guard phase == .aligning, let shot else { return }
        stopRehearsal()
        lockTimer?.cancel()
        // A take started by hand or by the countdown ends self-shoot coaching; the
        // ghost stays hidden while performing so the person is not drawn over.
        countdownTask?.cancel()
        holdTimer?.cancel()
        countdown = nil
        Task { @MainActor in
            let duration = max(1, shot.duration)
            let start = Date()
            phase = .recording(elapsed: 0)
            guide.setMode(.record(start: CACurrentMediaTime()))
            let clock = Task { @MainActor in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    if Task.isCancelled { break }
                    phase = .recording(elapsed: min(duration, Date().timeIntervalSince(start)))
                }
            }
            do {
                let url = try await services.capture.record(duration: duration)
                clock.cancel()
                guide.setMode(.align)
                phase = .saving
                try await saveTake(from: url, shot: shot)
            } catch {
                clock.cancel()
                guide.setMode(.align)
                phase = .aligning
                endPerforming()
                errorMessage = "Something went wrong while recording. Try the take again."
            }
        }
    }

    /// Moves the file next to the project and adds the take, then opens Take review.
    private func saveTake(from url: URL, shot: Shot) async throws {
        guard var updated = project else { return }
        let takeID = UUID()
        var path = url.path
        // The mock returns the bundled demo video: reference it in place.
        if !url.path.hasPrefix(Bundle.main.bundlePath) {
            let folder = try ShotThumbnailer.folder(for: updated.id).appendingPathComponent("takes", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = folder.appendingPathComponent("\(takeID.uuidString).mov")
            try FileManager.default.moveItem(at: url, to: target)
            path = target.path
        }
        updated.takes.append(Take(id: takeID, shotID: shot.id, videoPath: path, score: nil, isKept: false))
        updated.updatedAt = Date()
        await services.store.save(updated)
        project = updated
        phase = .aligning
        isLocked = false
        endPerforming()
        router.open(.takeReview(projectID: updated.id, takeID: takeID))
    }
}

// MARK: - Screen frame and edge arrow

/// The screen-fixed half of the line-up: the ghost's view frame matches this one
/// when the phone is in place (both drawn at 90 % of the view).
private struct ScreenFrame: View {
    var isLocked: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width * 0.9, h = geo.size.height * 0.9
            Rectangle()
                .strokeBorder(isLocked ? DS.Palette.signal : DS.Palette.paper.opacity(0.7),
                              style: StrokeStyle(lineWidth: isLocked ? 4 : 1.5, dash: isLocked ? [] : [8, 6]))
                .frame(width: w, height: h)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                .animation(.smooth(duration: 0.2), value: isLocked)
        }
    }
}

/// A Signal arrow on the screen edge, pointing at the ghost when it is off screen.
private struct EdgeArrow: View {
    var angle: Double

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = 36
            let half = CGSize(width: geo.size.width / 2 - inset, height: geo.size.height / 2 - inset)
            let dx = cos(angle), dy = sin(angle)
            // Scale the direction until it touches the inset screen edge.
            let scale = min(half.width / max(abs(dx), 0.0001), half.height / max(abs(dy), 0.0001))
            Image(systemName: "arrowtriangle.right.fill")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(DS.Palette.signal)
                .shadow(color: .black.opacity(0.3), radius: 4)
                .rotationEffect(.radians(angle))
                .position(x: geo.size.width / 2 + dx * scale, y: geo.size.height / 2 + dy * scale)
                .animation(.smooth(duration: 0.15), value: angle)
        }
    }
}

#Preview {
    NavigationStack {
        CaptureView()
    }
    .environment(AppRouter())
    .environment(\.services, .mock)
}
