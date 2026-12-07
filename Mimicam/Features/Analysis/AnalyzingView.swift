// Owner: P2. Task card: Docs/tasks/P2-04.md
// Figma: Analyzing (52:196 → 171:1766), Analyzed (52:346)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct AnalyzingView: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Analyzing", task: "P2-04", figmaFrame: "Analyzing (52:196 → 171:1766), Analyzed (52:346)")
    }
}

#Preview {
    AnalyzingView()
        .environment(\.services, .mock)
}
