/// A flat drawing on one of the base planes: points, curves between them, and constraints. Points carry the
/// geometry. The stored coordinates count; a solver only runs after a change.
public struct Sketch: Equatable, Sendable {
    public var plane: SketchPlane
    /// Moves the plane along its normal.
    public var offset: Double
    public var entities: [SketchEntity]
    public var constraints: [SketchConstraint]

    public init(
        plane: SketchPlane = .xy, offset: Double = 0, entities: [SketchEntity] = [], constraints: [SketchConstraint] = []
    ) {
        self.plane = plane
        self.offset = offset
        self.entities = entities
        self.constraints = constraints
    }

    /// The one length that separates "the same place" from "apart", in millimetres.
    static let same = 1e-6

    public func entity(_ id: String) -> SketchEntity? { entities.first { $0.id == id } }
    public func constraint(_ id: String) -> SketchConstraint? { constraints.first { $0.id == id } }

    /// Where a point is. Nil when `id` is not a point.
    public func position(_ id: String) -> Vec2? {
        guard case .point(let p)? = entity(id)?.shape else { return nil }
        return p
    }

    /// Such a sketch must not be solved, so it can only be looked at.
    public var hasUnknownConstraint: Bool { constraints.contains { $0.type == nil } }
}

public enum SketchPlane: String, CaseIterable, Sendable {
    case xy = "XY"
    case xz = "XZ"
    case yz = "YZ"

    /// The place in space of a sketch point at height `w` along the normal.
    public func world(_ p: Vec2, _ w: Double) -> Vec3 {
        switch self {
        case .xy: Vec3(p.x, p.y, w)
        case .xz: Vec3(p.x, 0 - w, p.y)
        case .yz: Vec3(w, p.x, p.y)
        }
    }

    /// The reverse: sketch x and y, and the height along the normal.
    public func local(_ p: Vec3) -> (point: Vec2, height: Double) {
        switch self {
        case .xy: (Vec2(p.x, p.y), p.z)
        case .xz: (Vec2(p.x, p.z), 0 - p.y)
        case .yz: (Vec2(p.y, p.z), p.x)
        }
    }
}

public struct SketchEntity: Equatable, Sendable {
    public enum Shape: Equatable, Sendable {
        case point(Vec2)
        case line(a: String, b: String)
        case circle(center: String, r: Double, segments: Int)
        /// Counter-clockwise from `start` to `end`.
        case arc(center: String, start: String, end: String, segments: Int)
    }

    public enum Kind: String, Sendable { case point, line, circle, arc }

    public var id: String
    public var shape: Shape
    /// Construction curves take part in constraints, but not in the outline.
    public var isConstruction: Bool
    public var extra: JSONObject

    public init(id: String, shape: Shape, isConstruction: Bool = false, extra: JSONObject = JSONObject()) {
        self.id = id
        self.shape = shape
        self.isConstruction = isConstruction
        self.extra = extra
    }

    public var kind: Kind {
        switch shape {
        case .point: .point
        case .line: .line
        case .circle: .circle
        case .arc: .arc
        }
    }

    /// The points where a line or an arc begins and ends.
    public var ends: [String] {
        switch shape {
        case .point, .circle: []
        case .line(let a, let b): [a, b]
        case .arc(_, let start, let end, _): [start, end]
        }
    }

    /// All points this entity refers to.
    public var points: [String] {
        switch shape {
        case .point: []
        case .line(let a, let b): [a, b]
        case .circle(let center, _, _): [center]
        case .arc(let center, let start, let end, _): [center, start, end]
        }
    }
}

public enum ConstraintType: String, CaseIterable, Sendable {
    case coincident
    case pointOn = "point_on"
    case horizontal, vertical, parallel, perpendicular, equal, tangent, symmetric, midpoint, fix
    case distance
    case distanceX = "distance_x"
    case distanceY = "distance_y"
    case radius, diameter, angle

    enum ValueRule { case none, positive, any }

    var valueRule: ValueRule {
        switch self {
        case .distance, .radius, .diameter: .positive
        case .distanceX, .distanceY, .angle: .any
        default: .none
        }
    }

    /// Has a number to edit.
    public var isDimension: Bool { valueRule != .none }

