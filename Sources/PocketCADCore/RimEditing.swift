/// Rounding and bevelling the edges of solids. The format does that on a prism, before it is moved or combined. The
/// person using the app chooses an edge of what is on screen; these functions find the prism that it comes from.
extension Document {
    var places: [String: Int] {
        Dictionary(features.enumerated().map { ($1.id, $0) }) { first, _ in first }
    }

    /// What a prism is there for, which decides what its edges are called.
    enum PrismRole {
        case solid
        /// Cut away: a pocket.
        case tool
        /// A pad joined to something else.
        case boss
    }

    /// Follows the prism `id` through rounds, bevels and moves to the first boolean that uses it.
    func role(of id: String) -> PrismRole {
        var wanted = id
        for feature in features where feature.inputs.contains(wanted) {
            guard case .boolean(let operation, let inputs) = feature.kind, inputs.count > 1 else {
                wanted = feature.id
                continue
            }
            if inputs[0] == wanted { return .solid }
            return operation == .subtract ? .tool : operation == .union ? .boss : .solid
        }
        return .solid
    }

    /// A pad that goes down from its sketch more than up, as that of a pocket cut from above does.
    private func goesDown(_ prism: Feature) -> Bool {
        guard case .pad(_, let h, let h2) = prism.kind else { return false }
        return role(of: prism.id) == .tool ? h2 >= h : h2 > h
    }

    /// Where the outline of a prism can be treated, the most usual place first.
    func rimPlaces(of prism: Feature) -> [Rim.Place] {
        guard prism.type == .pad else { return [.top, .bottom] }
        let isDown = goesDown(prism)
        return switch role(of: prism.id) {
        case .tool: isDown ? [.mouth, .bottom] : [.foot, .top]
        case .boss: isDown ? [.bottom, .mouth, .top] : [.top, .foot, .bottom]
        case .solid: [.top, .bottom]
        }
    }

    func words(for place: Rim.Place, of prism: Feature) -> String {
        if prism.type == .pad {
            let role = role(of: prism.id), isDown = goesDown(prism)
            switch (role, place) {
            case (.tool, .mouth) where isDown, (.tool, .foot) where !isDown: return "Pocket opening"
            case (.tool, .bottom) where isDown, (.tool, .top) where !isDown: return "Pocket floor"
            case (.boss, .foot) where !isDown, (.boss, .mouth) where isDown: return "Foot of the boss"
            case (_, .mouth), (_, .foot): return "At the sketch, wider"
            default: break
            }
        }
        var plane = SketchPlane.xy
        if case .pad(let sketch, _, _) = prism.kind, let own = feature(sketch)?.sketch?.plane { plane = own }
        return switch (plane, place.isUpper) {
        case (.xy, true): "Top"
        case (.xy, false): "Bottom"
        case (.xz, true): "Front end"
        case (.xz, false): "Back end"
        case (.yz, true): "Right end"
        case (.yz, false): "Left end"
        }
    }

    // MARK: Finding the prism

    /// The prisms that `id` is made of, the newest first. For a pocket only what is cut away, because that is what the
    /// pocket adds.
    public func rimTargets(of id: String) -> [String] {
        if let tool = pocketTool(of: id) { return [tool.id] }
        guard let at = index(of: id) else { return [] }
        var wanted: Set = [id]
        var found: [String] = []
        for feature in features[...at].reversed() where wanted.contains(feature.id) {
            if PrismState(feature) != nil { found.append(feature.id) } else { wanted.formUnion(feature.inputs) }
        }
        return found
    }

    /// Why nothing of this feature can be rounded.
    func reasonAgainstRims(on id: String) -> String {
        switch feature(id)?.type {
        case .sphere: "A sphere has no edge that could be rounded or bevelled."
        case .sketch: "A sketch has no solid edges. Make a pad or a pocket first, or round the corners in the sketch itself."
        default: "Nothing in \"\(id)\" has an edge that can be rounded or bevelled."
        }
    }

    // MARK: Adding

