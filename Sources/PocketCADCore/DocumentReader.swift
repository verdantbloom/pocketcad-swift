extension Document {
    /// Reads and checks a file. Every problem is collected, so the error lists all of them.
    public init(parsing bytes: [UInt8]) throws(InvalidDocument) {
        let json: JSON
        do {
            json = try JSON(parsing: bytes)
        } catch {
            throw InvalidDocument(problems: [
                CADError(.invalid, "This file is not valid JSON: \(error.reason) (line \(error.line)).")
            ])
        }
        var reader = Reader()
        guard let document = reader.document(json), reader.problems.isEmpty else {
            throw InvalidDocument(problems: reader.problems)
        }
        self = document
    }
}

private struct Reader {
    var problems: [CADError] = []
    /// Ids of the features before the one being read, including broken ones.
    var earlier: Set<String> = []
    /// Ids of all features, to tell a later input from a missing one.
    var all: Set<String> = []

    mutating func document(_ json: JSON) -> Document? {
        guard case .object(let top) = json, top["format"]?.string == "pocketcad" else {
            return fail("This is not a pocketcad document (its \"format\" is not \"pocketcad\").")
        }
        guard let version = top["version"]?.double else { return fail("The document has no valid \"version\".") }
        guard version == 1 else {
            return fail("Version \(shown(top["version"])) is not supported. This app reads version 1.")
        }
        guard case .array(let list)? = top["features"] else {
            return fail("The document has no \"features\" list.")
        }

        for case .object(let o) in list {
            if let id = o["id"]?.string { all.insert(id) }
        }
        var features: [Feature] = []
        for (index, item) in list.enumerated() {
            if let feature = feature(number: index + 1, item) { features.append(feature) }
        }

        guard let root = top["root"]?.string else { return fail("The document has no \"root\".") }
        guard isID(root), earlier.contains(root) else {
            return fail("The root \(shown(top["root"])) is not a feature in this document.")
        }
        // A name that is not text is kept with the unknown members, so saving does not lose it.
        let name = top["name"]?.string
        var known: Set = ["format", "version", "features", "root"]
        if name != nil { known.insert("name") }
        return Document(name: name, features: features, root: root, extra: top.without(known))
    }

    private mutating func feature(number: Int, _ json: JSON) -> Feature? {
        guard case .object(let o) = json else { return fail("Feature number \(number) is not an object.") }
        guard let id = o["id"]?.string else { return fail("Feature number \(number) has no \"id\".") }
        guard isID(id) else {
            return fail(
                feature: String(id.prefix(64)),
                "Feature number \(number) has a malformed id. Use 1 to 64 letters, digits, \"_\", \".\" or \"-\"."
            )
        }
        guard !earlier.contains(id) else {
            return fail(feature: id, "The id \"\(id)\" is used by more than one feature.")
        }
        defer { earlier.insert(id) }

        var fields = Fields(id: id, object: o, earlier: earlier, all: all)
        let kind = fields.kind()
        problems += fields.problems
        guard let kind, fields.problems.isEmpty else { return nil }
        return Feature(id: id, kind: kind, extra: o.without(fields.known))
    }

    private mutating func fail<T>(feature: String? = nil, _ message: String) -> T? {
        problems.append(CADError(.invalid, feature: feature, message))
        return nil
    }
}

/// Reads the fields of one feature. A failed read records a problem and returns nil.
private struct Fields {
    let id: String
    let object: JSONObject
    let earlier: Set<String>
    let all: Set<String>
    var known: Set = ["id", "type"]
    var problems: [CADError] = []

    init(id: String, object: JSONObject, earlier: Set<String>, all: Set<String>) {
        self.id = id
        self.object = object
        self.earlier = earlier
        self.all = all
    }

    mutating func kind() -> Feature.Kind? {
        guard let type = object["type"]?.string else { return fail("has no \"type\"") }
        // All fields are read before the first guard, so that every problem is reported.
        switch type {
        case "box":
            let x = size("x"), y = size("y"), z = size("z")
            guard let x, let y, let z else { return nil }
            return .box(x: x, y: y, z: z)
        case "cylinder":
            let r = size("r"), h = size("h"), n = segments()
            guard let r, let h, let n else { return nil }
            return .cylinder(r: r, h: h, segments: n)
        case "sphere":
            let r = size("r"), n = segments()
            guard let r, let n else { return nil }
            return .sphere(r: r, segments: n)
        case "extrude":
            let points = polygon(), h = size("h")
            guard let points, let h else { return nil }
            return .extrude(points: points, h: h)
        case "transform":
            let source = input(), translate = vector("translate"), rotate = vector("rotate")
            guard let source, let translate, let rotate else { return nil }
            return .transform(input: source, translate: translate, rotate: rotate)
        default:
            guard let operation = BooleanOperation(rawValue: type) else {
                return fail("has the unknown type \(shown(object["type"]))")
            }
            guard let sources = inputs() else { return nil }
            return .boolean(operation, inputs: sources)
        }
    }

