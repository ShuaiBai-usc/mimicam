// Where a shot goes before it is filmed: room scan and gear check once per
// video, then straight to the plan for every later shot.
// Owner: P2.
//
// Product decision (Murphy, Dec 10, after testing on device): scanning the
// room and choosing gear again for every shot of the same video was too much.
// The first shot of a project goes Scan → Gear check → Plan as before. Once
// the project has a room and a gear selection, later shots (and Shoot again)
// open the plan directly, with the plan fitted to that room and gear by the
// rules (no Gemini call, so it is instant and costs no quota). Gear can still
// be changed from the plan screen (PlanView's gear button opens Gear check).

import Foundation

enum ShotSetup {

    /// The next screen for `shotID`: `.scan` until the project has a room and gear,
    /// then `.plan`, after fitting this shot's plan to that room and gear once.
    @MainActor
    static func route(for shotID: UUID, in projectID: UUID, services: Services) async -> Route {
        guard var project = await services.store.loadAll().first(where: { $0.id == projectID }),
              let room = project.room,
              !project.gear.isEmpty,
              let index = project.analysis.shots.firstIndex(where: { $0.id == shotID }) else {
            return .scan(projectID: projectID, shotID: shotID)
        }
        if !isFitted(shotID) {
            let plan = project.analysis.shots[index].plan
            project.analysis.shots[index].plan = PlanAdapterRules.adapt(plan, room: room, gear: project.gear)
            project.updatedAt = Date()
            await services.store.save(project)
            markFitted(shotID)
        }
        return .plan(projectID: projectID, shotID: shotID)
    }

    // Shots already fitted here, so going back and forth does not stack adaptations.
    private static let key = "shotsFittedToProjectSetup"

    private static func isFitted(_ shotID: UUID) -> Bool {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).contains(shotID.uuidString)
    }

    private static func markFitted(_ shotID: UUID) {
        var ids = UserDefaults.standard.stringArray(forKey: key) ?? []
        ids.append(shotID.uuidString)
        UserDefaults.standard.set(ids, forKey: key)
    }
}
