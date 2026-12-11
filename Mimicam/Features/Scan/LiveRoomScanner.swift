// Live RoomScanner: LiDAR support check and the saved spaces.
// The scan UI itself is ScanView with RoomCaptureContainer. Saved spaces (several,
// named, with an AR world map) live in SavedSpaceStore; this keeps the contract's
// single-room view of them: the most recently used one.
// Owner: P4. Task card: Docs/tasks/P4-01.md

import Foundation
import RoomPlan

final class LiveRoomScanner: RoomScanner {
    var supportsLiDAR: Bool { RoomCaptureSession.isSupported }

    func savedScan() -> RoomScan? {
        SavedSpaceStore.shared.mostRecent?.room
    }

    func save(_ scan: RoomScan) {
        let store = SavedSpaceStore.shared
        store.add(name: store.suggestedName(), room: scan, link: nil, worldMap: nil, photo: nil)
    }
}