    /// Whether the references may be of these kinds, in this order.
    func accepts(_ kinds: [SketchEntity.Kind]) -> Bool {
        func isCurve(_ i: Int) -> Bool { kinds[i] == .circle || kinds[i] == .arc }
        func isPoint(_ i: Int) -> Bool { kinds[i] == .point }
        func isLine(_ i: Int) -> Bool { kinds[i] == .line }
        switch (self, kinds.count) {
        case (.fix, 1): return isPoint(0)
        case (.horizontal, 1), (.vertical, 1): return isLine(0)
        case (.radius, 1), (.diameter, 1): return isCurve(0)
        case (.coincident, 2), (.horizontal, 2), (.vertical, 2), (.distanceX, 2), (.distanceY, 2):
            return isPoint(0) && isPoint(1)
        case (.pointOn, 2): return isPoint(0) && !isPoint(1)
        case (.parallel, 2), (.perpendicular, 2), (.angle, 2): return isLine(0) && isLine(1)
        case (.equal, 2): return isLine(0) && isLine(1) || isCurve(0) && isCurve(1)
        case (.tangent, 2): return !isPoint(0) && isCurve(1)
        case (.tangent, 3): return !isPoint(0) && isCurve(1) && isPoint(2)
        case (.symmetric, 3): return isPoint(0) && isPoint(1) && (isPoint(2) || isLine(2))
        case (.midpoint, 2): return isPoint(0) && isLine(1)
        case (.distance, 2): return isPoint(0) && (isPoint(1) || isLine(1))
        default: return false
        }
    }
}

public struct SketchConstraint: Equatable, Sendable {
    public var id: String
    /// Nil for a type that this app does not know. `extra` then holds everything else, "type" included.
    public var type: ConstraintType?
    public var refs: [String]
    /// Millimetres, or degrees for an angle. Nil where the type has none, or for a reference dimension.
    public var value: Double?
    /// False for a reference dimension, which only measures.
    public var isDriving: Bool
    public var extra: JSONObject

    public init(
        id: String, type: ConstraintType?, refs: [String], value: Double? = nil, isDriving: Bool = true,
        extra: JSONObject = JSONObject()
    ) {
        self.id = id
        self.type = type
        self.refs = refs
        self.value = value
        self.isDriving = isDriving
        self.extra = extra
    }
}

// MARK: - Rules

extension Sketch {
    /// Everything that breaks a rule of the format, each phrased to follow "Feature x". `SketchReader` has checked
    /// the types of the fields, the ids and the ranges of `segments` before.
    func problems() -> [String] {
        var problems: [String] = []
        let byID = index()
        func place(_ id: String) -> Vec2? {
            guard case .point(let p)? = byID[id]?.shape else { return nil }
            return p
        }
        for entity in entities {
            let name = quoted(entity.id)
            if let wrong = entity.points.first(where: { place($0) == nil }) {
                problems.append(
                    "has the \(entity.kind.rawValue) \(name) that uses \(quoted(wrong)), which is not a point of the sketch")
                continue
            }
            switch entity.shape {
            case .point: break
            case .line(let a, let b):
                if !(distance(place(a)!, place(b)!) > Sketch.same) { problems.append("has the line \(name) without a length") }
            case .circle(_, let r, _):
                if !(r > Sketch.same) { problems.append("has the circle \(name) without a radius") }
            case .arc(let center, let start, let end, _):
                let c = place(center)!, s = place(start)!, e = place(end)!
                if !(distance(c, s) > Sketch.same) {
                    problems.append("has the arc \(name) without a radius")
                } else if !(distance(s, e) > Sketch.same) {
                    problems.append("has the arc \(name) that ends where it starts")
                } else if !(abs(distance(c, s) - distance(c, e)) <= Sketch.same) {
                    problems.append("has the arc \(name) with ends at different distances from its center")
                }
            }
        }
        for constraint in constraints {
            if let problem = Sketch.problem(of: constraint, byID) {
                problems.append("has the constraint \(quoted(constraint.id)) that \(problem)")
            }
        }
        return problems
    }

    func index() -> [String: SketchEntity] {
        Dictionary(entities.map { ($0.id, $0) }) { first, _ in first }
    }

