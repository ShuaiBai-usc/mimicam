// Live PlanAdapter: plan + room scan + gear → adjusted plan.
// Owner: P2. Task card: Docs/tasks/P2-05.md · Prompt: Docs/prompts/adapt.md
//
// A second, text-only Gemini call rewrites the plan for the user's room and
// gear. Its answer is then run through PlanAdapterRules, so lights and camera
// stay inside the walls and only owned gear is used even if Gemini slips.
// If the call fails, or there is no network (DemoMode), the rules alone run.

import Foundation

final class GeminiPlanAdapter: PlanAdapter {
    private let client: GeminiClient
    private let useNetwork: Bool

    private let timeout: Duration

    init(client: GeminiClient = GeminiClient(), useNetwork: Bool = !AppConfig.isDemoMode,
         timeout: Duration = .seconds(10)) {
        self.client = client
        self.useNetwork = useNetwork
        self.timeout = timeout
    }

    struct TimedOut: Error {}

    /// Runs `work`, or throws `TimedOut` once `limit` passes (the work is cancelled).
    static func withTimeout<T: Sendable>(_ limit: Duration,
                                         _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(for: limit)
                throw TimedOut()
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw TimedOut() }
            return first
        }
    }

    func adapt(plan: ShotPlan, room: RoomScan?, gear: [GearKind]) async throws -> ShotPlan {
        guard useNetwork else {
            return PlanAdapterRules.adapt(plan, room: room, gear: gear)
        }
        do {
            // Gear check waits on this call with a spinner. Gemini can take minutes (the
            // client allows 180 s per request), which looked like a frozen app on device,
            // so after `timeout` the rules alone answer.
            let json = try await Self.withTimeout(timeout) { [client] in
                try await client.generateJSON(prompt: Self.prompt(plan: plan, room: room, gear: gear),
                                              schema: AnalysisPrompt.planSchema)
            }
            let raw = try JSONDecoder().decode(RawPlan.self, from: json)
            let merged = Self.merge(raw.toContract(shotDuration: plan.move.duration), into: plan)
            return PlanAdapterRules.adapt(merged, room: room, gear: gear)
        } catch {
            // P2-05: if the call fails, the rule-based fallback still returns a valid plan.
            return PlanAdapterRules.adapt(plan, room: room, gear: gear)
        }
    }

    /// Keeps the original IDs (P3's long-press remove and checklists use them) and the
    /// subjects' kinds and labels; takes the new geometry, gear, notes and steps.
    static func merge(_ adapted: ShotPlan, into original: ShotPlan) -> ShotPlan {
        var result = adapted
        for index in result.lights.indices where index < original.lights.count {
            let new = result.lights[index]
            result.lights[index] = LightSpec(id: original.lights[index].id, role: new.role, gear: new.gear,
                                             position: new.position, intensity: new.intensity, note: new.note)
        }
        result.subjects = original.subjects.enumerated().map { offset, subject in
            var kept = subject
            if offset < adapted.subjects.count { kept.position = adapted.subjects[offset].position }
            return kept
        }
        result.shotType = original.shotType
        if result.setupSteps.isEmpty { result.setupSteps = original.setupSteps }
        return result
    }

    static func prompt(plan: ShotPlan, room: RoomScan?, gear: [GearKind]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let planJSON = (try? encoder.encode(plan)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let roomJSON = room.flatMap { try? encoder.encode($0) }.flatMap { String(data: $0, encoding: .utf8) }
            ?? "no scan: assume a 3 x 3 m room around the table"
        let gearList = gear.isEmpty ? "only a phone" : gear.map { PlanAdapterRules.name($0) }.joined(separator: ", ")
        return AdaptPrompt.text
            .replacingOccurrences(of: "{PLAN}", with: planJSON)
            .replacingOccurrences(of: "{ROOM}", with: roomJSON)
            .replacingOccurrences(of: "{GEAR}", with: gearList)
    }
}

enum AdaptPrompt {
    static let version = "adapt-v1"

    static let text = """
    You are a director of photography helping someone recreate a shot at home, alone, with a phone.

    Below is the shooting plan for the original shot, the user's room scan and the gear they have today. \
    Rewrite the plan so it works in THIS room with THIS gear while keeping the look as close to the \
    original as possible.

    Rules:
    - Same coordinate system as the plan: meters, origin at the center of the table top, x right, \
    y up, z toward the camera, floor at y = -0.75. The room scan uses the same system.
    - Every light, the camera start and the camera end must be inside the room's walls, at least \
    20 cm from each wall.
    - Use only the gear listed. If a light's gear is missing: a window in the room can become the \
    key or fill light (put the light at the window, gear "window"); otherwise pick the closest owned \
    light, or a reflector for fill. If nothing fits, keep the light and say in its note that it can \
    be skipped.
    - Keep the lights in the same order with the same roles. Keep the subjects in the same order.
    - Each light's note is one plain sentence that says what changed and why, with a direction and a \
    distance in centimeters, for example "No softbox today: the window works as your key light, keep \
    it on your left about 80 cm from the box."
    - If the camera move needs a slider or gimbal the user does not have, keep the move but make it \
    shorter and add a setup step about moving slowly by hand.
    - setupSteps: 3 to 6 short steps in order, with distances in centimeters, for this room.

    Plan:
    {PLAN}

    Room scan:
    {ROOM}

    Gear today: {GEAR}
    """
}
