import Feedback
import PocketCADCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var store: EditorStore

    @State private var isShowingLicences = false
    @State private var isKeyboardUp = false
    /// New points of a sketch go to its grid.
    @State private var usesGrid = true
    @State private var feedback = FeedbackForm()
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height

    /// On an iPad, and on an iPhone held sideways, the panel stands beside the 3D view.
    private var isPanelBeside: Bool { width == .regular || height == .compact }

    var body: some View {
        NavigationStack {
            drawing
                .overlay { if store.isBusy { ProgressView().controlSize(.large) } }
                .overlay(alignment: .topTrailing) {
                    // Above a sketch it would cover places to draw, so there it is in the panel.
                    if store.editor.mode == nil { ShowAllButton(store: store).padding(8) }
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let message = store.message {
                        MessageBanner(
                            text: feedback.isTakingPicture ? FeedbackReport.withoutNames(message.text) : message.text,
                            isError: message.isError, dismiss: store.dismissMessage)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !isPanelBeside {
                        // Smaller while typing, so that the part stays in view above the keyboard.
                        panel(showsBoth: false).frame(height: isKeyboardUp ? 220 : 320).background(.bar)
                    }
                }
                .safeAreaInset(edge: .trailing, spacing: 0) {
                    if isPanelBeside {
                        panel(showsBoth: height != .compact && !isKeyboardUp).frame(width: 340).background(.bar)
                    }
                }
                .navigationTitle(feedback.isTakingPicture ? "pocketcad" : store.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar { toolbar }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            withAnimation { isKeyboardUp = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation { isKeyboardUp = false }
        }
        .fileImporter(isPresented: $store.isPickingFile, allowedContentTypes: [.pocketcad, .json]) { result in
            switch result {
            case .success(let url): store.open(url)
            case .failure(let error): store.report(error)
            }
        }
        .modifier(SaveWindow(store: store))
        .modifier(Questions(store: store))
        .sheet(isPresented: $isShowingLicences) { LicencesView() }
        .feedback(feedback)
    }

    @ViewBuilder private var drawing: some View {
        if store.editor.mode != nil {
            SketchView(store: store, editor: store.editor, usesGrid: usesGrid)
        } else {
            Viewport(shown: store.shown, isStale: store.editor.buildError != nil, fitRequests: store.fitRequests) {
                place, camera, size in
                let hit = store.editor.solid?.hit(at: place, camera: camera, viewSize: size)
                store.edit { $0.pick(hit) }
            }
        }
    }

    @ViewBuilder private func panel(showsBoth: Bool) -> some View {
        if store.editor.mode != nil {
            SketchPanel(store: store, usesGrid: $usesGrid)
        } else {
            FeaturePanel(store: store, showsBoth: showsBoth, hidesNames: feedback.isTakingPicture)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu("File", systemImage: "doc") {
                Button("New", systemImage: "plus") { store.replace(with: .new) }
                Button("Open file…", systemImage: "folder") { store.replace(with: .pick) }
                Menu("Samples", systemImage: "cube") {
                    ForEach(store.samples) { sample in
                        Button(sample.title) { store.replace(with: .open(sample.url)) }
                    }
                }
                Section {
                    Button("Save", systemImage: "square.and.arrow.down") { store.save() }
                        .disabled(store.file != nil && !store.editor.hasChanges)
                    Button("Save as…", systemImage: "square.and.arrow.down.on.square") { store.isPickingPlace = true }
                    Button("Rename document…", systemImage: "pencil") { store.askName(of: nil) }
                }
                Section {
                    Button("Send feedback", systemImage: "bubble.left") { feedback.open(state: store.feedbackState) }
                    Button("Licences", systemImage: "info.circle") { isShowingLicences = true }
                }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Undo", systemImage: "arrow.uturn.backward") { store.edit { $0.undo() } }
                .disabled(!store.editor.canUndo)
            Button("Redo", systemImage: "arrow.uturn.forward") { store.edit { $0.redo() } }
                .disabled(!store.editor.canRedo)
            // Only when the part on screen is the one the document describes.
            if store.editor.isCurrent, let solid = store.editor.solid {
                let file = STLFile(name: store.editor.document.fileName, mesh: solid.mesh)
                ShareLink(item: file, preview: SharePreview(file.name + ".stl")) {
                    Label("Export STL", systemImage: "square.and.arrow.up")
                }
            } else {
                Button("Export STL", systemImage: "square.and.arrow.up") {}.disabled(true)
            }
        }
    }
}

/// Shows the whole part or sketch.
struct ShowAllButton: View {
    let store: EditorStore

    var body: some View {
        Button(action: store.showAll) {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .frame(width: 44, height: 44)
                .background(.bar, in: .circle)
                .contentShape(.circle)
        }
        .accessibilityLabel("Show all")
        .accessibilityIdentifier("show-all")
    }
}

/// The system's window for choosing where to save. It gets the document only while it is open.
private struct SaveWindow: ViewModifier {
    @Bindable var store: EditorStore

    func body(content: Content) -> some View {
        let file = store.isPickingPlace ? DocumentFile(store.editor.document) : nil
        content.fileExporter(
            isPresented: $store.isPickingPlace, document: file, contentType: .pocketcad,
            defaultFilename: store.editor.document.fileName
        ) { result in
            switch result {
            case .success(let url): store.finishSaving(store.editor.step, to: url)
            case .failure(let error): store.report(error)
            }
        }
    }
}

/// Small windows that ask something before going on.
private struct Questions: ViewModifier {
    @Bindable var store: EditorStore

    func body(content: Content) -> some View {
        content
            .alert("Your changes are not saved.", isPresented: isSet(\.waiting), presenting: store.waiting) { next in
                Button("Discard changes", role: .destructive) { store.goOn(with: next) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("To keep them, cancel and save first.")
            }
            .background { deleteQuestion }
            .background { nameQuestion }
    }

    private var deleteQuestion: some View {
        Color.clear.alert("Delete these features?", isPresented: isSet(\.deleting), presenting: store.deleting) { item in
            Button("Delete all", role: .destructive) { store.edit { $0.delete(item.feature) } }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            let others = item.others.map { "\"\($0)\"" }.joined(separator: ", ")
            Text("Without \"\(item.feature)\" there is nothing left for these to work on: \(others).")
        }
    }

    private var nameQuestion: some View {
        Color.clear.alert("Rename", isPresented: isSet(\.naming), presenting: store.naming) { item in
            TextField("Name", text: $store.newName)
                .autocorrectionDisabled()
                .textInputAutocapitalization(item.feature == nil ? .sentences : .never)
            Button("Rename") { store.rename(item) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text(item.feature == nil ? "The name of the document" : "Letters, digits, \"_\", \".\" and \"-\", without spaces")
        }
    }

    private func isSet<T>(_ path: ReferenceWritableKeyPath<EditorStore, T?>) -> Binding<Bool> {
        Binding(get: { store[keyPath: path] != nil }, set: { if !$0 { store[keyPath: path] = nil } })
    }
}

private struct MessageBanner: View {
    let text: String
    let isError: Bool
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle.fill").accessibilityHidden(true)
            Text(text).font(.callout).accessibilityIdentifier(isError ? "error" : "notice")
            Spacer()
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.leading)
        .padding(.vertical, 8)
        .foregroundStyle(.white)
        .background(isError ? Color(red: 0.55, green: 0.13, blue: 0.13) : Color(red: 0.16, green: 0.27, blue: 0.42))
    }
}

private struct LicencesView: View {
    @Environment(\.dismiss) private var dismiss

    private let text =
        Bundle.main.url(forResource: "THIRD-PARTY", withExtension: "md")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "The licence file is missing."

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(verbatim: text).font(.footnote).textSelection(.enabled).padding()
            }
            .navigationTitle("Licences")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
