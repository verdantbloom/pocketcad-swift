import Feedback
import Foundation

/// What the feedback form needs to know about this app. The other files in this folder are the same in every app.
enum AppFeedback {
    static let app = FeedbackApp(id: "pocketcad-swift", origin: "https://cad.verdantbloom.bar", endpoint: testEndpoint)

    /// Reports of tests wait in a folder of their own, so that a later start can never send them to the real service.
    static let sender = FeedbackSender(
        app: app,
        folder: URL.applicationSupportDirectory.appendingPathComponent(testEndpoint == nil ? "Feedback" : "Feedback-test"))

    /// Debug builds started with `-feedbackPort 8080` send to that port of this machine instead.
    private static var testEndpoint: URL? {
        #if DEBUG
            let port = UserDefaults.standard.integer(forKey: "feedbackPort")
            return port == 0 ? nil : URL(string: "http://localhost:\(port)/api/feedback")
        #else
            return nil
        #endif
    }
}

extension EditorStore {
    /// Counts and the errors on screen, but nothing from the document itself.
    var feedbackState: [String: FeedbackReport.Fact] {
        var state: [String: FeedbackReport.Fact] = ["features": .count(editor.document.features.count)]
        if let solid = editor.solid { state["triangles"] = .count(solid.mesh.triangles.count) }
        let errors = [message.flatMap { $0.isError ? $0.text : nil }, editor.refused?.message, editor.buildError?.message]
        // One by one, so that the quotes of one cannot be taken for those of another.
        let texts = errors.compactMap { $0 }.map(FeedbackReport.withoutNames)
        if !texts.isEmpty { state["error"] = .text(texts.joined(separator: "\n")) }
        return state
    }
}
