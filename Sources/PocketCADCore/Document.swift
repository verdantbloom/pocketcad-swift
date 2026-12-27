/// A version 1 pocketcad document. Lengths are millimetres, angles are degrees.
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
        case .box, .cylinder, .sphere, .extrude: []
        case .transform(let input, _, _): [input]
        case .boolean(_, let inputs): inputs
        }
    }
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
        top.append("version", JSON(1))
        if let name { top.append("name", .string(name)) }
        top.append("features", .array(features.map { .object($0.json) }))
        top.append("root", .string(root))
        for member in extra.members { top.append(member.key, member.value) }
        return JSON.object(top).formatted() + "\n"
    }
}

extension Feature {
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
        }
        for member in extra.members { o.append(member.key, member.value) }
        return o
    }
}