    /// Sizes to begin with: the first one that fits.
    private static let startSizes = [2, 1, 0.5, 0.2, 0.1]

    /// Puts a round or a bevel on a solid, below everything that uses it, so that moves and booleans stay as they are.
    /// Without `place` the most usual place with room for it is taken.
    public mutating func addRim(
        _ type: FeatureType, on id: String, at place: Rim.Place? = nil, wall: String? = nil
    ) throws(Refusal) -> String {
        guard feature(id) != nil else { throw missing(id) }
        guard let prism = rimTargets(of: id).first.flatMap(feature) else { throw Refusal(reasonAgainstRims(on: id)) }
        let outline: PrismOutline
        do throws(CADError) {
            outline = try features.outline(of: prism, places)
        } catch {
            throw Refusal(error.message)
        }
        // The last of those that are there already.
        var tail = prism.id
        for feature in features where feature.rim?.input == tail { tail = feature.id }

        var edges = Rim.Edges.all
        if let wall, prism.type == .pad, outline.loops.count > 1 { edges = .loops([wall]) }
        let new = freeID(type.rawValue)
        for place in place.map({ [$0] }) ?? rimPlaces(of: prism) {
            for size in Document.startSizes {
                let shape: Rim.Shape = type == .round ? .round(r: size, segments: 8) : .bevel(d: size, d2: nil)
                var next = self
                next.insert(Feature(id: new, kind: .rim(Rim(input: tail, place: place, shape: shape, edges: edges))), after: tail)
                // Which places go together does not depend on the size.
                guard (try? next.checkRims()) != nil, let chain = next.features.chain(to: new, next.places) else { break }
                if (try? RimmedPrism(prism.id, outline, chain.rims.map { ($0.id, $0.rim!) })) != nil {
                    self = next
                    return new
                }
            }
        }
        throw Refusal(
            "No \(type.rawValue) of 0.1 mm or more fits here. The edges may be treated already, or the outline has corners that "
                + "are too small for it.")
    }

    /// Everything that used `id` uses the new feature instead.
    private mutating func insert(_ new: Feature, after id: String) {
        guard let at = index(of: id) else { return }
        // A solid that is not part of the result yet becomes the result, as every new feature does.
        let isShown = root == id || !isUsedByRoot(id)
        for i in features.indices where features[i].inputs.contains(id) {
            features[i].setInputs(features[i].inputs.map { $0 == id ? new.id : $0 })
        }
        features.insert(new, at: at + 1)
        if isShown { root = new.id }
    }

    private func isUsedByRoot(_ id: String) -> Bool {
        var needed: Set = [root]
        for feature in features.reversed() where needed.contains(feature.id) { needed.formUnion(feature.inputs) }
        return needed.contains(id)
    }

    // MARK: Changing

    /// The rules of the format for which rounds and bevels go together.
    private func checkRims() throws(Refusal) {
        var prisms: [String: PrismState] = [:]
        for feature in features {
            guard let rim = feature.rim else {
                prisms[feature.id] = PrismState(feature)
                continue
            }
            guard var prism = prisms[rim.input] else {
                throw Refusal(
                    "\"\(feature.id)\" cannot use \"\(rim.input)\". Only a box, cylinder, extrusion or pad has edges to round or "
                        + "bevel, before it is moved or combined.")
            }
            if prism.type != .pad && rim.place.isAtPlane {
                throw Refusal("\"\(feature.id)\" is at the plane of a sketch, so it needs a pad.")
            }
            if prism.add(rim) != nil {
                throw Refusal("\"\(feature.id)\" does not go together with another round or bevel on the same solid.")
            }
            prisms[feature.id] = prism
        }
    }

    /// Puts a round or bevel on another solid. Names of edges mean nothing on another prism, so there all are taken.
    mutating func setPrism(_ new: String, of at: Int) throws(Refusal) {
        let places = places
        var next = self
        next.features[at].setInputs([new])
        for i in features.indices[at...] {
            guard var rim = next.features[i].rim, let old = features.chain(to: features[i].id, places)?.prism.id,
                next.features.chain(to: features[i].id, places)?.prism.id != old
            else { continue }
            rim.edges = .all
            next.features[i].kind = .rim(rim)
        }
        try next.checkRims()
        self = next
    }

