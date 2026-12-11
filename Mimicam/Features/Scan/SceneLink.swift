// Links the room scan to the AR capture guide.
// Owner: P4. Redesign of the capture guide (see the P4 capture-guide plan).
//
// The scan and the guide share one ARSession. When a scan ends we drop an anchor at
// the contract's origin (the frame RoomScanConverter uses) and keep the session
// running; the guide carries on in it and takes the table, floor and walls from the
// scan instead of guessing them from plane detection. A scan the user saves keeps
// the session's world map (anchor included) in SavedSpaceStore, so a later visit can
// skip the scan: Capture loads the map and the anchor reappears once ARKit finds the room.
// These types are P4's own storage, not part of the contract.

import ARKit
import Foundation
import simd

/// What the guide needs from the scan, in plan coordinates (meters, table top center).
struct SceneLink: Codable, Equatable {
    struct Wall: Codable, Equatable {
        /// Ends of the wall on the floor plan (x, z).
        var a: SIMD2<Float>
        var b: SIMD2<Float>
        var height: Float
    }

    /// Floor height (negative: below the table top).
    var floorY: Float
    var walls: [Wall]
    var hasTable: Bool
}

enum SceneLinkStore {
    /// Name of the ARAnchor at the plan's origin.
    static let anchorName = "mimicam.planOrigin"
}

/// Whether a shot's camera path fits the scanned room.
enum SceneFit {
    enum Problem: Equatable {
        case insideWall
        case nearWall
        case throughWall
        case tooHigh
        case belowFloor
    }

    /// Closest a camera may come to a wall, meters (room for the person holding it).
    static let wallClearance: Float = 0.25
    /// Highest a hand-held camera can go, meters above the floor.
    static let maxHeight: Float = 2.0

    static func check(_ plan: ShotPlan, in link: SceneLink) -> Problem? {
        let points = ShotPath.samples(plan, count: 24).map(\.position)
        for p in points {
            if p.y - link.floorY > maxHeight { return .tooHigh }
            if p.y < link.floorY + 0.05 { return .belowFloor }
        }
        guard !link.walls.isEmpty else { return nil }
        let flat = points.map { SIMD2($0.x, $0.z) }
        // A wall between the table and the camera: the camera is outside the room.
        for p in flat where link.walls.contains(where: { crosses(.zero, p, $0) }) { return .insideWall }
        for i in 1..<flat.count where link.walls.contains(where: { crosses(flat[i - 1], flat[i], $0) }) {
            return .throughWall
        }
        for p in flat where link.walls.contains(where: { distance(p, $0) < wallClearance }) {
            return .nearWall
        }
        return nil
    }

    private static func distance(_ p: SIMD2<Float>, _ wall: SceneLink.Wall) -> Float {
        let ab = wall.b - wall.a
        let t = simd_clamp(simd_dot(p - wall.a, ab) / max(1e-6, simd_length_squared(ab)), 0, 1)
        return simd_distance(p, wall.a + ab * t)
    }

    private static func crosses(_ p: SIMD2<Float>, _ q: SIMD2<Float>, _ wall: SceneLink.Wall) -> Bool {
        func cross(_ u: SIMD2<Float>, _ v: SIMD2<Float>) -> Float { u.x * v.y - u.y * v.x }
        let r = q - p, s = wall.b - wall.a
        let d = cross(r, s)
        guard abs(d) > 1e-6 else { return false }
        let t = cross(wall.a - p, s) / d
        let u = cross(wall.a - p, r) / d
        return t > 0 && t < 1 && u > 0 && u < 1
    }
}
