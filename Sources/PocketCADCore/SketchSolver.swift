/// The equations of one sketch. Sides, such as which way a tangent circle lies, are read from the coordinates it is
/// made with, and then kept. The unknowns are x and y of every point and r of every circle, in the order of the list.
struct SketchSystem {
    /// Largest size of a residual that counts as solved.
    static let solved = 1e-8
    /// What a residual is larger than after minimising when its constraint is part of a conflict.
    static let conflicting = 1e-4

    /// A radius: an unknown of its own, or the distance between two points for an arc.
    enum Radius {
        case unknown(Int)
        case span(center: Int, start: Int)
    }

    /// Points are given by the number of their x; y follows it.
    enum Form {
        /// factor * (q[i] - q[j]) - value; without j, q[i] - value.
        case difference(Int, Int?, value: Double, factor: Double)
        /// q[m] is halfway between q[i] and q[j].
        case halfway(Int, Int, Int)
        case length(Int, Int, value: Double)
        case equalLengths(Int, Int, Int, Int)
        /// factor * R - value
        case radius(Radius, factor: Double, value: Double)
        case equalRadii(Radius, Radius)
        /// |p - center| - R
        case onCurve(Int, center: Int, Radius)
        /// side * (distance of a point, or of the middle of two, from the line ab) - R - value
        case fromLine(Int, Int, a: Int, b: Int, side: Double, Radius?, value: Double)
        /// How far q is ahead of p in the direction of the line ab.
        case along(Int, Int, a: Int, b: Int)
        /// Sine, cosine, or value of the angle from one direction to another, each between two points.
        case direction(Int, Int, Int, Int, Turn)
        /// |c2 - c1| - (s1 * R1 + s2 * R2)
        case touching(Int, Int, Radius, Radius, Double, Double)
    }

    enum Turn {
        case sine, cosine
        case angle(Double)
    }

    struct Equation {
        /// Which constraint it belongs to. Nil for the equation that every arc has.
        let constraint: Int?
        let form: Form
    }

    /// A residual with its derivatives, those that are not listed being zero. A number may be listed twice.
    struct Row {
        var value = 0.0
        var slopes: [(Int, Double)] = []

        mutating func add(point i: Int, _ d: Vec2) {
            slopes.append((i, d.x))
            slopes.append((i + 1, d.y))
        }
    }

    private(set) var start: [Double] = []
    private(set) var equations: [Equation] = []
    /// The number of a point's x, or of a circle's r.
    private(set) var unknown: [String: Int] = [:]

    /// The sketch must be valid and without unknown constraints.
    init(_ sketch: Sketch) {
        let entities = sketch.index()
        for entity in sketch.entities {
            switch entity.shape {
            case .point(let p):
                unknown[entity.id] = start.count
                start += [p.x, p.y]
            case .circle(_, let r, _):
                unknown[entity.id] = start.count
                start.append(r)
            default: break
            }
        }
        for entity in sketch.entities {
            if case .arc(let center, let from, let to, _) = entity.shape {
                let c = unknown[center]!
                equations.append(
                    Equation(constraint: nil, form: .onCurve(unknown[to]!, center: c, .span(center: c, start: unknown[from]!))))
            }
        }
        for (i, constraint) in sketch.constraints.enumerated() where constraint.isDriving {
            for form in forms(of: constraint, entities) { equations.append(Equation(constraint: i, form: form)) }
        }
    }

