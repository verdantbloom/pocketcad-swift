/// Reads the fields of a sketch. Each problem is phrased to follow "Feature x".
struct SketchReader {
    private(set) var problems: [String] = []
    /// Entities and constraints share one set of ids.
    private var ids: Set<String> = []

    static let known: Set = ["plane", "offset", "entities", "constraints"]

    init() {}

    mutating func sketch(_ o: JSONObject) -> Sketch? {
        let plane = o["plane"]?.string.flatMap { SketchPlane(rawValue: $0) }
        if plane == nil { problems.append("needs \"plane\" to be XY, XZ or YZ, not \(shown(o["plane"]))") }
        let offset = o["offset"] == nil ? 0 : number(o, "offset", in: "")
        var entities: [SketchEntity] = []
        for item in list(o["entities"], "entities") ?? [] {
            if let entity = entity(item) { entities.append(entity) }
        }
        var constraints: [SketchConstraint] = []
        if o["constraints"] != nil {
            for item in list(o["constraints"], "constraints") ?? [] {
                if let constraint = constraint(item) { constraints.append(constraint) }
            }
        }
        guard let plane, let offset, problems.isEmpty else { return nil }
        let sketch = Sketch(plane: plane, offset: offset, entities: entities, constraints: constraints)
        problems = sketch.problems()
        return problems.isEmpty ? sketch : nil
    }

    private mutating func fail<T>(_ problem: String) -> T? {
        problems.append(problem)
        return nil
    }

    private mutating func list(_ json: JSON?, _ name: String) -> [JSON]? {
        guard case .array(let list)? = json else { return fail("needs \"\(name)\" to be a list") }
        return list
    }

    private mutating func id(_ json: JSON, _ what: String) -> (JSONObject, String)? {
        guard case .object(let o) = json, let id = o["id"]?.string, Feature.isID(id) else {
            return fail("has \(what) without a usable id")
        }
        guard ids.insert(id).inserted else { return fail("uses the id \(quoted(id)) more than once in its sketch") }
        return (o, id)
    }

    /// `place` says whose number it is, and ends with a space.
    private mutating func number(_ o: JSONObject, _ name: String, in place: String) -> Double? {
        guard let value = o[name]?.double, value.isFinite else {
            return fail("needs \"\(name)\" \(place)to be a number, not \(shown(o[name]))")
        }
        return value
    }

    private mutating func segments(_ o: JSONObject, _ range: ClosedRange<Int>, in place: String) -> Int? {
        guard let value = number(o, "segments", in: place) else { return nil }
        guard let n = Int(exactly: value), range.contains(n) else {
            return fail("needs \"segments\" \(place)to be a whole number from \(range.lowerBound) to \(range.upperBound)")
        }
        return n
    }

    private mutating func reference(_ o: JSONObject, _ name: String, in place: String) -> String? {
        o[name]?.string ?? fail("needs \"\(name)\" \(place)to name a point")
    }

    private mutating func flag(_ o: JSONObject, _ name: String, default value: Bool, in place: String) -> Bool? {
        switch o[name] {
        case nil: return value
        case .bool(let flag)?: return flag
        default: return fail("needs \"\(name)\" \(place)to be true or false")
        }
    }

    private mutating func entity(_ json: JSON) -> SketchEntity? {
        guard let (o, id) = id(json, "an entity") else { return nil }
        guard let kind = o["type"]?.string.flatMap({ SketchEntity.Kind(rawValue: $0) }) else {
            return fail("has the entity \(quoted(id)) of the unknown type \(shown(o["type"]))")
        }
        let place = "of \(quoted(id)) "
        let isConstruction = flag(o, "construction", default: false, in: place)
        var known: Set = ["id", "type", "construction"]
        var shape: SketchEntity.Shape? = nil
        switch kind {
        case .point:
            known.formUnion(["x", "y"])
            let x = number(o, "x", in: place), y = number(o, "y", in: place)
            if let x, let y { shape = .point(Vec2(x, y)) }
        case .line:
            known.formUnion(["a", "b"])
            let a = reference(o, "a", in: place), b = reference(o, "b", in: place)
            if let a, let b { shape = .line(a: a, b: b) }
        case .circle:
            known.formUnion(["center", "r", "segments"])
            let center = reference(o, "center", in: place), r = number(o, "r", in: place)
            let n = segments(o, Feature.segmentRange, in: place)
            if let center, let r, let n { shape = .circle(center: center, r: r, segments: n) }
        case .arc:
            known.formUnion(["center", "start", "end", "segments"])
            let center = reference(o, "center", in: place), start = reference(o, "start", in: place)
            let end = reference(o, "end", in: place), n = segments(o, Feature.arcSegmentRange, in: place)
            if let center, let start, let end, let n { shape = .arc(center: center, start: start, end: end, segments: n) }
        }
        guard let shape, let isConstruction else { return nil }
        return SketchEntity(id: id, shape: shape, isConstruction: isConstruction, extra: o.without(known))
    }

    private mutating func constraint(_ json: JSON) -> SketchConstraint? {
        guard let (o, id) = id(json, "a constraint") else { return nil }
        guard let word = o["type"]?.string else { return fail("has the constraint \(quoted(id)) without a type") }
        guard let type = ConstraintType(rawValue: word) else {
            // Kept as it is. Nothing else in it is judged.
            return SketchConstraint(id: id, type: nil, refs: [], extra: o.without(["id"]))
        }
        let place = "of \(quoted(id)) "
        let isDriving = flag(o, "driving", default: true, in: place)
        var refs: [String]? = nil
        if case .array(let list)? = o["refs"] {
            let names = list.compactMap(\.string)
            if names.count == list.count { refs = names }
        }
        if refs == nil { problems.append("needs \"refs\" \(place)to be a list of ids") }
        guard let refs, let isDriving else { return nil }
        var known: Set = ["id", "type", "refs", "driving"]
        var value: Double? = nil
        if type.isDimension {
            if isDriving {
                value = number(o, "value", in: place)
                known.insert("value")
            } else if let number = o["value"]?.double, number.isFinite {
                value = number
                known.insert("value")
            }
            // Anything else in a reference dimension's value is not read, and stays with the unknown members.
        }
        return SketchConstraint(id: id, type: type, refs: refs, value: value, isDriving: isDriving, extra: o.without(known))
    }
}
