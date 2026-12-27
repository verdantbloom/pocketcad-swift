/// What the app keeps for itself, so that it can go on where it was after the system or the user ended it.
public struct Session: Equatable, Sendable {
    public var document: Document
    public var hasChanges: Bool
    /// How the system finds the document's file again. Text that only the app understands.
    public var file: String?

    /// The sketch that was open for drawing.
    public var sketch: String?

    public init(document: Document, hasChanges: Bool, file: String?, sketch: String? = nil) {
        self.document = document
        self.hasChanges = hasChanges
        self.file = file
        self.sketch = sketch
    }

    public func serialized() -> String {
        var o = JSONObject()
        o.append("document", .string(document.serialized()))
        o.append("hasChanges", .bool(hasChanges))
        if let file { o.append("file", .string(file)) }
        if let sketch { o.append("sketch", .string(sketch)) }
        return JSON.object(o).formatted()
    }

    /// Nil when the text is damaged.
    public init?(parsing bytes: [UInt8]) {
        guard case .object(let o)? = try? JSON(parsing: bytes), let text = o["document"]?.string,
            let document = try? Document(parsing: Array(text.utf8))
        else { return nil }
        self.init(
            document: document, hasChanges: o["hasChanges"] != .bool(false), file: o["file"]?.string,
            sketch: o["sketch"]?.string)
    }
}
