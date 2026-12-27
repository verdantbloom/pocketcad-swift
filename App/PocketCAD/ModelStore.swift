import Foundation
import Observation
import PocketCADCore
import PocketCADKernel

/// Loads documents and holds what is on screen.
@MainActor
@Observable
final class ModelStore {
    struct Model: Sendable {
        let id: Int
        let title: String
        let fileName: String
        let featureCount: Int
        let solid: EvaluatedModel
        let buffers: RenderBuffers
    }

    struct Sample: Identifiable {
        let url: URL
        var id: URL { url }

        /// "2-bearing-plate.pcad" is shown as "Bearing plate".
        var title: String {
            let words = url.deletingPathExtension().lastPathComponent.split(separator: "-").dropFirst()
            let text = words.joined(separator: " ")
            return text.prefix(1).uppercased() + text.dropFirst()
        }
    }

    /// The last solid that worked. It stays on screen while `error` explains what went wrong.
    private(set) var model: Model?
    private(set) var error: String?
    private(set) var isLoading = false

    let samples = (Bundle.main.urls(forResourcesWithExtension: "pcad", subdirectory: "Samples") ?? [])
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
        .map(Sample.init)

    private var task: Task<Void, Never>?
    private var loads = 0

    func open(_ url: URL) {
        task?.cancel()
        loads += 1
        let id = loads
        isLoading = true
        task = Task.detached(priority: .userInitiated) {
            let result = Result { try ModelStore.load(url, id: id) }
            await self.finish(id, result)
        }
    }

    func report(_ error: Error) { self.error = ModelStore.describe(error) }

    func dismissError() { error = nil }

    private func finish(_ id: Int, _ result: Result<Model, Error>) {
        // A newer file may have been opened in the meantime.
        guard id == loads else { return }
        isLoading = false
        switch result {
        case .success(let model):
            self.model = model
            error = nil
        case .failure(let error): report(error)
        }
    }

    private nonisolated static func load(_ url: URL, id: Int) throws -> Model {
        let document = try Document(parsing: try read(url))
        let solid = try document.evaluate(with: ManifoldKernel()) { Task.isCancelled }
        let title = document.name.flatMap { $0.isEmpty ? nil : $0 } ?? url.deletingPathExtension().lastPathComponent
        return Model(
            id: id, title: title, fileName: document.fileName, featureCount: document.features.count, solid: solid,
            buffers: RenderBuffers(solid))
    }

    private struct TooLarge: LocalizedError {
        var errorDescription: String? { "This file is larger than 16 MB, which is too large to open." }
    }

    private nonisolated static func read(_ url: URL) throws -> [UInt8] {
        // Files from other apps and from iCloud need permission, and may have to be downloaded first.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var problem: NSError?
        var result: Result<[UInt8], Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: url, error: &problem) { url in
            result = Result {
                if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 16 << 20 {
                    throw TooLarge()
                }
                return Array(try Data(contentsOf: url))
            }
        }
        if let problem { throw problem }
        return try result.get()
    }

    private static func describe(_ error: Error) -> String {
        switch error {
        case let error as CADError: return error.message
        case let error as InvalidDocument:
            let more = error.problems.count - 1
            return error.problems[0].message
                + (more == 0 ? "" : more == 1 ? "\nThere is 1 more problem." : "\nThere are \(more) more problems.")
        default: return error.localizedDescription
        }
    }
}
