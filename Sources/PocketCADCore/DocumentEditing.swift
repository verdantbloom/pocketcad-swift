/// Changes that keep a document valid, so that whatever is saved can be opened again. A change that would break
/// a rule of the format is refused with a reason.
extension Document {
    /// A document must have a result, so a new one starts with a box.
    public static func new() -> Document {
        Document(name: "Untitled", features: [Feature(id: "box1", kind: .box(x: 20, y: 20, z: 20))], root: "box1")
    }

    public func index(of id: String) -> Int? { features.firstIndex { $0.id == id } }
    public func feature(_ id: String) -> Feature? { features.first { $0.id == id } }

    /// Features that have this one as an input.
    public func users(of id: String) -> [Feature] { features.filter { $0.inputs.contains(id) } }

    public mutating func setName(_ name: String) {
        self.name = name
        // A file can hold a "name" that is not text. Two of them would not do.
        extra = extra.without(["name"])
    }

    // MARK: Adding

    /// Adds a feature with usual sizes at the end and makes it the result. `source` is what a transform moves.
    @discardableResult
    public mutating func add(_ type: FeatureType, source: String? = nil) -> String {
        let used = Set(features.map(\.id))
        let id = (1...).lazy.map { "\(type.rawValue)\($0)" }.first { !used.contains($0) }!
        features.append(Feature(id: id, kind: starting(type, source: source ?? root)))
        root = id
        return id
    }

    private func starting(_ type: FeatureType, source: String) -> Feature.Kind {
        /// The two newest features that nothing uses yet.
        func open() -> [String] {
            let used = Set(features.flatMap(\.inputs))
            return features.map(\.id).filter { !used.contains($0) }.suffix(2)
        }
        switch type {
        case .box: return .box(x: 20, y: 20, z: 20)
        case .cylinder: return .cylinder(r: 5, h: 30, segments: 32)
        case .sphere: return .sphere(r: 10, segments: 32)
        case .extrude:
            let points = [Vec2(0, 0), Vec2(30, 0), Vec2(30, 10), Vec2(10, 10), Vec2(10, 20), Vec2(0, 20)]
            return .extrude(points: points, h: 10)
        case .transform: return .transform(input: source, translate: .zero, rotate: .zero)
        case .union: return .boolean(.union, inputs: open())
        case .subtract: return .boolean(.subtract, inputs: open())
        case .intersect: return .boolean(.intersect, inputs: open())
        }
    }

    // MARK: Order and names

    public mutating func rename(_ id: String, to new: String) throws(Refusal) {
        guard let at = index(of: id) else { throw missing(id) }
        if new == id { return }
        guard Feature.isID(new) else {
            throw Refusal("A name needs 1 to 64 letters, digits, \"_\", \".\" or \"-\", without spaces.")
        }
        if index(of: new) != nil { throw Refusal("Another feature is already called \"\(new)\".") }
        features[at].id = new
        for i in features.indices where features[i].inputs.contains(id) {
            features[i].setInputs(features[i].inputs.map { $0 == id ? new : $0 })
        }
        if root == id { root = new }
    }

    /// Moves a feature to another place in the list, counted after taking it out.
    public mutating func move(_ id: String, to place: Int) throws(Refusal) {
        guard let from = index(of: id) else { throw missing(id) }
        let to = min(max(place, 0), features.count - 1)
        if to < from, let input = features[to..<from].first(where: { features[from].inputs.contains($0.id) }) {
            throw Refusal("\"\(id)\" uses \"\(input.id)\", so it must stay below it.")
        }
        if to > from, let user = features[from...to].first(where: { $0.inputs.contains(id) }) {
            throw Refusal("\"\(user.id)\" uses \"\(id)\", so \"\(id)\" must stay above it.")
        }
        features.insert(features.remove(at: from), at: to)
    }

    public mutating func setRoot(_ id: String) throws(Refusal) {
        guard index(of: id) != nil else { throw missing(id) }
        root = id
    }

    // MARK: Numbers, points and inputs

    public mutating func set(_ field: NumberField, of id: String, to value: Double) throws(Refusal) {
        guard let at = index(of: id) else { throw missing(id) }
        try features[at].set(field, to: value)
    }

    /// Adds a point halfway between a point of an outline and the next one, which does not change the shape.
    public mutating func addPoint(after i: Int, of id: String) throws(Refusal) {
        guard let at = index(of: id), var points = features[at].points, points.indices.contains(i) else { throw missing(id) }
        let next = points[(i + 1) % points.count]
        points.insert(points[i] / 2 + next / 2, at: i + 1)
        try features[at].setPoints(points)
    }

