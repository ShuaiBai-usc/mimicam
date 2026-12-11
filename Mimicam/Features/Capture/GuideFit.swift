// Keeps the ghost phone inside the room the session can see.
// Owner: P4. Bug fix: the ghost phone stood inside walls or in places nobody can reach.
//
// The plan's camera comes from the reference video and the plan adapter (P2), which
// keeps it inside a box around the table. That box is only right when the walls run
// along the table's axes and the table stands in the middle of the room, and with no
// LiDAR scan it is a made-up 3.6 x 4.2 m room. So before the ghost is drawn, its
// path is checked against the walls this session really knows (the room scan's, plus
// the vertical planes ARKit finds while capturing). If the path hits a wall, the
// camera is moved straight in toward the subject, which keeps the angle of the shot
// and only shortens the distance. Its height is kept between the floor and arm's reach.
// Pure math, no ARKit.

import simd

enum GuideFit {
    struct Result: Equatable {
        /// The plan with its camera path fitted to the room.
        var plan: ShotPlan
        /// How far the camera's horizontal distance was scaled (1 = unchanged).
        var scale: Float
        /// The path clears every known wall. False when even the closest allowed
        /// path does not; the plan is then left at `maxScale`.
        var fits: Bool
    }

    /// Lowest the ghost goes, meters above the floor.
    static let minHeight: Float = 0.15
    /// Closest the camera may come to the subject on the floor plan, meters.
    static let minRadius: Float = 0.35
    /// Scale steps tried, from `maxScale` down.
    private static let step: Float = 0.02

    /// Fits `plan` to `walls` (plan coordinates). `maxScale` lets the caller keep an
    /// earlier, smaller fit so the ghost never moves back out as walls are found.
    static func fit(_ plan: ShotPlan, walls: [SceneLink.Wall], floorY: Float, maxScale: Float = 1) -> Result {
        let base = clampHeight(plan, floorY: floorY)
        let start = min(1, max(0, maxScale))
        guard !walls.isEmpty else { return Result(plan: scaled(base, by: start), scale: start, fits: true) }

        // The smallest scale that keeps every sample at least minRadius from the subject.
        let radii = ShotPath.samples(base, count: 24).map { simd_length(SIMD2($0.position.x, $0.position.z)) }
        let nearest = radii.min() ?? 0
        let floorScale = nearest > minRadius ? minRadius / nearest : 1

        var s = start
        while s >= floorScale - 1e-4 {
            let candidate = scaled(base, by: s)
            if clears(candidate, walls: walls) { return Result(plan: candidate, scale: s, fits: true) }
            s -= step
        }
        return Result(plan: scaled(base, by: start), scale: start, fits: false)
    }

    /// True when no sample of the path is behind, through or too close to a wall.
    static func clears(_ plan: ShotPlan, walls: [SceneLink.Wall]) -> Bool {
        let flat = ShotPath.samples(plan, count: 24).map { SIMD2($0.position.x, $0.position.z) }
        for p in flat {
            for wall in walls {
                // A wall between the subject and the camera: the camera is outside the room.
                if crosses(.zero, p, wall) { return false }
                if distance(p, wall) < SceneFit.wallClearance { return false }
            }
        }
        for i in flat.indices.dropFirst() {
            for wall in walls where crosses(flat[i - 1], flat[i], wall) { return false }
        }
        return true
    }

    // MARK: Plan edits

    private static func clampHeight(_ plan: ShotPlan, floorY: Float) -> ShotPlan {
        var result = plan
        let low = Double(floorY + minHeight), high = Double(floorY + SceneFit.maxHeight)
        result.camera.position.y = min(max(result.camera.position.y, low), high)
        result.move.end.position.y = min(max(result.move.end.position.y, low), high)
        return result
    }

    /// Moves the start and end of the camera path toward the subject on the floor plan.
    /// Every move type in ShotPath interpolates these two points (or their radius and
    /// angle), so the whole path scales with them.
    private static func scaled(_ plan: ShotPlan, by s: Float) -> ShotPlan {
        guard s < 0.9999 else { return plan }
        var result = plan
        let k = Double(s)
        result.camera.position.x *= k
        result.camera.position.z *= k
        result.move.end.position.x *= k
        result.move.end.position.z *= k
        return result
    }

    // MARK: Geometry (floor plan)

    static func distance(_ p: SIMD2<Float>, _ wall: SceneLink.Wall) -> Float {
        let ab = wall.b - wall.a
        let t = simd_clamp(simd_dot(p - wall.a, ab) / max(1e-6, simd_length_squared(ab)), 0, 1)
        return simd_distance(p, wall.a + ab * t)
    }

    static func crosses(_ p: SIMD2<Float>, _ q: SIMD2<Float>, _ wall: SceneLink.Wall) -> Bool {
        func cross(_ u: SIMD2<Float>, _ v: SIMD2<Float>) -> Float { u.x * v.y - u.y * v.x }
        let r = q - p, s = wall.b - wall.a
        let d = cross(r, s)
        guard abs(d) > 1e-6 else { return false }
        let t = cross(wall.a - p, s) / d
        let u = cross(wall.a - p, r) / d
        return t > 0 && t < 1 && u > 0 && u < 1
    }
}
