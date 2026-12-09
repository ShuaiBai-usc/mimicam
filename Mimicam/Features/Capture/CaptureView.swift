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
//
// In the simulator and in previews there is no AR: the mock guidance stream drives
// the pill and the shot's thumbnail stands in for the camera.
//
// v2 solo flow (branch p4/v2-capture, no room scan step):
//   1. Spot: the user taps where they will stand (or where the subject goes). A
//      stand-in their height appears there (GuideARView).
//   2. Place: the ghost phone as before; the user frames the stand-in.
//   3. Perform (shots with a person): once the phone is lined up and still on its
//      stand for a second, the ghost and stand-in hide, Vision finds the real person
//      and a voice coaches them onto the spot (SoloCoach). Held in place for a second,
//      it counts down 3-2-1 aloud and records.
// DESIGN-GAPs (v2): "Tap where you'll stand" / "Tap where the subject goes" pills,
// the height stepper, the re-mark button, the coach pills and the countdown number.

import simd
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
    // v2 solo flow
    @AppStorage("mimicam.standInHeightCM") private var heightCM = 170
    @State private var isPerforming = false
    @State private var cue: SoloCue = .stepIn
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

    /// The plan has someone in front of the camera: the solo flow applies.
    private var hasPerson: Bool { shot?.plan.subjects.contains { $0.kind == .person } ?? false }

    /// v2: the spot is marked, or a room scan gives the plan frame (always true without AR).
    private var spotMarked: Bool {
        guard let live else { return true }
        return live.hasSpot || live.sceneState != .none
    }

    var body: some View {
        ZStack {
            cameraLayer
            if live != nil, guide.hasFrame {
                ScreenFrame(isLocked: isLocked || (isRecording && guide.isAligned))
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            if phase == .aligning, !isRehearsing, !isPerforming, spotMarked, let angle = guide.offscreenAngle {
                EdgeArrow(angle: angle).ignoresSafeArea().allowsHitTesting(false)
            }
            if let countdown {
                // DESIGN-GAP: no countdown frame in v4.
                Text("\(countdown)")
                    .font(DS.Typography.display)
                    .foregroundStyle(DS.Palette.paper)
                    .frame(width: 96, height: 96)
                    .background(DS.Palette.scrim, in: Circle())
                    .allowsHitTesting(false)
            }
            VStack(spacing: 0) {
                topBar
                topPill.padding(.top, DS.Spacing.sm)
                if phase == .aligning, let fitText {
                    InstructionPill(text: fitText, systemImage: "exclamationmark.triangle.fill")
                        .padding(.top, DS.Spacing.xs)
                }
                Spacer()
                if live != nil, hasPerson, !isPerforming, phase == .aligning {
                    heightStepper.padding(.bottom, DS.Spacing.s)
                }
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
            live?.stop()
        }
        .onChange(of: heightCM) { _, cm in guide.setStandInHeight(Double(cm) / 100) }
        .onChange(of: performReady) { _, ready in updatePerformReady(ready) }
        .onChange(of: live?.isStill) { _, still in
            // The phone came off its stand: back to lining it up.
            if isPerforming, still == false, phase == .aligning { endPerforming() }
        }
        .onChange(of: live?.people) { _, people in
            if isPerforming { guide.setPeople(people ?? []) }
        }
        .onChange(of: guide.personFit) { _, fit in updateCue(SoloCue.from(fit)) }
        .onChange(of: live?.hasSpot) { _, marked in
            if marked == false { endPerforming() }
        }
        .onChange(of: shot?.id) { _, _ in
            guide.configure(plan: shot?.plan)
            live?.setLens(mm: shot?.plan.lensMM)
            stopRehearsal()
        }
        .onChange(of: live?.sceneState) { _, state in
            guide.setScene(state == .linked ? live?.sceneLink : nil)
        }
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
            GuideARView(session: live.session, model: guide) { hit in markSpot(hit) }
                .scaleEffect(previewZoom)
                .clipped()
                .ignoresSafeArea()
                .onChange(of: previewZoom) { _, zoom in guide.setZoom(zoom) }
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
            if live != nil, spotMarked, phase == .aligning {
                // DESIGN-GAP: mark the spot again.
                Button { remarkSpot() } label: {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DS.Palette.paper)
                        .frame(width: CaptureLayout.closeButton, height: CaptureLayout.closeButton)
                        .background(DS.Palette.scrim, in: Circle())
                }
                .accessibilityLabel("Mark the spot again")
            }
        }
        .padding(.top, DS.Spacing.s)
    }

    /// DESIGN-GAP: the stand-in's height, remembered for next time.
    private var heightStepper: some View {
        HStack(spacing: DS.Spacing.s) {
            Button { heightCM = max(100, heightCM - 2) } label: { Image(systemName: "minus") }
                .accessibilityLabel("Shorter")
            Text("Your height \(heightCM) cm").font(DS.Typography.label).monospacedDigit()
            Button { heightCM = min(220, heightCM + 2) } label: { Image(systemName: "plus") }
                .accessibilityLabel("Taller")
        }
        .font(.system(size: 13, weight: .bold))
        .foregroundStyle(DS.Palette.paper)
        .padding(.horizontal, DS.Spacing.sm)
        .frame(height: CaptureLayout.pillHeight)
        .background(DS.Palette.scrim, in: Capsule())
    }

    @ViewBuilder
    private var topPill: some View {
        switch phase {
        case .aligning:
            if live != nil, !spotMarked {
                InstructionPill(text: hasPerson ? "Tap where you'll stand" : "Tap where the subject goes",
                                systemImage: "hand.tap")
            } else if isPerforming {
                InstructionPill(text: countdown == nil ? cue.text : "Recording in \(countdown ?? 0)",
                                systemImage: cue.systemImage, style: cue == .holdStill ? .signal : .dark)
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
        } else if !guide.hasFrame, live?.sceneState == .relocalizing {
            InstructionPill(text: "Look around your space", systemImage: "viewfinder")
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

    private var bottomBar: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: DS.Spacing.s) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(Int(((guidance?.match ?? 0) * 100).rounded()))")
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
                .disabled(phase != .aligning || shot == nil || !spotMarked)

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
        "\(project?.id.uuidString ?? "-") \(shot?.id.uuidString ?? "-")"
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

    /// Why the shot does not fit the scanned room, if it does not.
    private var fitText: String? {
        guard let link = live?.sceneLink, let plan = shot?.plan, let problem = SceneFit.check(plan, in: link) else {
            return nil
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

    // MARK: Solo flow (v2)

    private func markSpot(_ hit: simd_float4x4) {
        guard let live, !live.hasSpot, phase == .aligning else { return }
        let person = shot?.plan.subjects.first { $0.kind == .person }
        let offset = person.map { SIMD2(Float($0.position.x), Float($0.position.z)) } ?? .zero
        live.setSpot(hit: hit, subjectOffset: offset)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    private func remarkSpot() {
        endPerforming()
        stopRehearsal()
        isLocked = false
        live?.clearSpot()
    }

    /// Lined up and still on a stand, on a shot with a person, not busy otherwise.
    private var performReady: Bool {
        live != nil && hasPerson && isLocked && (live?.isStill ?? false) && phase == .aligning && !isRehearsing
    }

    private func updatePerformReady(_ ready: Bool) {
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
        guide.setVisibility(standIn: false, ghost: false)
        guide.setPeople([])
        live?.setDetectsPeople(true)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        coach.say("Phone is set. " + SoloCue.stepIn.text, now: true)
    }

    private func endPerforming() {
        performTimer?.cancel()
        holdTimer?.cancel()
        countdownTask?.cancel()
        countdown = nil
        guard isPerforming else { return }
        isPerforming = false
        guide.setVisibility(standIn: true, ghost: true)
        guide.setPeople(nil)
        live?.setDetectsPeople(false)
        coach.stop()
    }

    /// Speaks each new cue; a second of "Hold still" starts the countdown, and any
    /// other cue stops it.
    private func updateCue(_ next: SoloCue) {
        guard isPerforming, phase == .aligning else { return }
        let changed = next != cue
        cue = next
        if next == .holdStill {
            guard countdown == nil, changed || holdTimer == nil else { return }
            if changed { coach.say(next.text) }
            holdTimer?.cancel()
            holdTimer = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, cue == .holdStill, isPerforming else { return }
                startCountdown()
            }
        } else {
            holdTimer?.cancel()
            holdTimer = nil
            if countdown != nil {
                countdownTask?.cancel()
                countdown = nil
            }
            coach.say(next.text, now: changed)
        }
    }

    private func startCountdown() {
        countdownTask?.cancel()
        countdownTask = Task { @MainActor in
            for n in [3, 2, 1] {
                countdown = n
                coach.say("\(n)", now: true)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
            }
            countdown = nil
            startTake()
        }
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
            if isMovingShot, !hasPerson, rehearsedShotID != shot?.id {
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

    // MARK: Work

    private func load() async {
        let stored = await services.store.loadAll().first { $0.id == projectID }
        // DESIGN-GAP: a project that is not in the store (previews, a fresh simulator)
        // falls back to the candle demo project.
        project = stored ?? MockData.project
        if activeShotID == nil { activeShotID = shotID }
        guide.configure(plan: shot?.plan)
        guide.setStandInHeight(Double(heightCM) / 100)
        live?.setLens(mm: shot?.plan.lensMM)
        guide.setFrame(live?.planFrame, floor: live?.floorOffset ?? -0.75)
        guide.setScene(live?.sceneState == .linked ? live?.sceneLink : nil)
    }

    private func runGuidance() async {
        guard let shot else { return }
        guidance = nil
        let reference = shot.thumbnailPath.map { URL(fileURLWithPath: $0) }
        for await next in services.capture.guidance(target: shot.plan.camera, referenceFrame: reference) {
            guidance = next
        }
    }

    /// Records right away (no countdown); the ghost starts the move with the take.
    private func startTake() {
        guard phase == .aligning, let shot else { return }
        stopRehearsal()
        lockTimer?.cancel()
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
