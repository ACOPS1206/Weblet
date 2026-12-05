import SwiftUI
import UniformTypeIdentifiers

@main
struct WebletApp: App {
    var body: some Scene {
        WindowGroup { LibraryView() }
    }
}

struct LibraryView: View {
    @StateObject private var library = ProjectLibrary()
    @State private var importing = false
    @State private var active: WebProject?
    @State private var renaming: WebProject?
    @State private var newName = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if library.projects.isEmpty {
                    ContentUnavailableView {
                        Label("Your web apps", systemImage: "curlybraces")
                    } description: {
                        Text("Import an HTML file or a folder with index.html to run it locally.")
                    } actions: {
                        Button("Import project") { importing = true }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        ForEach(library.projects) { project in
                            Button { active = project } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "globe")
                                        .font(.title2)
                                        .frame(width: 42, height: 42)
                                        .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(project.name).font(.headline).foregroundStyle(.primary)
                                        Text(project.entry).font(.caption.monospaced()).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "play.circle").font(.title2)
                                }
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Rename", systemImage: "pencil") {
                                    newName = project.name
                                    renaming = project
                                }
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    perform { try library.delete(project) }
                                }
                            }
                        }
                        .onDelete { offsets in
                            let items = offsets.map { library.projects[$0] }
                            perform { for project in items { try library.delete(project) } }
                        }
                    }
                }
            }
            .navigationTitle("Weblet")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { importing = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Import project")
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.html, .folder]) { result in
            perform { try library.importProject(result.get()) }
        }
        .fullScreenCover(item: $active) { project in
            RuntimeView(project: project, root: library.root(for: project))
        }
        .alert("Rename project", isPresented: Binding(
            get: { renaming != nil }, set: { if !$0 { renaming = nil } }
        )) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Save") {
                if let project = renaming { perform { try library.rename(project, to: newName) } }
                renaming = nil
            }
        }
        .alert("Weblet", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private func perform(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error.localizedDescription }
    }
}
