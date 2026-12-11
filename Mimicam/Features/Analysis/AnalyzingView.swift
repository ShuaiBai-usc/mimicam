// Owner: P2. Task card: Docs/tasks/P2-04.md
// Figma: Analyzing 1 (52:196), 2 (171:1460), 3 (171:1613), 4 (171:1766), Analyzed (52:346)
//
// The shot's plan already came back from Gemini on Reading. This screen walks
// through it in four steps (space, people & props, lights, camera move) while
// the illustration builds up, then shows the Analyzed summary.

import SwiftUI

struct AnalyzingView: View {
    let projectID: UUID
    let shotID: UUID

    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router
    @State private var project: Project?
    @State private var done = 0          // steps finished, 0…4
    @State private var percent = 0.0     // 0…100
    @State private var scanPhase = 0.0

    private var shot: Shot? { project?.analysis.shots.first { $0.id == shotID } }
    private var isReady: Bool { done >= Step.allCases.count }

    var body: some View {
        VStack(spacing: 0) {
            navBar
            if let shot, let project {
                panel(shot)
                    .padding(.horizontal, DS.Spacing.screen)
                    .padding(.top, DS.Spacing.home)
                if isReady {
                    summary(shot.plan)
                        .padding(.horizontal, DS.Spacing.screen)
                        .padding(.top, DS.Spacing.home)
                        .transition(.opacity)
                } else {
                    steps
                        .padding(.horizontal, DS.Spacing.screen)
                        .padding(.top, DS.Spacing.home)
                }
                Spacer(minLength: 0)
                Button("Continue") {
                    // Scan and Gear check once per video, then straight to the plan (ShotSetup).
                    Task { router.open(await ShotSetup.route(for: shot.id, in: project.id, services: services)) }
                }
                .buttonStyle(MimicamButtonStyle(kind: .primary))
                .disabled(!isReady)
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.bottom, DS.Spacing.s)
            } else {
                // DESIGN-GAP: no loading state in Figma; the store answers at once.
                Spacer()
            }
        }
        .background(DS.Palette.paper)
        .toolbar(.hidden, for: .navigationBar)
        .task { await run() }
    }

    // MARK: Steps

    private enum Step: Int, CaseIterable {
        case space, people, lights, move

        var title: String {
            switch self {
            case .space: "Space"
            case .people: "People & props"
            case .lights: "Lights"
            case .move: "Camera move"
            }
        }

        var icon: String {
            switch self {
            case .space: "icon-cube"
            case .people: "icon-user"
            case .lights: "icon-sun"
            case .move: "icon-route"
            }
        }
    }

    private func run() async {
        project = await services.store.loadAll().first { $0.id == projectID }
        guard shot != nil else { return }
        // A shot that was analyzed before opens straight on its summary.
        if PlanProgress.isPlanReady(shotID) {
            done = Step.allCases.count
            percent = 100
            return
        }
        let ticks = 12
        for step in Step.allCases {
            scanPhase = 0
            try? await Task.sleep(nanoseconds: 16_000_000)
            withAnimation(.linear(duration: Self.stepDuration)) { scanPhase = 1 }
            let from = Double(step.rawValue) * 25
            for tick in 1...ticks {
                try? await Task.sleep(nanoseconds: UInt64(Self.stepDuration / Double(ticks) * 1_000_000_000))
                if Task.isCancelled { return }
                percent = from + 24 * Double(tick) / Double(ticks)
            }
            withAnimation(.smooth(duration: 0.35)) { done = step.rawValue + 1 }
        }
        withAnimation(.smooth(duration: 0.35)) { percent = 100 }
        PlanProgress.markPlanReady(shotID)
    }

    /// Figma cannot show timing; one second and a bit per step keeps the screen readable.
    private static let stepDuration = 1.2

    private var steps: some View {
        VStack(spacing: 0) {
            ForEach(Step.allCases, id: \.self) { step in
                StepRow(title: step.title, icon: step.icon, state: state(of: step))
            }
        }
    }

    private func state(of step: Step) -> StepRow.State {
        if step.rawValue < done { return .done }
        if step.rawValue == done { return .active }
        return .pending
    }

    // MARK: Nav bar

    private var navBar: some View {
        HStack {
            IconButton(icon: "icon-back", label: "Back") { router.path.removeLast() }
            Spacer()
            // DESIGN-GAP: Analyzed (52:346) shows a share button; sharing a plan is P2 priority
            // in the PRD (PL-8) and has no sheet in Figma for this screen. Left out.
            Color.clear.frame(width: DS.Size.navButton, height: DS.Size.navButton)
        }
        .overlay {
            Text(shot.map { "Shot \($0.index)" } ?? "")
                .font(DS.Typography.navTitle)
                .foregroundStyle(DS.Palette.ink)
        }
        .frame(height: DS.Size.navBarHeight)
        .padding(.horizontal, DS.Spacing.screen)
    }

    // MARK: Panel

    private func panel(_ shot: Shot) -> some View {
        PlanSceneIllustration(plan: shot.plan, revealed: done, scanPhase: scanPhase,
                              hasTable: SceneSurface.hasTable(shot.id))
            .frame(height: Layout.panelHeight)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous))
            .overlay(alignment: .topLeading) { badge.padding(DS.Spacing.m) }
            .overlay(alignment: .bottomTrailing) {
                if !isReady {
                    ShotThumbnail(path: shot.thumbnailPath)
                        .frame(width: Layout.inset.width, height: Layout.inset.height)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.thumb, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: DS.Radius.thumb, style: .continuous)
                                .strokeBorder(DS.Palette.paperMuted, lineWidth: DS.Size.hairline)
                        }
                        .padding(DS.Spacing.m)
                        .transition(.opacity)
                }
            }
    }

    @ViewBuilder private var badge: some View {
        HStack(spacing: DS.Spacing.xsPlus) {
            if isReady {
                Image("icon-check")
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: DS.Size.iconSmall, height: DS.Size.iconSmall)
                Text("Ready")
            } else {
                Text("\(Int(percent))%")
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
        .font(DS.Typography.action)
        .foregroundStyle(DS.Palette.paper)
        .padding(.horizontal, DS.Spacing.sm)
        .padding(.vertical, DS.Spacing.xsPlus)
        .background(DS.Palette.paper.opacity(0.12), in: Capsule())
    }

    // MARK: Analyzed summary (52:346)

    private func summary(_ plan: ShotPlan) -> some View {
        let columns = [GridItem(.flexible(), spacing: DS.Spacing.sm), GridItem(.flexible(), spacing: DS.Spacing.sm)]
        return LazyVGrid(columns: columns, spacing: DS.Spacing.sm) {
            AnalyzedStatCard(value: "\(plan.lensMM)mm", label: "Lens")
            AnalyzedStatCard(value: String(format: "%.1f m", plan.camera.position.y + Self.tableHeight), label: "Height")
            AnalyzedStatCard(value: "\(plan.lights.count)", label: "Lights")
            AnalyzedStatCard(value: LibraryFormat.move(plan.move.type), label: "Move")
        }
    }

    /// Contract: the floor is at y = -(table height), about -0.75. Height is shown from the floor.
    private static let tableHeight = 0.75

    // TOKEN-REQUEST (P1): read from 52:196 and 52:346, not in DS yet.
    private enum Layout {
        static let panelHeight: CGFloat = 372
        static let inset = CGSize(width: 56, height: 100)
    }
}

