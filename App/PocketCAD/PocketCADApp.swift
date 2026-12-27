import SwiftUI

@main
struct PocketCADApp: App {
    @State private var store: EditorStore
    @Environment(\.scenePhase) private var phase

    init() {
        STLFile.cleanUp()
        let store = EditorStore()
        // Before the system can hand over a file to open, so that opening it asks about unsaved work.
        PocketCADApp.start(store)
        _store = State(initialValue: store)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                // The viewport has one, dark, set of colours.
                .preferredColorScheme(.dark)
                .onOpenURL { store.replace(with: .open($0)) }
        }
        .onChange(of: phase) {
            if phase != .active { store.keepSessionNow() }
        }
    }

    /// Shows what was open last time, or else the first sample. Debug builds understand launch arguments: `-fresh YES`
    /// forgets last time, and `-new YES`, `-open /path/to/file.pcad` or `-sample 2-bearing-plate` say what to show.
    private static func start(_ store: EditorStore) {
        #if DEBUG
            let arguments = UserDefaults.standard
            if arguments.bool(forKey: "fresh") { store.forgetSession() }
            if arguments.bool(forKey: "new") { return store.goOn(with: .new) }
            if let path = arguments.string(forKey: "open") {
                store.goOn(with: .new)
                return store.open(URL(fileURLWithPath: path))
            }
            let wanted = arguments.string(forKey: "sample")
            if let sample = store.samples.first(where: { $0.url.deletingPathExtension().lastPathComponent == wanted }) {
                return store.open(sample.url)
            }
        #endif
        if store.restoreSession() { return }
        store.goOn(with: store.samples.first.map { .open($0.url) } ?? .new)
    }
}
