/// What a finger does on a sketch.
public enum SketchTool: String, CaseIterable, Sendable {
    case select, point, line, rectangle, circle, arc
}

/// Where something is to be drawn.
public struct Placement: Equatable, Sendable {
    public var at: Vec2
    /// The point of the sketch that is there already.
    public var point: String?

    public init(at: Vec2, point: String? = nil) {
        self.at = at
        self.point = point
    }
}

/// The sketch that is open for drawing.
public struct SketchMode: Equatable, Sendable {
    /// The feature.
    public let id: String
    public internal(set) var tool = SketchTool.select
    /// Points of a shape that is not complete yet, such as the first corner of a rectangle.
    public var pending: [String] { begun?.points ?? [] }
    var begun: Begun?
    /// Entities or constraints, in the order in which they were chosen.
    public internal(set) var chosen: [String] = []
    /// Nil when the sketch has a constraint that this app does not know.
    public internal(set) var freedom: SketchFreedom?
    /// Why the curves cannot be filled yet.
    public internal(set) var fault: ProfileFault?
    var drag: Drag?

    struct Begun: Equatable, Sendable {
        let tool: SketchTool
        var points: [String]
        /// Those that were drawn for this shape, and make no sense without it.
        var drawn: [String]
    }

    struct Drag: Equatable, Sendable {
        let id: String
        let number: Int
        let before: Sketch
    }

    init(id: String) { self.id = id }
}

extension Editor {
    /// The sketch that is open.
    public var sketch: Sketch? { mode.flatMap { document.feature($0.id)?.sketch } }
    public var isDragging: Bool { mode?.drag != nil }

    // MARK: Opening and closing

    public mutating func newSketch(on plane: SketchPlane) {
        var next = document
        let id = next.addSketch(on: plane)
        refused = nil
        history.record(next)
        openSketch(id)
    }

    public mutating func openSketch(_ id: String) {
        guard document.feature(id)?.sketch != nil else { return }
        history.endMerging()
        selected = id
        refused = nil
        mode = SketchMode(id: id)
        lookAtSketch()
    }

    public mutating func closeSketch() {
        dropPending()
        history.endMerging()
        mode = nil
        refused = nil
    }

    public mutating func setTool(_ tool: SketchTool) {
        dropPending()
        history.endMerging()
        refused = nil
        mode?.tool = tool
        if tool != .select { mode?.chosen = [] }
    }

    /// Works out what the panel says about the open sketch, after every change of it.
    mutating func lookAtSketch() {
        guard let sketch else {
            mode = nil
            return
        }
        let ids = Set(sketch.entities.map(\.id) + sketch.constraints.map(\.id))
        mode?.chosen.removeAll { !ids.contains($0) }
        if mode?.pending.allSatisfy(ids.contains) == false { mode?.begun = nil }
        mode?.freedom = sketch.freedom()
        do throws(ProfileFault) {
            _ = try sketch.profile()
            mode?.fault = nil
        } catch {
            mode?.fault = error
        }
    }

    // MARK: Changing

    /// Changes the open sketch in one step for undo. `begun` is what then waits for more points.
    @discardableResult
    private mutating func changeSketch(
        merging: History.Merging? = nil, begun: SketchMode.Begun? = nil, canRepair: Bool = false,
        _ change: (inout Sketch) throws(Refusal) -> Void
    ) -> Bool {
        guard let id = mode?.id, var next = sketch else { return false }
        do throws(Refusal) {
            if next.hasUnknownConstraint && !canRepair {
                throw Refusal(
                    "This sketch has a constraint that this app does not know. Delete it to change the sketch here.",
                    constraints: next.constraints.filter { $0.type == nil }.map(\.id))
            }
            try change(&next)
            var document = self.document
            try document.setSketch(next, of: id)
            refused = nil
            mode?.begun = begun
            history.record(document, merging: merging, begun: begun)
            lookAtSketch()
            return true
        } catch {
            refused = Problem(feature: id, field: nil, message: error.message, constraints: error.constraints)
            return false
        }
    }

    // MARK: Drawing

