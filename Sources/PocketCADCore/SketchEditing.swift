/// Changes to a sketch. Each keeps it valid and, where it was solved before, solved. What cannot be is refused with a
/// reason in plain words, without names of points or curves.
extension Sketch {
    /// Vertices of a new circle. An arc gets as many as a circle of its size would have there.
    static let newSegments = 64

    /// Empty except for a fixed point at (0, 0), because the format has no origin of its own.
    static func starting(on plane: SketchPlane) -> Sketch {
        Sketch(
            plane: plane, entities: [SketchEntity(id: "origin", shape: .point(.zero))],
            constraints: [SketchConstraint(id: "origin-fix", type: .fix, refs: ["origin"])])
    }

    func freeID(_ letter: String) -> String {
        let used = Set(entities.map(\.id) + constraints.map(\.id))
        return (1...).lazy.map { "\(letter)\($0)" }.first { !used.contains($0) }!
    }

    // MARK: Solving after a change

    /// Solves after a change. When that is impossible the change is refused, unless `isLenient`: then the coordinates
    /// stay as they are, so that a sketch that came without a solution can be repaired bit by bit.
    mutating func settle(isLenient: Bool = false) throws(Refusal) {
        switch solved() {
        case .solved(let sketch): self = sketch
        case .conflicting(let ids):
            if isLenient && problems().isEmpty { return }
            throw refusal(ids)
        }
    }

    private func refusal(_ ids: [String]) -> Refusal {
        let all = ids.compactMap { constraint($0) }.map { describe($0) }
        if all.isEmpty { return Refusal("This would leave a line or a circle without a size.") }
        if all.count == 1 { return Refusal("This constraint cannot hold here: \(all[0]).", constraints: ids) }
        let list = all.dropLast().joined(separator: ", ") + " and " + all.last!
        return Refusal("These constraints cannot all hold together: \(list).", constraints: ids)
    }

    // MARK: Drawing

    mutating func addPoint(at p: Vec2) -> String {
        let id = freeID("p")
        entities.append(SketchEntity(id: id, shape: .point(p)))
        return id
    }

    @discardableResult
    private mutating func addCurve(_ letter: String, _ shape: SketchEntity.Shape) throws(Refusal) -> String {
        let curve = SketchEntity(id: freeID(letter), shape: shape)
        entities.append(curve)
        if !problems().isEmpty { throw Refusal("The points are too close together.") }
        return curve.id
    }

    /// Adds a line. When it lies exactly level or upright, it gets the constraint to stay so, unless that would only
    /// repeat what others say.
    @discardableResult
    mutating func addLine(_ a: String, _ b: String) throws(Refusal) -> String {
        let id = try addCurve("l", .line(a: a, b: b))
        guard let p = position(a), let q = position(b) else { return id }
        if abs(p.y - q.y) <= SketchSystem.solved { addUnlessRedundant(.horizontal, [id]) }
        if abs(p.x - q.x) <= SketchSystem.solved { addUnlessRedundant(.vertical, [id]) }
        return id
    }

    private mutating func addUnlessRedundant(_ type: ConstraintType, _ refs: [String]) {
        let new = SketchConstraint(id: freeID("k"), type: type, refs: refs)
        var next = self
        next.constraints.append(new)
        let before = freedom()?.redundant.count ?? 0
        if let after = next.freedom(), after.redundant.count <= before { self = next }
    }

    /// Four lines between two opposite corners.
    mutating func addRectangle(_ a: String, _ c: String) throws(Refusal) {
        guard let p = position(a), let q = position(c) else { return }
        if min(abs(p.x - q.x), abs(p.y - q.y)) <= Sketch.same {
            throw Refusal("A rectangle needs two corners that are neither level nor upright to each other.")
        }
        let b = addPoint(at: Vec2(q.x, p.y)), d = addPoint(at: Vec2(p.x, q.y))
        try addLine(a, b)
        try addLine(b, c)
        try addLine(c, d)
        try addLine(d, a)
    }

