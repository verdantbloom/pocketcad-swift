import Foundation
import PocketCADConformance
import PocketCADKernel
import Testing

@testable import PocketCADCore

let packageFolder = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let ownFixtures = packageFolder.appendingPathComponent("Fixtures")
let sharedFixtures = Conformance.sharedFixtures(package: packageFolder)

func parse(_ text: String) throws -> Document { try Document(parsing: Array(text.utf8)) }

/// A document around a list of features, each written as JSON.
func document(_ features: String..., root: String) -> String {
    #"{"format":"pocketcad","version":1,"name":"test","features":["#
        + features.joined(separator: ",") + #"],"root":"\#(root)"}"#
}

func problems(_ text: String) -> [CADError] {
    do {
        _ = try parse(text)
        return []
    } catch {
        return (error as? InvalidDocument)?.problems ?? []
    }
}

func isClose(_ a: Double, _ b: Double, relative: Double = 1e-9) -> Bool {
    abs(a - b) <= relative * max(1, abs(a), abs(b))
}

func isClose(_ a: Vec3, _ b: Vec3, within: Double = 1e-9) -> Bool { (a - b).length <= within }

@Suite struct ConformanceTests {
    @Test func sharedFixturesPass() throws {
        let run = try Conformance(directory: sharedFixtures, kernel: ManifoldKernel())
        for failure in run.failures { Issue.record("\(failure.name): \(failure.failure!)") }
        // Fails if the folder is only partly there.
        #expect(run.results.count >= 37)
        print("shared fixtures: \(run.results.count - run.failures.count) of \(run.results.count) passed")
    }

    @Test func sharedVersion2FixturesPass() throws {
        let folders = Conformance.version2(besides: sharedFixtures)
        for (folder, least) in zip(folders, [89, 34, 91, 34]) {
            let run = try Conformance(directory: folder, kernel: ManifoldKernel())
            for failure in run.failures { Issue.record("\(failure.name): \(failure.failure!)") }
            #expect(run.results.count >= least)
            print("\(folder.lastPathComponent): \(run.results.count - run.failures.count) of \(run.results.count) passed")
        }
    }

    @Test func ownFixturesPass() throws {
        let run = try Conformance(directory: ownFixtures, kernel: ManifoldKernel())
        for failure in run.failures { Issue.record("\(failure.name): \(failure.failure!)") }
        #expect(run.results.count >= 15)
        print("own fixtures: \(run.results.count - run.failures.count) of \(run.results.count) passed")
    }

    /// The runner itself must be able to fail.
    @Test func wrongExpectationsFail() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pocketcad-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func write(_ name: String, _ text: String) throws {
            try Data(text.utf8).write(to: folder.appendingPathComponent(name))
        }
        #expect(try !Conformance(directory: folder, kernel: ManifoldKernel()).passed)
        let box = document(#"{"id":"a","type":"box","x":1,"y":1,"z":1}"#, root: "a")
        for name in ["volume", "bbox", "error", "missing"] { try write("\(name).pcad", box) }
        try write("volume.expected.json", #"{"volume":1.01,"bbox":[[-0.5,-0.5,0],[0.5,0.5,1]]}"#)
        try write("bbox.expected.json", #"{"volume":1,"bbox":[[-0.5,-0.5,0],[0.5,0.51,1]]}"#)
        try write("error.expected.json", #"{"error":"E_INVALID"}"#)
        let run = try Conformance(directory: folder, kernel: ManifoldKernel())
        #expect(run.failures.map(\.name) == ["bbox", "error", "missing", "volume"])
    }
}
