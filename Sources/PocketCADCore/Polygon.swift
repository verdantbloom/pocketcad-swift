/// Checks and triangulates simple polygons with exact orientation tests.
enum Polygon {
    private static let crosses = "crosses or touches itself"

    /// What is wrong with `p`, phrased to follow "a polygon that", or nil when it is usable.
    static func problem(_ p: [Vec2]) -> String? {
        let n = p.count
        if n < 3 { return "has fewer than 3 points" }
        for i in 0..<n where p[i] == p[(i + 1) % n] {
            return i == n - 1 ? "repeats its first point at the end" : "repeats point \(i + 1)"
        }
        if (2..<n).allSatisfy({ turn(p[0], p[1], p[$0]) == 0 }) { return "has no area" }
        // Neighbouring edges share a point. They are only wrong when they fold back on each other.
        for i in 0..<n {
            let a = p[i], b = p[(i + 1) % n], c = p[(i + 2) % n]
            if turn(a, b, c) == 0 && !isBetween(a, b, c) { return crosses }
        }
        // Edges sorted by their left end, so that only edges overlapping in x are compared.
        let left = (0..<n).map { min(p[$0].x, p[($0 + 1) % n].x) }
        let right = (0..<n).map { max(p[$0].x, p[($0 + 1) % n].x) }
        let order = (0..<n).sorted { left[$0] < left[$1] }
        for (k, i) in order.enumerated() {
            for j in order[(k + 1)...] {
                if left[j] > right[i] { break }
                if (i + 1) % n == j || (j + 1) % n == i { continue }
                if touch(p[i], p[(i + 1) % n], p[j], p[(j + 1) % n]) { return crosses }
            }
        }
        return nil
    }

    static func isCounterClockwise(_ p: [Vec2]) -> Bool {
        // The lowest, then leftmost, point is a corner of the hull, so its turn gives the winding.
        let n = p.count
        let i = p.indices.min { (p[$0].y, p[$0].x) < (p[$1].y, p[$1].x) }!
        return turn(p[(i + n - 1) % n], p[i], p[(i + 1) % n]) > 0
    }

    /// Ear clipping of a counter-clockwise simple polygon into `n - 2` triangles. Points in the middle of
    /// a straight edge are kept, because the side walls use them too.
    static func triangulate(_ p: [Vec2]) -> [SIMD3<Int>] { clipEars(p, Array(p.indices)) }

    /// The same for a counter-clockwise outline with clockwise holes that touch nothing. The numbers in the triangles
    /// count the points of the outline first, and then those of the holes in their order.
    static func triangulate(_ outer: [Vec2], holes: [[Vec2]]) -> [SIMD3<Int>] {
        let p = outer + holes.flatMap { $0 }
        var ring = Array(outer.indices)
        var cuts: [(Vec2, Vec2)] = []
        var waiting: [[Int]] = []
        var first = outer.count
        for hole in holes {
            waiting.append(Array(first..<(first + hole.count)))
            first += hole.count
        }
        let loops = [ring] + waiting
        // The hole that reaches furthest to the right can always be joined to what is around it.
        waiting.sort { a, b in a.map { p[$0].x }.max()! > b.map { p[$0].x }.max()! }

        /// Nothing lies between p[i] and p[j].
        func sees(_ i: Int, _ j: Int) -> Bool {
            let a = p[i], b = p[j]
            for loop in loops {
                var c = loop[loop.count - 1]
                for d in loop {
                    // Edges that end in i or j may only do so there.
                    let isShared = c == i || c == j || d == i || d == j
                    if isShared {
                        let far = c == i || c == j ? d : c
                        if far != i && far != j && turn(a, b, p[far]) == 0 && isBetween(a, p[far], b) { return false }
                        if (c == i && d == j) || (c == j && d == i) { return false }
                    } else if touch(a, b, p[c], p[d]) {
                        return false
                    }
                    c = d
                }
            }
            // Cuts end in points of the loops. Two of them may meet there, but not cross.
            return !cuts.contains { c, d in c != a && c != b && d != a && d != b && touch(a, b, c, d) }
        }
        /// The way from ring[k] to `q` starts inside the ring.
        func opens(_ k: Int, to q: Vec2) -> Bool {
            let n = ring.count
            let before = p[ring[(k + n - 1) % n]], here = p[ring[k]], after = p[ring[(k + 1) % n]]
            let isLeftOfFirst = turn(before, here, q) > 0, isLeftOfSecond = turn(here, after, q) > 0
            return turn(before, here, after) > 0 ? isLeftOfFirst && isLeftOfSecond : isLeftOfFirst || isLeftOfSecond
        }

        for hole in waiting {
            let start = hole.indices.max { (p[hole[$0]].x, p[hole[$0]].y) < (p[hole[$1]].x, p[hole[$1]].y) }!
            let q = p[hole[start]]
            let nearest = ring.indices.sorted { distance(p[ring[$0]], q) < distance(p[ring[$1]], q) }
            guard let k = nearest.first(where: { opens($0, to: q) && sees(hole[start], ring[$0]) }) else {
                preconditionFailure("no way to a hole: the outlines were not checked")
            }
            cuts.append((q, p[ring[k]]))
            ring.insert(contentsOf: hole[start...] + hole[...start] + [ring[k]], at: k + 1)
        }
        return clipEars(p, ring)
    }

