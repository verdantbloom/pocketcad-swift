import Foundation
import Testing

@testable import PocketCADCore

/// Closed, facing outwards, without flat triangles, and with a sensible face for every triangle.
private func check(_ solid: Tessellator.Solid, volume: Double, _ lo: Vec3, _ hi: Vec3) throws {
    let mesh = solid.mesh
    #expect(mesh.isClosed)
    #expect(isClose(mesh.volume, volume), "volume \(mesh.volume), expected \(volume)")
    let bounds = try #require(mesh.bounds)
    #expect(isClose(bounds.min, lo) && isClose(bounds.max, hi), "\(bounds)")
    for t in mesh.triangles {
        let (a, b, c) = mesh.corners(t)
        #expect((b - a).cross(c - a).length > 0)
    }
    #expect(Set(mesh.faces) == Set(0..<UInt32(solid.faces.count)))
}

/// The outward normal of each named face, for solids whose faces are flat.
private func normals(_ solid: Tessellator.Solid) -> [String: Vec3] {
    var out: [String: Vec3] = [:]
    for (t, face) in zip(solid.mesh.triangles, solid.mesh.faces) {
        let (a, b, c) = solid.mesh.corners(t)
        let normal = (b - a).cross(c - a).normalized
        let name = solid.faces[Int(face)]
        if let other = out[name] { #expect(isClose(other, normal)) }
        out[name] = normal
    }
    return out
}

private func polygonArea(_ p: [Vec2]) -> Double {
    p.indices.reduce(0) { sum, i in
        let q = p[(i + 1) % p.count]
        return sum + (p[i].x * q.y - q.x * p[i].y) / 2
    }
}

@Suite struct TessellatorTests {
    @Test func box() throws {
        let solid = Tessellator.box(x: 10, y: 20, z: 30)
        try check(solid, volume: 6000, Vec3(-5, -10, 0), Vec3(5, 10, 30))
        #expect(normals(solid) == [
            "x-": Vec3(-1, 0, 0), "x+": Vec3(1, 0, 0), "y-": Vec3(0, -1, 0), "y+": Vec3(0, 1, 0),
            "z-": Vec3(0, 0, -1), "z+": Vec3(0, 0, 1),
        ])
    }

    @Test(arguments: [3, 4, 7, 64, 1024])
    func cylinder(n: Int) throws {
        let r = 5.0, h = 12.0
        let solid = Tessellator.cylinder(r: r, h: h, segments: n)
        let ring = (0..<n).map { k in Vec2(r * cos(2 * .pi * Double(k) / Double(n)), r * sin(2 * .pi * Double(k) / Double(n))) }
        let x = ring.map(\.x), y = ring.map(\.y)
        try check(
            solid, volume: Double(n) / 2 * r * r * sin(2 * .pi / Double(n)) * h,
            Vec3(x.min()!, y.min()!, 0), Vec3(x.max()!, y.max()!, h))
        #expect(solid.mesh.positions.count == 2 * n)
        for k in 0..<n {
            #expect(isClose(solid.mesh.positions[k], Vec3(ring[k].x, ring[k].y, 0)))
            #expect(isClose(solid.mesh.positions[k + n], Vec3(ring[k].x, ring[k].y, h)))
        }
    }

    @Test(arguments: [3, 4, 5, 7, 32, 257])
    func sphere(n: Int) throws {
        let r = 10.0, m = (n + 1) / 2
        let rings = (0...m).map { j in
            (a: r * sin(.pi * Double(j) / Double(m)), z: r * cos(.pi * Double(j) / Double(m)))
        }
        var sum = 0.0
        for j in 0..<m {
            let (a, z) = rings[j], (b, w) = rings[j + 1]
            sum += (z - w) * (a * a + a * b + b * b)
        }
        let solid = Tessellator.sphere(r: r, segments: n)
        let widest = rings.map(\.a).max()!
        let angles = (0..<n).map { 2 * .pi * Double($0) / Double(n) }
        try check(
            solid, volume: Double(n) / 6 * sin(2 * .pi / Double(n)) * sum,
            Vec3(widest * angles.map { cos($0) }.min()!, widest * angles.map { sin($0) }.min()!, -r),
            Vec3(widest, widest * angles.map { sin($0) }.max()!, r))
        #expect(solid.mesh.positions.count == (m - 1) * n + 2)
        for j in 1..<m {
            for k in 0..<n {
                let expected = Vec3(rings[j].a * cos(angles[k]), rings[j].a * sin(angles[k]), rings[j].z)
                #expect(isClose(solid.mesh.positions[1 + (j - 1) * n + k], expected))
            }
        }
    }

    @Test func extrudeNamesSidesByEdgeInEitherWinding() throws {
        // An L with an extra point in the middle of its first edge.
        let l = [Vec2(0, 0), Vec2(15, 0), Vec2(30, 0), Vec2(30, 10), Vec2(10, 10), Vec2(10, 20), Vec2(0, 20)]
        for points in [l, l.reversed()] {
            let solid = Tessellator.extrude(points: points, h: 5)
            try check(solid, volume: 2000, .zero, Vec3(30, 20, 5))
            let normals = normals(solid)
            let turn = polygonArea(points) > 0 ? 1.0 : -1.0
            for i in points.indices {
                let edge = points[(i + 1) % points.count] - points[i]
                #expect(isClose(normals["side:\(i)"]!, Vec3(edge.y, -edge.x, 0).normalized * turn))
            }
        }
    }

    @Test func rotatesAboutXThenYThenZThenMoves() {
        // The corner (3, 2, 1), by hand. About X by 90: (3, -1, 2). About Y by 90: (2, -1, -3).
        // About Z by 90: (1, 2, -3). Moved: (11, 22, 27).
        let mesh = Mesh(positions: [Vec3(3, 2, 1), Vec3(1, 0, 0), Vec3(0, 1, 0), Vec3(0, 0, 1)])
        func turned(_ x: Double, _ y: Double, _ z: Double, _ move: Vec3 = .zero) -> [Vec3] {
            Tessellator.transform(mesh, translate: move, rotate: Vec3(x, y, z)).positions
        }
        #expect(turned(90, 90, 90, Vec3(10, 20, 30))[0] == Vec3(11, 22, 27))
        // Positive turns are counter-clockwise looking down the axis at the origin.
        #expect(turned(90, 0, 0)[2] == Vec3(0, 0, 1))
        #expect(turned(0, 90, 0)[3] == Vec3(1, 0, 0))
        #expect(turned(0, 0, 90)[1] == Vec3(0, 1, 0))
        #expect(turned(-90, 0, 0)[2] == Vec3(0, 0, -1))
        // 30 degrees about Z then nothing else: (cos 30, sin 30).
        #expect(isClose(turned(0, 0, 30)[1], Vec3(3.0.squareRoot() / 2, 0.5, 0)))
    }

    @Test func anglesAreExactAtRightAngles() {
        for turns in -3...3 {
            let full = Double(turns) * 360
            #expect([0, 90, 180, 270].map { sinDegrees(full + $0) } == [0, 1, 0, -1])
            #expect([0, 90, 180, 270].map { cosDegrees(full + $0) } == [1, 0, -1, 0])
        }
    }
}