    public mutating func setPlace(_ place: Rim.Place, of id: String) throws(Refusal) {
        guard let at = index(of: id), var rim = features[at].rim else { throw missing(id) }
        rim.place = place
        var next = self
        next.features[at].kind = .rim(rim)
        do throws(Refusal) {
            try next.checkRims()
        } catch {
            throw Refusal("Another round or bevel of the same solid is in the way there. Change or delete that one first.")
        }
        self = next
    }

    public enum EdgeChoice: String, CaseIterable, Sendable { case all, loops, sides }

    /// Chooses by whole outlines or by single sides, beginning with what is chosen now.
    public mutating func setEdgeChoice(_ choice: EdgeChoice, of id: String) throws(Refusal) {
        guard let at = index(of: id), var rim = features[at].rim, let options = rimOptions(of: id) else { throw missing(id) }
        func names(_ edges: [RimOptions.Edge]) throws(Refusal) -> [String] {
            if edges.isEmpty { throw Refusal("This solid has nothing of that kind to choose from.") }
            let chosen = edges.filter(\.isChosen)
            return (chosen.isEmpty ? edges : chosen).map { $0.names[0] }
        }
        switch choice {
        case .all: rim.edges = .all
        case .loops: rim.edges = .loops(try names(options.loops))
        case .sides: rim.edges = .sides(try names(options.sides))
        }
        features[at].kind = .rim(rim)
    }

    /// Adds an outline or a side to the chosen ones, or takes it away. `wall` is the name of any side of it. Names that the outline does not have any more are dropped.
    public mutating func toggleEdge(_ wall: String, of id: String) throws(Refusal) {
        guard let at = index(of: id), var rim = features[at].rim, let options = rimOptions(of: id) else { throw missing(id) }
        let old = rim.edges.names
        func toggled(_ edges: [RimOptions.Edge]) throws(Refusal) -> [String] {
            let chosen = edges.filter { $0.isChosen != $0.names.contains(wall) }
            if chosen.isEmpty { throw Refusal("At least one edge has to stay chosen. To have none, delete this step.") }
            // Those from before keep their name and order, so that a file changes as little as possible.
            var names: [String] = []
            for name in old {
                guard let edge = chosen.first(where: { $0.names.contains(name) }), !names.contains(where: edge.names.contains)
                else { continue }
                names.append(name)
            }
            return names + chosen.filter { !names.contains(where: $0.names.contains) }.map { $0.names[0] }
        }
        switch rim.edges {
        case .all:
            // The only outline there is stays chosen.
            guard options.loops.count > 1, options.loops.contains(where: { $0.names.contains(wall) }) else { return }
            rim.edges = .loops(try toggled(options.loops))
        case .loops: rim.edges = .loops(try toggled(options.loops))
        case .sides: rim.edges = .sides(try toggled(options.sides))
        }
        features[at].kind = .rim(rim)
    }

    /// Forgets chosen edges that the outline does not have any more. Without any left, all edges are taken.
    public mutating func dropLostEdges(of id: String) throws(Refusal) {
        guard let at = index(of: id), var rim = features[at].rim, let options = rimOptions(of: id) else { throw missing(id) }
        let known = Set(options.sides.flatMap(\.names))
        let left = rim.edges.names.filter(known.contains)
        switch rim.edges {
        case .all: return
        case .loops: rim.edges = left.isEmpty ? .all : .loops(left)
        case .sides: rim.edges = left.isEmpty ? .all : .sides(left)
        }
        features[at].kind = .rim(rim)
    }

    // MARK: What there is to choose from

    /// Everything to show for a round or bevel. None of the words are names from the document.
    public struct RimOptions: Equatable, Sendable {
        public struct Place: Equatable, Sendable {
            public let place: Rim.Place
            public let words: String
        }

