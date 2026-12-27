/// A round or a bevel along the outline of a prism, where its walls meet an end or pass the plane of its sketch.
public struct Rim: Equatable, Sendable {
    /// Which end of the walls. The words are those of the format.
    public enum Place: String, CaseIterable, Sendable {
        case top, bottom
        /// At the plane of a pad's sketch: the solid gets wider up to the plane, and stays so above it.
        case mouth
        /// The same downwards.
        case foot

        var isUpper: Bool { self == .top || self == .mouth }
        /// Counts from the plane of the sketch and makes the solid wider. The others count from an end.
        var isAtPlane: Bool { self == .mouth || self == .foot }

        /// Where it goes when the solid is turned upside down.
        var flipped: Place {
            switch self {
            case .top: .bottom
            case .bottom: .top
            case .mouth: .foot
            case .foot: .mouth
            }
        }

        /// Places that cannot be treated on the same prism.
        var clashes: [Place] {
            switch self {
            case .top: [.mouth]
            case .bottom: [.foot]
            case .mouth: [.top, .foot]
            case .foot: [.bottom, .mouth]
            }
        }
    }

    public enum Shape: Equatable, Sendable {
        /// `segments` counts the steps of the quarter circle.
        case round(r: Double, segments: Int)
        /// `d` goes into the end face and `d2` along the wall. Without `d2` both are the same.
        case bevel(d: Double, d2: Double?)
    }

    public enum Edges: Equatable, Sendable {
        case all
        /// Every whole loop that has one of these curves in it. Only for pads.
        case loops([String])
        /// Single walls.
        case sides([String])

        var names: [String] {
            switch self {
            case .all: []
            case .loops(let names), .sides(let names): names
            }
        }
    }

    public var input: String
    public var place: Place
    public var shape: Shape
    public var edges: Edges

    public init(input: String, place: Place, shape: Shape, edges: Edges = .all) {
        self.input = input
        self.place = place
        self.shape = shape
        self.edges = edges
    }

    /// How far the outline moves in, and how far below the end that is, from the wall to the end.
    fileprivate var steps: [(inset: Double, down: Double)] {
        let sign = place.isAtPlane ? -1.0 : 1.0
        switch shape {
        case .bevel(let d, let d2): return [(0, d2 ?? d), (sign * d, 0)]
        case .round(let r, let n):
            return (0...n).map { k in
                let degrees = 90 * Double(k) / Double(n)
                return (sign * (r * (1 - cosDegrees(degrees))), r * (1 - sinDegrees(degrees)))
            }
        }
    }

    fileprivate static func inset(_ steps: [(inset: Double, down: Double)], at down: Double) -> Double {
        if let own = steps.first(where: { $0.down == down }) { return own.inset }
        for (a, b) in zip(steps, steps.dropFirst()) where b.down < down && down < a.down {
            return a.inset + (b.inset - a.inset) * (a.down - down) / (a.down - b.down)
        }
        return 0
    }

    /// How much of the wall it takes.
    fileprivate var reach: Double {
        switch shape {
        case .round(let r, _): r
        case .bevel(let d, let d2): d2 ?? d
        }
    }
}

/// What the rules of the format need to know about a prism with the rims on it so far.
struct PrismState {
    let type: FeatureType
    private(set) var places: Set<Rim.Place> = []

    /// Nil for a feature that is no prism.
    init?(_ feature: Feature) {
        guard [.box, .cylinder, .extrude, .pad].contains(feature.type) else { return nil }
        type = feature.type
    }

    /// Adds a rim, or says what is wrong with it, phrased to follow "Feature x".
    mutating func add(_ rim: Rim) -> String? {
        if type != .pad && rim.place.isAtPlane {
            return "is at the \(rim.place.rawValue), which only a pad has"
        }
        if type != .pad, case .loops = rim.edges { return "names \"loops\", which only a pad has" }
        if let other = rim.place.clashes.first(where: places.contains) {
            return "is at the \(rim.place.rawValue), which does not go together with the \(other.rawValue) of the same solid"
        }
        places.insert(rim.place)
        return nil
    }
}

/// The outline of a prism with a name for every edge. Material is on the left of all edges.
struct PrismOutline {
    var loops: [Profile.Loop]
    /// Numbers of loops: an outer one, then the holes directly in it.
    var regions: [[Int]]
    /// Heights over the plane.
    let low: Double
    let high: Double
    var plane = SketchPlane.xy
    var offset = 0.0
    let type: FeatureType

