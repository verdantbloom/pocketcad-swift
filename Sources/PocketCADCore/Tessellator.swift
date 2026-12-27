/// The solids of the shared format, with exactly the vertices it describes. Each result comes with the
/// names of its faces; `Mesh.faces` indexes them.
enum Tessellator {
    typealias Solid = (mesh: Mesh, faces: [String])

    static func box(x: Double, y: Double, z: Double) -> Solid {
        let a = x / 2, b = y / 2
        let outline = [Vec2(-a, -b), Vec2(a, -b), Vec2(a, b), Vec2(-a, b)]
        // The outline edges are y-, x+, y+, x-.
        return (prism(outline, h: z, cap: fan(4)) { [4, 3, 5, 2][$0] }, ["z-", "z+", "x-", "x+", "y-", "y+"])
    }

    static func cylinder(r: Double, h: Double, segments: Int) -> Solid {
        (prism(ring(r, segments), h: h, cap: fan(segments)) { _ in 2 }, ["bottom", "top", "side"])
    }

    /// `points` must have passed `Polygon.problem`. Side n belongs to the edge from point n to the next.
    static func extrude(points: [Vec2], h: Double) -> Solid {
        let n = points.count
        let names = ["bottom", "top"] + (0..<n).map { "side:\($0)" }
        if Polygon.isCounterClockwise(points) {
            return (prism(points, h: h, cap: Polygon.triangulate(points)) { $0 + 2 }, names)
        }
        let turned = Array(points.reversed())
        return (prism(turned, h: h, cap: Polygon.triangulate(turned)) { (2 * n - 2 - $0) % n + 2 }, names)
    }

    static func sphere(r: Double, segments n: Int) -> Solid {
        let bands = (n + 1) / 2
        var positions = [Vec3(0, 0, r)]
        for j in 1..<bands {
            let polar = 180 * Double(j) / Double(bands)
            let z = r * cosDegrees(polar)
            positions += ring(r * sinDegrees(polar), n).map { Vec3($0.x, $0.y, z) }
        }
        positions.append(Vec3(0, 0, -r))
        let bottom = positions.count - 1

        var triangles: [SIMD3<UInt32>] = []
        triangles.reserveCapacity(2 * n * (bands - 1))
        func add(_ a: Int, _ b: Int, _ c: Int) { triangles.append(SIMD3(UInt32(a), UInt32(b), UInt32(c))) }
        for k in 0..<n {
            let next = (k + 1) % n
            add(0, 1 + k, 1 + next)
            for j in 1..<(bands - 1) {
                let upper = 1 + (j - 1) * n, lower = upper + n
                add(lower + k, lower + next, upper + next)
                add(lower + k, upper + next, upper + k)
            }
            add(bottom, bottom - n + next, bottom - n + k)
        }
        let faces = [UInt32](repeating: 0, count: triangles.count)
        return (Mesh(positions: positions, triangles: triangles, faces: faces), ["surface"])
    }

    /// p' = Rz * Ry * Rx * p + translate, about the fixed world axes.
    static func transform(_ mesh: Mesh, translate: Vec3, rotate: Vec3) -> Mesh {
        let cx = cosDegrees(rotate.x), sx = sinDegrees(rotate.x)
        let cy = cosDegrees(rotate.y), sy = sinDegrees(rotate.y)
        let cz = cosDegrees(rotate.z), sz = sinDegrees(rotate.z)
        var out = mesh
        for i in out.positions.indices {
            let p = mesh.positions[i]
            let a = Vec3(p.x, cx * p.y - sx * p.z, sx * p.y + cx * p.z)
            let b = Vec3(cy * a.x + sy * a.z, a.y, cy * a.z - sy * a.x)
            out.positions[i] = Vec3(cz * b.x - sz * b.y, sz * b.x + cz * b.y, b.z) + translate
        }
        return out
    }

    private static func ring(_ r: Double, _ n: Int) -> [Vec2] {
        (0..<n).map { k in
            let angle = 360 * Double(k) / Double(n)
            return Vec2(r * cosDegrees(angle), r * sinDegrees(angle))
        }
    }

    private static func fan(_ n: Int) -> [SIMD3<Int>] { (1..<(n - 1)).map { SIMD3(0, $0, $0 + 1) } }

    /// Extrudes a counter-clockwise outline from z = 0 to z = h. `cap` triangulates the outline. Face 0 is
    /// the bottom, face 1 the top, and `side` gives the face for each outline edge.
    private static func prism(_ outline: [Vec2], h: Double, cap: [SIMD3<Int>], side: (Int) -> Int) -> Mesh {
        let n = outline.count
        var mesh = Mesh(positions: outline.map { Vec3($0.x, $0.y, 0) } + outline.map { Vec3($0.x, $0.y, h) })
        func add(_ a: Int, _ b: Int, _ c: Int, _ face: Int) {
            mesh.triangles.append(SIMD3(UInt32(a), UInt32(b), UInt32(c)))
            mesh.faces.append(UInt32(face))
        }
        for t in cap {
            add(t.z, t.y, t.x, 0)
            add(t.x + n, t.y + n, t.z + n, 1)
        }
        for i in 0..<n {
            let j = (i + 1) % n
            add(i, j, j + n, side(i))
            add(i, j + n, i + n, side(i))
        }
        return mesh
    }
}
