// Live RoomScanner: LiDAR support check and the saved space.
// The scan UI itself is ScanView with RoomCaptureContainer.
// Owner: P4. Task card: Docs/tasks/P4-01.md

import Foundation
import RoomPlan

final class LiveRoomScanner: RoomScanner {
    private let key = "savedRoomScan"

    var supportsLiDAR: Bool { RoomCaptureSession.isSupported }

    func savedScan() -> RoomScan? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(RoomScan.self, from: data)
    }

    func save(_ scan: RoomScan) {
        guard let data = try? JSONEncoder().encode(scan) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
