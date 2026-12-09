// Where the phone should be at each moment of a shot, in plan coordinates
// (meters, origin at the table top's center, y up). Drives the ghost phone, the
// move path and the rehearsal. Pure math, no ARKit.
// Owner: P4. Redesign of the capture guide (see the P4 capture-guide plan).
//
// The plan gives a start pose and an end pose as position + tilt. The phone's
// heading is implied: it faces the subject at the origin. A pan keeps the position
// and slides the aim point sideways by `move.distance` meters at the subject.

import simd

struct GuidePose: Equatable {
    /// Plan coordinates, meters.
    var position: SIMD3<Float>
    /// Unit vector the camera looks along, plan coordinates.
    var forward: SIMD3<Float>
    /// Unit vector of the phone's top edge (the screen's up), plan coordinates.
    var up: SIMD3<Float>

    /// Camera-to-plan transform with SceneKit's convention: -z looks forward, +y is up.
    var transform: simd_float4x4 {
        let z = -simd_normalize(forward)
        let x = simd_normalize(simd_cross(up, z))
        let y = simd_cross(z, x)
        return simd_float4x4(SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(position, 1))
    }
}

enum ShotPath {
    /// True when the plan asks the phone to move or turn during the take.
    static func isMoving(_ plan: ShotPlan) -> Bool {
        if plan.move.type == .staticShot { return false }
        let a = vec(plan.camera.position), b = vec(plan.move.end.position)
        return simd_distance(a, b) > 0.02 || abs(plan.camera.tiltDeg - plan.move.end.tiltDeg) > 2
            || plan.move.type == .pan
    }

    /// The pose at progress `t` (0 = start, 1 = end), eased so the move starts and ends gently.
    static func pose(_ plan: ShotPlan, at t: Double) -> GuidePose {
        let start = vec(plan.camera.position)
        guard isMoving(plan) else { return orient(at: start, aim: .zero, tiltDeg: plan.camera.tiltDeg) }
        let s = Float(ease(min(1, max(0, t))))
        let end = vec(plan.move.end.position)
        let tilt = plan.camera.tiltDeg + (plan.move.end.tiltDeg - plan.camera.tiltDeg) * Double(s)

        switch plan.move.type {
        case .orbit:
            // Arc around the subject: angle, radius and height each interpolate.
            let a0 = atan2(start.x, start.z), a1 = atan2(end.x, end.z)
            var da = a1 - a0
            if da > .pi { da -= 2 * .pi }
            if da < -.pi { da += 2 * .pi }
            let r0 = simd_length(SIMD2(start.x, start.z)), r1 = simd_length(SIMD2(end.x, end.z))
            let a = a0 + da * s, r = r0 + (r1 - r0) * s
            let p = SIMD3(sin(a) * r, start.y + (end.y - start.y) * s, cos(a) * r)
            return orient(at: p, aim: .zero, tiltDeg: tilt)
        case .pan:
            // Aim slides sideways at the subject, across the phone's view.
            let p = start + (end - start) * s
            let toSubject = SIMD3(-p.x, 0, -p.z)
            let side = simd_length(toSubject) > 0.01 ? simd_normalize(simd_cross(SIMD3(0, 1, 0), toSubject)) : SIMD3(1, 0, 0)
            let aim = -side * Float(plan.move.distance) * (s - 0.5) * 2 * 0.5
            return orient(at: p, aim: aim, tiltDeg: tilt)
        default:
            return orient(at: start + (end - start) * s, aim: .zero, tiltDeg: tilt)
        }
    }

    /// Points along the move for drawing its path, start to end.
    static func samples(_ plan: ShotPlan, count: Int = 40) -> [GuidePose] {
        guard isMoving(plan) else { return [pose(plan, at: 0)] }
        return (0...count).map { pose(plan, at: Double($0) / Double(count)) }
    }

    // MARK: Math

    /// Faces the aim point horizontally, then pitches by the plan's tilt (negative looks down).
    private static func orient(at position: SIMD3<Float>, aim: SIMD3<Float>, tiltDeg: Double) -> GuidePose {
        var flat = SIMD3(aim.x - position.x, 0, aim.z - position.z)
        if simd_length(flat) < 0.01 {
            // Straight above the subject: face -z, the plan's "away from the camera side".
            flat = SIMD3(0, 0, -1)
        }
        flat = simd_normalize(flat)
        let pitch = Float(tiltDeg * .pi / 180)
        let forward = simd_normalize(flat * cos(pitch) + SIMD3(0, 1, 0) * sin(pitch))
        let right = simd_normalize(simd_cross(flat, SIMD3(0, 1, 0)))
        let up = simd_normalize(simd_cross(right, forward))
        return GuidePose(position: position, forward: forward, up: up)
    }

    private static func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }

    static func vec(_ v: Vec3) -> SIMD3<Float> { SIMD3(Float(v.x), Float(v.y), Float(v.z)) }
}