        public struct Edge: Equatable, Sendable {
            /// The walls it consists of. The first one stands for it.
            public let names: [String]
            public let words: String
            public let isChosen: Bool
        }

        public let place: String
        public let places: [Place]
        public let choice: EdgeChoice
        /// Only pads have outlines that can be chosen as a whole.
        public let loops: [Edge]
        public let sides: [Edge]
        /// How many of the chosen edges are gone.
        public let lost: Int
    }

    /// Nil when `id` is no round or bevel. Without a usable outline there are no edges to choose.
    public func rimOptions(of id: String) -> RimOptions? {
        let index = places
        guard let rim = feature(id)?.rim, let prism = features.chain(to: id, index)?.prism else { return nil }
        var offered = rimPlaces(of: prism)
        if !offered.contains(rim.place) { offered.append(rim.place) }
        let outline = try? features.outline(of: prism, index)
        let loops = outline?.loops ?? []
        let names = loops.map { loop in
            var seen: Set<String> = []
            return loop.curves.filter { seen.insert($0).inserted }
        }
        let choice: EdgeChoice =
            switch rim.edges {
            case .all: .all
            case .loops: .loops
            case .sides: .sides
            }
        let named = Set(rim.edges.names)

        var sides: [RimOptions.Edge] = []
        for loop in names {
            let isWhole = choice == .all || choice == .loops && loop.contains(where: named.contains)
            for name in loop {
                sides.append(
                    RimOptions.Edge(
                        names: [name], words: "\(sides.count + 1): \(sideWords(name, of: prism))",
                        isChosen: choice == .sides ? named.contains(name) : isWhole))
            }
        }
        let isHole = loops.map { !Polygon.isCounterClockwise($0.vertices) }
        let whole = loops.indices.map { l in
            let number = isHole[...l].count { $0 == isHole[l] }
            let word = isHole[l] ? "Hole \(number)" : isHole.count { !$0 } > 1 ? "Outline \(number)" : "Outline"
            let x = loops[l].vertices.map(\.x), y = loops[l].vertices.map(\.y)
            let size = "\(Sketch.text(of: x.max()! - x.min()!)) × \(Sketch.text(of: y.max()! - y.min()!)) mm"
            return RimOptions.Edge(
                names: names[l], words: "\(word), \(size)", isChosen: choice == .all || names[l].contains(where: named.contains))
        }
        return RimOptions(
            place: words(for: rim.place, of: prism),
            places: offered.map { RimOptions.Place(place: $0, words: words(for: $0, of: prism)) },
            choice: choice, loops: prism.type == .pad ? whole : [], sides: sides,
            lost: outline == nil ? 0 : named.subtracting(names.joined()).count)
    }

    private func sideWords(_ name: String, of prism: Feature) -> String {
        switch prism.kind {
        case .box: return ["x-": "Left", "x+": "Right", "y-": "Front", "y+": "Back"][name] ?? "Side"
        case .extrude(let points, _):
            let k = Int(name) ?? 0
            return "Point \(k + 1) to \((k + 1) % points.count + 1)"
        case .pad(let id, _, _):
            guard let sketch = feature(id)?.sketch, let curve = sketch.entity(name) else { return "Side" }
            if let r = sketch.radius(of: curve) { return "\(curve.kind == .arc ? "Arc" : "Circle") R \(Sketch.text(of: r))" }
            let ends = curve.ends.compactMap(sketch.position)
            return ends.count == 2 ? "Line \(Sketch.text(of: distance(ends[0], ends[1]))) mm" : "Side"
        default: return "All around"
        }
    }

    // MARK: Tapping on the solid

    /// What a tap on the solid means for rounding.
    struct PickedEdge: Equatable, Sendable {
        /// The prism that the tapped surface comes from, or the feature itself when that is none.
        let prism: String
        /// Nil when the tap was not near an end of the walls.
        var place: Rim.Place? = nil
        var wall: String? = nil
        /// In plain words why the edge at this place cannot be rounded.
        var problem: String? = nil
    }