    private func forms(of constraint: SketchConstraint, _ entities: [String: SketchEntity]) -> [Form] {
        guard let type = constraint.type else { return [] }
        let refs = constraint.refs, value = constraint.value ?? 0
        let kinds = refs.map { entities[$0]!.kind }
        func point(_ i: Int) -> Int { unknown[refs[i]]! }
        func line(_ i: Int) -> (a: Int, b: Int) {
            let ends = entities[refs[i]]!.ends
            return (unknown[ends[0]]!, unknown[ends[1]]!)
        }
        func curve(_ i: Int) -> (center: Int, radius: Radius) {
            switch entities[refs[i]]!.shape {
            case .circle(let center, _, _): return (unknown[center]!, .unknown(unknown[refs[i]]!))
            case .arc(let center, let start, _, _):
                return (unknown[center]!, .span(center: unknown[center]!, start: unknown[start]!))
            default: preconditionFailure("not a circle or an arc")
            }
        }
        func side(_ p: Int, _ l: (a: Int, b: Int)) -> Double {
            let form = Form.fromLine(p, p, a: l.a, b: l.b, side: 1, nil, value: 0)
            return SketchSystem.row(form, start).value >= 0 ? 1 : -1
        }
        /// Both coordinates of the point p, less those of q.
        func both(_ p: Int, _ q: Int) -> [Form] {
            [.difference(p, q, value: 0, factor: 1), .difference(p + 1, q + 1, value: 0, factor: 1)]
        }

        switch type {
        case .coincident: return both(point(1), point(0))
        case .pointOn:
            if kinds[1] == .line {
                let l = line(1)
                return [.fromLine(point(0), point(0), a: l.a, b: l.b, side: 1, nil, value: 0)]
            }
            let k = curve(1)
            return [.onCurve(point(0), center: k.center, k.radius)]
        case .horizontal, .vertical:
            let (a, b) = refs.count == 1 ? line(0) : (point(0), point(1))
            let y = type == .horizontal ? 1 : 0
            return [.difference(b + y, a + y, value: 0, factor: 1)]
        case .parallel, .perpendicular, .angle:
            let one = line(0), two = line(1)
            let turn: Turn = type == .parallel ? .sine : type == .perpendicular ? .cosine : .angle(value * .pi / 180)
            return [.direction(one.a, one.b, two.a, two.b, turn)]
        case .equal:
            if kinds[0] == .line {
                let one = line(0), two = line(1)
                return [.equalLengths(one.a, one.b, two.a, two.b)]
            }
            return [.equalRadii(curve(0).radius, curve(1).radius)]
        case .tangent:
            let two = curve(1)
            if refs.count == 3 {
                let p = point(2)
                if kinds[0] == .line {
                    let l = line(0)
                    return [.direction(l.a, l.b, two.center, p, .cosine)]
                }
                return [.direction(curve(0).center, p, two.center, p, .sine)]
            }
            if kinds[0] == .line {
                let l = line(0)
                return [.fromLine(two.center, two.center, a: l.a, b: l.b, side: side(two.center, l), two.radius, value: 0)]
            }
            let one = curve(0)
            let gap = distance(at(start, one.center), at(start, two.center))
            let r1 = SketchSystem.radius(one.radius, start), r2 = SketchSystem.radius(two.radius, start)
            let outside = abs(gap - (r1 + r2)), inside = abs(gap - abs(r1 - r2))
            if outside <= inside { return [.touching(one.center, two.center, one.radius, two.radius, 1, 1)] }
            let larger = r1 >= r2 ? 1.0 : -1.0
            return [.touching(one.center, two.center, one.radius, two.radius, larger, -larger)]
        case .symmetric:
            let p = point(0), q = point(1)
            if kinds[2] == .point {
                let m = point(2)
                return [.halfway(m, p, q), .halfway(m + 1, p + 1, q + 1)]
            }
            let l = line(2)
            return [.fromLine(p, q, a: l.a, b: l.b, side: 1, nil, value: 0), .along(p, q, a: l.a, b: l.b)]
        case .midpoint:
            let p = point(0), l = line(1)
            return [.halfway(p, l.a, l.b), .halfway(p + 1, l.a + 1, l.b + 1)]
        case .fix:
            let p = point(0)
            return [
                .difference(p, nil, value: start[p], factor: 1), .difference(p + 1, nil, value: start[p + 1], factor: 1),
            ]
        case .distance:
            if kinds[1] == .point { return [.length(point(0), point(1), value: value)] }
            let l = line(1)
            return [.fromLine(point(0), point(0), a: l.a, b: l.b, side: side(point(0), l), nil, value: value)]
        case .distanceX: return [.difference(point(1), point(0), value: value, factor: 1)]
        case .distanceY: return [.difference(point(1) + 1, point(0) + 1, value: value, factor: 1)]
        case .radius: return [.radius(curve(0).radius, factor: 1, value: value)]
        case .diameter: return [.radius(curve(0).radius, factor: 2, value: value)]
        }
    }

