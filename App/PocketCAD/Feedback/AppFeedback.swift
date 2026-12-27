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

extension ModelStore {
    /// Counts and the error on screen, but nothing from the document itself.
    var feedbackState: [String: FeedbackReport.Fact] {
        var state: [String: FeedbackReport.Fact] = [:]
        if let model {
            state["features"] = .count(model.featureCount)
            state["triangles"] = .count(model.solid.mesh.triangles.count)
        }
        if let error { state["error"] = .text(FeedbackReport.withoutNames(error)) }
        return state
    }
}
