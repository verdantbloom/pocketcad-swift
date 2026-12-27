/// An indexed triangle mesh. Triangles wind counter-clockwise seen from outside.
public struct Mesh: Equatable, Sendable {
    public var positions: [Vec3]
    public var triangles: [SIMD3<UInt32>]
    /// For each triangle, an index into the face names of the evaluated model.
    public var faces: [UInt32]

    public init(positions: [Vec3] = [], triangles: [SIMD3<UInt32>] = [], faces: [UInt32] = []) {
        precondition(triangles.count == faces.count, "every triangle needs a face")
        self.positions = positions
        self.triangles = triangles
        self.faces = faces
    }

    public var isEmpty: Bool { triangles.isEmpty }
    public var isFinite: Bool { positions.allSatisfy(\.isFinite) }

    func corners(_ t: SIMD3<UInt32>) -> (Vec3, Vec3, Vec3) {
        (positions[Int(t.x)], positions[Int(t.y)], positions[Int(t.z)])
    }

    /// Nil for an empty mesh. Vertices that no triangle uses do not count.
    public var bounds: Bounds? {
        guard let first = triangles.first else { return nil }
        var lo = positions[Int(first.x)]
        var hi = lo
        for t in triangles {
            for i in 0..<3 {
                let p = positions[Int(t[i])]
                lo = Vec3(min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z))
                hi = Vec3(max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z))
            }
        }
        return Bounds(min: lo, max: hi)
    }

    /// Signed volume, positive when the triangles face outwards.
    public var volume: Double {
        // Measured from the middle of the solid, which keeps precision when it is far from the origin.
        guard let middle = bounds?.center else { return 0 }
        var sum = 0.0
        for t in triangles {
            let (a, b, c) = corners(t)
            sum += (a - middle).dot((b - middle).cross(c - middle))
        }
        return sum / 6
    }

    /// In square millimetres.
    public var area: Double {
        triangles.reduce(0) { sum, t in
            let (a, b, c) = corners(t)
            return sum + (b - a).cross(c - a).length / 2
        }
    }

    /// True when every directed edge appears once and its opposite appears once.
    public var isClosed: Bool {
        var edges: [UInt64] = []
        edges.reserveCapacity(triangles.count * 3)
        for t in triangles {
            for i in 0..<3 {
                let a = t[i], b = t[(i + 1) % 3]
                if a == b || Int(a) >= positions.count { return false }
                edges.append(UInt64(a) << 32 | UInt64(b))
            }
        }
        edges.sort()
        for i in edges.indices.dropFirst() where edges[i] == edges[i - 1] { return false }
        // Without repeats, all edges are matched exactly when reversing them gives the same set.
        return edges.map { $0 << 32 | $0 >> 32 }.sorted() == edges
    }
}
