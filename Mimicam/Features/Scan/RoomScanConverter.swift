// RoomPlan's CapturedRoom → the contract's RoomScan.
// Owner: P4. Task card: Docs/tasks/P4-01.md
//
// Contract coordinates: meters, origin at the center of the table top, y up.
// RoomPlan's world has an arbitrary origin and yaw, so every point is moved to the
// table top and turned so the table's long side becomes x, with +z (the plan's
// camera side) toward the side of the table with more room before a wall. With no table, the
// origin sits 0.75 m above the floor at the room's center (P2's no-table rule).

import Foundation
import RoomPlan
import simd

enum RoomScanConverter {
    /// Where the contract's origin sits in RoomPlan's (and the AR session's) world.
    private struct Placement {
        var origin: SIMD3<Float>
        var yaw: Float
        var floorY: Float
        var table: CapturedRoom.Object?
        /// Table top along the frame's x and z.
        var tableSize = SIMD2<Float>(0, 0)
    }

    private static func placement(_ room: CapturedRoom) -> Placement {
        let tables = room.objects.filter { object in
            if case .table = object.category { return true }
            return false
        }
        let table = tables.max { footprint($0.dimensions) < footprint($1.dimensions) }
        let walls = room.walls
        let floorY = walls.map { position($0.transform).y - $0.dimensions.y / 2 }.min() ?? 0
        if let table {
            let p = position(table.transform)
            let origin = SIMD3(p.x, p.y + table.dimensions.y / 2, p.z)
            var yaw = yawOf(table.transform)
            var size = SIMD2(table.dimensions.x, table.dimensions.z)
            if size.y > size.x {
                yaw += .pi / 2
                size = SIMD2(size.y, size.x)
            }
            // +z of a y-rotation by yaw is (sin, 0, cos): face it toward more room.
            func room(_ angle: Float) -> Float {
                clearance(from: SIMD2(origin.x, origin.z), toward: SIMD2(sin(angle), cos(angle)), walls: walls)
            }
            if room(yaw + .pi) > room(yaw) { yaw += .pi }
            return Placement(origin: origin, yaw: yaw, floorY: floorY, table: table, tableSize: size)
        }
        let c = wallsCenter(walls) ?? .zero
        return Placement(origin: SIMD3(c.x, floorY + 0.75, c.z), yaw: 0, floorY: floorY, table: nil)
    }

    /// Plan-to-world transform for the AR session the room was scanned in.
    static func planFrame(_ room: CapturedRoom) -> simd_float4x4 {
        let place = placement(room)
        var frame = simd_float4x4(simd_quatf(angle: place.yaw, axis: SIMD3(0, 1, 0)))
        frame.columns.3 = SIMD4(place.origin, 1)
        return frame
    }

    /// Floor and walls in plan coordinates, for the capture guide.
    static func link(_ room: CapturedRoom) -> SceneLink {
        let place = placement(room)
        func local(_ p: SIMD3<Float>) -> SIMD3<Float> { rotate(p - place.origin, by: -place.yaw) }
        let walls = room.walls.map { wall -> SceneLink.Wall in
            let center = local(position(wall.transform))
            let direction = rotate(axis(wall.transform, 0), by: -place.yaw)
            let half = direction * wall.dimensions.x / 2
            return SceneLink.Wall(a: SIMD2(center.x + half.x, center.z + half.z),
                                  b: SIMD2(center.x - half.x, center.z - half.z),
                                  height: wall.dimensions.y)
        }
        return SceneLink(floorY: place.floorY - place.origin.y, walls: walls, hasTable: place.table != nil)
    }