@Suite struct PolygonTests {
    @Test(arguments: [
        ([Vec2(0, 0), Vec2(1, 0)], "fewer than 3"),
        ([Vec2(0, 0), Vec2(0, 0), Vec2(1, 0), Vec2(1, 1)], "repeats point 1"),
        ([Vec2(0, 0), Vec2(1, 0), Vec2(1, 1), Vec2(0, 0)], "repeats its first point"),
        ([Vec2(0, 0), Vec2(5, 0), Vec2(10, 0)], "no area"),
        ([Vec2(0, 0), Vec2(10, 0), Vec2(2, 10), Vec2(8, 10)], "crosses"),
        // A spike, a corner touching an edge, and two corners at the same place.
        ([Vec2(0, 0), Vec2(20, 0), Vec2(10, 0), Vec2(10, 10)], "crosses"),
        ([Vec2(0, 0), Vec2(10, 0), Vec2(10, 10), Vec2(5, 0), Vec2(0, 10)], "crosses"),
        ([Vec2(0, 0), Vec2(10, 0), Vec2(5, 5), Vec2(10, 10), Vec2(0, 10), Vec2(5, 5)], "crosses"),
    ])
    func findsProblems(points: [Vec2], expected: String) {
        #expect(Polygon.problem(points)?.contains(expected) == true)
        #expect(Polygon.problem(points.reversed()) != nil)
    }

    @Test func orientationIsExact() {
        // Each of these rounds to the wrong answer with plain doubles.
        let a = Vec2(0.5, 0.5), b = Vec2(12, 12), c = Vec2(24, 24)
        #expect(Polygon.turn(a, b, c) == 0)
        #expect(Polygon.turn(Vec2(0.5.nextUp, 0.5), b, c) == -1)
        #expect(Polygon.turn(Vec2(0.5.nextDown, 0.5), b, c) == 1)
        #expect(Polygon.turn(Vec2(0.5, 0.5.nextUp), b, c) == 1)
        // Too large for the products of doubles.
        #expect(Polygon.turn(Vec2(0, 0), Vec2(1e300, 0), Vec2(1e300, 1e300)) == 1)
        #expect(Polygon.turn(Vec2(0, 0), Vec2(1e300, 1e300), Vec2(-1e300, -1e300)) == 0)
    }

    @Test func triangulatesRandomPolygons() throws {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            // One point per direction around the origin never crosses itself.
            let n = Int.random(in: 3...60, using: &random)
            let points = (0..<n).map { k in
                let angle = 2 * .pi * Double(k) / Double(n), r = Double.random(in: 1...20, using: &random)
                return Vec2(r * cos(angle), r * sin(angle))
            }
            try #require(Polygon.problem(points) == nil)
            #expect(Polygon.isCounterClockwise(points))
            let triangles = Polygon.triangulate(points)
            #expect(triangles.count == n - 2)
            #expect(triangles.allSatisfy { Polygon.turn(points[$0.x], points[$0.y], points[$0.z]) == 1 })
            let solid = Tessellator.extrude(points: points.reversed(), h: 3)
            #expect(solid.mesh.isClosed && isClose(solid.mesh.volume, polygonArea(points) * 3))
        }
    }
}
