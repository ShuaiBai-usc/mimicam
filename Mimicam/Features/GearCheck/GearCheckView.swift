// Owner: P3. Task card: Docs/tasks/P3-04.md
// Figma: Gear check (53:120): the "This shoot" sheet over the plan.
// Keep the type name: the router uses it.

import SwiftUI

struct GearCheckView: View {
    @Environment(\.services) private var services
    @Environment(AppRouter.self) private var router

    var projectID: UUID? = nil
    var shotID: UUID? = nil

    @State private var project: Project?
    @State private var selection: Set<GearKind> = []
    @State private var mode: Mode = .mine
    @State private var isAdapting = false

    enum Mode: Hashable { case mine, original }

    private var shot: Shot? {
        project?.analysis.shots.first { $0.id == shotID } ?? project?.analysis.shots.first
    }

    var body: some View {
        // The plan stays visible, dimmed, behind the sheet, as in 53:120.
        // DESIGN-GAP: drawn as a fixed panel rather than a draggable system sheet, so
        // it cannot be swiped away before a choice is made (every route into shooting
        // passes Gear check, PRD SC-1).
        ZStack(alignment: .bottom) {
            PlanView(projectID: projectID, shotID: shotID, isBehindSheet: true)
            DS.Palette.scrim.ignoresSafeArea()
            sheet
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
    }

    private var sheet: some View {
        SheetContainer {
            VStack(alignment: .leading, spacing: DS.Spacing.m) {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text("This shoot")
                        .font(DS.Typography.hero)
                        .tracking(DS.Tracking.sora * 24)
                        .foregroundStyle(DS.Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Picked for shot \(shot?.index ?? 1)")
                        .font(DS.Typography.subtitle)
                        .foregroundStyle(DS.Palette.mute)
                }

                SegmentedControl(selection: $mode, options: [(.mine, "My gear"), (.original, "Original")])

                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Spacing.m) {
                        caption(mode == .mine ? "YOUR GEAR" : "IN THE ORIGINAL")
                        grid(mode == .mine ? GearDisplay.ownable : originalGear, editable: mode == .mine)
                        if mode == .mine {
                            caption("AROUND YOU")
                            // DESIGN-GAP: Figma also shows "Flashlight"; the contract's GearKind
                            // has no flashlight, so only Window is listed.
                            grid([.window], editable: true)
                        }
                    }
                }
                .scrollIndicators(.hidden)

                VStack(spacing: DS.Spacing.sm) {
                    Button {
                        Task { await continueWith(Array(selection)) }
                    } label: {
                        if isAdapting {
                            // DESIGN-GAP: no loading state in Figma while the plan adapts.
                            ProgressView().tint(DS.Palette.paper)
                        } else {
                            Text("Use these \(selection.count)")
                        }
                    }
                    .buttonStyle(MimicamButtonStyle(kind: .primary))
                    .disabled(selection.isEmpty || isAdapting)

                    HStack {
                        Button("Phone only") { Task { await continueWith([.phoneOnly]) } }
                        Spacer()
                        Button("Skip") { finish() }
                    }
                    .font(DS.Typography.button)
                    .foregroundStyle(DS.Palette.graphite)
                    .buttonStyle(.plain)
                    .disabled(isAdapting)
                    .padding(.horizontal, DS.Spacing.l)
                }
            }
        }
        .padding(.bottom, DS.Spacing.sheetBottom - DS.Spacing.screen)
        .frame(height: DS.Size.gearCheckSheetHeight)
        .background(DS.Palette.paper,
                    in: UnevenRoundedRectangle(topLeadingRadius: DS.Radius.sheet, topTrailingRadius: DS.Radius.sheet))
        .ignoresSafeArea(edges: .bottom)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(DS.Typography.caption)
            .tracking(DS.Tracking.caption)
            .foregroundStyle(DS.Palette.mute)
    }

    private func grid(_ gear: [GearKind], editable: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(DS.Size.tileWidth), spacing: DS.Spacing.sm), count: 3),
                  alignment: .leading, spacing: DS.Spacing.sm) {
            ForEach(gear, id: \.self) { kind in
                GearTile(icon: GearDisplay.icon(kind), label: GearDisplay.title(kind),
                         isOn: editable ? selection.contains(kind) : true) {
                    guard editable else { return }
                    if selection.contains(kind) { selection.remove(kind) } else { selection.insert(kind) }
                }
                .allowsHitTesting(editable)
            }
        }
    }

    /// The gear the reference used, read from the plan: its lights, plus the mount
    /// a still shot needs or the slider a camera move was made with.
    private var originalGear: [GearKind] {
        guard let plan = shot?.plan else { return [] }
        var gear = plan.lights.map(\.gear)
        gear.append(plan.move.type == .staticShot ? .tripod : .slider)
        var seen = Set<GearKind>()
        return gear.filter { seen.insert($0).inserted }
    }

    // MARK: Actions

    @MainActor
    private func load() async {
        let projects = await services.store.loadAll()
        project = projects.first { $0.id == projectID } ?? projects.first ?? MockData.project
        // Prefilled from My gear (Profile), so Continue is one tap.
        selection = Set(MyGear.load())
    }

    /// Adapt the plan to the chosen gear, save, and open the plan.
    @MainActor
    private func continueWith(_ gear: [GearKind]) async {
        guard var project, let index = project.analysis.shots.firstIndex(where: { $0.id == shot?.id }) else {
            finish(); return
        }
        isAdapting = true
        let plan = project.analysis.shots[index].plan
        let adapted = (try? await services.planAdapter.adapt(plan: plan, room: project.room, gear: gear)) ?? plan
        project.analysis.shots[index].plan = adapted
        project.gear = gear
        project.updatedAt = Date()
        await services.store.save(project)
        self.project = project
        isAdapting = false
        finish()
    }

    /// Replace Gear check with the plan, so Back from the plan does not reopen this sheet.
    private func finish() {
        guard let project, let shot else { return }
        if !router.path.isEmpty { router.path.removeLast() }
        router.open(.plan(projectID: project.id, shotID: shot.id))
    }
}

#Preview {
    GearCheckView()
        .environment(\.services, .mock)
        .environment(AppRouter())
}
