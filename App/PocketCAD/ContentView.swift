import Feedback
import PocketCADCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    let store: ModelStore

    @State private var isPickingFile = false
    @State private var isShowingLicences = false
    @State private var fitRequests = 0
    @State private var feedback = FeedbackForm()

    var body: some View {
        NavigationStack {
            Viewport(model: store.model, isStale: store.error != nil, fitRequests: fitRequests)
                .ignoresSafeArea(edges: .horizontal)
                .overlay { if store.isLoading { ProgressView().controlSize(.large) } }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        if let error = store.error {
                            ErrorBanner(
                                message: feedback.isTakingPicture ? FeedbackReport.withoutNames(error) : error,
                                dismiss: store.dismissError)
                        }
                        if let model = store.model { InfoPanel(solid: model.solid) }
                    }
                }
                .navigationTitle(feedback.isTakingPicture ? "pocketcad" : store.model?.title ?? "pocketcad")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbar { toolbar }
        }
        .fileImporter(isPresented: $isPickingFile, allowedContentTypes: [.pocketcad, .json]) { result in
            switch result {
            case .success(let url): store.open(url)
            case .failure(let error): store.report(error)
            }
        }
        .sheet(isPresented: $isShowingLicences) { LicencesView() }
        .feedback(feedback)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu("Open", systemImage: "folder") {
                Button("Open file…", systemImage: "doc") { isPickingFile = true }
                Section("Samples") {
                    ForEach(store.samples) { sample in
                        Button(sample.title) { store.open(sample.url) }
                    }
                }
                Button("Send feedback", systemImage: "bubble.left") { feedback.open(state: store.feedbackState) }
                Button("Licences", systemImage: "info.circle") { isShowingLicences = true }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Show all", systemImage: "arrow.up.left.and.arrow.down.right") { fitRequests += 1 }
                .disabled(store.model == nil)
            // Not while an error is shown: the part on screen is then not the file that was opened.
            if let model = store.model, store.error == nil {
                let file = STLFile(name: model.fileName, mesh: model.solid.mesh)
                ShareLink(item: file, preview: SharePreview(model.fileName + ".stl")) {
                    Label("Export STL", systemImage: "square.and.arrow.up")
                }
            }
        }
    }
}

extension UTType {
    /// Declared in Info.plist.
    static let pocketcad = UTType(exportedAs: "bar.verdantbloom.pocketcad")
}

private struct ErrorBanner: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
            Text(message).accessibilityIdentifier("error")
            Spacer()
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.leading)
        .padding(.vertical, 8)
        .foregroundStyle(.white)
        .background(Color(red: 0.55, green: 0.13, blue: 0.13))
    }
}

private struct InfoPanel: View {
    let solid: EvaluatedModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            row("Volume", "\(number(solid.volume)) mm³").accessibilityIdentifier("volume")
            let size = solid.bounds.size
            row("Size", "\(number(size.x)) × \(number(size.y)) × \(number(size.z)) mm")
            row("Triangles", solid.mesh.triangles.count.formatted())
        }
        .font(.callout.monospacedDigit())
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
        .accessibilityElement(children: .combine)
    }

    private func number(_ value: Double) -> String {
        value.formatted(abs(value) < 100 ? .number.precision(.significantDigits(1...4)) : .number.precision(.fractionLength(0...1)))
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
