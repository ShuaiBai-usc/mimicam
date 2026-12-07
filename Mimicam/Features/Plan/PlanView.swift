// Owner: P3. Task card: Docs/tasks/P3-03.md
// Figma: Plan · Scene (53:302), Lights (53:447), Move (53:585)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct PlanView: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Shooting plan", task: "P3-03", figmaFrame: "Plan · Scene (53:302), Lights (53:447), Move (53:585)")
    }
}

#Preview {
    PlanView()
        .environment(\.services, .mock)
}
