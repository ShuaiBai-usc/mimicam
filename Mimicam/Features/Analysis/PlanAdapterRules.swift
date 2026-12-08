// Rule-based plan adaptation: fits a plan to the scanned room and the gear the
// user has today. Used on its own when Gemini can't be reached, and after the
// Gemini call as a guard, so the result always keeps P2-05's promises.
// Owner: P2. Task card: Docs/tasks/P2-05.md
//
// Coordinates follow the contract: meters, origin at the table top center,
// x right, y up, z toward the camera, floor at about -0.75. RoomScan uses the
// same frame (see Resources/Mocks/room_apartment.json).

import Foundation

enum PlanAdapterRules {

    /// The full rule pass: substitute missing gear, then keep everything inside the room.
    static func adapt(_ plan: ShotPlan, room: RoomScan?, gear: [GearKind]) -> ShotPlan {
        var result = substituteGear(plan, room: room, gear: gear)
        if let room { result = keepInside(result, bounds: RoomBounds(room)) }
        return result
    }

    // MARK: - Room

    /// Inner box of the room, from its walls when there are any, else from its size around the table.
    struct RoomBounds {
        var minX: Double, maxX: Double, minZ: Double, maxZ: Double, floor: Double, ceiling: Double

        init(_ room: RoomScan) {
            let floor = -(Self.tableHeight)
            let xWalls = room.walls.filter { $0.size.x < 0.05 }.map(\.center.x)
            let zWalls = room.walls.filter { $0.size.z < 0.05 }.map(\.center.z)
            let halfX = room.size.x / 2, halfZ = room.size.z / 2
            minX = xWalls.min() ?? -halfX
            maxX = xWalls.max() ?? halfX
            minZ = zWalls.min() ?? -halfZ
            maxZ = zWalls.max() ?? halfZ
            if maxX - minX < 0.5 { minX = -halfX; maxX = halfX }
            if maxZ - minZ < 0.5 { minZ = -halfZ; maxZ = halfZ }
            self.floor = floor
            ceiling = floor + max(room.size.y, 2.0)
        }

        static let tableHeight = 0.75

        /// Pulls a point inside the walls, `margin` meters from each, and between floor and ceiling.
        func clamp(_ v: Vec3, margin: Double) -> Vec3 {
            Vec3(x: min(max(v.x, minX + margin), maxX - margin),
                 y: min(max(v.y, floor + 0.05), ceiling - margin),
                 z: min(max(v.z, minZ + margin), maxZ - margin))
        }

        func contains(_ v: Vec3, margin: Double) -> Bool {
            let c = clamp(v, margin: margin)
            return abs(c.x - v.x) < 0.001 && abs(c.y - v.y) < 0.001 && abs(c.z - v.z) < 0.001
        }
    }

    static func keepInside(_ plan: ShotPlan, bounds: RoomBounds) -> ShotPlan {
        var result = plan
        var moved = false
        for index in result.lights.indices where result.lights[index].gear != .window {
            let position = result.lights[index].position
            if !bounds.contains(position, margin: lightMargin) {
                result.lights[index].position = bounds.clamp(position, margin: lightMargin)
                moved = true
            }
        }
        for index in result.subjects.indices {
            result.subjects[index].position = bounds.clamp(result.subjects[index].position, margin: 0.1)
        }
        if !bounds.contains(result.camera.position, margin: cameraMargin) {
            result.camera.position = bounds.clamp(result.camera.position, margin: cameraMargin)
            moved = true
        }
        if !bounds.contains(result.move.end.position, margin: cameraMargin) {
            result.move.end.position = bounds.clamp(result.move.end.position, margin: cameraMargin)
            moved = true
        }
        if result.move.type == .staticShot { result.move.end = result.camera }
        if moved, !result.setupSteps.contains(where: { $0.hasPrefix(roomStepPrefix) }) {
            result.setupSteps.insert(roomStepPrefix + "the lights and camera were moved closer so they fit between your walls.", at: 0)
        }
        return result
    }

    private static let lightMargin = 0.15
    private static let cameraMargin = 0.2
    private static let roomStepPrefix = "Your room is smaller than the original set: "