    /// Nil when the solid on screen is older than the document and has parts that are gone.
    func edge(at hit: SurfaceHit) -> PickedEdge? {
        struct Side {
            let prism: Feature
            /// Set on the surface of a round or bevel.
            let rim: Rim?
            let wall: String?
            let end: Rim.Place?
        }
        let index = places
        func side(_ face: FaceName?) -> Side? {
            guard let face, let owner = feature(face.feature), let prism = features.chain(to: face.feature, index)?.prism
            else { return nil }
            return Side(
                prism: prism, rim: owner.rim, wall: PrismOutline.wall(of: face.face, on: prism.type),
                end: owner.rim?.place ?? PrismOutline.end(of: face.face))
        }
        guard let owner = feature(hit.face.feature) else { return nil }
        guard let own = side(hit.face) else {
            return PickedEdge(prism: owner.id, problem: reasonAgainstRims(on: owner.id))
        }
        guard let next = side(hit.neighbour) else {
            let problem = hit.neighbour == nil ? nil : "The edge between these two surfaces cannot be rounded or bevelled."
            return PickedEdge(prism: own.prism.id, place: own.end, wall: own.wall, problem: problem)
        }
        if next.prism.id == own.prism.id {
            let wall = own.wall ?? next.wall
            // Between two walls there is an upright edge, which belongs to neither end.
            return PickedEdge(prism: own.prism.id, place: own.end ?? next.end, wall: wall)
        }
        // Two solids meet here. Where one is a pocket or a boss, the edge is at the plane of its sketch.
        for side in [own, next] where side.wall != nil && side.prism.type == .pad && role(of: side.prism.id) != .solid {
            let place = side.rim?.place ?? (goesDown(side.prism) ? .mouth : .foot)
            return PickedEdge(prism: side.prism.id, place: place, wall: side.wall)
        }
        return PickedEdge(
            prism: own.prism.id, place: own.end, wall: own.wall,
            problem: "This edge was made by combining two solids, so it cannot be rounded or bevelled. That works for the edges "
                + "of each solid itself, for the opening and the floor of a pocket, and for the foot of a boss.")
    }
}

// MARK: - The editor

extension Editor {
    /// What was tapped on the solid, in words without names.
    public var pickedWords: String? {
        guard let picked, let prism = document.feature(picked.prism) else { return nil }
        if let problem = picked.problem { return problem }
        return picked.place.map { "Tapped: \(document.words(for: $0, of: prism))" }
    }

    /// Rounds or bevels an edge of a feature: the tapped one, or else the most usual one.
    public mutating func addRim(_ type: FeatureType, on id: String) {
        let tapped = picked.flatMap { edge in edge.prism == id || document.rimTargets(of: id).contains(edge.prism) ? edge : nil }
        var made: String?
        let isDone = change(id) { (d) throws(Refusal) in
            if let problem = tapped?.problem { throw Refusal(problem) }
            made = try d.addRim(type, on: tapped?.prism ?? id, at: tapped?.place, wall: tapped?.wall)
        }
        if isDone { selected = made }
    }

    public mutating func setPlace(_ place: Rim.Place, of id: String) {
        change(id) { (d) throws(Refusal) in try d.setPlace(place, of: id) }
    }
    public mutating func setEdgeChoice(_ choice: Document.EdgeChoice, of id: String) {
        change(id) { (d) throws(Refusal) in try d.setEdgeChoice(choice, of: id) }
    }
    public mutating func toggleEdge(_ wall: String, of id: String) {
        change(id) { (d) throws(Refusal) in try d.toggleEdge(wall, of: id) }
    }
    public mutating func dropLostEdges(of id: String) {
        change(id) { (d) throws(Refusal) in try d.dropLostEdges(of: id) }
    }