    /// `rim` is a point of the sketch on the circle, if there is one.
    mutating func addCircle(center: String, through p: Vec2, rim: String? = nil) throws(Refusal) {
        guard let c = position(center) else { return }
        let id = try addCurve("c", .circle(center: center, r: distance(c, p), segments: Sketch.newSegments))
        if let rim, rim != center { addUnlessRedundant(.pointOn, [rim, id]) }
    }

    /// An arc between two points that passes through `m`.
    mutating func addArc(_ a: String, _ b: String, through m: Vec2) throws(Refusal) {
        guard let s = position(a), let e = position(b) else { return }
        let u = e - s, v = m - s
        let cross = u.x * v.y - u.y * v.x
        let uu = u.x * u.x + u.y * u.y, vv = v.x * v.x + v.y * v.y
        // Almost straight means a huge circle.
        guard abs(cross) > 1e-3 * uu else { throw Refusal("An arc needs a third point beside the line between its ends.") }
        let x = (v.y * uu - u.y * vv) / (2 * cross), y = (u.x * vv - v.x * uu) / (2 * cross)
        let center = addPoint(at: Vec2(s.x + x, s.y + y))
        // Counter-clockwise, so the arc passes on the right of the way from its start to its end.
        let (from, to) = cross < 0 ? (a, b) : (b, a)
        let sweep = Sketch.arcAngles(center: position(center)!, start: position(from)!, end: position(to)!).sweep
        let n = (sweep / (2 * .pi) * Double(Sketch.newSegments)).rounded(.up)
        try addCurve("a", .arc(center: center, start: from, end: to, segments: max(2, Int(n))))
    }

    // MARK: Changing

    /// Deletes entities and constraints. Curves go with their points, constraints with what they refer to, and points
    /// go when they only served what was deleted, unless they are fixed.
    mutating func delete(_ ids: Set<String>) {
        var gone = ids
        for entity in entities where entity.points.contains(where: ids.contains) { gone.insert(entity.id) }
        let left = entities.filter { !gone.contains($0.id) }
        let inUse = Set(left.flatMap(\.points))
        let isFixed = Set(constraints.filter { $0.type == .fix && !gone.contains($0.id) }.flatMap(\.refs))
        for entity in entities where gone.contains(entity.id) {
            for point in entity.points where !inUse.contains(point) && !isFixed.contains(point) { gone.insert(point) }
        }
        entities.removeAll { gone.contains($0.id) }
        constraints.removeAll { gone.contains($0.id) || $0.refs.contains(where: gone.contains) }
    }

    /// Turns curves into construction curves, or back when all of them are.
    mutating func toggleConstruction(_ ids: [String]) {
        let chosen = entities.indices.filter { ids.contains(entities[$0].id) && entities[$0].kind != .point }
        let isOn = !chosen.allSatisfy { entities[$0].isConstruction }
        for i in chosen { entities[i].isConstruction = isOn }
    }

    /// Puts a point at exact coordinates and lets the rest follow.
    mutating func movePoint(_ id: String, to p: Vec2) throws(Refusal) {
        guard let i = entities.firstIndex(where: { $0.id == id }) else { return }
        entities[i].shape = .point(p)
        try settle(holding: SketchConstraint(id: "", type: .fix, refs: [id]), "The constraints do not allow this place.")
    }

    mutating func setRadius(_ id: String, to r: Double) throws(Refusal) {
        guard let i = entities.firstIndex(where: { $0.id == id }), case .circle(let center, _, let n) = entities[i].shape
        else { return }
        guard r > Sketch.same else { throw Refusal("The radius must be greater than 0.") }
        entities[i].shape = .circle(center: center, r: r, segments: n)
        try settle(
            holding: SketchConstraint(id: "", type: .radius, refs: [id], value: r), "The constraints do not allow this radius.")
    }

