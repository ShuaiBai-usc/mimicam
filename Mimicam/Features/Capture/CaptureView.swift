// Mimic: the AR guide. Lines the phone up with the plan's camera, counts down,
// records the shot for its duration and saves the take.
// Owner: P4. Task cards: Docs/tasks/P4-03.md, P4-04.md, P4-05.md, P4-06.md, P4-07.md
// Figma: AR sequence (54:387, 169:1376, 169:1428, 169:1480, 169:1532, 169:1584, 169:1636),
//        countdown (169:1711).
//
// On a device the camera and readings come from ARCaptureService. In the simulator
// and in previews the mock guidance stream drives the same screen, with the shot's
// thumbnail standing in for the camera (DESIGN-GAP: no camera there).

import SwiftUI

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
    @State private var countdownSeconds = 3
    @State private var errorMessage: String?

    enum Phase: Equatable {
        case aligning
        case countdown(Int)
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

    var body: some View {
        ZStack {
            cameraLayer
            EdgeGlow(edge: state?.edge, strength: state?.strength ?? 0,
                     isLocked: (state?.isLocked ?? false) && phase == .aligning)
            VStack(spacing: 0) {
                topBar
                topPill.padding(.top, DS.Spacing.sm)
                Spacer()
                TargetRing(guidance: guidance, isLocked: (state?.isLocked ?? false) || isRecording)
                Spacer()
                bottomPill.padding(.bottom, DS.Spacing.m)
                bottomBar
            }
            .padding(.horizontal, DS.Spacing.m)
            if case .countdown(let n) = phase {
                Text("\(n)")
                    .font(CaptureLayout.countdownFont)
                    .foregroundStyle(DS.Palette.paper)
                    .contentTransition(.numericText(countsDown: true))
                    .allowsHitTesting(false)
            }
        }
        .background(DS.Palette.night)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        .task { await load() }
        .task(id: guidanceKey) { await runGuidance() }
        .onAppear { live?.start(outdoor: outdoor.isOutdoor) }
        .onDisappear { live?.stop() }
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
            ARPreview(session: live.session).ignoresSafeArea()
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
            if live != nil, live?.pose == nil {
                InstructionPill(text: "Point the camera at the table", systemImage: "viewfinder")
            } else if let state {
                if state.isLocked {
                    if let hint = lightHint {
                        InstructionPill(text: hint, systemImage: "sun.max.fill")
                    } else {
                        InstructionPill(text: "Locked", systemImage: "checkmark", style: .signal)
                    }
                } else {
                    InstructionPill(text: state.text, arrow: state.arrow)
                }
            }
        case .countdown:
            InstructionPill(text: "Hold steady", style: .signal)
        case .recording(let elapsed):
            InstructionPill(text: String(format: "%.1f / %.1f", elapsed, shot?.duration ?? 0),
                            systemImage: "circle.fill")
        case .saving:
            // DESIGN-GAP: no frame for saving; the plainest pill.
            InstructionPill(text: "Saving take…")
        }
    }

    @ViewBuilder
    private var bottomPill: some View {
        if isRecording, let move = shot?.plan.move {
            let hint = GuidanceEngine.moveHint(move)
            InstructionPill(text: hint.text, arrow: hint.arrow, style: .signal)
        } else {
            Color.clear.frame(height: CaptureLayout.pillHeight)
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
                .opacity(isCountingDown ? 0.4 : 1)
                ShotThumbnail(path: shot?.thumbnailPath)
                    .frame(width: CaptureLayout.insetSize.width, height: CaptureLayout.insetSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb))
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.thumb).strokeBorder(DS.Palette.paper, lineWidth: 1.5))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            RecordButton(isRecording: isRecording) { startTake() }
                .disabled(phase != .aligning || shot == nil)

            Button {
                countdownSeconds = countdownSeconds == 3 ? 10 : 3
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image("icon-timer")
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: DS.Size.iconNav, height: DS.Size.iconNav)
                        .foregroundStyle(DS.Palette.paper)
                        .frame(width: DS.Size.navButton, height: DS.Size.navButton)
                        .background(DS.Palette.scrim, in: Circle())
                    if countdownSeconds == 10 {
                        // DESIGN-GAP: the frame does not show the 10 s self-timer state.
                        Text("10")
                            .font(DS.Typography.micro)
                            .foregroundStyle(DS.Palette.paper)
                            .padding(.horizontal, 4)
                            .background(DS.Palette.signal, in: Capsule())
                    }
                }
            }
            .accessibilityLabel(countdownSeconds == 10 ? "Self-timer 10 seconds" : "Self-timer 3 seconds")
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.bottom, DS.Spacing.s)
    }

    // MARK: State

    private var isRecording: Bool {
        if case .recording = phase { return true }
        return false
    }

    private var isCountingDown: Bool {
        if case .countdown = phase { return true }
        return false
    }

    private var filmedIDs: Set<UUID> {
        Set(project?.takes.map(\.shotID) ?? [])
    }

    private var guidanceKey: String {
        "\(project?.id.uuidString ?? "-") \(shot?.id.uuidString ?? "-")"
    }

    /// What the screen shows: turn outdoors, then height, distance and tilt.
    private var state: GuidanceState? {
        guard let guidance, let plan = shot?.plan else { return nil }
        var distanceDelta: Double?
        if let current = live?.pose?.distanceToTable {
            distanceDelta = current - GuidanceEngine.targetDistance(plan)
        }
        var turn: (turn: Double, phrase: String)?
        if outdoor.isOutdoor, let sun = outdoor.sun, sun.elevation > 0, let heading = live?.pose?.headingDeg {
            turn = GuidanceEngine.turnDelta(plan: plan, sunAzimuth: sun.azimuth, cameraHeading: heading)
        }
        return GuidanceEngine.evaluate(guidance, distanceDelta: distanceDelta,
                                       turnDelta: turn?.turn, sunPhrase: turn?.phrase)
    }

    private var lightHint: String? {
        guard let light = live?.light, let plan = shot?.plan else { return nil }
        return LightAdvisor.hint(light, daylightPlan: LightAdvisor.isDaylightPlan(plan, outdoor: outdoor.isOutdoor),
                                 outdoor: outdoor.isOutdoor)
    }

    // MARK: Work

    private func load() async {
        let stored = await services.store.loadAll().first { $0.id == projectID }
        // DESIGN-GAP: a project that is not in the store (previews, a fresh simulator)
        // falls back to the candle demo project.
        project = stored ?? MockData.project
        if activeShotID == nil { activeShotID = shotID }
    }

    private func runGuidance() async {
        guard let shot else { return }
        guidance = nil
        let reference = shot.thumbnailPath.map { URL(fileURLWithPath: $0) }
        for await next in services.capture.guidance(target: shot.plan.camera, referenceFrame: reference) {
            guidance = next
        }
    }

    private func startTake() {
        guard phase == .aligning, let shot else { return }
        Task { @MainActor in
            for n in stride(from: countdownSeconds, through: 1, by: -1) {
                withAnimation(.smooth(duration: 0.35)) { phase = .countdown(n) }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            let duration = max(1, shot.duration)
            let start = Date()
            phase = .recording(elapsed: 0)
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
                phase = .saving
                try await saveTake(from: url, shot: shot)
            } catch {
                clock.cancel()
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
        router.open(.takeReview(projectID: updated.id, takeID: takeID))
    }
}

#Preview {
    NavigationStack {
        CaptureView()
    }
    .environment(AppRouter())
    .environment(\.services, .mock)
}