    /// A tap on the solid. While a round or bevel is selected it chooses the edges of that. Else it selects the step that
    /// made the surface, and keeps the edge in mind for rounding it. Nil is a tap beside the solid.
    public mutating func pick(_ hit: SurfaceHit?) {
        guard mode == nil, let hit, let edge = document.edge(at: hit) else { return }
        if let id = selected, let rim = document.feature(id)?.rim,
            document.features.chain(to: id, document.places)?.prism.id == edge.prism
        {
            if let problem = edge.problem {
                refused = Problem(feature: id, field: nil, message: problem)
            } else if hit.neighbour != nil, let place = edge.place {
                // Only near an edge, so that a stray tap changes nothing.
                if place != rim.place { setPlace(place, of: id) } else if let wall = edge.wall { toggleEdge(wall, of: id) }
            }
            return
        }
        // A pocket is one step for the user, although it is two in the file.
        let pocket = document.features.first { document.pocketTool(of: $0.id)?.id == edge.prism }
        select(document.feature(hit.face.feature)?.rim != nil ? hit.face.feature : pocket?.id ?? edge.prism)
        picked = edge
    }
}

// MARK: - Where a finger touches the solid

/// A surface under a finger, and the one across the nearest edge when that is in reach.
public struct SurfaceHit: Equatable, Sendable {
    public let face: FaceName
    public let neighbour: FaceName?

    public init(face: FaceName, neighbour: FaceName? = nil) {
        self.face = face
        self.neighbour = neighbour
    }
}

extension OrbitCamera {
    /// Where a point is on the screen, with y pointing down, and how near it is to the viewer.
    func project(_ p: Vec3, viewSize: Vec2) -> (at: Vec2, nearness: Double) {
        let d = p - target, scale = viewSize.y / (2 * halfHeight)
        let x: Double = viewSize.x / 2 + d.dot(right) * scale
        let y: Double = viewSize.y / 2 - d.dot(up) * scale
        return (Vec2(x, y), d.dot(toViewer))
    }
}

extension EvaluatedModel {
    /// The surface at a place on the screen. An edge counts when it is within `reach`.
    public func hit(at s: Vec2, camera: OrbitCamera, viewSize: Vec2, reach: Double = 22) -> SurfaceHit? {
        guard viewSize.x > 0, viewSize.y > 0 else { return nil }
        let places = mesh.positions.map { camera.project($0, viewSize: viewSize) }
        func cross(_ a: Vec2, _ b: Vec2) -> Double { a.x * b.y - a.y * b.x }
        var best: (face: UInt32, nearness: Double)?
        for (t, face) in zip(mesh.triangles, mesh.faces) {
            let a = places[Int(t.x)], b = places[Int(t.y)], c = places[Int(t.z)]
            // Counter-clockwise from outside is negative here, because y points down. The others face away.
            let whole = cross(b.at - a.at, c.at - a.at)
            guard whole < 0 else { continue }
            let u = cross(b.at - s, c.at - s) / whole, v = cross(c.at - s, a.at - s) / whole
            let w = 1 - u - v
            guard u >= 0, v >= 0, w >= 0 else { continue }
            var nearness = u * a.nearness
            nearness += v * b.nearness
            nearness += w * c.nearness
            if nearness > best?.nearness ?? -.infinity { best = (face, nearness) }
        }
        guard let best else { return nil }

        // The edges of that face, each with the face on its other side.
        func key(_ a: UInt32, _ b: UInt32) -> UInt64 { UInt64(a) << 32 | UInt64(b) }
        var across: [UInt64: UInt32] = [:]
        for (t, face) in zip(mesh.triangles, mesh.faces) where face != best.face {
            for i in 0..<3 { across[key(t[i], t[(i + 1) % 3])] = face }
        }
        var nearest: (face: UInt32, gap: Double)?
        for (t, face) in zip(mesh.triangles, mesh.faces) where face == best.face {
            for i in 0..<3 {
                let a = t[i], b = t[(i + 1) % 3]
                guard let other = across[key(b, a)] else { continue }
                let gap = Profile.gap(s, places[Int(a)].at, places[Int(b)].at)
                if gap <= nearest?.gap ?? reach { nearest = (other, gap) }
            }
        }
        return SurfaceHit(face: faces[Int(best.face)], neighbour: nearest.map { faces[Int($0.face)] })
    }
}