    private mutating func settle(holding extra: SketchConstraint, _ reason: String) throws(Refusal) {
        var held = self
        held.constraints.append(extra)
        switch held.solved() {
        case .solved(var sketch):
            sketch.constraints.removeLast()
            self = sketch
        case .conflicting(let ids): throw Refusal(reason, constraints: ids.filter { $0 != extra.id })
        }
    }

    mutating func setSegments(_ id: String, to value: Double) throws(Refusal) {
        guard let i = entities.firstIndex(where: { $0.id == id }) else { return }
        let range = entities[i].kind == .arc ? Feature.arcSegmentRange : Feature.segmentRange
        guard let n = Int(exactly: value), range.contains(n) else {
            throw Refusal("Segments must be a whole number from \(range.lowerBound) to \(range.upperBound).")
        }
        switch entities[i].shape {
        case .circle(let center, let r, _): entities[i].shape = .circle(center: center, r: r, segments: n)
        case .arc(let center, let start, let end, _):
            entities[i].shape = .arc(center: center, start: start, end: end, segments: n)
        default: break
        }
    }

    // MARK: Constraints

    mutating func add(_ constraint: SketchConstraint) throws(Refusal) {
        var new = constraint
        new.id = freeID("k")
        constraints.append(new)
        try settle()
    }

    /// A number for a dimension. One that only measured becomes a rule by that.
    mutating func setValue(_ value: Double, of id: String) throws(Refusal) {
        guard let i = constraints.firstIndex(where: { $0.id == id }), let type = constraints[i].type, type.isDimension
        else { return }
        guard value.isFinite else { throw Refusal("\(type.words) is too large.") }
        if type.valueRule == .positive && !(value > 0) { throw Refusal("\(type.words) must be greater than 0.") }
        constraints[i].value = value
        constraints[i].isDriving = true
        // What stood there while it only measured, if that was no number.
        constraints[i].extra = constraints[i].extra.without(["value"])
        let before = cutLines()
        try settle()
        if !before.isSubset(of: cutLines()) {
            throw Refusal(
                "This size does not fit: a line next to a rounded or bevelled corner would be used up. Use another size, or change "
                    + "the size of that corner first.")
        }
    }

    /// Lets a constraint only measure, or makes it a rule again with what it measures now.
    mutating func setDriving(_ isDriving: Bool, of id: String) throws(Refusal) {
        guard let i = constraints.firstIndex(where: { $0.id == id }) else { return }
        if !isDriving {
            constraints[i].isDriving = false
            return try settle(isLenient: true)
        }
        if constraints[i].type?.isDimension == true {
            guard let value = measure(constraints[i]) else { return }
            return try setValue(value, of: id)
        }
        constraints[i].isDriving = true
        try settle()
    }

    /// The present size of what a dimension is about. Nil for other constraints.
    public func measure(_ constraint: SketchConstraint) -> Double? {
        let refs = constraint.refs
        guard let type = constraint.type, type.isDimension, let first = refs.first.flatMap(entity) else { return nil }
        let second = refs.count > 1 ? entity(refs[1]) : nil
        func ends(_ line: SketchEntity) -> (Vec2, Vec2)? {
            guard line.kind == .line, let a = position(line.ends[0]), let b = position(line.ends[1]) else { return nil }
            return (a, b)
        }
        switch type {
        case .radius: return radius(of: first)
        case .diameter: return radius(of: first).map { 2 * $0 }
        case .angle:
            guard let second, let one = ends(first), let two = ends(second) else { return nil }
            let u = one.1 - one.0, v = two.1 - two.0
            return PocketCADCore.angle(of: Vec2(u.x * v.x + u.y * v.y, u.x * v.y - u.y * v.x)) * 180 / .pi
        default:
            guard let second, let p = position(first.id) else { return nil }
            if let line = ends(second) {
                let d = line.1 - line.0, w = p - line.0
                return abs(d.x * w.y - d.y * w.x) / length(d)
            }
            guard let q = position(second.id) else { return nil }
            return type == .distanceX ? q.x - p.x : type == .distanceY ? q.y - p.y : distance(p, q)
        }
    }