    // MARK: Residuals

    func rows(_ q: [Double]) -> [Row] { equations.map { SketchSystem.row($0.form, q) } }

    func worst(_ q: [Double]) -> Double {
        // Not `max`, which would lose a value that is not a number.
        rows(q).reduce(0) { abs($1.value) <= $0 ? $0 : abs($1.value) }
    }

    static func radius(_ radius: Radius, _ q: [Double]) -> Double {
        switch radius {
        case .unknown(let i): q[i]
        case .span(let c, let s): distance(at(q, c), at(q, s))
        }
    }

    static func row(_ form: Form, _ q: [Double]) -> Row {
        var row = Row()
        /// Adds factor * R.
        func add(_ r: Radius, _ factor: Double) {
            row.value += factor * radius(r, q)
            switch r {
            case .unknown(let i): row.slopes.append((i, factor))
            case .span(let c, let s): addLength(c, s, factor, value: false)
            }
        }
        /// Adds factor * |q - p|.
        func addLength(_ p: Int, _ s: Int, _ factor: Double, value: Bool = true) {
            let d = at(q, s) - at(q, p)
            let size = length(d)
            if value { row.value += factor * size }
            // Points in one place have no direction. Any will do to get them apart.
            let u = size > 0 ? d / size : Vec2(1, 0)
            row.add(point: s, u * factor)
            row.add(point: p, u * -factor)
        }

        switch form {
        case .difference(let i, let j, let value, let factor):
            row.value = factor * (j.map { q[i] - q[$0] } ?? q[i]) - value
            row.slopes.append((i, factor))
            if let j { row.slopes.append((j, -factor)) }
        case .halfway(let m, let i, let j):
            row.value = q[m] - (q[i] + q[j]) / 2
            row.slopes = [(m, 1), (i, -0.5), (j, -0.5)]
        case .length(let a, let b, let value):
            addLength(a, b, 1)
            row.value -= value
        case .equalLengths(let a, let b, let c, let d):
            addLength(c, d, 1)
            addLength(a, b, -1)
        case .radius(let r, let factor, let value):
            add(r, factor)
            row.value -= value
        case .equalRadii(let one, let two):
            add(two, 1)
            add(one, -1)
        case .onCurve(let p, let c, let r):
            addLength(c, p, 1)
            add(r, -1)
        case .touching(let c, let d, let one, let two, let s1, let s2):
            addLength(c, d, 1)
            add(one, -s1)
            add(two, -s2)
        case .fromLine(let p, let s, let a, let b, let side, let r, let value):
            let (e, size) = direction(q, a, b)
            let n = Vec2(-e.y, e.x) * side
            let w = (at(q, p) + at(q, s)) / 2 - at(q, a)
            row.value = n.x * w.x + n.y * w.y - value
            // How far along the line the point stands, in lengths of the line.
            let t = (e.x * w.x + e.y * w.y) / size
            row.add(point: p, n / 2)
            row.add(point: s, n / 2)
            row.add(point: b, n * -t)
            row.add(point: a, n * (t - 1))
            if let r { add(r, -1) }
        case .along(let p, let s, let a, let b):
            let (e, size) = direction(q, a, b)
            let n = Vec2(-e.y, e.x)
            let w = at(q, s) - at(q, p)
            row.value = e.x * w.x + e.y * w.y
            row.add(point: s, e)
            row.add(point: p, e * -1)
            let turn = n * ((n.x * w.x + n.y * w.y) / size)
            row.add(point: b, turn)
            row.add(point: a, turn * -1)
        case .direction(let a, let b, let c, let d, let turn):
            let (u, uSize) = direction(q, a, b)
            let (v, vSize) = direction(q, c, d)
            let sine = u.x * v.y - u.y * v.x, cosine = u.x * v.x + u.y * v.y
            let slope: Double
            switch turn {
            case .sine: (row.value, slope) = (sine, cosine)
            case .cosine: (row.value, slope) = (cosine, -sine)
            case .angle(let wanted):
                let off = PocketCADCore.angle(of: Vec2(cosine, sine)) - wanted
                (row.value, slope) = (off.remainder(dividingBy: 2 * .pi), 1)
            }
            // Turning the second direction adds to the angle, turning the first takes away from it.
            let second = Vec2(-v.y, v.x) * (slope / vSize), first = Vec2(u.y, -u.x) * (slope / uSize)
            row.add(point: d, second)
            row.add(point: c, second * -1)
            row.add(point: b, first)
            row.add(point: a, first * -1)
        }
        return row
    }

