import Foundation
import PocketCADConformance
import PocketCADCore
import PocketCADKernel

/// Exit codes: 0 success, 1 the document or a fixture failed, 2 wrong use.
@main
enum Tool {
    static let usage = """
        usage: pocketcad validate <file.pcad>
               pocketcad eval <file.pcad>
               pocketcad export <file.pcad> --stl <out.stl>
               pocketcad conformance [folder]

        """

    static func main() {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            switch (arguments.first, arguments.count) {
            case ("validate", 2):
                let document = try read(arguments[1])
                print("valid: \(document.features.count) features, root \"\(document.root)\"")
            case ("eval", 2):
                print(summary(try evaluate(arguments[1])).formatted())
            case ("export", 4) where arguments[2] == "--stl":
                let bytes = STL.binary(try evaluate(arguments[1]).mesh)
                try Data(bytes).write(to: URL(fileURLWithPath: arguments[3]), options: .atomic)
                print("wrote \(bytes.count) bytes")
            case ("conformance", 1), ("conformance", 2):
                try conformance(arguments.count == 2 ? URL(fileURLWithPath: arguments[1]) : nil)
            default:
                fail(usage, code: 2)
            }
        } catch let error as InvalidDocument {
            fail("\(error)\n", code: 1)
        } catch let error as CADError {
            fail("\(error)\n", code: 1)
        } catch {
            fail("\(error.localizedDescription)\n", code: 1)
        }
    }

    private static func fail(_ message: String, code: Int32) -> Never {
        FileHandle.standardError.write(Data(message.utf8))
        exit(code)
    }

    private static func read(_ path: String) throws -> Document {
        try Document(parsing: Array(try Data(contentsOf: URL(fileURLWithPath: path))))
    }

    private static func evaluate(_ path: String) throws -> EvaluatedModel {
        try read(path).evaluate(with: ManifoldKernel())
    }

    private static func summary(_ model: EvaluatedModel) -> JSON {
        func list(_ v: Vec3) -> JSON { .array([JSON(v.x), JSON(v.y), JSON(v.z)]) }
        var out = JSONObject()
        out.append("volume", JSON(model.volume))
        out.append("bbox", .array([list(model.bounds.min), list(model.bounds.max)]))
        out.append("triangles", JSON(Double(model.mesh.triangles.count)))
        out.append("closed", .bool(model.mesh.isClosed))
        return .object(out)
    }

    /// Without a folder: all shared fixtures if they are there, otherwise this repository's own.
    private static func conformance(_ folder: URL?) throws {
        let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let shared = Conformance.sharedFixtures(package: here)
        let own = here.appendingPathComponent("Fixtures")
        let isShared = FileManager.default.fileExists(atPath: shared.path)
        let folders = folder.map { [$0] } ?? (isShared ? [shared] + Conformance.version2(besides: shared) : [own])
        // Every folder reports before the exit code says whether all passed.
        if try !folders.map(conformance(in:)).allSatisfy({ $0 }) { exit(1) }
    }

    private static func conformance(in folder: URL) throws -> Bool {
        let run = try Conformance(directory: folder, kernel: ManifoldKernel())
        for result in run.results {
            let time = String(format: "%7.1f ms", result.seconds * 1000)
            let reason = result.failure.map { ": \($0)" } ?? ""
            print("\(result.failure == nil ? "pass" : "FAIL") \(time)  \(result.name)\(reason)")
        }
        print("\(run.results.count - run.failures.count) of \(run.results.count) passed in \(folder.lastPathComponent)")
        return run.passed
    }
}
