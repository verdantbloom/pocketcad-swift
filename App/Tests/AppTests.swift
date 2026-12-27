import PocketCADCore
import PocketCADKernel
import XCTest

@testable import PocketCAD

/// Runs inside the app. The core has its own tests in the package.
@MainActor
final class AppTests: XCTestCase {
    private func solid(_ sample: String) throws -> EvaluatedModel {
        let url = try XCTUnwrap(Bundle.main.url(forResource: sample, withExtension: "pcad", subdirectory: "Samples"))
        return try Document(parsing: Array(try Data(contentsOf: url))).evaluate(with: ManifoldKernel())
    }

    /// Draws an image and returns its pixels as blue, green, red, alpha.
    private func render(_ solid: EvaluatedModel?, dimmed: Bool = false, size: Int = 400) throws -> [SIMD4<UInt8>] {
        let renderer = try Renderer()
        try renderer.load(solid.map(RenderBuffers.init))
        var camera = OrbitCamera()
        let view = Vec2(Double(size), Double(size))
        if let solid { camera.fit(solid.bounds, viewSize: view) }
        let image = try XCTUnwrap(renderer.image(camera: camera, dimmed: dimmed, size: view, scale: 1))
        XCTAssertEqual(image.bytesPerRow, size * 4)
        let bytes = try XCTUnwrap(image.dataProvider?.data)
        var pixels = [SIMD4<UInt8>](repeating: .zero, count: size * size)
        _ = pixels.withUnsafeMutableBytes { (bytes as Data).copyBytes(to: $0) }
        return pixels
    }

    /// The colour of the solid: much more red than blue, and green in between.
    private func isSolid(_ p: SIMD4<UInt8>) -> Bool { Int(p.z) > Int(p.x) * 2 && p.y > p.x && p.z > 60 && p.z > p.y }

    func testDrawsTheSolidWithItsHole() throws {
        XCTAssertFalse(try render(nil).contains(where: isSolid))
        let pixels = try render(try solid("2-bearing-plate"))
        let share = Double(pixels.filter(isSolid).count) / Double(pixels.count)
        XCTAssertGreaterThan(share, 0.15)
        XCTAssertLessThan(share, 0.6)
        // Top, front and side faces catch the light differently.
        XCTAssertGreaterThan(Set(pixels.filter(isSolid).map { $0.z / 16 }).count, 3)
        XCTAssertFalse(try render(try solid("2-bearing-plate"), dimmed: true).contains(where: isSolid))
    }

    func testASolidWithoutEdgesDraws() throws {
        let ball = Document(name: nil, features: [Feature(id: "a", kind: .sphere(r: 5, segments: 64))], root: "a")
        XCTAssertTrue(try render(try ball.evaluate(with: ManifoldKernel())).contains(where: isSolid))
    }

    func testWritesTheSTLFile() throws {
        let solid = try solid("1-wall-bracket")
        let url = try STLFile(name: "Wall bracket", mesh: solid.mesh).write()
        XCTAssertEqual(url.lastPathComponent, "Wall bracket.stl")
        XCTAssertEqual(try Data(contentsOf: url).count, 84 + 50 * solid.mesh.triangles.count)
        STLFile.cleanUp()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testTheLicencesAreInTheApp() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "THIRD-PARTY", withExtension: "md"))
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).contains("Manifold"))
    }

    func testThePrivacyManifestIsInTheApp() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let manifest = try PropertyListSerialization.propertyList(from: try Data(contentsOf: url), format: nil)
        let entries = try XCTUnwrap(manifest as? [String: Any])
        XCTAssertEqual(entries["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((entries["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 2)
    }
}
