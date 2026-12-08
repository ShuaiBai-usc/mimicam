// Owner: P1. Task card: Docs/tasks/P1-07.md
// The gear the user owns, edited in Profile → My gear. Gear check (P3-04) reads
// `MyGear.load()` as its default selection, and Discover gives new projects this gear.

import Foundation

enum MyGear {
    /// UserDefaults key. The value is the gear's raw values joined by commas.
    static let storageKey = "myGear"

    /// The saved gear, or `MockData.gear` until the user edits it.
    static func load() -> [GearKind] {
        guard let stored = UserDefaults.standard.string(forKey: storageKey) else { return MockData.gear }
        return decode(stored)
    }

    static func save(_ gear: [GearKind]) {
        UserDefaults.standard.set(encode(gear), forKey: storageKey)
    }

    static func encode(_ gear: [GearKind]) -> String {
        gear.map(\.rawValue).joined(separator: ",")
    }

    static func decode(_ stored: String) -> [GearKind] {
        stored.split(separator: ",").compactMap { GearKind(rawValue: String($0)) }
    }
}
