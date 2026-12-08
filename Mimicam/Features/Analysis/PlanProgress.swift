// Which shots have been through Analyzing, for the "plan ready" status on
// Project · shots. Owner: P2. Task card: Docs/tasks/P2-04.md
//
// The contract has no field for this (every shot carries its plan from the
// first analysis), so it is kept on the device, keyed by shot ID, without
// touching Shared/Models.

import Foundation

enum PlanProgress {
    private static let key = "planReadyShotIDs"

    static func isPlanReady(_ shotID: UUID) -> Bool {
        ids.contains(shotID.uuidString)
    }

    static func markPlanReady(_ shotID: UUID) {
        var current = ids
        current.insert(shotID.uuidString)
        UserDefaults.standard.set(Array(current), forKey: key)
    }

    private static var ids: Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }
}

/// Status shown at the right of each shot row.
enum ShotStatus: Equatable {
    case notPlanned
    case planReady
    case filmed(takes: Int)

    static func of(_ shot: Shot, in project: Project) -> ShotStatus {
        // Filmed means a kept take, as on Home, My shots and Project progress (LibraryFormat.isFilmed).
        if LibraryFormat.isFilmed(shot, in: project) {
            return .filmed(takes: LibraryFormat.takes(in: project, for: shot).count)
        }
        return PlanProgress.isPlanReady(shot.id) ? .planReady : .notPlanned
    }
}
