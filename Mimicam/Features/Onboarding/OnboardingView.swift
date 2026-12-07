// Owner: P1. Task card: Docs/tasks/P1-05.md
// Figma: 00 Onboarding (125:1030)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct OnboardingView: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Onboarding", task: "P1-05", figmaFrame: "00 Onboarding (125:1030)")
    }
}

#Preview {
    OnboardingView()
        .environment(\.services, .mock)
}