    private mutating func fail<T>(_ problem: String) -> T? {
        problems.append(CADError(.invalid, feature: id, "Feature \"\(id)\" \(problem)."))
        return nil
    }

    private mutating func field(_ name: String) -> JSON? {
        known.insert(name)
        return object[name] ?? fail("has no \"\(name)\"")
    }

    private mutating func finite(_ json: JSON, _ name: String) -> Double? {
        guard let value = json.double else { return fail("needs \"\(name)\" to be a number, not \(shown(json))") }
        return value.isFinite ? value : fail("has a number in \"\(name)\" that is too large")
    }

    private mutating func size(_ name: String) -> Double? {
        guard let json = field(name), let value = finite(json, name) else { return nil }
        return value > 0 ? value : fail("needs \"\(name)\" to be greater than 0, but it is \(shown(json))")
    }

    private mutating func segments() -> Int? {
        guard let json = field("segments"), let value = finite(json, "segments") else { return nil }
        guard let n = Int(exactly: value), Feature.segmentRange.contains(n) else {
            return fail("needs \"segments\" to be a whole number from 3 to 1024, but it is \(shown(json))")
        }
        return n
    }

    private mutating func vector(_ name: String) -> Vec3? {
        guard let json = field(name) else { return nil }
        guard case .array(let a) = json, a.count == 3 else {
            return fail("needs \"\(name)\" to be a list of 3 numbers")
        }
        guard let x = finite(a[0], name), let y = finite(a[1], name), let z = finite(a[2], name) else { return nil }
        return Vec3(x, y, z)
    }

    private mutating func input() -> String? {
        guard let json = field("input") else { return nil }
        return reference(json)
    }

    private mutating func inputs() -> [String]? {
        guard let json = field("inputs") else { return nil }
        guard case .array(let list) = json else { return fail("needs \"inputs\" to be a list") }
        if list.isEmpty { return fail("has an empty \"inputs\" list") }
        var ids: [String] = []
        for item in list {
            guard let id = reference(item) else { return nil }
            if ids.contains(id) { return fail("uses the input \"\(id)\" more than once") }
            ids.append(id)
        }
        return ids
    }

    private mutating func reference(_ json: JSON) -> String? {
        guard let id = json.string else { return fail("has an input that is not a feature id") }
        if isID(id) {
            if earlier.contains(id) { return id }
            if id == self.id { return fail("uses itself as an input") }
            if all.contains(id) { return fail("uses the input \"\(id)\", which comes later in the list") }
        }
        return fail("uses the input \(shown(json)), which does not exist")
    }

    private mutating func polygon() -> [Vec2]? {
        guard let json = field("points") else { return nil }
        guard case .array(let list) = json else { return fail("needs \"points\" to be a list") }
        var points: [Vec2] = []
        points.reserveCapacity(list.count)
        for (i, item) in list.enumerated() {
            guard case .array(let pair) = item, pair.count == 2 else {
                return fail("needs point \(i + 1) to be a pair of numbers")
            }
            guard let x = finite(pair[0], "points"), let y = finite(pair[1], "points") else { return nil }
            points.append(Vec2(x, y))
        }
        if let problem = Polygon.problem(points) { return fail("has a polygon that \(problem)") }
        return points
    }
}

private func isID(_ s: String) -> Bool { Feature.isID(s) }

/// A text from the document, for use in a message. Its own quotes become single ones, so that the double quotes of a
/// message always enclose names. The feedback form relies on that to leave them out.
private func quoted(_ text: String) -> String {
    let short = text.count > 40 ? text.prefix(37) + "…" : text
    return "\"" + String(short.map { $0 == "\"" ? "'" : $0.isNewline ? " " : $0 }) + "\""
}

/// A value from the file, short enough for a message.
private func shown(_ json: JSON?) -> String {
    switch json {
    case nil: return "missing"
    case .array?: return "a list"
    case .object?: return "an object"
    case .string(let text)?: return quoted(text)
    case let json?:
        let text = json.formatted()
        return text.count > 40 ? text.prefix(40) + "…" : text
    }
}
