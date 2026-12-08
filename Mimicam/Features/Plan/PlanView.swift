// Owner: P3. Task card: Docs/tasks/P3-03.md (P3-01 adds the 3D card)
// Figma: Plan · Scene (53:302), Lights (53:447), Move (53:585)
// Keep the type name: the router uses it.

import SwiftUI

struct PlanView: View {
    @Environment(\.services) private var services

    /// The router still calls `PlanView()`. Until it passes the route's IDs,
    /// both are nil and the screen shows the first shot of the newest project.
    var projectID: UUID? = nil
    var shotID: UUID? = nil

    @State private var shot: Shot?
    @State private var room: RoomScan?

    var body: some View {
        VStack(spacing: DS.Spacing.m) {
            if let shot {
                PlanSceneView(plan: shot.plan, room: room)
                    // Card size from Figma 53:302: 345 x 220. TODO(P3-03): ask P1 for a DS.Size token.
                    .frame(height: 220)
                    .padding(.horizontal, DS.Spacing.screen)
                // TODO(P3-03): shot switcher, view presets, Scene / Lights / Move tabs,
                // checklists, Start shooting and the more menu.
                Spacer()
            } else {
                // DESIGN-GAP: loading state, plain system spinner.
                ProgressView()
            }
        }
        .navigationTitle(shot.map { "Shot \($0.index)" } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    @MainActor
    private func load() async {
        let projects = await services.store.loadAll()
        let project = projects.first { $0.id == projectID }
            ?? projects.max { $0.updatedAt < $1.updatedAt }
            ?? MockData.project
        shot = project.analysis.shots.first { $0.id == shotID } ?? project.analysis.shots.first
        room = project.room
    }
}

#Preview {
    NavigationStack {
        PlanView()
    }
    .environment(\.services, .mock)
}
