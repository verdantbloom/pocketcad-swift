/// Looks straight at the plane of a sketch. Screen positions have y pointing down, in points.
public struct SketchCamera: Equatable, Sendable {
    /// The sketch point in the middle of the view.
    public var center = Vec2.zero
    /// Screen points per millimetre.
    public var scale = 4.0
    public var viewSize = Vec2(1, 1)

    public init() {}

    public func screen(_ p: Vec2) -> Vec2 {
        Vec2(viewSize.x / 2 + (p.x - center.x) * scale, viewSize.y / 2 - (p.y - center.y) * scale)
    }

    public func sketch(_ s: Vec2) -> Vec2 {
        Vec2(center.x + (s.x - viewSize.x / 2) / scale, center.y - (s.y - viewSize.y / 2) / scale)
    }

    /// The distance between grid lines: 1, 2 or 5 times a power of ten, and never too narrow for a finger.
    public var gridStep: Double {
        let least = 14 / scale
        let ten = powerOfTen(below: least)
        return [1, 2, 5, 10].map { $0 * ten }.first { $0 >= least * 0.999 } ?? 10 * ten
    }

    /// Shows everything between two corners, with a margin on each side that small views reduce.
    public mutating func fit(_ low: Vec2, _ high: Vec2, margin: Double) {
        guard viewSize.x > 0, viewSize.y > 0 else { return }
        center = low / 2 + high / 2
        let size = high - low
        func room(_ whole: Double) -> Double { max(whole - 2 * margin, 0.6 * whole) }
        let across = min(room(viewSize.x) / max(size.x, 1e-3), room(viewSize.y) / max(size.y, 1e-3))
        scale = min(1e5, max(1e-5, across))
    }

    /// Follows fingers from where they were to where they are. One moves the view, two also zoom it.
    public mutating func drag(from old: [Vec2], to new: [Vec2]) {
        guard old.count == new.count, (1...2).contains(new.count) else { return }
        let count = Double(new.count)
        let before = old.reduce(.zero, +) / count, after = new.reduce(.zero, +) / count
        let held = sketch(before)
        if new.count == 2 {
            let spans = (distance(old[0], old[1]), distance(new[0], new[1]))
            // Fingers that almost touch give no usable distance.
            if min(spans.0, spans.1) > 10 { scale = min(1e5, max(1e-5, scale * spans.1 / spans.0)) }
        }
        // What was under the fingers stays there.
        let now = sketch(after)
        center += held - now
    }
}

/// What to draw of a sketch, in screen positions.
public struct SketchPicture: Equatable, Sendable {
    public enum Style: Sendable {
        case normal
        /// Nothing in the sketch can move any more.
        case settled
        case construction, chosen
        /// Takes part in a conflict, or says what others say already.
        case wrong
        case dimension
        /// What is being drawn just now.
        case preview
    }

    public struct Curve: Equatable, Sendable {
        public let points: [Vec2]
        public let isClosed: Bool
        public let style: Style
    }

    public struct Dot: Equatable, Sendable {
        public let at: Vec2
        public let style: Style
    }

    /// A number or a sign for a constraint.
    public struct Label: Equatable, Sendable {
        public let constraint: String
        public let at: Vec2
        public let text: String
        public let style: Style
    }

    public fileprivate(set) var curves: [Curve] = []
    public fileprivate(set) var dots: [Dot] = []
    public fileprivate(set) var labels: [Label] = []
    /// Where the outline is not closed or not clean.
    public fileprivate(set) var fault: Vec2?
}

/// The view of the open sketch: what it shows, and what fingers do on it.
public struct SketchCanvas: Equatable, Sendable {
    public var camera = SketchCamera()
    /// New points go to the grid.
    public var usesGrid = true
    /// Where the finger is about to put a point.
    public private(set) var aim: Placement?
    /// The middle of the magnifying glass, while a finger covers what it does.
    public private(set) var focus: Vec2?

    private var gesture = Gesture.none

    private enum Gesture: Equatable, Sendable {
        case none
        case aiming
        /// Not moved far enough to be more than a tap.
        case pressing(Vec2, String?)
        case dragging(Vec2)
        /// Moving the view. Stays so until all fingers are gone.
        case viewing
    }

    public init() {}

    // MARK: Fingers

    /// The first finger goes down, or another one, which always means the view.
    public mutating func began(_ s: Vec2, isFirst: Bool, _ editor: inout Editor) {
        guard let mode = editor.mode, let sketch = editor.sketch else { return }
        if !isFirst {
            cancel(&editor)
            gesture = .viewing
        } else if mode.tool == .select {
            gesture = .pressing(s, hit(s, editor))
        } else {
            gesture = .aiming
            aim = snap(s, sketch, mode)
            focus = s
        }
    }

