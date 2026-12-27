import PocketCADCore

extension Conformance {
    /// One corner case: a sketch, a corner to round or bevel, and the sketch that must come out or the reason against it.
    static func checkCorner(_ test: JSONObject) throws -> String? {
        guard case .object(let stored)? = test["sketch"], case .object(let expected)? = test["expected"],
            case .object(let operation)? = test["operation"], case .array(let list)? = operation["lines"], list.count == 2,
            let first = list[0].string, let second = list[1].string, let cut = cut(operation)
        else { return "the case needs a sketch, an operation and what is expected" }
        let before = try sketch(stored)
        let got: Sketch
        do throws(CornerRefusal) {
            got = try before.cutting(first, second, cut).sketch
        } catch {
            let wanted = expected["reason"]?.string
            return wanted == error.rawValue ? nil : "refused because of \(error.rawValue), expected \(wanted ?? "a sketch")"
        }
        if let reason = expected["reason"]?.string { return "done, expected a refusal because of \(reason)" }
        guard case .object(let after)? = expected["sketch"], let dof = expected["dof"]?.double else { return "no sketch is expected" }
        let wanted = try sketch(after)
        if let problem = difference(got, wanted, old: Set(before.entities.map(\.id) + before.constraints.map(\.id))) { return problem }
        for entity in before.entities where entity.kind == .point && got.entity(entity.id) != entity {
            return "the point \(entity.id) has changed"
        }

        let redundant = names(expected["redundant"])
        for (name, sketch) in [("the start", before), ("the result", got), ("the expected sketch", wanted)] {
            guard let freedom = sketch.freedom(), freedom.isSolved else { return "\(name) is not solved" }
            if Double(freedom.count) != dof { return "\(name) has \(freedom.count) degrees of freedom, expected \(dof)" }
            if Set(freedom.redundant) != redundant { return "\(name) has other redundant constraints" }
        }
        guard case .array(let steps)? = test["then"] ?? .array([]) else { return "\"then\" is not a list" }
        for (n, step) in steps.enumerated() {
            guard case .object(var step) = step else { return "edit \(n) is not an object" }
            step.append("sketch", .object(after))
            if let problem = try checkSolver(step) { return "edit \(n): \(problem)" }
        }
        return nil
    }

    private static func cut(_ operation: JSONObject) -> CornerCut? {
        if operation["type"]?.string == "fillet" {
            guard let r = operation["r"]?.double, let n = operation["segments"]?.double else { return nil }
            return .fillet(r: r, segments: Int(n))
        }
        return operation["d"]?.double.map { .chamfer(d: $0, d2: operation["d2"]?.double) }
    }

    /// Nil when both are equal up to the ids of new things. New points are matched by place, the rest by what it names.
    private static func difference(_ got: Sketch, _ wanted: Sketch, old: Set<String>) -> String? {
        if got.plane != wanted.plane || got.offset != wanted.offset { return "the plane differs" }
        if got.entities.count != wanted.entities.count {
            return "\(got.entities.count) entities, expected \(wanted.entities.count)"
        }
        var name: [String: String] = [:]
        for entity in got.entities {
            guard case .point(let p) = entity.shape else { continue }
            if old.contains(entity.id) {
                name[entity.id] = entity.id
                continue
            }
            let near = wanted.entities.filter { other in
                guard case .point(let q) = other.shape, !old.contains(other.id) else { return false }
                let d = q - p
                return (d.x * d.x + d.y * d.y).squareRoot() <= 1e-9
            }
            if near.count != 1 { return "no single point is expected at \(p)" }
            name[entity.id] = near[0].id
        }
        func renamed(_ id: String) -> String { name[id] ?? id }
        for entity in got.entities where entity.kind != .point {
            let shape: SketchEntity.Shape =
                switch entity.shape {
                case .point: entity.shape
                case .line(let a, let b): .line(a: renamed(a), b: renamed(b))
                case .circle(let c, let r, let n): .circle(center: renamed(c), r: r, segments: n)
                case .arc(let c, let s, let e, let n): .arc(center: renamed(c), start: renamed(s), end: renamed(e), segments: n)
                }
            let twins = wanted.entities.filter { other in
                (other.id == entity.id || !old.contains(other.id) && !old.contains(entity.id))
                    && other.shape == shape && other.isConstruction == entity.isConstruction
            }
            if twins.count != 1 { return "nothing single is expected like the \(entity.kind.rawValue) \(entity.id)" }
            name[entity.id] = twins[0].id
        }
        if Set(name.values).count != wanted.entities.count { return "two entities match the same one" }

        func rule(_ k: SketchConstraint, _ refs: [String]) -> String {
            let value = k.value.map { "\(($0 * 1e9).rounded() / 1e9)" } ?? "-"
            return "\(old.contains(k.id) ? k.id : "new") \(k.type?.rawValue ?? "?") \(refs) \(value) \(k.isDriving)"
        }
        let rules = got.constraints.map { rule($0, $0.refs.map(renamed)) }.sorted()
        let wantedRules = wanted.constraints.map { rule($0, $0.refs) }.sorted()
        return rules == wantedRules ? nil : "constraints \(rules), expected \(wantedRules)"
    }
}
