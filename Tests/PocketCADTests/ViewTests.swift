import Foundation
import PocketCADKernel
import Testing

@testable import PocketCADCore

private let view = Vec2(1000, 2000)

/// Where a world point lands: x and y in view units with y down, and depth from 0 (near) to 1 (far).
private func project(_ camera: OrbitCamera, _ p: Vec3) -> Vec3 {
    let origin = Vec3(1, 2, 3)
    let m = camera.clipMatrix(origin: origin, depth: 1000, viewSize: view)
    let q = p - origin
    let clip = m[0] * Float(q.x) + m[1] * Float(q.y) + m[2] * Float(q.z) + m[3]
    return Vec3((Double(clip.x) + 1) / 2 * view.x, (1 - Double(clip.y)) / 2 * view.y, Double(clip.z))
}

@Suite struct OrbitCameraTests {
    @Test func looksFromTheFrontWithZUp() {
        var camera = OrbitCamera()
        camera.yaw = -90
        camera.pitch = 0
        camera.halfHeight = 100
        #expect(isClose(project(camera, .zero), Vec3(500, 1000, 0.5), within: 0.01))
        #expect(isClose(project(camera, Vec3(10, 0, 0)), Vec3(600, 1000, 0.5), within: 0.01))
        #expect(isClose(project(camera, Vec3(0, 0, 10)), Vec3(500, 900, 0.5), within: 0.01))
        // Nearer things have a smaller depth: 10 of the 2000 mm range.
        #expect(isClose(project(camera, Vec3(0, -10, 0)), Vec3(500, 1000, 0.495), within: 0.01))
        #expect(project(camera, Vec3(0, -10, 0)).z < 0.496)
    }

    @Test func panFollowsTheFingers() {
        var camera = OrbitCamera()
        let before = project(camera, .zero)
        camera.pan(by: Vec2(30, -50), viewSize: view)
        let after = project(camera, .zero)
        #expect(abs(after.x - before.x - 30) < 0.01 && abs(after.y - before.y + 50) < 0.01)
    }

    @Test func zoomKeepsThePointUnderTheFingers() {
        var camera = OrbitCamera()
        let p = Vec3(12, 0, 20), at = project(camera, p)
        camera.zoom(by: 3, at: Vec2(at.x, at.y), viewSize: view)
        let after = project(camera, p)
        #expect(abs(after.x - at.x) < 0.01 && abs(after.y - at.y) < 0.01)
        #expect(isClose(camera.halfHeight, 50.0 / 3))
        camera.zoom(by: 0, at: .zero, viewSize: view)
        camera.zoom(by: .nan, at: .zero, viewSize: view)
        #expect(isClose(camera.halfHeight, 50.0 / 3))
    }

    @Test func orbitTurnsWithTheFingerAndStopsAtThePoles() {
        var camera = OrbitCamera()
        camera.yaw = -90
        camera.pitch = 0
        // The near side of the solid follows a finger moving right.
        let near = Vec3(0, -10, 0)
        let before = project(camera, near).x
        camera.orbit(by: Vec2(50, 0), viewSize: view)
        #expect(project(camera, near).x > before)
        #expect(camera.right.z == 0)
        camera.orbit(by: Vec2(0, 1e6), viewSize: view)
        #expect(camera.pitch == 90)
        camera.orbit(by: Vec2(0, -1e7), viewSize: view)
        #expect(camera.pitch == -90)
    }

    @Test func twoFingersKeepWhatIsUnderThem() {
        var camera = OrbitCamera()
        // Two points in the plane of the screen stay under the fingers that hold them, without a twist.
        let p = camera.right * 10, q = camera.right * -10 + camera.up * 8
        func screen(_ v: Vec3) -> Vec2 { Vec2(project(camera, v).x, project(camera, v).y) }
        let old = [screen(p), screen(q)]
        let middle = Vec2(300, 700)
        let new = old.map { middle + ($0 - (old[0] + old[1]) / 2) * 2.5 }
        camera.drag(from: old, to: new, viewSize: view)
        for (point, finger) in zip([p, q], new) {
            #expect(abs(screen(point).x - finger.x) < 0.01 && abs(screen(point).y - finger.y) < 0.01)
        }
        // A changed number of fingers does nothing, so the view never jumps.
        let still = camera
        camera.drag(from: [old[0]], to: new, viewSize: view)
        #expect(camera == still)
        camera.drag(from: [Vec2(0, 0)], to: [Vec2(10, 0)], viewSize: view)
        #expect(camera.yaw != still.yaw && camera.target == still.target)
    }