    /// `sketch` is what a pad fills. Other prisms have none.
    init(_ prism: Feature, sketch: Sketch?) throws(ProfileFault) {
        type = prism.type
        switch prism.kind {
        case .pad(_, let h, let h2):
            guard let sketch else { throw ProfileFault(reason: .empty, entities: [], place: nil) }
            loops = []
            regions = []
            for region in try sketch.profile().regions() {
                regions.append(Array(loops.count..<(loops.count + region.loops.count)))
                loops += region.loops
            }
            (low, high) = (0 - h2, h)
            (plane, offset) = (sketch.plane, sketch.offset)
            return
        case .box(let x, let y, let z):
            let a = x / 2, b = y / 2
            let corners = [Vec2(-a, -b), Vec2(a, -b), Vec2(a, b), Vec2(-a, b)]
            loops = [Profile.Loop(vertices: corners, curves: ["y-", "x+", "y+", "x-"])]
            (low, high) = (0, z)
        case .cylinder(let r, let h, let n):
            loops = [Profile.Loop(vertices: Tessellator.ring(r, n), curves: [String](repeating: "side", count: n))]
            (low, high) = (0, h)
        case .extrude(let points, let h):
            let n = points.count
            // Edges count in the order in which the points are written, whichever way they run.
            loops = Polygon.isCounterClockwise(points)
                ? [Profile.Loop(vertices: points, curves: (0..<n).map(String.init))]
                : [Profile.Loop(vertices: points.reversed(), curves: (0..<n).map { String((2 * n - 2 - $0) % n) })]
            (low, high) = (0, h)
        default: preconditionFailure("not a prism")
        }
        regions = [[0]]
    }

    fileprivate var endFaces: (low: String, high: String) { type == .box ? ("z-", "z+") : ("bottom", "top") }

    fileprivate func wallFace(_ name: String) -> String {
        type == .box || type == .cylinder ? name : "side:" + name
    }

    /// The name of the wall that a face belongs to, or belonged to before it became a rim.
    static func wall(of face: String, on type: FeatureType) -> String? {
        if face.hasPrefix("rim:") { return String(face.dropFirst(4)) }
        switch type {
        case .box: return ["x-", "x+", "y-", "y+"].contains(face) ? face : nil
        case .cylinder: return face == "side" ? face : nil
        default: return face.hasPrefix("side:") ? String(face.dropFirst(5)) : nil
        }
    }

    static func end(of face: String) -> Rim.Place? {
        switch face {
        case "top", "z+": .top
        case "bottom", "z-": .bottom
        default: nil
        }
    }
}

/// A prism with all its rims, cut into sections. Making one checks that the rims fit.
struct RimmedPrism {
    private struct Level {
        let height: Double
        /// For each loop, how far each edge moves in.
        let insets: [[Double]]
    }

    private let prism: String
    private let outline: PrismOutline
    private let rims: [(id: String, rim: Rim)]
    /// From the bottom to the top.
    private var levels: [Level] = []
    /// How many of the levels belong to the lower end.
    private var lowerCount = 0
    /// For the lower and the upper end, the rim on each loop.
    private var owners: [[Int?]] = []

    init(_ prism: String, _ outline: PrismOutline, _ rims: [(id: String, rim: Rim)]) throws(CADError) {
        self.prism = prism
        self.outline = outline
        self.rims = rims

        // First the names, for all rims, then the sizes.
        let known = Set(outline.loops.flatMap(\.curves))
        for (id, rim) in rims {
            guard let lost = rim.edges.names.first(where: { !known.contains($0) }) else { continue }
            throw CADError(
                .brokenReference, feature: id,
                "Feature \"\(id)\" is on the edge \(quoted(lost)), which the outline of \"\(prism)\" does not have any more. "
                    + "Choose its edges again.")
        }
        let chosen = rims.map { item in outline.loops.map { RimmedPrism.chosen(item.rim.edges, of: $0) } }

        for isUpper in [false, true] {
            var owner = [Int?](repeating: nil, count: outline.loops.count)
            for (r, item) in rims.enumerated() where item.rim.place.isUpper == isUpper {
                for l in owner.indices where chosen[r][l].contains(true) {
                    if owner[l] != nil {
                        throw fault(r, "this outline is rounded or bevelled there already")
                    }
                    owner[l] = r
                }
            }
            owners.append(owner)
        }
        let lower = side(isUpper: false, chosen), upper = side(isUpper: true, chosen)
        if !(upper[0].height - lower[0].height > Sketch.same) {
            var tallest = 0
            for r in rims.indices where rims[r].rim.reach >= rims[tallest].rim.reach { tallest = r }
            throw fault(tallest, "no straight wall would be left. Use a smaller size")
        }
        try check(lower.last!, end: 0)
        try check(upper.last!, end: 1)
        levels = lower.reversed() + upper
        lowerCount = lower.count
    }