// MARK: - Step row (52:196 → 171:1766)

private struct StepRow: View {
    enum State { case pending, active, done }
    let title: String
    let icon: String
    let state: State

    var body: some View {
        HStack(spacing: DS.Spacing.row) {
            Image(icon)
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.iconNav, height: DS.Size.iconNav)
                .foregroundStyle(iconColor)
                .frame(width: DS.Size.rowIcon, height: DS.Size.rowIcon)
                .background(circleColor, in: Circle())
            Text(title)
                .font(DS.Typography.rowLabel)
                .foregroundStyle(state == .pending ? DS.Palette.mute : DS.Palette.ink)
            Spacer()
            trailing
        }
        .padding(.vertical, DS.Spacing.xsPlus / 2)
        .frame(height: DS.Size.rowIcon + DS.Spacing.s + DS.Spacing.xs / 2)
        .accessibilityElement(children: .combine)
        .accessibilityValue(state == .done ? "Done" : state == .active ? "In progress" : "Waiting")
    }

    private var iconColor: Color {
        switch state {
        case .pending: DS.Palette.faint
        case .active: DS.Palette.signal
        case .done: DS.Palette.paper
        }
    }

    private var circleColor: Color {
        switch state {
        case .pending: DS.Palette.mist
        case .active: DS.Palette.signalSoft
        case .done: DS.Palette.ink
        }
    }

    @ViewBuilder private var trailing: some View {
        switch state {
        case .pending:
            EmptyView()
        case .active:
            Spinner()
        case .done:
            Image("icon-check")
                .renderingMode(.template)
                .resizable()
                .frame(width: DS.Size.iconNav, height: DS.Size.iconNav)
                .foregroundStyle(DS.Palette.ink)
        }
    }
}

/// Signal arc that turns while a step runs.
private struct Spinner: View {
    @State private var turning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.3)
            .stroke(DS.Palette.signal, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .background(Circle().stroke(DS.Palette.line, lineWidth: 2))
            .frame(width: DS.Size.iconNav, height: DS.Size.iconNav)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .onAppear {
                withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { turning = true }
            }
    }
}

// MARK: - Stat card (52:346)

private struct AnalyzedStatCard: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(value)
                .font(DS.Typography.title)
                .tracking(DS.Tracking.sora * 22)
                .foregroundStyle(DS.Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(DS.Typography.detail)
                .foregroundStyle(DS.Palette.mute)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.m)
        .background(DS.Palette.mist, in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    let services = Services.mock
    var project = MockData.project
    for index in project.analysis.shots.indices {
        project.analysis.shots[index].thumbnailPath = DiscoverCatalog.imagePath("discover-candle-\(min(index + 1, 4))")
    }
    let shot = project.analysis.shots[2]
    let id = project.id
    Task { await services.store.save(project) }
    return NavigationStack { AnalyzingView(projectID: id, shotID: shot.id) }
        .environment(AppRouter())
        .environment(\.services, services)
}
