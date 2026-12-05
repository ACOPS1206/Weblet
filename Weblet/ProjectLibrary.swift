import Foundation
import Combine

struct WebProject: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    let entry: String
}

final class ProjectLibrary: ObservableObject {
    @Published private(set) var projects: [WebProject] = []
    private let fm = FileManager.default
    private let base: URL

    init() {
        base = URL.applicationSupportDirectory.appendingPathComponent("Weblet", isDirectory: true)
        do {
            try fm.createDirectory(at: base, withIntermediateDirectories: true)
            let folders = try fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)
            projects = folders.compactMap { folder in
                guard let data = try? Data(contentsOf: folder.appendingPathComponent("project.json")),
                      let item = try? JSONDecoder().decode(WebProject.self, from: data),
                      folder.lastPathComponent == item.id.uuidString else { return nil }
                return item
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } catch { print("Library initialization: \(error)") }
    }

    private func folder(for project: WebProject) -> URL {
        base.appendingPathComponent(project.id.uuidString, isDirectory: true)
    }

    func root(for project: WebProject) -> URL {
        folder(for: project).appendingPathComponent("site", isDirectory: true)
    }

    func importProject(_ source: URL) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var importError: Error?
        NSFileCoordinator().coordinate(readingItemAt: source, options: .withoutChanges, error: &coordinationError) { url in
            do { try self.copyProject(url) } catch { importError = error }
        }
        if let error = coordinationError { throw error }
        if let error = importError { throw error }
    }

    private func copyProject(_ source: URL) throws {
        let values = try source.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard values.isSymbolicLink != true else { throw ImportError.unsupported }
        let directory = values.isDirectory == true
        guard directory || (values.isRegularFile == true && ["html", "htm"].contains(source.pathExtension.lowercased())) else {
            throw ImportError.unsupported
        }
        let entry: String
        if directory {
            guard let name = ["index.html", "index.htm"].first(where: {
                fm.fileExists(atPath: source.appendingPathComponent($0).path)
            }) else { throw ImportError.noIndex }
            entry = name
        } else { entry = source.lastPathComponent }

        let project = WebProject(id: UUID(), name: directory ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent, entry: entry)
        let destination = root(for: project)
        do {
            try fm.createDirectory(at: folder(for: project), withIntermediateDirectories: true)
            if directory {
                try copySafe(source, to: destination)
            } else {
                try fm.createDirectory(at: destination, withIntermediateDirectories: true)
                try copySafe(source, to: destination.appendingPathComponent(entry))
            }
            let entryValues = try destination.appendingPathComponent(entry).resourceValues(forKeys: [.isRegularFileKey])
            guard entryValues.isRegularFile == true else { throw ImportError.noIndex }
            try persist(project)
            projects.append(project)
            sort()
        } catch {
            try? fm.removeItem(at: folder(for: project))
            throw error
        }
    }

    private func copySafe(_ source: URL, to destination: URL) throws {
        let values = try source.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard values.isSymbolicLink != true else { throw ImportError.unsupported }
        if values.isDirectory == true {
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            for child in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                try copySafe(child, to: destination.appendingPathComponent(child.lastPathComponent))
            }
        } else if values.isRegularFile == true {
            try fm.copyItem(at: source, to: destination)
        } else { throw ImportError.unsupported }
    }

    private func persist(_ project: WebProject) throws {
        let data = try JSONEncoder().encode(project)
        try data.write(to: folder(for: project).appendingPathComponent("project.json"), options: .atomic)
    }

    func rename(_ project: WebProject, to name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = projects.firstIndex(where: { $0.id == project.id }) else { return }
        var updated = projects[index]
        updated.name = trimmed
        try persist(updated)
        projects[index] = updated
        sort()
    }

    func delete(_ project: WebProject) throws {
        try fm.removeItem(at: folder(for: project))
        projects.removeAll { $0.id == project.id }
    }

    private func sort() { projects.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }

    enum ImportError: LocalizedError {
        case noIndex, unsupported
        var errorDescription: String? {
            switch self {
            case .noIndex: return "The folder must contain index.html or index.htm."
            case .unsupported: return "Only HTML, ordinary files and folders are supported. Symbolic links are not allowed."
            }
        }
    }
}
