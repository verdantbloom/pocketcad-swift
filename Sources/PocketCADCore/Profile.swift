/// The closed outlines that a sketch makes, by the rules of the format. Everything works on the straight pieces of
/// the curves, never on the true curves.
public struct Profile: Equatable, Sendable {
    public struct Loop: Equatable, Sendable {
        public var vertices: [Vec2]
        /// For each vertex, the curve that the edge to the next vertex belongs to.
        public var curves: [String]
        /// How many other loops are around this one. Even is solid, odd is a hole.
        public fileprivate(set) var depth = 0

        /// The same loop walked the other way.
        fileprivate var reversed: Loop {
            // Edge n now runs from vertex n to vertex n - 1 of before.
            let turned = Array(curves.reversed())
            return Loop(vertices: vertices.reversed(), curves: Array(turned[1...]) + [turned[0]], depth: depth)
        }

        /// Counter-clockwise, or clockwise.
        fileprivate func turned(counterClockwise: Bool) -> Loop {
            Polygon.isCounterClockwise(vertices) == counterClockwise ? self : reversed
        }
    }

    /// An outline that is filled, counter-clockwise, and the holes directly in it, clockwise.
    struct Region {
        var outer: Loop
        var holes: [Loop]

        var loops: [Loop] { [outer] + holes }
    }

    public private(set) var loops: [Loop]

    func regions() -> [Region] {
        loops.indices.filter { loops[$0].depth % 2 == 0 }.map { i in
            let holes = loops.indices.filter { j in
                loops[j].depth == loops[i].depth + 1 && Profile.contains(loops[i].vertices, loops[j].vertices[0])
            }
            return Region(
                outer: loops[i].turned(counterClockwise: true),
                holes: holes.map { loops[$0].turned(counterClockwise: false) })
        }
    }
}

/// Why the curves of a sketch make no usable outline.
public struct ProfileFault: Error, Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case empty, open, branch(Int), returns, flat, short, contact
    }

    public let reason: Reason
    /// The curves or points where it goes wrong, and the place.
    public let entities: [String]
    public let place: Vec2?

    /// A sentence without its full stop, to follow a colon.
    public func message(names: Bool) -> String {
        let at = names && !entities.isEmpty ? " at " + entities.map(quoted).joined(separator: " and ") : ""
        switch reason {
        case .empty: return "it has no closed outline yet"
        case .open: return "the outline is open\(at)"
        case .branch(let n): return "\(n) curves meet in one point\(at), where only 2 may meet"
        case .returns: return "a curve ends in the point where it starts\(at)"
        case .flat: return "two curves lie on each other\(at)"
        case .short: return "a piece of the outline is too short\(at)"
        case .contact: return "the outline touches or crosses itself or another one\(at)"
        }
    }
}

