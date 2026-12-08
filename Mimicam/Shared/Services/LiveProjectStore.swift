// SwiftData-backed ProjectStore: projects survive an app restart.
// Owner: P5. Task card: Docs/tasks/P5-03.md
//
// The contract types stay untouched (AGENTS.md): each Project is stored as its
// JSON encoding inside one SwiftData record, keyed by the project's id.

import Foundation
import SwiftData

@Model
final class StoredProject {
    @Attribute(.unique) var id: UUID
    var updatedAt: Date
    var payload: Data

    init(id: UUID, updatedAt: Date, payload: Data) {
        self.id = id
        self.updatedAt = updatedAt
        self.payload = payload
    }
}

/// Serializes all SwiftData access on one background context.
@ModelActor
actor ProjectRecords {
    func payloads() -> [Data] {
        let newestFirst = FetchDescriptor<StoredProject>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        return ((try? modelContext.fetch(newestFirst)) ?? []).map(\.payload)
    }

    func upsert(id: UUID, updatedAt: Date, payload: Data) {
        if let record = record(id) {
            record.updatedAt = updatedAt
            record.payload = payload
        } else {
            modelContext.insert(StoredProject(id: id, updatedAt: updatedAt, payload: payload))
        }
        try? modelContext.save()
    }

    func delete(id: UUID) {
        guard let record = record(id) else { return }
        modelContext.delete(record)
        try? modelContext.save()
    }

    private func record(_ id: UUID) -> StoredProject? {
        var match = FetchDescriptor<StoredProject>(predicate: #Predicate { $0.id == id })
        match.fetchLimit = 1
        return try? modelContext.fetch(match).first
    }
}

final class LiveProjectStore: ProjectStore {
    static let shared = LiveProjectStore()

    private let records: ProjectRecords
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    /// `inMemory` is for previews and tests. If the on-disk store cannot open,
    /// the app still runs with an in-memory store rather than crashing.
    init(inMemory: Bool = false) {
        let schema = Schema([StoredProject.self])
        let container = (try? ModelContainer(for: schema,
                                              configurations: ModelConfiguration(isStoredInMemoryOnly: inMemory)))
            ?? (try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        records = ProjectRecords(modelContainer: container)
    }

    func loadAll() async -> [Project] {
        // A record that no longer decodes (contract changed) is skipped, not fatal.
        await records.payloads().compactMap { try? decoder.decode(Project.self, from: $0) }
    }

    func save(_ project: Project) async {
        guard let payload = try? encoder.encode(project) else { return }
        await records.upsert(id: project.id, updatedAt: project.updatedAt, payload: payload)
    }

    func delete(id: UUID) async {
        await records.delete(id: id)
    }
}
