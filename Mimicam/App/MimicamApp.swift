// App entry. Owner: P1.

import SwiftUI

@main
struct MimicamApp: App {
    @State private var router = AppRouter()
    private let services = Services.forLaunch()

    var body: some Scene {
        WindowGroup {
            // LOCAL TEST BRANCH ONLY, never merge: opens the P2 Gemini check
            // with the live analysis service instead of the app.
            GeminiCheckView()
                .environment(\.services, {
                    var live = Services.mock
                    live.analysis = GeminiAnalysisService()
                    return live
                }())
        }
    }
}
