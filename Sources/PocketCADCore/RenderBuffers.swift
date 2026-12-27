/// What the renderer uploads for one solid, so that the renderer needs no geometry code.
public struct RenderBuffers: Sendable {
    /// Six floats per vertex: position relative to `origin`, then normal.
    public private(set) var vertices: [Float] = []
    public private(set) var indices: [UInt32] = []
    /// Three floats per end, two ends per line: the edges to draw on the solid.
    public private(set) var edges: [Float] = []
    /// Six floats per end, two ends per line: position relative to `origin`, then colour.
    public private(set) var grid: [Float] = []
    /// The middle of the solid. Positions near it keep their precision as 32-bit floats.
    public let origin: Vec3
    /// Everything lies within this distance of `origin`.
    public let reach: Double

    /// Triangles of one face that meet at less than this angle look like one smooth surface.
    private static let creaseCosine = cosDegrees(40)

    public init(_ model: EvaluatedModel) {
        origin = model.bounds.center
        let size = model.bounds.diagonal
        let ground = GroundGrid(size: size)
        reach = origin.length + size + ground.half * 2
        let normals = model.mesh.triangles.map { t in
            let (a, b, c) = model.mesh.corners(t)
            return (b - a).cross(c - a).normalized
        }
        addSurface(model.mesh, normals)
        addEdges(model.mesh, normals)
        for line in ground.lines {
            for end in [line.from, line.to] {
                RenderBuffers.append(end - origin, to: &grid)
                grid += [line.color.x, line.color.y, line.color.z]
            }
        }
    }

    private static func append(_ v: Vec3, to list: inout [Float]) {
        list.append(Float(v.x))
        list.append(Float(v.y))
        list.append(Float(v.z))
    }

    private mutating func addSurface(_ mesh: Mesh, _ normals: [Vec3]) {
        // The corners (three per triangle) around each vertex, in one list with an offset per vertex.
        var start = [Int](repeating: 0, count: mesh.positions.count + 1)
        for t in mesh.triangles { for i in 0..<3 { start[Int(t[i]) + 1] += 1 } }
        for v in mesh.positions.indices { start[v + 1] += start[v] }
        var filled = start
        var corners = [Int](repeating: 0, count: mesh.triangles.count * 3)
        for (n, t) in mesh.triangles.enumerated() {
            for i in 0..<3 {
                corners[filled[Int(t[i])]] = n * 3 + i
                filled[Int(t[i])] += 1
            }
        }

        indices = [UInt32](repeating: 0, count: corners.count)
        for v in mesh.positions.indices {
            let around = corners[start[v]..<start[v + 1]]
            let p = mesh.positions[v]
            // Weighting by the angle at the vertex makes the result independent of how faces are split.
            let weighted = around.map { corner in
                let t = mesh.triangles[corner / 3]
                let a = (mesh.positions[Int(t[(corner + 1) % 3])] - p).normalized
                let b = (mesh.positions[Int(t[(corner + 2) % 3])] - p).normalized
                return normals[corner / 3] * arcCosine(a.dot(b))
            }
            var made: [(normal: Vec3, index: UInt32)] = []
            for corner in around {
                let own = normals[corner / 3], face = mesh.faces[corner / 3]
                var sum = Vec3.zero
                for (other, normal) in zip(around, weighted)
                where mesh.faces[other / 3] == face && normals[other / 3].dot(own) > RenderBuffers.creaseCosine {
                    sum += normal
                }
                let normal = sum.normalized
                if let same = made.first(where: { $0.normal == normal }) {
                    indices[corner] = same.index
                    continue
                }
                let index = UInt32(vertices.count / 6)
                made.append((normal, index))
                indices[corner] = index
                RenderBuffers.append(p - origin, to: &vertices)
                RenderBuffers.append(normal, to: &vertices)
            }
        }
    }

    /// An edge is drawn where two faces meet, and where one face has a crease.
    private mutating func addEdges(_ mesh: Mesh, _ normals: [Vec3]) {
        var sides: [(edge: UInt64, triangle: Int)] = []
        sides.reserveCapacity(mesh.triangles.count * 3)
        for (n, t) in mesh.triangles.enumerated() {
            for i in 0..<3 {
                let a = t[i], b = t[(i + 1) % 3]
                sides.append((UInt64(min(a, b)) << 32 | UInt64(max(a, b)), n))
            }
        }
        sides.sort { $0.edge < $1.edge }
        // The mesh is closed, so the two sides of every edge are now next to each other.
        for i in stride(from: 0, to: sides.count - 1, by: 2) {
            let m = sides[i].triangle, n = sides[i + 1].triangle
            // A triangle without area has no direction, so it says nothing about creases.
            if normals[m] == .zero || normals[n] == .zero { continue }
            if mesh.faces[m] == mesh.faces[n] && normals[m].dot(normals[n]) > RenderBuffers.creaseCosine { continue }
            RenderBuffers.append(mesh.positions[Int(sides[i].edge >> 32)] - origin, to: &edges)
            RenderBuffers.append(mesh.positions[Int(sides[i].edge & 0xFFFF_FFFF)] - origin, to: &edges)
        }
    }
}

/// The ground at z = 0 and the X, Y and Z axes, with a spacing that suits the size of the solid.
private struct GroundGrid {
    let half: Double
    var lines: [(from: Vec3, to: Vec3, color: SIMD3<Float>)] = []

    init(size: Double) {
        let step = powerOfTen(below: size / 4)
        let cells = size / step > 15 ? 30 : 10
        half = Double(cells) * step
        let minor = SIMD3<Float>(0.24, 0.26, 0.29), major = SIMD3<Float>(0.40, 0.42, 0.46)
        for i in -cells...cells where i != 0 {
            let at = Double(i) * step
            let color = i % 10 == 0 ? major : minor
            lines.append((Vec3(at, -half, 0), Vec3(at, half, 0), color))
            lines.append((Vec3(-half, at, 0), Vec3(half, at, 0), color))
        }
        lines.append((Vec3(-half, 0, 0), .zero, major))
        lines.append((Vec3(0, -half, 0), .zero, major))
        lines.append((.zero, Vec3(half, 0, 0), SIMD3(0.90, 0.30, 0.30)))
        lines.append((.zero, Vec3(0, half, 0), SIMD3(0.35, 0.75, 0.35)))
        lines.append((.zero, Vec3(0, 0, half), SIMD3(0.35, 0.55, 0.95)))
    }
}
