/// The open document with everything around editing it: undo, the selected feature, what is wrong and where, and
/// the last solid that worked. The document in it is always valid. Building the solid can still fail.
public struct Editor: Sendable {
    /// Something that was wrong with the last change, which was therefore not made.
    public struct Problem: Equatable, Sendable {
        /// Nil when it is about the document as a whole.
        public let feature: String?
        public let field: NumberField?
        public let message: String
        /// Constraints of the sketch that stand in the way.
        public var constraints: [String] = []
    }

    var history: History
    private var savedStep: Int?

    public internal(set) var selected: String?
    public internal(set) var refused: Problem?
    /// The edge that was tapped last on the solid, until something else is done.
    var picked: Document.PickedEdge?
    /// Set while a sketch is open for drawing.
    public internal(set) var mode: SketchMode?
    /// Counts drags, so that each is one step for undo.
    var drags = 0

    /// The last solid that could be built. It stays while `buildError` says why there is no newer one.
    public private(set) var solid: EvaluatedModel?
    public private(set) var buildError: CADError?
    /// The step that `solid` or `buildError` belongs to.
    private var builtStep: Int?

    /// `sketch` is a feature to open for drawing at once.
    public init(_ document: Document = .new(), isSaved: Bool = true, sketch: String? = nil) {
        history = History(document)
        savedStep = isSaved ? history.step : nil
        if let sketch { openSketch(sketch) }
    }

    public var document: Document { history.document }
    public var selectedFeature: Feature? { selected.flatMap(document.feature) }

    /// Names the present state of the document. Every change gives a new number, and undo goes back to an old one.
    public var step: Int { history.step }
    public var hasChanges: Bool { step != savedStep }
    public var canUndo: Bool { history.canUndo }
    public var canRedo: Bool { history.canRedo }

    /// What to show at a feature.
    public func problem(at id: String) -> String? {
        if let refused, refused.feature == id { return refused.message }
        return buildError?.feature == id ? buildError?.message : nil
    }

    // MARK: Building

    /// The solid on screen is what the document describes now.
    public var isCurrent: Bool { builtStep == step && buildError == nil }
    public var needsBuild: Bool { builtStep != step }

    /// Takes the result of building the document of `step`. A result that comes too late is dropped.
    public mutating func finishBuild(of step: Int, _ result: Result<EvaluatedModel, CADError>) {
        guard step == self.step else { return }
        builtStep = step
        switch result {
        case .success(let solid):
            self.solid = solid
            buildError = nil
        case .failure(let error): buildError = error
        }
    }

    // MARK: Saving

    /// `step` is what was written. Something may have changed since.
    public mutating func markSaved(_ step: Int) {
        savedStep = step
        history.endMerging()
    }

    // MARK: Undo

    public mutating func undo() {
        history.undo()
        tidyUp()
    }

    public mutating func redo() {
        history.redo()
        tidyUp()
    }

    private mutating func tidyUp() {
        refused = nil
        picked = nil
        if selectedFeature == nil { selected = nil }
        guard mode != nil else { return }
        mode?.drag = nil
        // A line goes on from where it was.
        let begun = history.begun
        let isSameTool = begun?.tool == mode?.tool
        mode?.begun = isSameTool ? begun : nil
        lookAtSketch()
    }

    // MARK: Changing

    public mutating func select(_ id: String?) {
        history.endMerging()
        if id != selected { refused = nil }
        picked = nil
        selected = id.flatMap(document.feature)?.id
    }

    public mutating func add(_ type: FeatureType) {
        if type == .round || type == .bevel { return addRim(type, on: selected ?? document.root) }
        var next = document
        selected = next.add(type, source: selected)
        refused = nil
        history.record(next)
    }

    public mutating func setName(_ name: String) {
        if name != document.name { change(nil) { $0.setName(name) } }
    }

    /// The name of a feature is its id, so everything that uses it follows.
    public mutating func rename(_ id: String, to new: String) {
        if change(id, { (d) throws(Refusal) in try d.rename(id, to: new) }), selected == id { selected = new }
    }

    public mutating func move(_ id: String, to place: Int) { change(id) { (d) throws(Refusal) in try d.move(id, to: place) } }

    public mutating func moveUp(_ id: String) { shift(id, by: -1) }
    public mutating func moveDown(_ id: String) { shift(id, by: 1) }
    private mutating func shift(_ id: String, by n: Int) {
        if let at = document.index(of: id) { move(id, to: at + n) }
    }

    public mutating func setRoot(_ id: String) { change(id) { (d) throws(Refusal) in try d.setRoot(id) } }

