/// A pocketcad document. Lengths are millimetres, angles are degrees.
public struct Document: Equatable, Sendable {
    /// Nil when the file has no usable name.
    public var name: String?
    /// In evaluation order: inputs always come before the features that use them.
    public var features: [Feature]
    public var root: String
    /// Members this app does not know. They are written back on save.
    public var extra: JSONObject

    public init(name: String?, features: [Feature], root: String, extra: JSONObject = JSONObject()) {
        self.name = name
        self.features = features
        self.root = root
        self.extra = extra
    }

    /// The name, made safe to use as the name of an exported file, without an ending.
    public var fileName: String {
        let safe = (name ?? "").map { c -> Character in
            c.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F } || "/\\:".contains(c) ? "-" : c
        }
        let trimmed = safe.drop { $0 == " " || $0 == "." }.prefix(80)
        return trimmed.isEmpty ? "model" : String(trimmed)
    }
}

public struct Feature: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case box(x: Double, y: Double, z: Double)
        case cylinder(r: Double, h: Double, segments: Int)
        case sphere(r: Double, segments: Int)
        case extrude(points: [Vec2], h: Double)
        case transform(input: String, translate: Vec3, rotate: Vec3)
        case boolean(BooleanOperation, inputs: [String])
        /// Makes no solid by itself.
        case sketch(Sketch)
        /// Fills a sketch from `h2` below its plane to `h` above it.
        case pad(sketch: String, h: Double, h2: Double)
        /// Rounds or bevels edges of a prism.
        case rim(Rim)
    }

    public var id: String
    public var kind: Kind
    public var extra: JSONObject

    public init(id: String, kind: Kind, extra: JSONObject = JSONObject()) {
        self.id = id
        self.kind = kind
        self.extra = extra
    }

    public var inputs: [String] {
        switch kind {
        case .box, .cylinder, .sphere, .extrude, .sketch: []
        case .transform(let input, _, _): [input]
        case .boolean(_, let inputs): inputs
        case .pad(let sketch, _, _): [sketch]
        case .rim(let rim): [rim.input]
        }
    }

    public var sketch: Sketch? {
        guard case .sketch(let sketch) = kind else { return nil }
        return sketch
    }

    public var rim: Rim? {
        guard case .rim(let rim) = kind else { return nil }
        return rim
    }

    public var isSolid: Bool { sketch == nil }
}

public enum BooleanOperation: String, Sendable {
    case union
    /// The first input minus all the others.
    case subtract
    case intersect
}

// MARK: - Writing

extension Document {
    /// The document as it is saved. The same document always gives the same bytes.
    public func serialized() -> String {
        var top = JSONObject()
        top.append("format", .string("pocketcad"))
        // The lowest version that can hold the document.
        let needs = capabilities
        top.append("version", JSON(needs.isEmpty ? 1 : 2))
        if let name { top.append("name", .string(name)) }
        if !needs.isEmpty { top.append("requires", .array(needs.map { .string($0.rawValue) })) }
        top.append("features", .array(features.map { .object($0.json) }))
        top.append("root", .string(root))
        // A version 1 file can hold something else called "requires", which means nothing there.
        let extra = needs.isEmpty ? extra : extra.without(["requires"])
        for member in extra.members { top.append(member.key, member.value) }
        return JSON.object(top).formatted() + "\n"
    }

    /// Parts of version 2 that a reader has to know.
    enum Capability: String, CaseIterable { case sketch, rims }

    /// Exactly those that this document needs.
    private var capabilities: [Capability] {
        let used = Set(features.compactMap(\.capability))
        return Capability.allCases.filter(used.contains)
    }
}

extension Feature {
    fileprivate var capability: Document.Capability? {
        switch kind {
        case .sketch, .pad: .sketch
        case .rim: .rims
        case .box, .cylinder, .sphere, .extrude, .transform, .boolean: nil
        }
    }

    fileprivate var json: JSONObject {
        var o = JSONObject()
        o.append("id", .string(id))
        func list(_ v: Vec3) -> JSON { .array([JSON(v.x), JSON(v.y), JSON(v.z)]) }
        switch kind {
        case .box(let x, let y, let z):
            o.append("type", .string("box"))
            o.append("x", JSON(x))
            o.append("y", JSON(y))
            o.append("z", JSON(z))
        case .cylinder(let r, let h, let segments):
            o.append("type", .string("cylinder"))
            o.append("r", JSON(r))
            o.append("h", JSON(h))
            o.append("segments", JSON(Double(segments)))
        case .sphere(let r, let segments):
            o.append("type", .string("sphere"))
            o.append("r", JSON(r))
            o.append("segments", JSON(Double(segments)))
        case .extrude(let points, let h):
            o.append("type", .string("extrude"))
            o.append("points", .array(points.map { .array([JSON($0.x), JSON($0.y)]) }))
            o.append("h", JSON(h))
        case .transform(let input, let translate, let rotate):
            o.append("type", .string("transform"))
            o.append("input", .string(input))
            o.append("translate", list(translate))
            o.append("rotate", list(rotate))
        case .boolean(let operation, let inputs):
            o.append("type", .string(operation.rawValue))
            o.append("inputs", .array(inputs.map { .string($0) }))
        case .sketch(let sketch):
            o.append("type", .string("sketch"))
            sketch.write(to: &o)
        case .pad(let sketch, let h, let h2):
            o.append("type", .string("pad"))
            o.append("sketch", .string(sketch))
            o.append("h", JSON(h))
            if h2 != 0 { o.append("h2", JSON(h2)) }
        case .rim(let rim):
            o.append("type", .string(type.rawValue))
            o.append("input", .string(rim.input))
            o.append("at", .string(rim.place.rawValue))
            switch rim.shape {
            case .round(let r, let segments):
                o.append("r", JSON(r))
                o.append("segments", JSON(Double(segments)))
            case .bevel(let d, let d2):
                o.append("d", JSON(d))
                if let d2 { o.append("d2", JSON(d2)) }
            }
            switch rim.edges {
            case .all: break
            case .loops(let names): o.append("loops", .array(names.map { .string($0) }))
            case .sides(let names): o.append("sides", .array(names.map { .string($0) }))
            }
        }
        for member in extra.members { o.append(member.key, member.value) }
        return o
    }
}