    private static func problem(of constraint: SketchConstraint, _ byID: [String: SketchEntity]) -> String? {
        guard let type = constraint.type else { return nil }
        let refs = constraint.refs
        if let wrong = refs.first(where: { byID[$0] == nil }) {
            return "uses \(quoted(wrong)), which is not in the sketch"
        }
        if Set(refs).count != refs.count { return "uses the same thing twice" }
        let used = refs.map { byID[$0]! }
        if !type.accepts(used.map(\.kind)) {
            let kinds = used.map(\.kind.rawValue).joined(separator: ", ")
            return "cannot use \(kinds.isEmpty ? "nothing" : kinds) for \(type.rawValue)"
        }
        if type == .tangent {
            let one = used[0].ends, two = used[1].ends
            if refs.count == 3 {
                if !one.contains(refs[2]) && !two.contains(refs[2]) { return "touches at a point where neither curve ends" }
            } else if one.contains(where: two.contains) {
                return "must name the point where the two curves meet"
            }
        }
        if constraint.isDriving && type.isDimension {
            guard let value = constraint.value else { return "has no \"value\"" }
            if type.valueRule == .positive && !(value > 0) { return "needs a \"value\" greater than 0" }
        }
        return nil
    }

    func isAllowed(_ constraint: SketchConstraint) -> Bool { Sketch.problem(of: constraint, index()) == nil }
}

func distance(_ a: Vec2, _ b: Vec2) -> Double { length(b - a) }

func length(_ v: Vec2) -> Double {
    let sum = v.x * v.x + v.y * v.y
    return sum.squareRoot()
}

// MARK: - Curves as straight pieces

extension Sketch {
    /// The vertices of a curve by the rule of the format: from the first end of a line or arc to the second, or once
    /// around a circle. `place` says where points are. The sketch must be valid.
    static func vertices(of shape: SketchEntity.Shape, place: (String) -> Vec2) -> [Vec2] {
        switch shape {
        case .point: return []
        case .line(let a, let b): return [place(a), place(b)]
        case .circle(let center, let r, let n):
            let c = place(center)
            return (0..<n).map { k in
                let degrees = 360 * Double(k) / Double(n)
                return Vec2(c.x + r * cosDegrees(degrees), c.y + r * sinDegrees(degrees))
            }
        case .arc(let center, let start, let end, let n):
            let c = place(center), s = place(start), e = place(end)
            let r = distance(c, s)
            let (first, sweep) = arcAngles(center: c, start: s, end: e)
            let between = (1..<max(1, n)).map { k -> Vec2 in
                let (sine, cosine) = sineAndCosine(first + sweep * Double(k) / Double(n))
                return Vec2(c.x + r * cosine, c.y + r * sine)
            }
            return [s] + between + [e]
        }
    }

    public func vertices(of entity: SketchEntity) -> [Vec2] {
        Sketch.vertices(of: entity.shape) { position($0) ?? .zero }
    }

    /// Where an arc starts and how far it runs counter-clockwise, in radians.
    static func arcAngles(center: Vec2, start: Vec2, end: Vec2) -> (first: Double, sweep: Double) {
        let first = angle(of: start - center)
        var sweep = angle(of: end - center) - first
        if sweep <= 0 { sweep += 2 * .pi }
        return (first, sweep)
    }
}

// MARK: - Writing

extension Sketch {
    func write(to o: inout JSONObject) {
        o.append("plane", .string(plane.rawValue))
        if offset != 0 { o.append("offset", JSON(offset)) }
        o.append("entities", .array(entities.map { .object($0.json) }))
        o.append("constraints", .array(constraints.map { .object($0.json) }))
    }
}

extension SketchEntity {
    fileprivate var json: JSONObject {
        var o = JSONObject()
        o.append("id", .string(id))
        o.append("type", .string(kind.rawValue))
        switch shape {
        case .point(let p):
            o.append("x", JSON(p.x))
            o.append("y", JSON(p.y))
        case .line(let a, let b):
            o.append("a", .string(a))
            o.append("b", .string(b))
        case .circle(let center, let r, let segments):
            o.append("center", .string(center))
            o.append("r", JSON(r))
            o.append("segments", JSON(Double(segments)))
        case .arc(let center, let start, let end, let segments):
            o.append("center", .string(center))
            o.append("start", .string(start))
            o.append("end", .string(end))
            o.append("segments", JSON(Double(segments)))
        }
        if isConstruction { o.append("construction", .bool(true)) }
        for member in extra.members { o.append(member.key, member.value) }
        return o
    }
}

extension SketchConstraint {
    fileprivate var json: JSONObject {
        var o = JSONObject()
        o.append("id", .string(id))
        if let type {
            o.append("type", .string(type.rawValue))
            o.append("refs", .array(refs.map { .string($0) }))
            if let value { o.append("value", JSON(value)) }
            if !isDriving { o.append("driving", .bool(false)) }
        }
        for member in extra.members { o.append(member.key, member.value) }
        return o
    }
}
