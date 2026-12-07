// Owner: P5. Task card: Docs/tasks/P5-04.md
// Figma: Take review (54:518)
// Replace the placeholder with the real screen. Keep the type name: the router uses it.

import SwiftUI

struct TakeReviewView: View {
    @Environment(\.services) private var services

    var body: some View {
        PlaceholderScreen(title: "Take review", task: "P5-04", figmaFrame: "Take review (54:518)")
    }
}

#Preview {
    TakeReviewView()
        .environment(\.services, .mock)
}