    /// `old` and `new` hold every finger that is down.
    public mutating func moved(from old: [Vec2], to new: [Vec2], _ editor: inout Editor) {
        guard let mode = editor.mode, let sketch = editor.sketch, let s = new.first else { return }
        switch gesture {
        case .none: break
        case .aiming:
            aim = snap(s, sketch, mode)
            focus = s
        case .pressing(let start, let id):
            if distance(start, s) < 8 { return }
            // On a constraint or beside everything, the finger moves the view.
            guard let id, sketch.entity(id) != nil else {
                gesture = .viewing
                camera.drag(from: [start], to: [s])
                return
            }
            editor.beginDrag(id)
            guard editor.isDragging else {
                gesture = .none
                return
            }
            gesture = .dragging(start)
            drag(from: start, to: s, &editor)
        case .dragging(let start): drag(from: start, to: s, &editor)
        case .viewing: camera.drag(from: Array(old.prefix(2)), to: Array(new.prefix(2)))
        }
    }

    private mutating func drag(from start: Vec2, to s: Vec2, _ editor: inout Editor) {
        focus = s
        let from = camera.sketch(start)
        var to = camera.sketch(s)
        // A point goes to the grid, wherever on it the finger took hold.
        if usesGrid, let drag = editor.mode?.drag, let p = drag.before.position(drag.id) {
            to = from + (onGrid(p + (to - from)) - p)
        }
        editor.drag(from: from, to: to)
    }

    /// The last finger goes up.
    public mutating func ended(_ editor: inout Editor) {
        switch gesture {
        case .aiming: if let aim { editor.place(aim) }
        case .pressing(_, let id): editor.choose(id)
        case .dragging: editor.endDrag()
        case .none, .viewing: break
        }
        gesture = .none
        aim = nil
        focus = nil
    }

    public mutating func cancel(_ editor: inout Editor) {
        if case .dragging = gesture { editor.endDrag() }
        gesture = .none
        aim = nil
        focus = nil
    }

    // MARK: Finding and snapping

    /// The nearest thing within reach of a finger: points first, because curves run through them.
    func hit(_ s: Vec2, _ editor: Editor) -> String? {
        guard let sketch = editor.sketch else { return nil }
        var best: (id: String, gap: Double)?
        func consider(_ id: String, _ gap: Double) { if gap < best?.gap ?? 1 { best = (id, gap) } }
        for entity in sketch.entities {
            if case .point(let p) = entity.shape { consider(entity.id, distance(camera.screen(p), s) / 20) }
        }
        if let best { return best.id }
        for label in picture(editor).labels { consider(label.constraint, distance(label.at, s) / 16) }
        for entity in sketch.entities where entity.kind != .point {
            let points = sketch.vertices(of: entity).map(camera.screen)
            for i in points.indices.dropLast(entity.kind == .circle ? 0 : 1) {
                consider(entity.id, Profile.gap(s, points[i], points[(i + 1) % points.count]) / 18)
            }
        }
        return best?.id
    }

    /// Where a point goes when the finger lifts at `s`: onto a point that is there, level with or above the point
    /// before it, or onto the grid.
    func snap(_ s: Vec2, _ sketch: Sketch, _ mode: SketchMode) -> Placement {
        var nearest: (id: String, at: Vec2, gap: Double)?
        for entity in sketch.entities {
            guard case .point(let p) = entity.shape else { continue }
            let gap = distance(camera.screen(p), s)
            if gap < nearest?.gap ?? 18 { nearest = (entity.id, p, gap) }
        }
        if let nearest { return Placement(at: nearest.at, point: nearest.id) }
        var p = camera.sketch(s)
        if usesGrid { p = onGrid(p) }
        if mode.tool == .line, let last = mode.pending.first.flatMap(sketch.position) {
            if abs(p.y - last.y) * camera.scale < 8 { p.y = last.y } else if abs(p.x - last.x) * camera.scale < 8 { p.x = last.x }
        }
        // The grid can lead back to a point that is just out of reach.
        let same = sketch.entities.first { entity in
            guard case .point(let q) = entity.shape else { return false }
            return distance(p, q) <= 1e-3
        }
        if let same { return Placement(at: sketch.position(same.id)!, point: same.id) }
        return Placement(at: p)
    }

    private func onGrid(_ p: Vec2) -> Vec2 {
        let step = camera.gridStep
        func round(_ v: Double) -> Double {
            // Dividing by a whole number keeps 0.1 what it should be.
            step >= 1 ? (v / step).rounded() * step : (v / step).rounded() / (1 / step).rounded()
        }
        return Vec2(round(p.x), round(p.y))
    }