    private static func direction(_ q: [Double], _ a: Int, _ b: Int) -> (unit: Vec2, size: Double) {
        let d = at(q, b) - at(q, a)
        let size = max(length(d), 1e-150)
        return (d / size, size)
    }
}

private func at(_ q: [Double], _ i: Int) -> Vec2 { Vec2(q[i], q[i + 1]) }

// MARK: - Levenberg-Marquardt

extension SketchSystem {
    /// Draws an unknown towards a value while something is dragged.
    struct Pull {
        let unknown: Int
        let target: Double
    }

    /// How strong a pull is beside a constraint.
    private static let pullWeight = 0.05

    /// Makes the sum of the squared residuals as small as it gets near `q`.
    func minimise(from q: [Double], pulls: [Pull] = [], steps: Int = 2000) -> [Double] {
        let n = q.count
        if n == 0 { return q }
        func look(_ q: [Double]) -> (rows: [Row], cost: Double, worst: Double) {
            var rows = rows(q)
            for pull in pulls {
                let w = SketchSystem.pullWeight
                rows.append(Row(value: w * (q[pull.unknown] - pull.target), slopes: [(pull.unknown, w)]))
            }
            var cost = 0.0, worst = 0.0
            for row in rows {
                cost += row.value * row.value
                worst = max(worst, abs(row.value))
            }
            return (rows, cost, worst)
        }

        var q = q, now = look(q)
        var damping = 1e-3
        var slow = 0
        for _ in 0..<steps {
            if now.worst < 1e-13 { break }
            // The normal equations: J'J * step = -J'r
            var matrix = [Double](repeating: 0, count: n * n)
            var right = [Double](repeating: 0, count: n)
            for row in now.rows {
                for (i, d) in row.slopes {
                    right[i] -= d * row.value
                    for (j, e) in row.slopes where j <= i { matrix[i * n + j] += d * e }
                }
            }
            var hasMoved = false
            while damping < 1e12 {
                if let step = SketchSystem.solve(matrix, plus: damping, right) {
                    let next = zip(q, step).map { $0 + $1 }
                    let then = look(next)
                    if then.cost < now.cost {
                        // Near the least that is possible every step gains almost nothing.
                        slow = now.cost - then.cost <= 1e-13 * now.cost ? slow + 1 : 0
                        hasMoved = slow < 20 && step.contains { abs($0) > 1e-14 }
                        (q, now) = (next, then)
                        damping = max(damping / 10, 1e-12)
                        break
                    }
                }
                damping *= 10
            }
            if !hasMoved { break }
        }
        return q
    }