    private static func clipEars(_ p: [Vec2], _ ring: [Int]) -> [SIMD3<Int>] {
        var left = ring
        var out: [SIMD3<Int>] = []
        out.reserveCapacity(ring.count - 2)
        while left.count > 3 {
            let m = left.count
            guard let ear = left.indices.first(where: { isEar(p, left, $0) }) else {
                preconditionFailure("no ear found: the polygon was not checked")
            }
            out.append(SIMD3(left[(ear + m - 1) % m], left[ear], left[(ear + 1) % m]))
            left.remove(at: ear)
        }
        out.append(SIMD3(left[0], left[1], left[2]))
        return out
    }

    private static func isEar(_ p: [Vec2], _ left: [Int], _ i: Int) -> Bool {
        let ia = left[(i + left.count - 1) % left.count], ib = left[i], ic = left[(i + 1) % left.count]
        let a = p[ia], b = p[ib], c = p[ic]
        if turn(a, b, c) <= 0 { return false }
        let x = min(a.x, b.x, c.x)...max(a.x, b.x, c.x)
        let y = min(a.y, b.y, c.y)...max(a.y, b.y, c.y)
        return !left.contains { k in
            let q = p[k]
            return x.contains(q.x) && y.contains(q.y) && k != ia && k != ib && k != ic && q != a && q != b && q != c
                && turn(a, b, q) >= 0 && turn(b, c, q) >= 0 && turn(c, a, q) >= 0
        }
    }

    /// For points on one line: is `b` between `a` and `c`?
    private static func isBetween(_ a: Vec2, _ b: Vec2, _ c: Vec2) -> Bool {
        (min(a.x, c.x)...max(a.x, c.x)).contains(b.x) && (min(a.y, c.y)...max(a.y, c.y)).contains(b.y)
    }

    /// Do the closed segments ab and cd share any point?
    private static func touch(_ a: Vec2, _ b: Vec2, _ c: Vec2, _ d: Vec2) -> Bool {
        if max(a.x, b.x) < min(c.x, d.x) || max(c.x, d.x) < min(a.x, b.x) { return false }
        if max(a.y, b.y) < min(c.y, d.y) || max(c.y, d.y) < min(a.y, b.y) { return false }
        return turn(a, b, c) * turn(a, b, d) <= 0 && turn(c, d, a) * turn(c, d, b) <= 0
    }

    /// Which way a, b, c turns: 1 is counter-clockwise, -1 clockwise, 0 exactly straight.
    static func turn(_ a: Vec2, _ b: Vec2, _ c: Vec2) -> Int {
        let l = (a.x - c.x) * (b.y - c.y)
        let r = (a.y - c.y) * (b.x - c.x)
        let det = l - r
        // Shewchuk's bound for this rounded determinant: (3 + 16e)e with e = 2^-53.
        if det.isFinite && abs(det) > 3.3306690738754716e-16 * (abs(l) + abs(r)) { return det > 0 ? 1 : -1 }
        return exactTurn(a, b, c)
    }

    /// The same sign, from a sum of doubles kept without rounding. Exact unless the products of the
    /// differences are vanishingly small beside the coordinates (below about 1e-290 of their square).
    private static func exactTurn(_ a: Vec2, _ b: Vec2, _ c: Vec2) -> Int {
        let largest = [a.x, a.y, b.x, b.y, c.x, c.y].map { abs($0) }.max()!
        if largest == 0 { return 0 }
        // Scaling by a power of two is exact and keeps the products from overflowing.
        let shift = -Int(largest.exponent)
        func scaled(_ v: Double) -> Double { Double(sign: .plus, exponent: shift, significand: v) }
        /// p - q as a rounded value and its rounding error.
        func difference(_ p: Double, _ q: Double) -> [Double] {
            let p = scaled(p), q = scaled(q)
            let d = p - q
            let t = d - p
            return [d, (p - (d - t)) - (q + t)]
        }
        // An expansion: parts that do not overlap, smallest first.
        var sum: [Double] = []
        func add(_ value: Double) {
            var carry = value
            for i in sum.indices {
                let s = carry + sum[i]
                let t = s - carry
                sum[i] = (carry - (s - t)) + (sum[i] - t)
                carry = s
            }
            sum.append(carry)
        }
        func addProduct(_ p: [Double], _ q: [Double], sign: Double) {
            for x in p {
                for y in q {
                    let product = x * y
                    add(sign * (-product).addingProduct(x, y))
                    add(sign * product)
                }
            }
        }
        addProduct(difference(a.x, c.x), difference(b.y, c.y), sign: 1)
        addProduct(difference(a.y, c.y), difference(b.x, c.x), sign: -1)
        // The largest part that is not zero decides the sign.
        guard let top = sum.last(where: { $0 != 0 }) else { return 0 }
        return top > 0 ? 1 : -1
    }
}