    /// Of a circle or an arc.
    public func radius(of entity: SketchEntity) -> Double? {
        switch entity.shape {
        case .circle(_, let r, _): return r
        case .arc(let center, let start, _, _):
            guard let c = position(center), let s = position(start) else { return nil }
            return distance(c, s)
        default: return nil
        }
    }

    /// The constraints that would fit the chosen entities, dimensions with their present size. The order in which they
    /// were chosen counts where it makes a difference. Constraints that are there already are left out.
    public func offers(for chosen: [String]) -> [SketchConstraint] {
        guard (1...3).contains(chosen.count), !hasUnknownConstraint else { return [] }
        let picked = chosen.compactMap(entity)
        guard picked.count == chosen.count else { return [] }
        var offers: [SketchConstraint] = []
        for type in ConstraintType.allCases {
            var orders = Sketch.orders(of: chosen)
            // The size of a line is the distance between its ends.
            if picked.count == 1, picked[0].kind == .line, [.distance, .distanceX, .distanceY].contains(type) {
                orders = Sketch.orders(of: picked[0].ends)
            }
            // Curves that share an end touch there.
            if type == .tangent, picked.count == 2, let shared = picked[0].ends.first(where: picked[1].ends.contains) {
                orders = orders.map { $0 + [shared] }
            }
            for refs in orders {
                var offer = SketchConstraint(id: "", type: type, refs: refs)
                if type.isDimension { offer.value = measure(offer) }
                if let value = offer.value {
                    if type.valueRule == .positive && value <= Sketch.same { continue }
                    // Read from left to right and upwards.
                    if type != .angle && value < 0 { continue }
                }
                if !isAllowed(offer) { continue }
                let isThere = constraints.contains { $0.type == type && Set($0.refs) == Set(refs) }
                if !isThere { offers.append(offer) }
                break
            }
        }
        return offers
    }

    private static func orders(of ids: [String]) -> [[String]] {
        if ids.count <= 1 { return [ids] }
        // The given order comes first.
        return ids.indices.flatMap { i -> [[String]] in
            var rest = ids
            let first = rest.remove(at: i)
            return orders(of: rest).map { [first] + $0 }
        }
    }

    // MARK: Words

    /// For example "Distance 30 mm".
    public func describe(_ constraint: SketchConstraint) -> String {
        guard let type = constraint.type else { return "Unknown constraint" }
        guard type.isDimension else { return constraint.isDriving ? type.words : type.words + " (off)" }
        let value = constraint.isDriving ? constraint.value : measure(constraint)
        let words = value.map { "\(type.words) \(Sketch.text(of: $0))\(type == .angle ? "°" : " mm")" } ?? type.words
        return constraint.isDriving ? words : words + " (measured)"
    }

    /// A number for the screen, with at most three places after the point.
    public static func text(of value: Double) -> String {
        guard abs(value) < 1e12 else { return JSON.text(of: value.isFinite ? value : 0) }
        let rounded = (value * 1000).rounded() / 1000
        return JSON.text(of: rounded == 0 ? 0 : rounded)
    }
}

extension ConstraintType {
    public var words: String {
        switch self {
        case .coincident: "Same place"
        case .pointOn: "Point on curve"
        case .horizontal: "Horizontal"
        case .vertical: "Vertical"
        case .parallel: "Parallel"
        case .perpendicular: "Right angle"
        case .equal: "Equal size"
        case .tangent: "Tangent"
        case .symmetric: "Symmetric"
        case .midpoint: "Midpoint"
        case .fix: "Fixed"
        case .distance: "Distance"
        case .distanceX: "Horizontal distance"
        case .distanceY: "Vertical distance"
        case .radius: "Radius"
        case .diameter: "Diameter"
        case .angle: "Angle"
        }
    }
}

extension SketchFreedom {
    public var words: String {
        switch count {
        case 0: "0 degrees of freedom: fully constrained"
        case 1: "1 degree of freedom left"
        default: "\(count) degrees of freedom left"
        }
    }
}
