// Service protocols. Frozen Monday 11:00 with the data contract.
// Owner: P5. Each protocol has a Mock (Shared/Services/Mocks) that every
// feature builds against first. The owner listed on each protocol adds the
// Live implementation in their own feature folder.

import Foundation

/// Owner: P2. Uploads the reference video to Gemini and returns shots with a plan each.
protocol AnalysisService {
    func analyze(videoURL: URL) async throws -> VideoAnalysis
}

/// Owner: P2. Fits a plan to the scanned room and the gear the user has today.
protocol PlanAdapter {
    func adapt(plan: ShotPlan, room: RoomScan?, gear: [GearKind]) async throws -> ShotPlan
}

/// Owner: P4. The scan UI itself (RoomCaptureView or plane detection) lives in
/// Features/Scan and calls `save(_:)` when it finishes.
protocol RoomScanner {
    /// True on iPhones with LiDAR (RoomPlan). False means plane-detection fallback.
    var supportsLiDAR: Bool { get }
    func savedScan() -> RoomScan?
    func save(_ scan: RoomScan)
}

/// Live alignment between the phone and the plan's camera.
struct Guidance: Hashable {
    /// Meters. Positive means raise the phone.
    var heightDelta: Double
    /// Degrees. Positive means tilt up.
    var tiltDelta: Double
    /// Meters. Positive means move right.
    var lateralDelta: Double
    /// 0 to 1, similarity of the live frame to the reference frame.
    var match: Double
}

/// Owner: P4.
protocol CaptureService {
    /// Emits guidance at 15 fps or more until the stream is cancelled.
    func guidance(target: CameraSpec, referenceFrame: URL?) -> AsyncStream<Guidance>
    /// Records the clean camera feed (no overlays) for `duration` seconds and returns the file.
    func record(duration: Double) async throws -> URL
}

/// Owner: P5.
protocol ScoringService {
    func score(take: Take, reference: Shot, referenceVideo: URL?) async -> TakeScore
}

/// Owner: P5.
protocol EditService {
    /// Builds the edit on the reference's cut points; unfilmed shots use the original clip.
    func build(project: Project) async throws -> URL
    func exportToPhotos(_ url: URL) async throws
}

/// Owner: P5. SwiftData-backed in the Live version.
protocol ProjectStore {
    func loadAll() async -> [Project]
    func save(_ project: Project) async
    func delete(id: UUID) async
}
