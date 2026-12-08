// Whether a shot's subject rests on a table, for the illustration on
// Analyzing and Analyzed. Owner: P2. Task card: Docs/tasks/P2-02.md
//
// Gemini reports it per shot (analyze-v2, field "surface"). The contract has
// no field for it yet, so it is kept on the device by shot ID. Asked P5 in
// PR #8 whether ShotPlan should carry it, since P3's 3D plan needs it too.

import Foundation

enum SceneSurface {
    private static let key = "shotsWithoutTable"

    /// True unless Gemini said there is no table. Mock and older data have a table.
    static func hasTable(_ shotID: UUID) -> Bool {
        !(UserDefaults.standard.stringArray(forKey: key) ?? []).contains(shotID.uuidString)
    }

    static func record(hasTable: Bool, for shotID: UUID) {
        guard !hasTable else { return }
        var ids = UserDefaults.standard.stringArray(forKey: key) ?? []
        ids.append(shotID.uuidString)
        UserDefaults.standard.set(ids, forKey: key)
    }
}