    private static func chosen(_ edges: Rim.Edges, of loop: Profile.Loop) -> [Bool] {
        switch edges {
        case .all: loop.curves.map { _ in true }
        case .loops(let names):
            [Bool](repeating: loop.curves.contains(where: Set(names).contains), count: loop.curves.count)
        case .sides(let names):
            loop.curves.map(Set(names).contains)
        }
    }

    private func fault(_ r: Int, _ reason: String) -> CADError {
        CADError(.rim, feature: rims[r].id, "Feature \"\(rims[r].id)\" does not fit: \(reason).")
    }

    /// The levels of one end, from the middle outwards.
    private func side(isUpper: Bool, _ chosen: [[[Bool]]]) -> [Level] {
        let owner = owners[isUpper ? 1 : 0]
        let limit = isUpper ? outline.high : outline.low
        let here = rims.map { $0.rim.place.isUpper == isUpper ? $0.rim.steps : [] }
        func level(_ height: Double, down: Double) -> Level {
            let moves = here.map { Rim.inset($0, at: down) }
            return Level(
                height: height,
                insets: outline.loops.indices.map { l in
                    guard let r = owner[l] else { return outline.loops[l].curves.map { _ in 0 } }
                    return chosen[r][l].map { $0 ? moves[r] : 0 }
                })
        }
        guard let first = rims.first(where: { $0.rim.place.isUpper == isUpper })?.rim else { return [level(limit, down: .infinity)] }
        let start = first.place.isAtPlane ? 0 : limit
        var out = Set(here.flatMap { $0.map(\.down) }).sorted(by: >).map { down in
            level(isUpper ? start - down : start + down, down: down)
        }
        // Past the plane the outline stays as wide as it has become.
        if limit != start { out.append(level(limit, down: 0)) }
        return out
    }

    /// The loop with every edge moved to its left. Each corner is where the two moved lines meet.
    private static func moved(_ p: [Vec2], _ insets: [Double]) -> [Vec2]? {
        if insets.allSatisfy({ $0 == 0 }) { return p }
        let n = p.count
        let along = (0..<n).map { k -> Vec2 in
            let d = p[(k + 1) % n] - p[k]
            return d / length(d)
        }
        var out: [Vec2] = []
        out.reserveCapacity(n)
        for k in 0..<n {
            let u = along[(k + n - 1) % n], v = along[k]
            let x = insets[(k + n - 1) % n], y = insets[k]
            if x == y {
                let cosine = u.x * v.x + u.y * v.y
                let t = x / (1 + cosine)
                out.append(Vec2(p[k].x - t * (u.y + v.y), p[k].y + t * (u.x + v.x)))
            } else {
                let sine = u.x * v.y - u.y * v.x
                if abs(sine) <= Sketch.same { return nil }
                out.append(p[k] + (v * x - u * y) / sine)
            }
        }
        return out
    }