    /// Solves (matrix + plus * 1) x = right by Cholesky. Only the lower half of the matrix is read. Nil when rounding
    /// leaves it not positive.
    private static func solve(_ matrix: [Double], plus: Double, _ right: [Double]) -> [Double]? {
        let n = right.count
        var m = matrix, x = right
        let isGood = m.withUnsafeMutableBufferPointer { m in
            for i in 0..<n {
                for j in 0...i {
                    var sum = m[i * n + j]
                    if i == j { sum += plus }
                    for k in 0..<j { sum -= m[i * n + k] * m[j * n + k] }
                    if i == j {
                        guard sum > 0, sum.isFinite else { return false }
                        m[i * n + i] = sum.squareRoot()
                    } else {
                        m[i * n + j] = sum / m[j * n + j]
                    }
                }
            }
            return true
        }
        if !isGood { return nil }
        for i in 0..<n {
            for k in 0..<i { x[i] -= m[i * n + k] * x[k] }
            x[i] /= m[i * n + i]
        }
        for i in (0..<n).reversed() {
            for k in (i + 1)..<max(n, i + 1) { x[i] -= m[k * n + i] * x[k] }
            x[i] /= m[i * n + i]
        }
        return x
    }

    /// `sketch` with these coordinates.
    func apply(_ q: [Double], to sketch: Sketch) -> Sketch {
        var sketch = sketch
        for i in sketch.entities.indices {
            guard let at = unknown[sketch.entities[i].id] else { continue }
            switch sketch.entities[i].shape {
            case .point: sketch.entities[i].shape = .point(Vec2(q[at], q[at + 1]))
            case .circle(let center, _, let n): sketch.entities[i].shape = .circle(center: center, r: q[at], segments: n)
            default: break
            }
        }
        return sketch
    }
}

// MARK: - Freedom

/// How much a sketch can still move, and which constraints say what others say already.
public struct SketchFreedom: Equatable, Sendable {
    /// Degrees of freedom.
    public let count: Int
    /// Each of these can go without anything getting more freedom. Not all of them at once.
    public let redundant: [String]
    /// The stored coordinates satisfy the constraints.
    public let isSolved: Bool
}

extension Sketch {
    /// Nil when the sketch has a constraint that this app does not know.
    public func freedom() -> SketchFreedom? {
        if hasUnknownConstraint { return nil }
        let system = SketchSystem(self)
        let isSolved = system.worst(system.start) <= SketchSystem.solved
        let (rank, spare) = system.dependencies()
        return SketchFreedom(
            count: system.start.count - rank, redundant: isSolved ? spare.map { constraints[$0].id } : [], isSolved: isSolved)
    }
}

extension SketchSystem {
    /// The rank of the derivatives at the start, and the constraints whose rows can all go without lowering it.
    fileprivate func dependencies() -> (rank: Int, spare: [Int]) {
        let n = start.count, m = equations.count
        // Rows of length 1, or zero.
        var rows = rows(start).map { row -> [Double] in
            var full = [Double](repeating: 0, count: n)
            for (i, d) in row.slopes { full[i] += d }
            let size = norm(full)
            return size < 1e-12 ? [Double](repeating: 0, count: n) : full.map { $0 / size }
        }
        // Gram-Schmidt, always with the row that has the most left. `parts[k]` holds, for every row, how much of the
        // direction k is in it, so these columns span the same space as those of the matrix.
        var parts: [[Double]] = []
        while parts.count < min(m, n) {
            let sizes = rows.map(norm)
            let pivot = sizes.indices.max { sizes[$0] < sizes[$1] }!
            if !(sizes[pivot] > 1e-6) { break }
            let unit = rows[pivot].map { $0 / sizes[pivot] }
            var part = [Double](repeating: 0, count: m)
            // The second pass removes what rounding left.
            for _ in 0..<2 {
                for i in 0..<m {
                    let s = dot(rows[i], unit)
                    part[i] += s
                    subtract(s, unit, from: &rows[i])
                }
            }
            rows[pivot] = [Double](repeating: 0, count: n)
            parts.append(part)
        }
        let rank = parts.count
        // The same columns at right angles, each of length 1.
        for k in parts.indices {
            for _ in 0..<2 {
                for j in 0..<k {
                    let s = dot(parts[k], parts[j])
                    subtract(s, parts[j], from: &parts[k])
                }
                let size = norm(parts[k])
                for i in 0..<m { parts[k][i] /= size }
            }
        }
        // What is left of a row's own direction is how it takes part in sums of rows that vanish. The rows of a
        // constraint can go when those parts are independent of each other.
        func share(_ i: Int, _ j: Int) -> Double {
            (i == j ? 1 : 0) - parts.reduce(0) { $0 + $1[i] * $1[j] }
        }
        var own: [Int: [Int]] = [:]
        for (i, equation) in equations.enumerated() {
            if let constraint = equation.constraint { own[constraint, default: []].append(i) }
        }
        let spare = own.filter { _, rows in
            let a = share(rows[0], rows[0])
            if rows.count == 1 { return a > 1e-9 }
            let b = share(rows[0], rows[1]), c = share(rows[1], rows[1])
            let half = (a - c) / 2
            return (a + c) / 2 - (half * half + b * b).squareRoot() > 1e-9
        }
        return (rank, spare.keys.sorted())
    }
}

