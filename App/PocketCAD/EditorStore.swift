import Foundation
import OSLog
import Observation
import PocketCADCore
import PocketCADKernel

/// The open document and everything the interface does with it: editing, building the solid, files, and going on
/// after the app was ended. All rules of editing are in `Editor`.
@MainActor
@Observable
final class EditorStore {
    private(set) var editor = Editor()

    /// What the 3D view draws: the last solid that worked.
    struct Shown: Sendable {
        let id: Int
        let bounds: Bounds
        let buffers: RenderBuffers
    }
    private(set) var shown: Shown?
    /// Counts up whenever the whole part should be shown.
    private(set) var fitRequests = 0

    struct Message: Equatable {
        let text: String
        /// Errors stopped something. Other messages only inform.
        let isError: Bool
    }
    private(set) var message: Message?
    private(set) var isBusy = false

    /// The file that "Save" writes to. Nil until the document has one. Samples have none.
    private(set) var file: URL?
    private var bookmark: String?
    /// Count up, so that a slow file can tell whether it is still wanted.
    private var openings = 0
    private var documents = 0

    /// Things that would lose unsaved changes wait here until the user has agreed.
    enum Replacement { case new, pick, open(URL) }
    var waiting: Replacement?
    var isPickingFile = false
    var isPickingPlace = false

    struct Naming {
        /// Nil for the document itself.
        let feature: String?
    }
    var naming: Naming?
    /// What is in the text field of that question.
    var newName = ""

    struct Deleting {
        let feature: String
        let others: [String]
    }
    var deleting: Deleting?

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

    let samples = (Bundle.main.urls(forResourcesWithExtension: "pcad", subdirectory: "Samples") ?? [])
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
        .map(Sample.init)

    private var building: Task<Void, Never>?
    private var builds = 0
    private var keeping: Task<Void, Never>?
    /// Says what became of files. Names and contents stay private.
    private let log = Logger(subsystem: "bar.verdantbloom.cad", category: "files")

    var title: String {
        if let name = editor.document.name, !name.isEmpty { return name }
        return file?.deletingPathExtension().lastPathComponent ?? "Untitled"
    }

    // MARK: Editing

    /// Every change of the editor goes through here. `change` must not read the store: Swift stops the app when
    /// something is read while it is being changed.
    func edit(_ change: (inout Editor) -> Void) {
        let before = editor.step, sketch = editor.mode?.id
        change(&editor)
        if editor.step == before {
            // Which sketch is open is kept as well.
            if editor.mode?.id != sketch { keepSession(after: .seconds(1)) }
            return
        }
        build()
        keepSession(after: .seconds(1))
    }

    func askName(of feature: String?) {
        newName = feature ?? title
        naming = Naming(feature: feature)
    }

    func rename(_ naming: Naming) {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let feature = naming.feature {
            edit { $0.rename(feature, to: name) }
        } else if !name.isEmpty {
            edit { $0.setName(name) }
        }
    }

    /// Asks first when other features would go too.
    func delete(_ feature: String) {
        let others = editor.alsoDeleted(with: feature)
        if others.isEmpty { edit { $0.delete(feature) } } else { deleting = Deleting(feature: feature, others: others) }
    }

    func showAll() { fitRequests += 1 }

    // MARK: Building the solid

    /// One build at a time. A newer one stops the one before at the next feature.
    private func build() {
        let document = editor.document, step = editor.step
        let earlier = building
        earlier?.cancel()
        builds += 1
        let id = builds
        building = Task.detached(priority: .userInitiated) {
            await earlier?.value
            do {
                let solid = try document.evaluate(with: ManifoldKernel()) { Task.isCancelled }
                let shown = Shown(id: id, bounds: solid.bounds, buffers: RenderBuffers(solid))
                await self.finishBuild(id, of: step, .success(solid), shown)
            } catch let error as CADError {
                await self.finishBuild(id, of: step, .failure(error), nil)
            } catch {
                // Stopped, because a newer build waits.
            }
        }
    }

    private func finishBuild(_ id: Int, of step: Int, _ result: Result<EvaluatedModel, CADError>, _ new: Shown?) {
        // Another document may have been opened, and its steps have the same numbers.
        guard id == builds else { return }
        editor.finishBuild(of: step, result)
        if let new { shown = new }
    }

    // MARK: Messages

    func dismissMessage() { message = nil }

    func report(_ error: Error) {
        log.error("\(String(describing: type(of: error)), privacy: .public) \((error as NSError).code)")
        message = Message(text: EditorStore.describe(error), isError: true)
    }

