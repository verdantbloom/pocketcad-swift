/// Rounding and bevelling the corner between two lines of a sketch. The result is made of ordinary curves and
/// constraints, by the rules of the format, so that every app makes the same.
public enum CornerCut: Equatable, Sendable {
    case fillet(r: Double, segments: Int)
    /// `d` goes along the first line and `d2` along the second. Without `d2` both are the same.
    case chamfer(d: Double, d2: Double? = nil)
}

/// Why a corner stays as it is. The names are those of the format.
public enum CornerRefusal: String, Error, Sendable {
    case locked, unsolved, corner, angle, size, tangent

    public var message: String {
        switch self {
        case .locked: "This sketch has a constraint that this app does not know. Delete it to change the sketch here."
        case .unsolved: "The constraints of this sketch do not hold now. Repair them first."
        case .corner:
            "Only a corner where exactly two straight lines meet can be rounded or bevelled. Arcs and construction lines do not "
                + "count, and ends that are only close to each other are no corner."
        case .angle: "These two lines run almost in line, so there is no corner between them."
        case .size: "This size does not fit here: each line must keep a part of its own. Use a smaller size."
        case .tangent: "A tangent constraint holds this corner. Delete that constraint first."
        }
    }
}

extension Sketch {
    /// The sketch with a cut corner, and the constraints with its sizes. No point that was there moves.
    public func cutting(
        _ first: String, _ second: String, _ cut: CornerCut
    ) throws(CornerRefusal) -> (sketch: Sketch, sizes: [String]) {
        if hasUnknownConstraint { throw .locked }
        guard freedom()?.isSolved == true else { throw .unsolved }

        guard first != second, let one = entity(first), let two = entity(second), one.kind == .line, two.kind == .line,
            !one.isConstruction, !two.isConstruction
        else { throw .corner }
        let pairs = one.ends.flatMap { p in two.ends.filter { p == $0 || isJoined(p, $0) }.map { (p, $0) } }
        guard pairs.count == 1 else { throw .corner }
        let (e1, e2) = pairs[0]
        let meeting = entities.filter { !$0.isConstruction }.flatMap(\.ends).count { $0 == e1 || $0 == e2 }
        guard meeting == 2 else { throw .corner }

        func away(_ line: SketchEntity, from end: String) -> (unit: Vec2, size: Double) {
            let d = position(line.ends[0] == end ? line.ends[1] : line.ends[0])! - position(end)!
            return (d / length(d), length(d))
        }
        let (u, room1) = away(one, from: e1), (v, room2) = away(two, from: e2)
        let sine = u.x * v.y - u.y * v.x
        let cosine = u.x * v.x + u.y * v.y
        if abs(sine) < sinDegrees(1) { throw .angle }

        let back: (Double, Double)
        var smallest: Double
        switch cut {
        case .fillet(let r, _):
            let t = r * (1 + cosine) / abs(sine)
            back = (t, t)
            smallest = min(r, t)
        case .chamfer(let d, let d2):
            back = (d, d2 ?? d)
            smallest = min(back.0, back.1)
        }
        smallest = min(smallest, room1 - back.0, room2 - back.1)
        guard smallest > Sketch.same, smallest.isFinite else { throw .size }

        let isHeld = constraints.contains { k in
            k.type == .tangent && k.refs.count == 3 && (k.refs[2] == e1 || k.refs[2] == e2)
                && k.refs[..<2].contains { $0 == first || $0 == second }
        }
        if isHeld { throw .tangent }

        var next = self
        let corner = position(e1)!
        let t1 = next.addPoint(at: corner + u * back.0), t2 = next.addPoint(at: corner + v * back.1)
        for (line, end, new) in [(first, e1, t1), (second, e2, t2)] {
            let i = next.entities.firstIndex { $0.id == line }!
            let ends = next.entities[i].ends.map { $0 == end ? new : $0 }
            next.entities[i].shape = .line(a: ends[0], b: ends[1])
        }

        // Sizes and middles belong to the full side, not to what is left of it.
        var full: [String: String] = [:]
        for i in next.constraints.indices where [.equal, .midpoint].contains(next.constraints[i].type) {
            for line in [one, two] where next.constraints[i].refs.contains(line.id) && full[line.id] == nil {
                let id = next.freeID("l")
                next.entities.append(SketchEntity(id: id, shape: line.shape, isConstruction: true))
                full[line.id] = id
            }
            next.constraints[i].refs = next.constraints[i].refs.map { full[$0] ?? $0 }
        }

        func add(_ type: ConstraintType, _ refs: [String], _ value: Double? = nil) -> String {
            let id = next.freeID("k")
            next.constraints.append(SketchConstraint(id: id, type: type, refs: refs, value: value))
            return id
        }
        _ = add(.pointOn, [e1, first])
        _ = add(.pointOn, [e2, second])
        let sizes: [String]
        switch cut {
        case .fillet(let r, let segments):
            let side = sine > 0 ? r : -r
            let center = next.addPoint(at: next.position(t1)! + Vec2(-u.y, u.x) * side)
            let (start, end) = sine < 0 ? (t1, t2) : (t2, t1)
            let arc = next.freeID("a")
            next.entities.append(SketchEntity(id: arc, shape: .arc(center: center, start: start, end: end, segments: segments)))
            _ = add(.tangent, [first, arc, t1])
            _ = add(.tangent, [second, arc, t2])
            sizes = [add(.radius, [arc], r)]
        case .chamfer:
            next.entities.append(SketchEntity(id: next.freeID("l"), shape: .line(a: t1, b: t2)))
            sizes = [add(.distance, [e1, t1], back.0), add(.distance, [e2, t2], back.1)]
        }
        return (next, sizes)
    }