    public mutating func addPoint(after i: Int, of id: String) {
        change(id) { (d) throws(Refusal) in try d.addPoint(after: i, of: id) }
    }
    public mutating func removePoint(_ i: Int, of id: String) {
        change(id) { (d) throws(Refusal) in try d.removePoint(i, of: id) }
    }
    public mutating func setInput(_ i: Int, of id: String, to new: String) {
        change(id) { (d) throws(Refusal) in try d.setInput(i, of: id, to: new) }
    }
    public mutating func addInput(_ new: String, to id: String) {
        change(id) { (d) throws(Refusal) in try d.addInput(new, to: id) }
    }
    public mutating func removeInput(_ i: Int, of id: String) {
        change(id) { (d) throws(Refusal) in try d.removeInput(i, of: id) }
    }

    /// Other features that `delete` would take along, so that the app can ask first.
    public func alsoDeleted(with id: String) -> [String] { (try? document.deleting(id))?.others ?? [] }

    public mutating func delete(_ id: String) {
        if change(id, { (d) throws(Refusal) in d = try d.deleting(id).document }), selectedFeature == nil { selected = nil }
    }

    /// Takes text as it is typed. Numbers that follow each other in the same field are one step for undo, until
    /// `endTyping`. `start` is the value from before, which comes back when the field is empty.
    public mutating func type(_ text: String, in field: NumberField, of id: String, start: Double) {
        let isEmpty = text.allSatisfy(\.isWhitespace)
        guard let value = isEmpty ? start : Editor.number(text) else {
            refused = Problem(feature: id, field: field, message: "\(field.name) must be a number, such as 12.5.")
            return
        }
        change(id, field: field) { (d) throws(Refusal) in try d.set(field, of: id, to: value) }
    }

    public mutating func endTyping() { history.endMerging() }

    /// Reads a number as people type it: a comma may stand for the decimal point.
    public static func number(_ text: String) -> Double? {
        let plain = text.map { c -> Character in c == "," ? "." : c == "\u{2212}" ? "-" : c }.filter { !$0.isWhitespace }
        // Double also understands words and hexadecimal numbers.
        guard plain.allSatisfy({ "0123456789.-+eE".contains($0) }) else { return nil }
        return Double(String(plain))
    }

    @discardableResult
    mutating func change(
        _ id: String?, field: NumberField? = nil, _ change: (inout Document) throws(Refusal) -> Void
    ) -> Bool {
        var next = document
        do throws(Refusal) {
            try change(&next)
        } catch {
            refused = Problem(feature: id, field: field, message: error.message, constraints: error.constraints)
            return false
        }
        refused = nil
        picked = nil
        history.record(next, merging: field.flatMap { field in id.map { .typing($0, field) } })
        return true
    }
}

/// Documents before and after each change. They share the storage of features that did not change.
struct History: Sendable {
    /// Changes that follow each other in the same number, or in the same drag, are one step.
    enum Merging: Equatable, Sendable {
        case typing(String, NumberField)
        case drag(Int)
    }

    private struct Step: Sendable {
        let id: Int
        let document: Document
        /// Set while the next change of the same kind replaces this step.
        var merging: Merging?
        /// The shape in the open sketch that was not complete.
        var begun: SketchMode.Begun?
    }

    private var steps: [Step]
    private var at = 0
    private var made = 0

    init(_ document: Document) { steps = [Step(id: 0, document: document)] }

    var document: Document { steps[at].document }
    var step: Int { steps[at].id }
    var canUndo: Bool { at > 0 }
    var canRedo: Bool { at + 1 < steps.count }

    mutating func record(_ document: Document, merging: Merging? = nil, begun: SketchMode.Begun? = nil) {
        if document == self.document { return }
        steps.removeSubrange((at + 1)...)
        if at > 0, let merging, steps[at].merging == merging {
            steps.removeLast()
            at -= 1
            // Typed back to what it was: nothing has changed.
            if document == self.document { return }
        }
        made += 1
        steps.append(Step(id: made, document: document, merging: merging, begun: begun))
        at += 1
        let extra = steps.count - History.limit(for: document)
        if extra > 0 {
            steps.removeFirst(extra)
            at -= extra
        }
    }

    /// Fewer steps for very large documents, so that they do not fill the memory.
    private static func limit(for document: Document) -> Int {
        let size = document.features.reduce(0) { $0 + 10 + ($1.points?.count ?? 0) + $1.inputs.count
                + 8 * (($1.sketch?.entities.count ?? 0) + ($1.sketch?.constraints.count ?? 0)) }
        return min(1000, max(10, 5_000_000 / max(1, size)))
    }

    mutating func endMerging() { steps[at].merging = nil }

    var begun: SketchMode.Begun? { steps[at].begun }

    mutating func undo() {
        endMerging()
        if canUndo { at -= 1 }
    }

    mutating func redo() {
        endMerging()
        if canRedo { at += 1 }
    }
}
