// Mock implementations of every service. They return the bundled demo data
// (the candle unboxing video) so every screen can be built and previewed
// before the Live services exist. Owner: P5.

import Foundation

enum MockData {
    /// Analysis of the candle unboxing demo video (Resources/Mocks/analysis_candle.json).
    static var analysis: VideoAnalysis {
        (try? BundleJSON.load(VideoAnalysis.self, named: "analysis_candle")) ?? fallbackAnalysis
    }

    /// A scanned small apartment room with one window and a desk (Resources/Mocks/room_apartment.json).
    static var room: RoomScan {
        (try? BundleJSON.load(RoomScan.self, named: "room_apartment"))
            ?? RoomScan(size: Vec3(x: 3.6, y: 2.6, z: 4.2), windows: [], walls: [], table: nil)
    }

    /// Gear in My gear by default.
    static let gear: [GearKind] = [.tripod, .ledPanel, .lamp, .window]

    static var project: Project {
        Project(id: UUID(uuidString: "6F1E2D3C-0000-4000-8000-000000000001")!,
                analysis: analysis,
                room: room,
                gear: gear,
                takes: [],
                referenceVideoPath: Bundle.main.url(forResource: "demo_candle", withExtension: "mp4")?.path)
    }

    /// Used only if the JSON is missing from the bundle, so previews never crash.
    private static var fallbackAnalysis: VideoAnalysis {
        VideoAnalysis(id: UUID(), title: "Demo video", duration: 0, shots: [])
    }
}

enum MockError: Error {
    case missingDemoVideo
}

final class MockAnalysisService: AnalysisService {
    func analyze(videoURL: URL) async throws -> VideoAnalysis {
        try await Task.sleep(nanoseconds: 1_500_000_000)
        return MockData.analysis
    }
}

final class MockPlanAdapter: PlanAdapter {
    func adapt(plan: ShotPlan, room: RoomScan?, gear: [GearKind]) async throws -> ShotPlan {
        var adapted = plan
        // Simple substitution so the effect is visible in previews:
        // a softbox the user does not own becomes the window, if there is one.
        if !gear.contains(.softbox), room?.windows.isEmpty == false {
            for index in adapted.lights.indices where adapted.lights[index].gear == .softbox {
                adapted.lights[index].gear = .window
                adapted.lights[index].note = "No softbox today: use the window as this light."
            }
        }
        return adapted
    }
}

final class MockRoomScanner: RoomScanner {
    private var stored: RoomScan?
    var supportsLiDAR: Bool { true }
    func savedScan() -> RoomScan? { stored }
    func save(_ scan: RoomScan) { stored = scan }
}

final class MockCaptureService: CaptureService {
    /// Starts off target and converges, so the edge glow and match % can be built without a device.
    func guidance(target: CameraSpec, referenceFrame: URL?) -> AsyncStream<Guidance> {
        AsyncStream { continuation in
            let task = Task {
                var current = Guidance(heightDelta: 0.12, tiltDelta: -6, lateralDelta: 0.05, match: 0.42)
                while !Task.isCancelled {
                    continuation.yield(current)
                    current.heightDelta *= 0.92
                    current.tiltDelta *= 0.92
                    current.lateralDelta *= 0.92
                    current.match = min(0.96, current.match + 0.02)
                    try? await Task.sleep(nanoseconds: 66_000_000)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func record(duration: Double) async throws -> URL {
        try await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
        guard let url = Bundle.main.url(forResource: "demo_candle", withExtension: "mp4") else {
            throw MockError.missingDemoVideo
        }
        return url
    }
}

final class MockScoringService: ScoringService {
    func score(take: Take, reference: Shot, referenceVideo: URL?) async -> TakeScore {
        TakeScore(framing: 86, move: 78, timing: 90, total: 85)
    }
}

final class MockEditService: EditService {
    func build(project: Project) async throws -> URL {
        try await Task.sleep(nanoseconds: 1_000_000_000)
        guard let url = Bundle.main.url(forResource: "demo_candle", withExtension: "mp4") else {
            throw MockError.missingDemoVideo
        }
        return url
    }

    func exportToPhotos(_ url: URL) async throws {}
}

final class MockProjectStore: ProjectStore {
    private var projects: [UUID: Project] = [:]

    func loadAll() async -> [Project] {
        projects.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    func save(_ project: Project) async {
        projects[project.id] = project
    }

    func delete(id: UUID) async {
        projects[id] = nil
    }
}