    // MARK: - Gear

    /// What can stand in for each light role, best first.
    private static func preferences(for role: LightRole) -> [GearKind] {
        switch role {
        case .key: [.softbox, .ledPanel, .window, .ringLight, .lamp]
        case .fill: [.softbox, .ledPanel, .reflector, .window, .lamp, .ringLight]
        case .rim, .practical: [.ledPanel, .lamp, .ringLight]
        case .window: [.window, .softbox, .ledPanel, .lamp]
        }
    }

    static func substituteGear(_ plan: ShotPlan, room: RoomScan?, gear: [GearKind]) -> ShotPlan {
        var result = plan
        let window = room?.windows.first
        let hasWindow = window != nil || gear.contains(.window)
        var windowUsed = result.lights.contains { $0.gear == .window && gear.contains(.window) }
        // My gear has no counts, so each owned light is used once: one desk lamp can't be fill and rim.
        var used: Set<GearKind> = []

        // Key first, then fill, so the window goes to the most important light.
        let order = result.lights.indices.sorted { rank(result.lights[$0].role) < rank(result.lights[$1].role) }
        for index in order {
            let light = result.lights[index]
            if light.gear == .window {
                if hasWindow, !windowUsed || gear.contains(.window) { windowUsed = true; continue }
            } else if gear.contains(light.gear), !used.contains(light.gear) {
                used.insert(light.gear)
                continue
            }

            let options = preferences(for: light.role).filter { $0 != light.gear }
            let pick = options.first { option in
                option == .window ? (hasWindow && !windowUsed) : (gear.contains(option) && !used.contains(option))
            }
            guard let pick else {
                result.lights[index].note = "You don't have a \(name(light.gear)) today. Skip this light, the shot still works without it."
                continue
            }

            result.lights[index].gear = pick
            used.insert(pick)
            if pick == .window {
                windowUsed = true
                if let window {
                    // Light comes from the window itself, just inside the room.
                    result.lights[index].position = Vec3(x: window.center.x + window.facing.x * 0.3,
                                                         y: window.center.y,
                                                         z: window.center.z + window.facing.z * 0.3)
                }
                result.lights[index].note = windowNote(role: light.role, missing: light.gear, window: window)
            } else {
                result.lights[index].note = "No \(name(light.gear)) today: use your \(name(pick)) here instead."
                    + (pick == .lamp ? " Tape baking paper over it to soften the light." : "")
            }
        }

        // No slider or gimbal for a moving shot: move slowly by hand.
        let needsRig: Set<MoveType> = [.pushIn, .pullOut, .orbit]
        if needsRig.contains(result.move.type), !gear.contains(.slider), !gear.contains(.gimbal),
           !result.setupSteps.contains(where: { $0.hasPrefix(handheldStepPrefix) }) {
            result.setupSteps.append(handheldStepPrefix + "hold the phone with both hands and move it slowly and steadily.")
        }
        return result
    }

    private static let handheldStepPrefix = "No slider today: "

    private static func rank(_ role: LightRole) -> Int {
        switch role {
        case .key: 0
        case .fill: 1
        case .window: 2
        case .rim: 3
        case .practical: 4
        }
    }

    private static func windowNote(role: LightRole, missing: GearKind, window: Opening?) -> String {
        let roleName = role == .key ? "key light" : role == .fill ? "fill light" : "light"
        var note = "No \(name(missing)) today: the window works as your \(roleName)."
        if let window {
            let distance = hypot(window.center.x, window.center.z)
            let side = window.center.x < 0 ? "left" : "right"
            note += " Keep it on your \(side), about \(Int((distance * 100 / 10).rounded()) * 10) cm from the subject."
        }
        return note
    }

    static func name(_ gear: GearKind) -> String {
        switch gear {
        case .softbox: "softbox"
        case .ledPanel: "LED panel"
        case .reflector: "reflector"
        case .tripod: "tripod"
        case .gimbal: "gimbal"
        case .lamp: "desk lamp"
        case .ringLight: "ring light"
        case .slider: "slider"
        case .phoneOnly: "phone"
        case .window: "window"
        }
    }
}