    private static func describe(_ error: Error) -> String {
        guard let error = error as? InvalidDocument else { return error.localizedDescription }
        let more = error.problems.count - 1
        return error.problems[0].message
            + (more == 0 ? "" : more == 1 ? "\nThere is 1 more problem." : "\nThere are \(more) more problems.")
    }

    // MARK: Opening

    /// Asks first when there is something to lose.
    func replace(with next: Replacement) {
        if editor.hasChanges { waiting = next } else { goOn(with: next) }
    }

    func goOn(with next: Replacement) {
        waiting = nil
        switch next {
        case .new: show(Editor(), from: nil)
        case .pick: isPickingFile = true
        case .open(let url): open(url)
        }
    }

    func open(_ url: URL) {
        log.notice("opening a file")
        isBusy = true
        openings += 1
        let opening = openings, step = editor.step
        Task {
            let result = await EditorStore.load(url)
            // Something else was opened in the meantime.
            if opening != openings { return }
            isBusy = false
            switch result {
            case .success where editor.step != step && editor.hasChanges:
                // Loading took so long that there are new changes to lose.
                waiting = .open(url)
            case .success(let document):
                log.notice("opened a file")
                show(Editor(document), from: samples.contains { $0.url == url } ? nil : url)
            // What was open stays open.
            case .failure(let error): report(error)
            }
        }
    }

    private nonisolated static func load(_ url: URL) async -> Result<Document, Error> {
        await Task.detached(priority: .userInitiated) {
            Result { try Document(parsing: try FileAccess.read(url)) }
        }.value
    }

    private func show(_ editor: Editor, from url: URL?) {
        // A file that is still loading is no longer wanted.
        openings += 1
        documents += 1
        isBusy = false
        self.editor = editor
        setFile(url)
        shown = nil
        message = nil
        build()
        keepSession(after: .zero)
        showAll()
    }

    private func setFile(_ url: URL?) {
        file = url
        bookmark = url.flatMap { try? FileAccess.bookmark(for: $0) }
    }

    // MARK: Saving

    func save() {
        guard let file else { return isPickingPlace = true }
        let document = editor.document, step = editor.step, number = documents
        isBusy = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try FileAccess.write(Data(document.serialized().utf8), to: file) }
            }.value
            // Another document was opened in the meantime.
            if number != documents { return }
            isBusy = false
            switch result {
            case .success: finishSaving(step, to: file)
            case .failure(let error): report(error)
            }
        }
    }

    /// The document of `step` has been written.
    func finishSaving(_ step: Int, to url: URL) {
        log.notice("saved a file")
        setFile(url)
        editor.markSaved(step)
        message = nil
        keepSession(after: .zero)
    }

    // MARK: Going on after the app was ended

    nonisolated private static let sessionFile = URL.applicationSupportDirectory.appendingPathComponent("Session.json")

    private var session: Session {
        Session(document: editor.document, hasChanges: editor.hasChanges, file: bookmark, sketch: editor.mode?.id)
    }

    private func keepSession(after delay: Duration) {
        let earlier = keeping
        earlier?.cancel()
        keeping = Task {
            // Two of them must never write at the same time.
            await earlier?.value
            try? await Task.sleep(for: delay)
            if Task.isCancelled { return }
            let session = session
            await Task.detached { EditorStore.write(session) }.value
        }
    }

    /// The same at once, for when the app may be stopped any moment.
    func keepSessionNow() {
        keeping?.cancel()
        EditorStore.write(session)
    }

    nonisolated private static func write(_ session: Session) {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? Data(session.serialized().utf8).write(to: sessionFile, options: .atomic)
    }

    /// Shows what was open when the app was last ended. False when there is nothing.
    func restoreSession() -> Bool {
        guard let data = try? Data(contentsOf: EditorStore.sessionFile), let session = Session(parsing: Array(data))
        else { return false }
        let url = session.file.flatMap(FileAccess.url(fromBookmark:))
        show(Editor(session.document, isSaved: !session.hasChanges, sketch: session.sketch), from: url)
        if session.hasChanges {
            message = Message(text: "This is your unsaved work from last time.", isError: false)
        } else if let url {
            // Another app may have changed the file since.
            Task {
                if case .success(let document) = await EditorStore.load(url), document != editor.document,
                    !editor.hasChanges, file == url
                {
                    show(Editor(document), from: url)
                }
            }
        }
        return true
    }

    func forgetSession() { try? FileManager.default.removeItem(at: EditorStore.sessionFile) }
}