    public mutating func removePoint(_ i: Int, of id: String) throws(Refusal) {
        guard let at = index(of: id), var points = features[at].points, points.indices.contains(i) else { throw missing(id) }
        if points.count == 3 { throw Refusal("The outline needs at least 3 points.") }
        points.remove(at: i)
        try features[at].setPoints(points)
    }

    /// What `id` could use besides what it uses now: only features above it.
    public func freeInputs(of id: String) -> [String] {
        guard let at = index(of: id) else { return [] }
        return features[..<at].map(\.id).filter { !features[at].inputs.contains($0) }
    }

    /// Replaces an input. One that is in the list already changes places with it.
    public mutating func setInput(_ i: Int, of id: String, to new: String) throws(Refusal) {
        guard let at = index(of: id), features[at].inputs.indices.contains(i) else { throw missing(id) }
        var inputs = features[at].inputs
        if let j = inputs.firstIndex(of: new) {
            inputs.swapAt(i, j)
        } else {
            try checkInput(new, for: at)
            inputs[i] = new
        }
        features[at].setInputs(inputs)
    }

    public mutating func addInput(_ new: String, to id: String) throws(Refusal) {
        guard let at = index(of: id), case .boolean(let operation, let inputs) = features[at].kind else { throw missing(id) }
        if inputs.contains(new) { throw Refusal("\"\(id)\" uses \"\(new)\" already.") }
        try checkInput(new, for: at)
        features[at].kind = .boolean(operation, inputs: inputs + [new])
    }

    public mutating func removeInput(_ i: Int, of id: String) throws(Refusal) {
        guard let at = index(of: id), features[at].inputs.indices.contains(i) else { throw missing(id) }
        var inputs = features[at].inputs
        if inputs.count == 1 { throw Refusal("\"\(id)\" needs at least one input.") }
        inputs.remove(at: i)
        features[at].setInputs(inputs)
    }

    private func checkInput(_ new: String, for at: Int) throws(Refusal) {
        guard let place = index(of: new) else { throw missing(new) }
        if place >= at { throw Refusal("\"\(features[at].id)\" can only use features above it in the list.") }
    }

    private func missing(_ id: String) -> Refusal { Refusal("There is no feature \"\(id)\".") }

    // MARK: Deleting

    public struct Deletion: Equatable, Sendable {
        public let document: Document
        /// Other features that go too, because nothing is left for them to work on.
        public let others: [String]
    }

    /// The document without a feature. Features that used it go on without it where that makes sense:
    /// - a boolean loses the input, unless it was its base or its only one;
    /// - what used a transform or the base boolean gets the input of that instead;
    /// - anything else goes as well.
    public func deleting(_ id: String) throws(Refusal) -> Deletion {
        guard index(of: id) != nil else { throw missing(id) }
        var left: [Feature] = []
        /// What takes the place of each deleted feature, if anything does.
        var heirs: [String: String?] = [:]
        for var feature in features {
            func isGone(_ input: String) -> Bool { heirs.index(forKey: input) != nil }
            func heir(of input: String) -> String? { isGone(input) ? heirs[input]! : input }
            if feature.id == id {
                heirs.updateValue(feature.inputs.first, forKey: id)
                continue
            }
            if !feature.inputs.contains(where: isGone) {
                left.append(feature)
                continue
            }
            var inputs: [String] = []
            for (i, input) in feature.inputs.enumerated() {
                // Union and intersect have no base: any input may simply go.
                let isBase = i == 0 && feature.type == .subtract
                let isOnly = feature.inputs.count == 1
                guard let next = isBase || isOnly || !isGone(input) ? heir(of: input) : nil else {
                    if isBase { inputs = []; break }
                    continue
                }
                if !inputs.contains(next) { inputs.append(next) }
            }
            if inputs.isEmpty {
                heirs.updateValue(nil, forKey: feature.id)
            } else {
                feature.setInputs(inputs)
                left.append(feature)
            }
        }
        guard let last = left.last else {
            throw Refusal("\"\(id)\" cannot be deleted, because no other feature would be left.")
        }
        var document = self
        document.features = left
        if heirs.index(forKey: root) != nil { document.root = (heirs[root] ?? nil) ?? last.id }
        return Deletion(document: document, others: features.map(\.id).filter { $0 != id && heirs.index(forKey: $0) != nil })
    }
}