    // MARK: Drawing

    /// Shows the sketch, what is behind it, and at least 40 mm around the middle.
    public mutating func fit(_ sketch: Sketch, behind: [(Vec2, Vec2)]) {
        var low = Vec2(-40, -40), high = Vec2(40, 40)
        let points = sketch.entities.flatMap { entity -> [Vec2] in
            if case .point(let p) = entity.shape { return [p] }
            return sketch.vertices(of: entity)
        }
        for p in points + behind.flatMap({ [$0.0, $0.1] }) where p.x.isFinite && p.y.isFinite {
            low = Vec2(min(low.x, p.x), min(low.y, p.y))
            high = Vec2(max(high.x, p.x), max(high.y, p.y))
        }
        // Dimensions stand outside the sketch.
        camera.fit(low, high, margin: 52)
    }

    public func picture(_ editor: Editor) -> SketchPicture {
        var out = SketchPicture()
        guard let mode = editor.mode, let sketch = editor.sketch else { return out }
        let wrong = Set((mode.freedom?.redundant ?? []) + (editor.refused?.constraints ?? []))
        let isSettled = mode.freedom?.count == 0
        func style(_ entity: SketchEntity) -> SketchPicture.Style {
            if mode.chosen.contains(entity.id) || mode.pending.contains(entity.id) { return .chosen }
            // What a chosen constraint is about.
            if mode.chosen.contains(where: { sketch.constraint($0)?.refs.contains(entity.id) == true }) { return .chosen }
            if entity.isConstruction { return .construction }
            return isSettled ? .settled : .normal
        }
        for entity in sketch.entities {
            if case .point(let p) = entity.shape {
                out.dots.append(SketchPicture.Dot(at: camera.screen(p), style: style(entity)))
            } else {
                out.curves.append(
                    SketchPicture.Curve(
                        points: sketch.vertices(of: entity).map(camera.screen), isClosed: entity.kind == .circle,
                        style: style(entity)))
            }
        }
        let pieces = out.curves.flatMap { curve -> [(Vec2, Vec2)] in
            let p = curve.points
            return zip(p, p.dropFirst()) + (curve.isClosed && p.count > 1 ? [(p[p.count - 1], p[0])] : [])
        }
        var layout = LabelLayout(
            curves: pieces, dots: out.dots.map(\.at), viewSize: camera.viewSize, count: sketch.constraints.count)
        // Short dimensions first, so that long ones go around them, and signs where there is room left.
        for constraint in inOrder(sketch) {
            let style: SketchPicture.Style =
                mode.chosen.contains(constraint.id) ? .chosen : wrong.contains(constraint.id) ? .wrong : .dimension
            addLabels(constraint, sketch, style, &layout, &out)
        }
        // A sketch without any curves is just empty, not wrong.
        if let place = mode.fault?.place, sketch.entities.contains(where: { $0.kind != .point }), mode.pending.isEmpty {
            out.fault = camera.screen(place)
        }
        addPreview(sketch, mode, &out)
        return out
    }

    private func middle(_ entity: SketchEntity, _ sketch: Sketch) -> Vec2 {
        if case .point(let p) = entity.shape { return camera.screen(p) }
        let points = sketch.vertices(of: entity)
        if points.count == 2 { return camera.screen(points[0] / 2 + points[1] / 2) }
        return camera.screen(points[entity.kind == .circle ? points.count / 8 : points.count / 2])
    }

    private func inOrder(_ sketch: Sketch) -> [SketchConstraint] {
        func rank(_ constraint: SketchConstraint) -> Double {
            guard let type = constraint.type, type.isDimension else { return .infinity }
            return type == .angle ? 0 : abs(sketch.measure(constraint) ?? 0)
        }
        return sketch.constraints.enumerated().map { (rank($0.element), $0.offset, $0.element) }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }

