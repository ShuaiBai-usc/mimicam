// Rename, delete and "new project from chosen shots", shared by every screen
// that lists projects: Home, My shots, Project · shots and Project progress.
// Owner: P5 (Edit). Added for the history-projects ask; see the PR.
//
// The contract stays untouched: a project made from chosen shots is an
// ordinary Project whose `analysis.shots` holds only those shots, so progress,
// "Edit ready" and the auto edit all count just them.

import SwiftUI

enum ProjectActions {
    /// Saves the project under a new title. Returns the saved copy, or nil if the title is empty.
    @discardableResult
    static func rename(_ project: Project, to title: String, store: any ProjectStore) async -> Project? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var updated = project
        updated.analysis.title = trimmed
        updated.updatedAt = Date()
        await store.save(updated)
        return updated
    }

    /// Removes the project and the files only it uses. A project made from chosen
    /// shots shares the original's thumbnails, reference video and takes, so a file
    /// another project still points to is kept.
    static func delete(_ project: Project, store: any ProjectStore) async {
        let others = await store.loadAll().filter { $0.id != project.id }
        let stillUsed = Set(others.flatMap(files(of:)))
        for path in files(of: project) where !stillUsed.contains(path) {
            try? FileManager.default.removeItem(atPath: path)
        }
        // The rendered edits are per project and never shared.
        if let edits = try? LiveEditService.workFolder(for: project.id) {
            try? FileManager.default.removeItem(at: edits)
        }
        await store.delete(id: project.id)
    }

    /// A new project holding only `shotIDs`, in the original's order. Shots keep their
    /// ids and index ("Shot 3"), so plan status and kept takes carry over.
    static func project(from project: Project, keeping shotIDs: Set<UUID>) -> Project {
        let shots = project.analysis.shots.filter { shotIDs.contains($0.id) }
        let title = "\(project.analysis.title) · \(shots.count == 1 ? "1 shot" : "\(shots.count) shots")"
        return Project(id: UUID(),
                       analysis: VideoAnalysis(id: UUID(), title: title,
                                               duration: project.analysis.duration, shots: shots),
                       room: project.room,
                       gear: project.gear,
                       takes: project.takes.filter { shotIDs.contains($0.shotID) },
                       referenceVideoPath: project.referenceVideoPath)
    }

    /// Files on disk the project points to. Bundled files (the demo video) are never listed.
    private static func files(of project: Project) -> [String] {
        let paths = project.takes.map(\.videoPath)
            + project.analysis.shots.compactMap(\.thumbnailPath)
            + [project.referenceVideoPath].compactMap { $0 }
        return paths.filter { !$0.isEmpty && !$0.hasPrefix(Bundle.main.bundlePath) }
    }
}

// MARK: - Rename sheet and delete confirm for lists

/// What a list asked to do with one project (long-press menu on Home and My shots).
enum ProjectRequest: Identifiable {
    case rename(Project)
    case delete(Project)

    var id: String {
        switch self {
        case .rename(let project): "rename-\(project.id)"
        case .delete(let project): "delete-\(project.id)"
        }
    }
}

extension View {
    /// Long-press menu for a project card or row: Rename and Delete project.
    /// DESIGN-GAP: Figma has these only in Project more (74:893); the same two
    /// actions are offered from the list with the plain system context menu.
    func projectContextMenu(_ project: Project, request: Binding<ProjectRequest?>) -> some View {
        contextMenu {
            Button { request.wrappedValue = .rename(project) } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button(role: .destructive) { request.wrappedValue = .delete(project) } label: {
                Label("Delete project", systemImage: "trash")
            }
        }
    }

    /// Shows the rename sheet or the delete confirm (95:1433) for `request`,
    /// then calls `onChange` so the list reloads.
    func projectRequests(_ request: Binding<ProjectRequest?>, onChange: @escaping () -> Void) -> some View {
        modifier(ProjectRequestsModifier(request: request, onChange: onChange))
    }
}

private struct ProjectRequestsModifier: ViewModifier {
    @Binding var request: ProjectRequest?
    let onChange: () -> Void

    @Environment(\.services) private var services
    @State private var renameText = ""

    private var renaming: Project? {
        if case .rename(let project) = request { return project }
        return nil
    }

    private var deleting: Project? {
        if case .delete(let project) = request { return project }
        return nil
    }

    func body(content: Content) -> some View {
        content
            .mimicamSheet(isPresented: Binding(get: { renaming != nil },
                                               set: { if !$0 { request = nil } }),
                          height: Layout.renameSheetHeight) {
                RenameProjectForm(text: $renameText,
                                  onCancel: { request = nil },
                                  onSave: {
                                      guard let project = renaming else { return }
                                      let title = renameText
                                      request = nil
                                      Task {
                                          await ProjectActions.rename(project, to: title, store: services.store)
                                          onChange()
                                      }
                                  })
            }
            .onChange(of: renaming?.id) { _, _ in
                renameText = renaming?.analysis.title ?? ""
            }
            .overlay {
                if let project = deleting {
                    DeleteProjectConfirm(onCancel: { request = nil },
                                         onDelete: {
                                             request = nil
                                             Task {
                                                 await ProjectActions.delete(project, store: services.store)
                                                 onChange()
                                             }
                                         })
                }
            }
            .animation(.smooth(duration: 0.35), value: deleting?.id)
    }

    // TOKEN-REQUEST (P1): rename sheet height; no frame for it in Figma.
    private enum Layout {
        static let renameSheetHeight: CGFloat = 260
    }
}