extension Sketch {
    /// Joins the curves that are not construction to closed loops, and checks that they stay apart.
    public func profile() throws(ProfileFault) -> Profile {
        let drawn = entities.filter { $0.kind != .point && !$0.isConstruction }
        let chain = drawn.filter { !$0.ends.isEmpty }
        let node = joinedEnds(of: chain)
        let at = Dictionary(
            entities.compactMap { entity -> (String, Vec2)? in
                guard case .point(let p) = entity.shape else { return nil }
                return (entity.id, p)
            }
        ) { first, _ in first }
        func place(_ id: String) -> Vec2 { at[node[id] ?? id] ?? .zero }

        // Which curves meet in each node, in the order in which they are listed.
        var meets: [String: [Int]] = [:]
        for (i, curve) in chain.enumerated() {
            let a = node[curve.ends[0]]!, b = node[curve.ends[1]]!
            if a == b { throw ProfileFault(reason: .returns, entities: [curve.id], place: at[a]) }
            meets[a, default: []].append(i)
            meets[b, default: []].append(i)
        }
        for curve in chain {
            for end in curve.ends {
                let count = meets[node[end]!]!.count
                if count == 1 { throw ProfileFault(reason: .open, entities: [end], place: at[end]) }
                if count > 2 { throw ProfileFault(reason: .branch(count), entities: [end], place: at[end]) }
            }
        }

        var loops = drawn.filter { $0.kind == .circle }.map { circle in
            let vertices = Sketch.vertices(of: circle.shape, place: place)
            return Profile.Loop(vertices: vertices, curves: vertices.map { _ in circle.id })
        }
        var isUsed = [Bool](repeating: false, count: chain.count)
        for first in chain.indices where !isUsed[first] {
            let start = node[chain[first].ends[0]]!
            var here = start, i = first
            var loop = Profile.Loop(vertices: [], curves: [])
            repeat {
                isUsed[i] = true
                let curve = chain[i]
                let a = node[curve.ends[0]]!, b = node[curve.ends[1]]!
                var vertices = Sketch.vertices(of: curve.shape, place: place)
                if here != a { vertices.reverse() }
                loop.vertices += vertices.dropLast()
                loop.curves += vertices.dropLast().map { _ in curve.id }
                here = here == a ? b : a
                let next = meets[here]!
                i = next[0] == i ? next[1] : next[0]
            } while here != start
            if loop.vertices.count < 3 {
                throw ProfileFault(reason: .flat, entities: Array(Set(loop.curves)).sorted(), place: loop.vertices[0])
            }
            loops.append(loop)
        }
        if loops.isEmpty { throw ProfileFault(reason: .empty, entities: [], place: nil) }
        try Profile.checkDistances(loops)
        return Profile(nesting: loops)
    }

    /// For each end point of the curves the point that stands for its node: the first in the list of all that are at
    /// the same place, directly or through others.
    private func joinedEnds(of chain: [SketchEntity]) -> [String: String] {
        let used = Set(chain.flatMap(\.ends))
        var ends: [(id: String, at: Vec2)] = []
        for entity in entities {
            if case .point(let p) = entity.shape, used.contains(entity.id) { ends.append((entity.id, p)) }
        }
        var parent = Array(ends.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { i = parent[i] }
            return i
        }
        let order = ends.indices.sorted { ends[$0].at.x < ends[$1].at.x }
        for (k, i) in order.enumerated() {
            for j in order[(k + 1)...] {
                if ends[j].at.x - ends[i].at.x > Sketch.same { break }
                if distance(ends[i].at, ends[j].at) <= Sketch.same {
                    let a = root(i), b = root(j)
                    // The smaller number was listed first.
                    parent[max(a, b)] = min(a, b)
                }
            }
        }
        return Dictionary(uniqueKeysWithValues: ends.indices.map { (ends[$0].id, ends[root($0)].id) })
    }
}

extension Profile {
    fileprivate init(nesting loops: [Loop]) {
        self.loops = loops
        for i in loops.indices {
            let p = loops[i].vertices[0]
            self.loops[i].depth = loops.indices.count { $0 != i && Profile.contains(loops[$0].vertices, p) }
        }
    }

    /// `p` must not be on the loop.
    static func contains(_ loop: [Vec2], _ p: Vec2) -> Bool {
        var isInside = false
        var a = loop[loop.count - 1]
        for b in loop {
            // The edge passes the height of p. Is p to the left of it, going up?
            if (a.y > p.y) != (b.y > p.y) {
                let side = b.y > a.y ? Polygon.turn(a, b, p) : Polygon.turn(b, a, p)
                if side > 0 { isInside.toggle() }
            }
            a = b
        }
        return isInside
    }

    private struct Edge {
        let loop: Int
        let number: Int
        let count: Int
        let a: Vec2
        let b: Vec2
        let curve: String

        var left: Double { min(a.x, b.x) }
        var right: Double { max(a.x, b.x) }
    }

