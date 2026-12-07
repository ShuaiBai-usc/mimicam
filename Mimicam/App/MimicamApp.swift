// App entry. Owner: P1.

import SwiftUI

@main
struct MimicamApp: App {
    @State private var router = AppRouter()
    private let services = Services.forLaunch()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(router)
                .environment(\.services, services)
        }
    }
}
