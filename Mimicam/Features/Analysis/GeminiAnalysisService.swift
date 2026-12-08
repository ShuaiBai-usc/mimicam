// Live AnalysisService: reference video → Gemini → VideoAnalysis.
// Owner: P2. Task card: Docs/tasks/P2-01.md
//
// Gemini answers in the shape of AnalysisPrompt.schema, which has no IDs.
// IDs are generated here on the device (Docs/contract.md, "JSON rules"),
// and obviously broken numbers are pulled back into range so the 3D plan
// and AR screens never receive a light under the floor or a negative shot.

import Foundation

final class GeminiAnalysisService: AnalysisService {
    private let client: GeminiClient

    init(client: GeminiClient = GeminiClient()) {
        self.client = client
    }

    func analyze(videoURL: URL) async throws -> VideoAnalysis {
        do {
            return try await attempt(videoURL: videoURL)
        } catch let error as GeminiError where error.isRetryable {
            // One retry (P2-01 acceptance).
            return try await attempt(videoURL: videoURL)
        } catch let error as URLError where error.code != .notConnectedToInternet {
            return try await attempt(videoURL: videoURL)
        }
    }

    private func attempt(videoURL: URL) async throws -> VideoAnalysis {
        let client = self.client
        let file = try await client.uploadVideo(at: videoURL)
        defer { Task { await client.delete(file) } }
        let json = try await client.generateJSON(file: file, prompt: AnalysisPrompt.text, schema: AnalysisPrompt.schema)
        return try Self.decode(json)
    }

    /// Turns Gemini's JSON into the contract type. Public so DemoMode (P2-06)
    /// and the prompt tests can map a saved response the same way.
    static func decode(_ json: Data) throws -> VideoAnalysis {
        let raw: RawAnalysis
        do {
            raw = try JSONDecoder().decode(RawAnalysis.self, from: json)
        } catch {
            throw GeminiError.invalidJSON(String(describing: error))
        }
        return raw.toContract()
    }
}

// MARK: - Gemini's answer (no IDs)

struct RawAnalysis: Decodable {
    let title: String
    let duration: Double
    let shots: [RawShot]

    func toContract() -> VideoAnalysis {
        let ordered = shots
            .filter { $0.end > $0.start }
            .sorted { $0.start < $1.start }
        let total = max(duration, ordered.last?.end ?? 0)
        let mapped = ordered.enumerated().map { offset, shot in
            shot.toContract(index: offset + 1, videoDuration: total)
        }
        return VideoAnalysis(id: UUID(), title: title, duration: total, shots: mapped)
    }
}

struct RawShot: Decodable {
    let index: Int
    let start: Double
    let end: Double
    let summary: String
    /// "table" or "none" (analyze-v2). Optional so older saved responses still decode.
    let surface: String?
    let plan: RawPlan

    func toContract(index: Int, videoDuration: Double) -> Shot {
        let start = max(0, start)
        let end = min(max(end, start + 0.1), max(videoDuration, start + 0.1))
        let shot = Shot(id: UUID(), index: index, start: start, end: end,
                        summary: summary, thumbnailPath: nil,
                        plan: plan.toContract(shotDuration: end - start))
        SceneSurface.record(hasTable: surface != "none", for: shot.id)
        return shot
    }
}

struct RawPlan: Decodable {
    let shotType: String
    let lensMM: Int
    let camera: CameraSpec
    let move: RawMove
    let lights: [RawLight]
    let subjects: [RawSubject]
    let setupSteps: [String]

    func toContract(shotDuration: Double) -> ShotPlan {
        let start = camera.clamped()
        let moveType = MoveType(rawValue: move.type) ?? .staticShot
        let end = moveType == .staticShot ? start : move.end.clamped()
        return ShotPlan(
            shotType: shotType,
            lensMM: min(max(lensMM, 13), 120),
            camera: start,
            move: CameraMove(type: moveType,
                             distance: moveType == .staticShot ? 0 : max(0, move.distance),
                             duration: move.duration > 0 ? move.duration : shotDuration,
                             end: end),
            lights: lights.map { $0.toContract() },
            subjects: subjects.map { $0.toContract() },
            setupSteps: setupSteps
        )
    }
}

struct RawMove: Decodable {
    let type: String
    let distance: Double
    let duration: Double
    let end: CameraSpec
}

struct RawLight: Decodable {
    let role: String
    let gear: String
    let position: Vec3
    let intensity: Double
    let note: String

    func toContract() -> LightSpec {
        LightSpec(id: UUID(),
                  role: LightRole(rawValue: role) ?? .fill,
                  gear: GearKind(rawValue: gear) ?? .ledPanel,
                  position: position.clampedToRoom(),
                  intensity: min(max(intensity, 0), 1),
                  note: note)
    }
}

struct RawSubject: Decodable {
    let kind: String
    let label: String
    let position: Vec3
    let removable: Bool

    func toContract() -> Subject {
        Subject(id: UUID(),
                kind: SubjectKind(rawValue: kind) ?? .prop,
                label: label,
                position: position.clampedToRoom(),
                removable: removable)
    }
}

// MARK: - Range checks (contract units: meters, origin at the table top)

private extension Vec3 {
    /// The prompt asks for x and z within ±2 m and y from the floor (-0.75) to 1.6 m.
    func clampedToRoom() -> Vec3 {
        Vec3(x: min(max(x, -2), 2),
             y: min(max(y, -0.75), 1.6),
             z: min(max(z, -2), 2))
    }
}

private extension CameraSpec {
    func clamped() -> CameraSpec {
        CameraSpec(position: position.clampedToRoom(), tiltDeg: min(max(tiltDeg, -90), 90))
    }
}