    private func addLabels(
        _ constraint: SketchConstraint, _ sketch: Sketch, _ style: SketchPicture.Style, _ layout: inout LabelLayout,
        _ out: inout SketchPicture
    ) {
        guard let type = constraint.type else { return }
        let used = constraint.refs.compactMap(sketch.entity)
        guard let first = used.first else { return }
        func add(_ text: String, _ options: [LabelLayout.Option]) {
            guard let best = layout.place(text, options) else { return }
            for (a, b) in best.lines { out.curves.append(SketchPicture.Curve(points: [a, b], isClosed: false, style: style)) }
            out.labels.append(SketchPicture.Label(constraint: constraint.id, at: best.at, text: text, style: style))
        }
        guard type.isDimension else {
            let sign = constraint.isDriving ? type.sign : "(\(type.sign))"
            let curves = used.filter { $0.kind != .point }
            for entity in curves.isEmpty ? [first] : curves { add(sign, LabelLayout.around(middle(entity, sketch))) }
            return
        }

        let value = (constraint.isDriving ? constraint.value : nil) ?? sketch.measure(constraint) ?? 0
        let size = Sketch.text(of: value)
        let prefix = type == .radius ? "R " : type == .diameter ? "⌀ " : ""
        let number = prefix + size + (type == .angle ? "°" : "")
        let text = constraint.isDriving ? number : "(\(number))"
        let a = middle(first, sketch)
        guard used.count > 1 else {
            // From the centre to the rim.
            let c = first.points.first.flatMap(sketch.position).map(camera.screen) ?? a
            add(text, LabelLayout.along(c, a))
            return
        }
        if used[1].kind == .point || first.kind != .point {
            let b = middle(used[1], sketch)
            switch type {
            case .distanceX:
                let y = layout.middle.y > (a.y + b.y) / 2 ? min(a.y, b.y) : max(a.y, b.y)
                add(text, layout.beside(Vec2(a.x, y), Vec2(b.x, y), from: a, b, across: Vec2(0, 1)))
            case .distanceY:
                let x = layout.middle.x >= (a.x + b.x) / 2 ? min(a.x, b.x) : max(a.x, b.x)
                add(text, layout.beside(Vec2(x, a.y), Vec2(x, b.y), from: a, b, across: Vec2(-1, 0)))
            case .angle: add(text, [LabelLayout.Option(at: (a + b) / 2)] + LabelLayout.around((a + b) / 2))
            default:
                let d = b - a
                add(text, layout.beside(a, b, from: a, b, across: length(d) > 0 ? Vec2(d.y, -d.x) / length(d) : Vec2(0, -1)))
            }
            return
        }
        // From a point straight to a line.
        let ends = sketch.vertices(of: used[1]).map(camera.screen)
        let d = ends[1] - ends[0], w = a - ends[0]
        let t = (d.x * w.x + d.y * w.y) / max(d.x * d.x + d.y * d.y, 1e-12)
        add(text, LabelLayout.along(a, ends[0] + d * t))
    }

    private func addPreview(_ sketch: Sketch, _ mode: SketchMode, _ out: inout SketchPicture) {
        guard let aim else { return }
        out.dots.append(SketchPicture.Dot(at: camera.screen(aim.at), style: aim.point == nil ? .preview : .chosen))
        let points = mode.pending.compactMap(sketch.position)
        guard let first = points.first else { return }
        func add(_ points: [Vec2], isClosed: Bool = false) {
            out.curves.append(SketchPicture.Curve(points: points.map(camera.screen), isClosed: isClosed, style: .preview))
        }
        switch mode.tool {
        case .line: add([first, aim.at])
        case .rectangle: add([first, Vec2(aim.at.x, first.y), aim.at, Vec2(first.x, aim.at.y)], isClosed: true)
        case .circle, .arc:
            var trial = Sketch()
            let a = trial.addPoint(at: first)
            if mode.tool == .circle {
                try? trial.addCircle(center: a, through: aim.at)
            } else if points.count == 1 {
                add([first, aim.at])
            } else {
                let b = trial.addPoint(at: points[1])
                try? trial.addArc(a, b, through: aim.at)
            }
            if let curve = trial.entities.last, curve.kind != .point {
                add(trial.vertices(of: curve), isClosed: curve.kind == .circle)
            }
        case .select, .point: break
        }
    }
}

extension ConstraintType {
    /// One letter or sign beside a curve.
    var sign: String {
        switch self {
        case .coincident: "C"
        case .pointOn: "O"
        case .horizontal: "H"
        case .vertical: "V"
        case .parallel: "∥"
        case .perpendicular: "⊥"
        case .equal: "="
        case .tangent: "T"
        case .symmetric: "S"
        case .midpoint: "M"
        default: "F"
        }
    }
}

extension RenderBuffers {
    /// The edges of the solid, looked at along the normal of a plane.
    public func edges(on plane: SketchPlane) -> [(Vec2, Vec2)] {
        func place(_ i: Int) -> Vec2 {
            plane.local(origin + Vec3(Double(edges[i]), Double(edges[i + 1]), Double(edges[i + 2]))).point
        }
        return stride(from: 0, to: edges.count - 5, by: 6).map { (place($0), place($0 + 3)) }
            .filter { distance($0.0, $0.1) > Sketch.same }
    }
}
