import SwiftUI

@main
struct PocketCADApp: App {
    @State private var store = ModelStore()

    init() { STLFile.cleanUp() }

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                // The viewport has one, dark, set of colours.
                .preferredColorScheme(.dark)
                .onOpenURL { store.open($0) }
                .task { if store.model == nil && !store.isLoading { openFirst() } }
        }
    }

    /// The first sample, or what the launch arguments ask for: `-sample 2-bearing-plate`, and in debug
    /// builds `-open /path/to/file.pcad`.
    private func openFirst() {
        let arguments = UserDefaults.standard
        #if DEBUG
            if let path = arguments.string(forKey: "open") { return store.open(URL(fileURLWithPath: path)) }
        #endif
        let wanted = arguments.string(forKey: "sample")
        let sample = store.samples.first { $0.url.deletingPathExtension().lastPathComponent == wanted }
        if let sample = sample ?? store.samples.first { store.open(sample.url) }
    }
}
