import Foundation
import PocketCADCore

extension Conformance {
    /// A case for sketches: a corner to cut when it has an operation, else something for the solver.
    static func checkSketch(_ file: URL) throws -> String? {
        guard case .object(let test) = try JSON(parsing: Array(try Data(contentsOf: file))) else { return "the case is not an object" }
        return try test["operation"] == nil ? checkSolver(test) : checkCorner(test)
    }

    /// One solver case: a sketch, perhaps a change to it, and what the solver must then find. Sketches are read and
    /// changed as documents are, inside a small file around them.
    static func checkSolver(_ test: JSONObject) throws -> String? {
        guard case .object(let stored)? = test["sketch"], case .object(let expected)? = test["expected"], let edit = test["edit"]
        else { return "the case needs a sketch, an edit and what is expected" }
        guard let before = try sketch(stored).freedom(), before.isSolved else { return "the stored sketch is not solved" }

        let start = try sketch(edited(stored, edit))
        switch (start.solved(), expected["status"]?.string) {
        case (.conflicting(let ids), "conflicting"):
            let wanted = names(expected["conflicting"])
            return Set(ids) == wanted ? nil : "conflicting \(ids.sorted()), expected \(wanted.sorted())"
        case (.conflicting(let ids), _): return "no solution was found, because of \(ids.sorted())"
        case (.solved, "conflicting"): return "solved, although there is no solution"
        case (.solved(let sketch), _):
            guard let freedom = sketch.freedom(), let wantedFreedom = expected["dof"]?.double else { return "there is no dof" }
            // This looks at all residuals with the sides of the solved sketch, not with those of the solver's start.
            if !freedom.isSolved { return "a residual is too large" }
            if Double(freedom.count) != wantedFreedom { return "\(freedom.count) degrees of freedom, expected \(wantedFreedom)" }
            let redundant = names(expected["redundant"])
            if Set(freedom.redundant) != redundant {
                return "redundant \(freedom.redundant.sorted()), expected \(redundant.sorted())"
            }
            let isUnchanged = expected["unchanged"] == .bool(true)
            if isUnchanged && sketch != start { return "something has moved" }
            guard case .object(let coordinates)? = expected["coordinates"] else { return "there are no coordinates" }
            for member in coordinates.members {
                guard case .object(let numbers) = member.value else { return "\(member.key) has no coordinates" }
                for number in numbers.members {
                    guard let wanted = number.value.double, let got = value(number.key, of: member.key, in: sketch) else {
                        return "\(member.key) has no \(number.key)"
                    }
                    if !(abs(got - wanted) <= (isUnchanged ? 0 : 1e-6)) {
                        return "\(number.key) of \(member.key) is \(got), expected \(wanted)"
                    }
                }
            }
            return nil
        }
    }

    static func names(_ json: JSON?) -> Set<String> {
        guard case .array(let list)? = json else { return [] }
        return Set(list.compactMap(\.string))
    }

    private static func value(_ key: String, of id: String, in sketch: Sketch) -> Double? {
        switch (sketch.entity(id)?.shape, key) {
        case (.point(let p)?, "x"): p.x
        case (.point(let p)?, "y"): p.y
        case (.circle(_, let r, _)?, "r"): r
        default: nil
        }
    }

    static func sketch(_ json: JSONObject) throws -> Sketch {
        let id = json["id"]?.string ?? ""
        let box = #"{"id":"solid-beside-it","type":"box","x":1,"y":1,"z":1}"#
        let text =
            #"{"format":"pocketcad","version":2,"requires":["sketch"],"features":[\#(box),"#
            + JSON.object(json).formatted() + #"],"root":"solid-beside-it"}"#
        guard let sketch = try Document(parsing: Array(text.utf8)).feature(id)?.sketch else {
            throw CADError(.invalid, "the case holds no sketch")
        }
        return sketch
    }

    private static func edited(_ sketch: JSONObject, _ edit: JSON) throws -> JSONObject {
        guard case .object(let edit) = edit else { return sketch }
        var out = JSONObject()
        for member in sketch.members {
            guard case .array(var items) = member.value else {
                out.append(member.key, member.value)
                continue
            }
            if let new = edit["add"] {
                if member.key == "constraints" { items.append(new) }
            } else if case .object(let set)? = edit["set"] {
                items = items.map { item in
                    guard case .object(let old) = item, old["id"] == edit["id"] else { return item }
                    var changed = JSONObject()
                    for field in old.members { changed.append(field.key, set[field.key] ?? field.value) }
                    for field in set.members where old[field.key] == nil { changed.append(field.key, field.value) }
                    return .object(changed)
                }
            }
            out.append(member.key, .array(items))
        }
        return out
    }
}