    /// Lines that end before a corner that they are held to, on the side where they belong. A size that is too large can turn
    /// such a line around, which satisfies every constraint but is not what anybody means.
    func cutLines() -> Set<String> {
        var lines: Set<String> = []
        for k in constraints where k.type == .pointOn && k.isDriving {
            guard let corner = position(k.refs[0]), let line = entity(k.refs[1]), line.kind == .line, !line.isConstruction,
                let a = position(line.ends[0]), let b = position(line.ends[1])
            else { continue }
            let u = a - corner, v = b - corner
            let isBeside = u.x * v.x + u.y * v.y > 0
            // Which end is nearer to the corner must stay so as well.
            if isBeside { lines.insert(line.id + (length(u) < length(v) ? " a " : " b ") + k.refs[0]) }
        }
        return lines
    }

    private func isJoined(_ p: String, _ q: String) -> Bool {
        constraints.contains { $0.type == .coincident && $0.isDriving && Set($0.refs) == [p, q] }
    }

    /// The curves of the corner that was chosen, by itself or by two curves. Nil when neither was chosen. The two are
    /// not always lines, so that the reason can be given when somebody tries.
    func cornerCurves(_ chosen: [String]) -> [String]? {
        let picked = chosen.compactMap(entity)
        guard picked.count == chosen.count, !picked.isEmpty else { return nil }
        if picked.count == 2, picked.allSatisfy({ $0.kind == .line || $0.kind == .arc }) { return chosen }
        guard picked.count == 1, picked[0].kind == .point else { return nil }
        let curves = entities.filter { curve in
            !curve.isConstruction && curve.ends.contains { $0 == chosen[0] || isJoined($0, chosen[0]) }
        }
        return curves.count < 2 ? nil : curves.map(\.id)
    }

    /// Cuts a corner with the first of some usual sizes that fits.
    func cuttingCorner(_ curves: [String], isRound: Bool) throws(Refusal) -> (sketch: Sketch, sizes: [String]) {
        guard curves.count == 2 else { throw Refusal(CornerRefusal.corner.message) }
        for size in [5, 2, 1, 0.5, 0.2, 0.1] {
            do throws(CornerRefusal) {
                return try cutting(curves[0], curves[1], isRound ? .fillet(r: size, segments: segments(curves)) : .chamfer(d: size))
            } catch {
                if error != .size { throw Refusal(error.message) }
            }
        }
        throw Refusal("Even a size of 0.1 mm does not fit here, because the lines are too short.")
    }

    /// As many as a circle has on that part of it.
    private func segments(_ lines: [String]) -> Int {
        let d = lines.compactMap(entity).compactMap { line -> Vec2? in
            let ends = line.ends.compactMap(position)
            return ends.count == 2 ? ends[1] - ends[0] : nil
        }
        guard d.count == 2, let one = entity(lines[0]), let two = entity(lines[1]) else { return 16 }
        // Both seen from the corner on.
        let isTurned = (one.ends[0] == two.ends[0] || one.ends[1] == two.ends[1] || isJoined(one.ends[0], two.ends[0])
            || isJoined(one.ends[1], two.ends[1]))
        let sine = d[0].x * d[1].y - d[0].y * d[1].x, cosine = d[0].x * d[1].x + d[0].y * d[1].y
        let bend = abs(angle(of: Vec2(isTurned ? -cosine : cosine, sine)))
        return max(2, Int((bend / (2 * .pi) * Double(Sketch.newSegments)).rounded(.up)))
    }
}