    @Test func fitShowsEveryCornerFromAnyDirection() {
        let bounds = Bounds(min: Vec3(10, 20, 30), max: Vec3(110, 40, 35))
        for size in [view, Vec2(2000, 1000)] {
            for yaw in stride(from: 0.0, to: 360, by: 30) {
                var camera = OrbitCamera()
                camera.yaw = yaw
                camera.fit(bounds, viewSize: size)
                let m = camera.clipMatrix(origin: .zero, depth: 1000, viewSize: size)
                for corner in 0..<8 {
                    let x: Float = corner & 1 == 0 ? 10 : 110
                    let y: Float = corner & 2 == 0 ? 20 : 40
                    let z: Float = corner & 4 == 0 ? 30 : 35
                    let clip = m[0] * x + m[1] * y + m[2] * z + m[3]
                    #expect(abs(clip.x) < 1 && abs(clip.y) < 1)
                }
            }
        }
    }
}

@Suite struct RenderBuffersTests {
    private func buffers(_ kind: Feature.Kind) throws -> RenderBuffers {
        RenderBuffers(
            try Document(name: nil, features: [Feature(id: "a", kind: kind)], root: "a").evaluate(with: ManifoldKernel()))
    }

    @Test func boxHasTwelveEdgesAndFlatFaces() throws {
        let b = try buffers(.box(x: 1, y: 2, z: 3))
        #expect(b.edges.count == 12 * 6)
        #expect(b.indices.count == 36)
        // Four corners on each of six faces.
        #expect(b.vertices.count == 24 * 6)
        for i in stride(from: 3, to: b.vertices.count, by: 6) {
            #expect(b.vertices[i..<(i + 3)].map { abs($0) }.sorted() == [0, 0, 1])
        }
    }

    @Test func cylinderShowsItsRingsAndASmoothSide() throws {
        let b = try buffers(.cylinder(r: 5, h: 10, segments: 32))
        #expect(b.edges.count == 64 * 6)
        for i in stride(from: 0, to: b.vertices.count, by: 6) where b.vertices[i + 5] == 0 {
            // On the side, the normal points straight away from the axis.
            #expect(abs(b.vertices[i] / 5 - b.vertices[i + 3]) < 1e-5)
            #expect(abs(b.vertices[i + 1] / 5 - b.vertices[i + 4]) < 1e-5)
        }
        // With 6 segments the side has creases: 6 more edges.
        #expect(try buffers(.cylinder(r: 5, h: 10, segments: 6)).edges.count == 18 * 6)
    }

    @Test func sphereIsSmooth() throws {
        let b = try buffers(.sphere(r: 10, segments: 32))
        #expect(b.edges.isEmpty)
        #expect(b.vertices.count == (15 * 32 + 2) * 6)
    }

    @Test func aHoleGetsEdgesAndTheTrianglesStay() throws {
        let bytes = Array(try Data(contentsOf: sharedFixtures.appendingPathComponent("subtract-hole.pcad")))
        let model = try Document(parsing: bytes).evaluate(with: ManifoldKernel())
        let b = RenderBuffers(model)
        #expect(b.edges.count == (12 + 64) * 6)
        #expect(b.indices.count == model.mesh.triangles.count * 3)
        #expect(b.indices.allSatisfy { Int($0) < b.vertices.count / 6 })
        #expect(b.vertices.allSatisfy(\.isFinite) && b.grid.allSatisfy(\.isFinite))
        // Everything drawn is inside the range the renderer uses for depth.
        for list in [(b.vertices, 6), (b.edges, 3), (b.grid, 6)] {
            for i in stride(from: 0, to: list.0.count, by: list.1) {
                let p = Vec3(Double(list.0[i]), Double(list.0[i + 1]), Double(list.0[i + 2]))
                #expect(p.length <= b.reach)
            }
        }
    }
}