    /// All edges must be further apart than `Sketch.same`, except neighbours, which must not fold back.
    fileprivate static func checkDistances(_ loops: [Loop]) throws(ProfileFault) {
        var edges: [Edge] = []
        for (l, loop) in loops.enumerated() {
            let n = loop.vertices.count
            for i in 0..<n {
                let edge = Edge(
                    loop: l, number: i, count: n, a: loop.vertices[i], b: loop.vertices[(i + 1) % n], curve: loop.curves[i])
                if !(distance(edge.a, edge.b) > Sketch.same) {
                    throw ProfileFault(reason: .short, entities: [edge.curve], place: edge.a)
                }
                edges.append(edge)
            }
        }
        // Sorted by their left end, so that only edges overlapping in x are compared.
        edges.sort { $0.left < $1.left }
        for i in edges.indices {
            let one = edges[i]
            for j in (i + 1)..<edges.count {
                let two = edges[j]
                if two.left > one.right + Sketch.same { break }
                if gap(one, two) > Sketch.same { continue }
                let names = one.curve == two.curve ? [one.curve] : [one.curve, two.curve]
                throw ProfileFault(reason: .contact, entities: names, place: two.a)
            }
        }
    }

    private static func gap(_ one: Edge, _ two: Edge) -> Double {
        if one.loop == two.loop {
            if (one.number + 1) % one.count == two.number {
                return min(gap(two.b, one.a, one.b), gap(one.a, two.a, two.b))
            }
            if (two.number + 1) % two.count == one.number {
                return min(gap(one.b, two.a, two.b), gap(two.a, one.a, one.b))
            }
        }
        let (a, b, c, d) = (one.a, one.b, two.a, two.b)
        if max(a.y, b.y) + 2 * Sketch.same < min(c.y, d.y) || max(c.y, d.y) + 2 * Sketch.same < min(a.y, b.y) {
            return .infinity
        }
        let isCrossing =
            Polygon.turn(a, b, c) * Polygon.turn(a, b, d) < 0 && Polygon.turn(c, d, a) * Polygon.turn(c, d, b) < 0
        if isCrossing { return 0 }
        return min(min(gap(a, c, d), gap(b, c, d)), min(gap(c, a, b), gap(d, a, b)))
    }

    /// From a point to the nearest point between a and b.
    static func gap(_ p: Vec2, _ a: Vec2, _ b: Vec2) -> Double {
        let d = b - a, w = p - a
        let along = w.x * d.x + w.y * d.y
        let size = d.x * d.x + d.y * d.y
        let t = min(1, max(0, size > 0 ? along / size : 0))
        return distance(p, a + d * t)
    }
}

// MARK: - Solids

extension Tessellator {
    /// Fills the regions of a sketch from `h2` below its plane to `h` above. The faces are "bottom", "top", and one
    /// "side:" for each curve.
    static func pad(_ regions: [Profile.Region], of sketch: Sketch, h: Double, h2: Double) -> Solid {
        var names = ["bottom", "top"]
        var side: [String: UInt32] = [:]
        var mesh = Mesh()
        func add(_ a: Int, _ b: Int, _ c: Int, _ face: UInt32) {
            mesh.triangles.append(SIMD3(UInt32(a), UInt32(b), UInt32(c)))
            mesh.faces.append(face)
        }
        for region in regions {
            let outline = region.loops.flatMap(\.vertices)
            let low = mesh.positions.count, high = low + outline.count
            mesh.positions += outline.map { sketch.plane.world($0, sketch.offset - h2) }
            mesh.positions += outline.map { sketch.plane.world($0, sketch.offset + h) }
            for t in Polygon.triangulate(region.outer.vertices, holes: region.holes.map(\.vertices)) {
                add(low + t.z, low + t.y, low + t.x, 0)
                add(high + t.x, high + t.y, high + t.z, 1)
            }
            var first = 0
            for loop in region.loops {
                let n = loop.vertices.count
                for i in 0..<n {
                    let a = first + i, b = first + (i + 1) % n
                    let curve = loop.curves[i]
                    if side[curve] == nil {
                        side[curve] = UInt32(names.count)
                        names.append("side:" + curve)
                    }
                    add(low + a, low + b, high + b, side[curve]!)
                    add(low + a, high + b, high + a, side[curve]!)
                }
                first += n
            }
        }
        return (mesh, names)
    }
}
