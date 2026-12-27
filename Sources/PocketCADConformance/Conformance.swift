import Foundation
import PocketCADCore

/// Runs conformance fixtures: `<name>.pcad` against `<name>.expected.json`, and the same in the `invalid`
/// folder. Any other `<name>.json` is a case for the sketch solver or for cutting a corner of a sketch. Used by the command line tool, the tests, and the tests in the iOS Simulator.
public struct Conformance: Sendable {
    public struct Result: Sendable {
        public let name: String
        /// Nil when the fixture passed.
        public let failure: String?
        public let seconds: Double
    }

    public let results: [Result]

    public var failures: [Result] { results.filter { $0.failure != nil } }
    /// An empty folder is a mistake, not a pass.
    public var passed: Bool { !results.isEmpty && failures.isEmpty }

    public init(directory: URL, kernel: some Kernel) throws {
        var names: Set<String> = []
        for folder in ["", "invalid/", "refused/"] {
            let url = directory.appendingPathComponent(folder)
            if !folder.isEmpty && !FileManager.default.fileExists(atPath: url.path) { continue }
            for file in try FileManager.default.contentsOfDirectory(atPath: url.path) {
                // Either half counts, so a fixture with a missing half fails instead of vanishing.
                if let ending = [".pcad", ".expected.json"].first(where: file.hasSuffix) {
                    names.insert(folder + file.dropLast(ending.count))
                } else if file.hasSuffix(".json") {
                    names.insert(folder + file)
                }
            }
        }
        results = names.sorted().map { name in
            var failure: String?
            let time = ContinuousClock().measure {
                do {
                    failure =
                        name.hasSuffix(".json")
                        ? try Conformance.checkSketch(directory.appendingPathComponent(name))
                        : try Conformance.check(name, in: directory, kernel)
                } catch {
                    failure = "\(error)"
                }
            }
            return Result(name: name, failure: failure, seconds: time / .seconds(1))
        }
    }

    private static func check(_ name: String, in directory: URL, _ kernel: some Kernel) throws -> String? {
        func bytes(_ ending: String) throws -> [UInt8] {
            Array(try Data(contentsOf: directory.appendingPathComponent(name + ending)))
        }
        let document = try bytes(".pcad")
        guard case .object(let expected) = try JSON(parsing: try bytes(".expected.json")) else {
            return "the expected file is not an object"
        }

        let model: EvaluatedModel
        do {
            model = try Document(parsing: document).evaluate(with: kernel)
        } catch {
            let code = (error as? InvalidDocument)?.problems.first?.code ?? (error as? CADError)?.code
            guard let code else { throw error }
            let wanted = expected["error"]?.string
            return wanted == code.rawValue ? nil : "expected \(wanted ?? "a solid"), got \(error)"
        }
        if let wanted = expected["error"]?.string { return "expected \(wanted), got a solid" }
        guard let volume = expected["volume"]?.double, let lo = corner(expected, 0), let hi = corner(expected, 1)
        else { return "the expected file has no usable volume and bbox" }

        if !model.mesh.isClosed { return "the mesh is not closed" }
        if !(model.volume > 0) { return "the volume is not positive: \(model.volume)" }
        if !(abs(model.volume - volume) <= 1e-3 * abs(volume)) {
            return "volume \(model.volume), expected \(volume)"
        }
        // Only version 2 fixtures say how large the surface is.
        if let area = expected["area"]?.double, !(abs(model.mesh.area - area) <= 1e-3 * area) {
            return "surface \(model.mesh.area), expected \(area)"
        }
        let bounds = model.bounds
        let tolerance = 1e-3 * (hi - lo).length
        for i in 0..<3 {
            let good = abs(bounds.min[i] - lo[i]) <= tolerance && abs(bounds.max[i] - hi[i]) <= tolerance
            if !good { return "bounding box \(bounds.min) to \(bounds.max), expected \(lo) to \(hi)" }
        }
        return nil
    }

    private static func corner(_ expected: JSONObject, _ index: Int) -> Vec3? {
        guard case .array(let corners)? = expected["bbox"], corners.count == 2,
            case .array(let c) = corners[index], c.count == 3,
            let x = c[0].double, let y = c[1].double, let z = c[2].double
        else { return nil }
        return Vec3(x, y, z)
    }

    /// The folders for version 2, next to that with the version 1 documents: sketches, solver cases, rounded and bevelled
    /// solids, and sketch corners.
    public static func version2(besides fixtures: URL) -> [URL] {
        ["cad-v2", "cad-v2-solve", "cad-v2-rims", "cad-v2-corners"].map { fixtures.deletingLastPathComponent().appendingPathComponent($0) }
    }

    /// `POCKETCAD_FIXTURES` if it is set, else the fixtures of the pocketcad repository around `package`.
    public static func sharedFixtures(package: URL) -> URL {
        if let path = ProcessInfo.processInfo.environment["POCKETCAD_FIXTURES"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return package.deletingLastPathComponent().appendingPathComponent("fixtures/cad")
    }
}