    /// Takes the next point of what the tool draws.
    public mutating func place(_ placement: Placement) {
        guard let mode, let sketch, placement.at.x.isFinite, placement.at.y.isFinite else { return }
        let first = mode.pending
        /// The last point of a circle or an arc only gives a size, so nothing is added for it.
        func point(in sketch: inout Sketch) -> String { placement.point ?? sketch.addPoint(at: placement.at) }

        switch (mode.tool, first.count) {
        case (.select, _): break
        case (.point, _):
            if placement.point == nil { changeSketch { (s) throws(Refusal) in _ = s.addPoint(at: placement.at) } }
        case (.line, 1...):
            // Back on the last point: the chain is done.
            if placement.point == first[0] {
                history.endMerging()
                self.mode?.begun = nil
                return
            }
            // It also ends where it meets something that is there already.
            let next = placement.point == nil
                ? SketchMode.Begun(tool: .line, points: [sketch.freeID("p")], drawn: []) : nil
            changeSketch(begun: next) { (s) throws(Refusal) in
                let end = point(in: &s)
                try s.addLine(first[0], end)
                try s.settle(isLenient: true)
            }
        case (.rectangle, 1...):
            changeSketch { (s) throws(Refusal) in
                let corner = point(in: &s)
                try s.addRectangle(first[0], corner)
                try s.settle(isLenient: true)
            }
        case (.circle, 1...):
            changeSketch { (s) throws(Refusal) in
                try s.addCircle(center: first[0], through: placement.at, rim: placement.point)
                try s.settle(isLenient: true)
            }
        case (.arc, 2...):
            changeSketch { (s) throws(Refusal) in
                try s.addArc(first[0], first[1], through: placement.at)
                try s.settle(isLenient: true)
            }
        default:
            // The first point, or the second one of an arc.
            var begun = mode.begun ?? SketchMode.Begun(tool: mode.tool, points: [], drawn: [])
            if let id = placement.point, !sketch.hasUnknownConstraint {
                if first.contains(id) { return }
                begun.points.append(id)
                self.mode?.begun = begun
                return
            }
            let new = sketch.freeID("p")
            begun.points.append(new)
            begun.drawn.append(new)
            changeSketch(begun: begun) { (s) throws(Refusal) in _ = s.addPoint(at: placement.at) }
        }
    }

    /// Forgets a shape that was begun, with those of its points that nothing uses.
    private mutating func dropPending() {
        guard let begun = mode?.begun, let sketch else { return }
        mode?.begun = nil
        let inUse = Set(sketch.entities.flatMap(\.points) + sketch.constraints.flatMap(\.refs))
        let left = Set(begun.drawn).subtracting(inUse)
        if !left.isEmpty { changeSketch { (s) throws(Refusal) in s.delete(left) } }
    }

    // MARK: Choosing and dragging

    /// Adds something to what is chosen, or takes it away again. Nil clears it all.
    public mutating func choose(_ id: String?) {
        history.endMerging()
        refused = nil
        guard let id else {
            mode?.chosen = []
            return
        }
        if let at = mode?.chosen.firstIndex(of: id) {
            mode?.chosen.remove(at: at)
        } else if sketch?.constraint(id) != nil {
            // A constraint is chosen alone, to see and change it.
            mode?.chosen = [id]
        } else {
            let sketch = self.sketch
            mode?.chosen.removeAll { sketch?.constraint($0) != nil }
            mode?.chosen.append(id)
        }
    }

    public mutating func beginDrag(_ id: String) {
        guard let sketch, sketch.entity(id) != nil else { return }
        // Says why when nothing may be moved.
        if sketch.hasUnknownConstraint {
            changeSketch { (_) throws(Refusal) in }
            return
        }
        history.endMerging()
        refused = nil
        drags += 1
        mode?.drag = SketchMode.Drag(id: id, number: drags, before: sketch)
    }

    /// Moves what is being dragged, and lets the rest follow as the constraints want it. The whole way of the finger
    /// is one step for undo.
    public mutating func drag(from start: Vec2, to end: Vec2) {
        guard let drag = mode?.drag, let entity = drag.before.entity(drag.id), let sketch else { return }
        var points: [String: Vec2] = [:]
        var radii: [String: Double] = [:]
        switch entity.shape {
        case .point(let p): points[drag.id] = p + (end - start)
        case .circle(let center, _, _):
            if let c = drag.before.position(center) { radii[drag.id] = max(distance(c, end), 1e-3) }
        default: for id in entity.points { points[id] = drag.before.position(id).map { $0 + (end - start) } }
        }
        guard let moved = sketch.pulled(points: points, radii: radii), moved != sketch else { return }
        changeSketch(merging: .drag(drag.number)) { (s) throws(Refusal) in s = moved }
    }

    public mutating func endDrag() {
        mode?.drag = nil
        history.endMerging()
    }

    // MARK: Constraints and numbers

    public mutating func add(_ constraint: SketchConstraint) {
        let id = sketch?.freeID("k")
        let isDone = changeSketch { (s) throws(Refusal) in try s.add(constraint) }
        // The next thing to do with a dimension is to change its number.
        if isDone, let id { mode?.chosen = constraint.type?.isDimension == true ? [id] : [] }
    }