    static func convert(_ room: CapturedRoom) -> RoomScan {
        let place = placement(room)
        let table = place.table
        let walls = room.walls
        let origin = place.origin
        let yaw = place.yaw

        func local(_ p: SIMD3<Float>) -> SIMD3<Float> { rotate(p - origin, by: -yaw) }
        func vec(_ v: SIMD3<Float>) -> Vec3 { Vec3(x: Double(v.x), y: Double(v.y), z: Double(v.z)) }

        // Walls as axis-aligned extents in the new frame; room bounds from their ends.
        var minX = Float.greatestFiniteMagnitude, maxX = -Float.greatestFiniteMagnitude
        var minZ = Float.greatestFiniteMagnitude, maxZ = -Float.greatestFiniteMagnitude
        var wallHeight: Float = 0
        var planes: [Plane] = []
        for wall in walls {
            let center = local(position(wall.transform))
            let direction = rotate(axis(wall.transform, 0), by: -yaw)
            let width = wall.dimensions.x
            let height = wall.dimensions.y
            wallHeight = max(wallHeight, height)
            for end in [center + direction * width / 2, center - direction * width / 2] {
                minX = min(minX, end.x); maxX = max(maxX, end.x)
                minZ = min(minZ, end.z); maxZ = max(maxZ, end.z)
            }
            planes.append(Plane(center: vec(center), size: wallSize(direction: direction, width: width, height: height)))
        }

        let size: Vec3
        let roomCenter: SIMD3<Float>
        if walls.isEmpty {
            size = Vec3(x: 3.6, y: 2.6, z: 4.2)
            roomCenter = .zero
        } else {
            size = Vec3(x: Double(maxX - minX), y: Double(wallHeight), z: Double(maxZ - minZ))
            roomCenter = SIMD3((minX + maxX) / 2, 0, (minZ + maxZ) / 2)
        }

        let windows: [Opening] = room.windows.map { window in
            let center = local(position(window.transform))
            var normal = rotate(axis(window.transform, 2), by: -yaw)
            normal.y = 0
            if simd_length(normal) > 0.001 { normal = simd_normalize(normal) }
            // Point the normal into the room.
            let toRoom = roomCenter - SIMD3(center.x, 0, center.z)
            if simd_dot(normal, toRoom) < 0 { normal = -normal }
            return Opening(center: vec(center), width: Double(window.dimensions.x),
                           height: Double(window.dimensions.y), facing: vec(normal))
        }

        let tablePlane = table.map { _ in
            Plane(center: Vec3(x: 0, y: 0, z: 0),
                  size: Vec3(x: Double(place.tableSize.x), y: 0.03, z: Double(place.tableSize.y)))
        }
        return RoomScan(size: size, windows: windows, walls: planes, table: tablePlane)
    }

    // MARK: Math

    /// A wall's extent along the plan axes. The plan adapter (P2's RoomBounds) only
    /// treats a plane as a wall when one of its x or z sizes is under 5 cm, so a wall
    /// a few degrees off the table's axes was ignored and the camera was kept inside a
    /// made-up box around the table instead, often beyond the real wall. Walls within
    /// 12° of an axis are reported as lying exactly along it.
    private static func wallSize(direction: SIMD3<Float>, width: Float, height: Float) -> Vec3 {
        let snap: Float = 0.21 // sin 12°
        var x = abs(direction.x) * width, z = abs(direction.z) * width
        if abs(direction.x) < snap { x = 0; z = width } else if abs(direction.z) < snap { x = width; z = 0 }
        return Vec3(x: Double(x), y: Double(height), z: Double(z))
    }

    /// Meters from `point` along `direction` (floor plan) to the first wall; very far if none.
    private static func clearance(from point: SIMD2<Float>, toward direction: SIMD2<Float>,
                                  walls: [CapturedRoom.Surface]) -> Float {
        var best: Float = 100
        for wall in walls {
            let c = position(wall.transform), x = axis(wall.transform, 0)
            let half = SIMD2(x.x, x.z) * wall.dimensions.x / 2
            let a = SIMD2(c.x, c.z) - half, s = half * 2
            let d = direction.x * s.y - direction.y * s.x
            guard abs(d) > 1e-6 else { continue }
            let w = a - point
            let t = (w.x * s.y - w.y * s.x) / d
            let u = (w.x * direction.y - w.y * direction.x) / d
            if t > 0, u >= 0, u <= 1 { best = min(best, t) }
        }
        return best
    }

    private static func footprint(_ d: SIMD3<Float>) -> Float { d.x * d.z }

    private static func position(_ t: simd_float4x4) -> SIMD3<Float> {
        SIMD3(t.columns.3.x, t.columns.3.y, t.columns.3.z)
    }

    private static func axis(_ t: simd_float4x4, _ column: Int) -> SIMD3<Float> {
        let c = column == 0 ? t.columns.0 : (column == 1 ? t.columns.1 : t.columns.2)
        return SIMD3(c.x, c.y, c.z)
    }

    /// Rotation about y: column 0 of a y-rotation by θ is (cos θ, 0, -sin θ).
    private static func yawOf(_ t: simd_float4x4) -> Float {
        atan2(-t.columns.0.z, t.columns.0.x)
    }

    private static func rotate(_ v: SIMD3<Float>, by angle: Float) -> SIMD3<Float> {
        let c = cos(angle), s = sin(angle)
        return SIMD3(c * v.x + s * v.z, v.y, -s * v.x + c * v.z)
    }

    private static func wallsCenter(_ walls: [CapturedRoom.Surface]) -> SIMD3<Float>? {
        guard !walls.isEmpty else { return nil }
        let sum = walls.reduce(SIMD3<Float>.zero) { $0 + position($1.transform) }
        return sum / Float(walls.count)
    }
}