    /// The widest section of an end must still be the same outline, only with moved edges.
    private func check(_ widest: Level, end: Int) throws(CADError) {
        let owner = owners[end]
        if owner.allSatisfy({ $0 == nil }) { return }
        var loops = outline.loops
        for l in loops.indices {
            guard let r = owner[l] else { continue }
            let old = loops[l].vertices, n = old.count
            guard let new = RimmedPrism.moved(old, widest.insets[l]) else {
                throw fault(r, "a chosen side runs straight on into one that is not chosen. Choose the whole outline instead")
            }
            for k in 0..<n {
                let was = old[(k + 1) % n] - old[k], now = new[(k + 1) % n] - new[k]
                let along = (was.x * now.x + was.y * now.y) / length(was)
                guard along > Sketch.same, along.isFinite else {
                    throw fault(r, "a side or an arc of the outline is too short for it. Use a smaller size")
                }
            }
            loops[l].vertices = new
        }
        do throws(ProfileFault) {
            try Profile.checkDistances(loops)
        } catch {
            let near = loops.indices.filter { l in loops[l].curves.contains(where: error.entities.contains) }
            let r = near.compactMap { owner[$0] }.max() ?? owner.compactMap { $0 }.max()!
            throw fault(r, "the outline would touch or cross itself or another one. Use a smaller size")
        }
        for l in loops.indices {
            for m in loops.indices where m != l && (owner[l] != nil || owner[m] != nil) {
                let was = Profile.contains(outline.loops[m].vertices, outline.loops[l].vertices[0])
                if Profile.contains(loops[m].vertices, loops[l].vertices[0]) != was {
                    throw fault(max(owner[l] ?? 0, owner[m] ?? 0), "one outline would move past another. Use a smaller size")
                }
            }
        }
    }

    /// One section for every level, and one flat face for every edge between neighbouring sections.
    func solid() -> (mesh: Mesh, faces: [FaceName]) {
        let sections = levels.map { level in
            (level.height, zip(outline.loops, level.insets).map { RimmedPrism.moved($0.vertices, $1)! })
        }
        let ends = outline.endFaces
        return Tessellator.stack(
            sections, regions: outline.regions, place: { outline.plane.world($0, outline.offset + $1) },
            bottom: FaceName(feature: prism, face: ends.low), top: FaceName(feature: prism, face: ends.high)
        ) { band, l, k in
            let name = outline.loops[l].curves[k]
            if levels[band].insets[l][k] != levels[band + 1].insets[l][k],
                let r = owners[band + 1 < lowerCount ? 0 : 1][l]
            {
                return FaceName(feature: rims[r].id, face: "rim:" + name)
            }
            return FaceName(feature: prism, face: outline.wallFace(name))
        }
    }
}

extension Tessellator {
    /// Joins sections with the same loops, from the bottom to the top, to one solid for each region. The two ends are
    /// filled on their own, because the triangles of one section can overlap in another.
    static func stack<Face: Hashable>(
        _ sections: [(height: Double, loops: [[Vec2]])], regions: [[Int]], place: (Vec2, Double) -> Vec3,
        bottom: Face, top: Face, side: (_ band: Int, _ loop: Int, _ edge: Int) -> Face
    ) -> (mesh: Mesh, faces: [Face]) {
        var faces = [bottom, top]
        var numbers: [Face: UInt32] = [bottom: 0, top: 1]
        var mesh = Mesh()
        func add(_ a: Int, _ b: Int, _ c: Int, _ face: UInt32) {
            mesh.triangles.append(SIMD3(UInt32(a), UInt32(b), UInt32(c)))
            mesh.faces.append(face)
        }
        for region in regions {
            let count = region.reduce(0) { $0 + sections[0].loops[$1].count }
            let first = mesh.positions.count
            for section in sections {
                for l in region { mesh.positions += section.loops[l].map { place($0, section.height) } }
            }
            func fill(_ loops: [[Vec2]]) -> [SIMD3<Int>] {
                Polygon.triangulate(loops[region[0]], holes: region.dropFirst().map { loops[$0] })
            }
            for t in fill(sections[0].loops) { add(first + t.z, first + t.y, first + t.x, 0) }
            let last = first + (sections.count - 1) * count
            for t in fill(sections[sections.count - 1].loops) { add(last + t.x, last + t.y, last + t.z, 1) }
            for band in 0..<(sections.count - 1) {
                var low = first + band * count
                for l in region {
                    let n = sections[band].loops[l].count
                    for i in 0..<n {
                        let j = (i + 1) % n
                        let face = side(band, l, i)
                        let number = numbers[face] ?? UInt32(faces.count)
                        if number == faces.count {
                            numbers[face] = number
                            faces.append(face)
                        }
                        add(low + i, low + j, low + count + j, number)
                        add(low + i, low + count + j, low + count + i, number)
                    }
                    low += n
                }
            }
        }
        return (mesh, faces)
    }
}