    /// A corner is chosen, by itself or by its two lines.
    public var hasChosenCorner: Bool { mode.flatMap { sketch?.cornerCurves($0.chosen) } != nil }

    /// Rounds or bevels the chosen corner, and chooses its sizes, to change them next.
    public mutating func cutCorner(isRound: Bool) {
        guard let mode, let curves = sketch?.cornerCurves(mode.chosen) else { return }
        var sizes: [String] = []
        let isDone = changeSketch { (s) throws(Refusal) in
            let done = try s.cuttingCorner(curves, isRound: isRound)
            s = done.sketch
            sizes = done.sizes
        }
        if isDone { self.mode?.chosen = sizes }
    }

    /// A number of the open sketch that can be typed.
    public enum SketchNumber: Hashable, Sendable {
        case x, y, radius, segments, value

        public var name: String {
            switch self {
            case .x: "X"
            case .y: "Y"
            case .radius: "Radius"
            case .segments: "Segments"
            case .value: "Value"
            }
        }
    }

    public func value(of number: SketchNumber, of id: String) -> Double? {
        guard let sketch else { return nil }
        switch (number, sketch.entity(id)?.shape) {
        case (.value, _):
            guard let constraint = sketch.constraint(id) else { return nil }
            return constraint.isDriving ? constraint.value : sketch.measure(constraint)
        case (.x, .point(let p)?): return p.x
        case (.y, .point(let p)?): return p.y
        case (.radius, .circle(_, let r, _)?): return r
        case (.segments, .circle(_, _, let n)?), (.segments, .arc(_, _, _, let n)?): return Double(n)
        default: return nil
        }
    }

    /// Takes a number when it is complete: solving for every digit would let the shape jump about.
    public mutating func enter(_ text: String, as number: SketchNumber, of id: String) {
        guard let value = Editor.number(text) else {
            refused = Problem(
                feature: mode?.id, field: nil, message: "\(number.name) must be a number, such as 12.5.", constraints: [])
            return
        }
        refused = nil
        if value == self.value(of: number, of: id), sketch?.constraint(id)?.isDriving != false { return }
        guard value.isFinite, abs(value) <= 1e7 else {
            refused = Problem(feature: mode?.id, field: nil, message: "\(number.name) is too large.", constraints: [])
            return
        }
        changeSketch { (s) throws(Refusal) in
            switch number {
            case .value: try s.setValue(value, of: id)
            case .x: if let p = s.position(id) { try s.movePoint(id, to: Vec2(value, p.y)) }
            case .y: if let p = s.position(id) { try s.movePoint(id, to: Vec2(p.x, value)) }
            case .radius: try s.setRadius(id, to: value)
            case .segments: try s.setSegments(id, to: value)
            }
        }
    }

    public mutating func setDriving(_ isDriving: Bool, of id: String) {
        changeSketch { (s) throws(Refusal) in try s.setDriving(isDriving, of: id) }
    }

    public mutating func toggleConstruction() {
        guard let chosen = mode?.chosen else { return }
        changeSketch { (s) throws(Refusal) in s.toggleConstruction(chosen) }
    }

    /// Deletes what is chosen, or one thing.
    public mutating func deleteInSketch(_ id: String? = nil) {
        guard let chosen = id.map({ [$0] }) ?? mode?.chosen, !chosen.isEmpty, let sketch else { return }
        // Unknown constraints may always go. That is how such a sketch can be used again.
        let isRepair = chosen.allSatisfy { sketch.constraint($0) != nil }
        changeSketch(canRepair: isRepair) { (s) throws(Refusal) in
            s.delete(Set(chosen))
            if !s.hasUnknownConstraint { try s.settle(isLenient: true) }
        }
    }

    // MARK: Solids

    public mutating func addPad(of sketch: String) {
        var made: String?
        if change(sketch, { (d) throws(Refusal) in made = try d.addPad(of: sketch) }) { selected = made }
    }

    public mutating func addPocket(of sketch: String) {
        var made: String?
        // The bounds only help to choose the way to cut, so they may be those of the last solid that worked.
        let bounds = solid?.bounds
        if change(sketch, { (d) throws(Refusal) in made = try d.addPocket(of: sketch, bounds: bounds) }) { selected = made }
    }

    public mutating func flip(_ pad: String) { change(pad) { (d) throws(Refusal) in try d.flip(pad) } }

    public mutating func setPlane(_ plane: SketchPlane, of id: String) {
        change(id) { (d) throws(Refusal) in try d.setPlane(plane, of: id) }
    }
}
