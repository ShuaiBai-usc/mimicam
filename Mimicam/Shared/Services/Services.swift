// The set of services the app runs with, injected through the SwiftUI environment.
// Views read `@Environment(\.services) private var services` and never create
// a service themselves. Owner: P5.

import SwiftUI

struct Services {
    var analysis: any AnalysisService
    var planAdapter: any PlanAdapter
    var roomScanner: any RoomScanner
    var capture: any CaptureService
    var scoring: any ScoringService
    var edit: any EditService
    var store: any ProjectStore

    /// Everything mocked. Used by previews and by DemoMode until Live versions exist.
    static let mock = Services(
        analysis: MockAnalysisService(),
        planAdapter: MockPlanAdapter(),
        roomScanner: MockRoomScanner(),
        capture: MockCaptureService(),
        scoring: MockScoringService(),
        edit: MockEditService(),
        store: MockProjectStore()
    )

    /// The services the app launches with.
    /// Each owner swaps their Mock for the Live version here when it is ready,
    /// e.g. `s.analysis = GeminiAnalysisService()`. In DemoMode, P2-06 makes the
    /// Live analysis return the cached response instead of calling the network.
    static func forLaunch() -> Services {
        var s = Services.mock
        // P2-01: live Gemini analysis outside DemoMode. Inside it, the pre-analyzed
        // videos in DemoLibrary answer in seconds; any other video gets the mock.
        if AppConfig.isDemoMode {
            s.analysis = DemoAnalysisService()
        } else {
            s.analysis = GeminiAnalysisService()
        }
        // P2-05: Gemini outside DemoMode, the rule-based fallback alone inside it.
        s.planAdapter = GeminiPlanAdapter()
        // P5-03: projects are saved on the device, in DemoMode too.
        s.store = LiveProjectStore.shared
        // P5-04: takes scored against the reference with Vision.
        s.scoring = LiveScoringService()
        // P5-05 / P5-06: the edit is built on the device and saved to Photos.
        s.edit = LiveEditService()
        // P4: live AR capture on devices that support it; the simulator keeps the mock.
        #if !targetEnvironment(simulator)
        if ARCaptureService.isSupported {
            s.capture = ARCaptureService.shared
        }
        #endif
        // P4: LiDAR check and the saved space.
        s.roomScanner = LiveRoomScanner()
        return s
    }
}

private struct ServicesKey: EnvironmentKey {
    static let defaultValue: Services = .mock
}

extension EnvironmentValues {
    var services: Services {
        get { self[ServicesKey.self] }
        set { self[ServicesKey.self] = newValue }
    }
}
