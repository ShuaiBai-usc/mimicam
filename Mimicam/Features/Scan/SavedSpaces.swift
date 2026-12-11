// Saved spaces: rooms the user scanned once and named, so a later shoot in the same
// room can skip the scan. Each one keeps the room (for the plan), the SceneLink (for
// the AR guide), a photo (so the user knows which room it is) and, on LiDAR phones,
// the ARKit world map. Capture loads the map and ARKit finds the room again in the
// camera view (relocalization), so the guide sits in the room where it was planned.
// Owner: P4. P4's own storage, not part of the contract.
//
// Files: Application Support/SavedSpaces/index.json, <id>.worldmap, <id>.jpg.

import ARKit
import CoreImage
import Foundation
import Observation
import simd
import UIKit

struct SavedSpace: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var createdAt: Date
    var lastUsedAt: Date?
    var room: RoomScan
    /// The scan's floor and walls for the AR guide. Nil for plane-fallback rooms.
    var link: SceneLink?
    /// Whether an ARKit world map was saved with it (LiDAR scans only).
    var hasWorldMap: Bool

    /// Most recently used (or made) first.
    var sortDate: Date { lastUsedAt ?? createdAt }
}

@Observable
final class SavedSpaceStore {
    static let shared = SavedSpaceStore()

    private(set) var spaces: [SavedSpace] = []

    private let folder: URL
    private var indexURL: URL { folder.appendingPathComponent("index.json") }
    /// The one room the first version kept in UserDefaults (LiveRoomScanner).
    private let legacyKey = "savedRoomScan"

    init(folder: URL? = nil) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.folder = folder ?? base.appendingPathComponent("SavedSpaces", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        load()
    }

    // MARK: Reading

    var mostRecent: SavedSpace? { spaces.first }

    func worldMap(for space: SavedSpace) -> ARWorldMap? {
        guard space.hasWorldMap, let data = try? Data(contentsOf: mapURL(space.id)) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: ARWorldMap.self, from: data)
    }

    func photo(for space: SavedSpace) -> UIImage? {
        UIImage(contentsOfFile: photoURL(space.id).path)
    }

    /// "Living room", "Living room 2", …: a name no saved space has yet.
    func suggestedName(_ base: String = "My space") -> String {
        let names = Set(spaces.map(\.name))
        guard names.contains(base) else { return base }
        var n = 2
        while names.contains("\(base) \(n)") { n += 1 }
        return "\(base) \(n)"
    }

    // MARK: Writing

    @discardableResult
    func add(name: String, room: RoomScan, link: SceneLink?, worldMap: ARWorldMap?, photo: UIImage?) -> SavedSpace {
        let id = UUID()
        var hasMap = false
        if let worldMap,
           let data = try? NSKeyedArchiver.archivedData(withRootObject: worldMap, requiringSecureCoding: true) {
            hasMap = (try? data.write(to: mapURL(id), options: .atomic)) != nil
        }
        if let jpeg = photo?.jpegData(compressionQuality: 0.7) {
            try? jpeg.write(to: photoURL(id), options: .atomic)
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let space = SavedSpace(id: id, name: trimmed.isEmpty ? suggestedName() : trimmed, createdAt: Date(),
                               lastUsedAt: nil, room: room, link: link, hasWorldMap: hasMap)
        spaces.insert(space, at: 0)
        persist()
        return space
    }

    func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = spaces.firstIndex(where: { $0.id == id }) else { return }
        spaces[i].name = trimmed
        persist()
    }

    func delete(_ id: UUID) {
        spaces.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: mapURL(id))
        try? FileManager.default.removeItem(at: photoURL(id))
        persist()
    }

    func markUsed(_ id: UUID) {
        guard let i = spaces.firstIndex(where: { $0.id == id }) else { return }
        spaces[i].lastUsedAt = Date()
        sort()
        persist()
    }

    // MARK: Files

    private func mapURL(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).worldmap") }
    private func photoURL(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).jpg") }

    private func sort() {
        spaces.sort { $0.sortDate > $1.sortDate }
    }

    private func load() {
        if let data = try? Data(contentsOf: indexURL),
           let decoded = try? JSONDecoder().decode([SavedSpace].self, from: data) {
            spaces = decoded
            sort()
            return
        }
        // First launch with this store: bring over the single room the old version saved.
        if let data = UserDefaults.standard.data(forKey: legacyKey),
           let room = try? JSONDecoder().decode(RoomScan.self, from: data) {
            spaces = [SavedSpace(id: UUID(), name: "My space", createdAt: Date(), lastUsedAt: nil,
                                 room: room, link: nil, hasWorldMap: false)]
            persist()
            UserDefaults.standard.removeObject(forKey: legacyKey)
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(spaces) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }
}

/// A small upright photo of what the camera sees, for a saved space's card.
enum SpacePhoto {
    private static let context = CIContext()

    static func make(from frame: ARFrame?, maxSide: CGFloat = 480) -> UIImage? {
        guard let frame else { return nil }
        // The camera image is landscape; the app is portrait only.
        var image = CIImage(cvPixelBuffer: frame.capturedImage).oriented(.right)
        let scale = maxSide / max(image.extent.width, image.extent.height)
        if scale < 1 {
            image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        guard let cg = context.createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
