// RoomPlan's CapturedRoom → the contract's RoomScan.
// Owner: P4. Task card: Docs/tasks/P4-01.md
//
// Contract coordinates: meters, origin at the center of the table top, y up.
// RoomPlan's world has an arbitrary origin and yaw, so every point is moved to the
// table top and turned so the table's own x axis becomes x. With no table, the
// origin sits 0.75 m above the floor at the room's center (P2's no-table rule).

import Foundation
import RoomPlan
import simd

enum RoomScanConverter {
    static func convert(_ room: CapturedRoom) -> RoomScan {
        let tables = room.objects.filter { object in
            if case .table = object.category { return true }
            return false
        }
        let table = tables.max { footprint($0.dimensions) < footprint($1.dimensions) }
        let walls = room.walls

        let floorY = walls.map { position($0.transform).y - $0.dimensions.y / 2 }.min() ?? 0
        let origin: SIMD3<Float>
        let yaw: Float
        if let table {
            let p = position(table.transform)
            origin = SIMD3(p.x, p.y + table.dimensions.y / 2, p.z)
            yaw = yawOf(table.transform)
        } else {
            let c = wallsCenter(walls) ?? .zero
            origin = SIMD3(c.x, floorY + 0.75, c.z)
            yaw = 0
        }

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
            planes.append(Plane(center: vec(center),
                                size: Vec3(x: Double(abs(direction.x) * width), y: Double(height),
                                           z: Double(abs(direction.z) * width))))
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

        let tablePlane = table.map { t in
            Plane(center: Vec3(x: 0, y: 0, z: 0),
                  size: Vec3(x: Double(t.dimensions.x), y: 0.03, z: Double(t.dimensions.z)))
        }
        return RoomScan(size: size, windows: windows, walls: planes, table: tablePlane)
    }

    // MARK: Math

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