private func dot(_ a: [Double], _ b: [Double]) -> Double {
    a.withUnsafeBufferPointer { a in
        b.withUnsafeBufferPointer { b in
            var sum = 0.0
            for i in 0..<a.count { sum += a[i] * b[i] }
            return sum
        }
    }
}

private func norm(_ a: [Double]) -> Double { dot(a, a).squareRoot() }

private func subtract(_ s: Double, _ b: [Double], from a: inout [Double]) {
    if s == 0 { return }
    a.withUnsafeMutableBufferPointer { a in
        b.withUnsafeBufferPointer { b in
            for i in 0..<a.count { a[i] -= s * b[i] }
        }
    }
}

// MARK: - Solving

public enum SolveResult: Equatable, Sendable {
    case solved(Sketch)
    /// There is no solution. These constraints take part in that. They can be none when a solution would leave a line
    /// or a circle without a size.
    case conflicting([String])
}

extension Sketch {
    /// Moves the points until all constraints hold, starting from the present coordinates. A sketch that is solved
    /// already stays exactly as it is. Must not be used on a sketch with unknown constraints.
    public func solved() -> SolveResult {
        precondition(!hasUnknownConstraint, "this sketch must not be solved")
        let system = SketchSystem(self)
        if system.worst(system.start) <= SketchSystem.solved { return .solved(self) }
        return finish(system, system.minimise(from: system.start))
    }

    private func finish(_ system: SketchSystem, _ q: [Double]) -> SolveResult {
        let rows = system.rows(q)
        if rows.allSatisfy({ abs($0.value) <= SketchSystem.solved }) {
            let moved = system.apply(q, to: self)
            return moved.problems().isEmpty ? .solved(moved) : .conflicting([])
        }
        var stuck: Set<Int> = []
        for (row, equation) in zip(rows, system.equations) where !(abs(row.value) <= SketchSystem.conflicting) {
            if let constraint = equation.constraint { stuck.insert(constraint) }
        }
        return .conflicting(stuck.sorted().map { constraints[$0].id })
    }

    /// Moves points and radii towards the given values as far as the constraints allow. Nil when that fails, or when
    /// the sketch is not solved before.
    func pulled(points: [String: Vec2], radii: [String: Double] = [:]) -> Sketch? {
        if hasUnknownConstraint { return nil }
        let system = SketchSystem(self)
        guard system.worst(system.start) <= SketchSystem.solved else { return nil }
        var pulls: [SketchSystem.Pull] = []
        for (id, target) in points {
            guard let x = system.unknown[id] else { continue }
            pulls.append(SketchSystem.Pull(unknown: x, target: target.x))
            pulls.append(SketchSystem.Pull(unknown: x + 1, target: target.y))
        }
        for (id, target) in radii {
            if let r = system.unknown[id] { pulls.append(SketchSystem.Pull(unknown: r, target: target)) }
        }
        let near = system.minimise(from: system.start, pulls: pulls, steps: 60)
        let q = system.worst(near) <= SketchSystem.solved ? near : system.minimise(from: near, steps: 200)
        guard case .solved(let sketch) = finish(system, q) else { return nil }
        return sketch
    }
}
