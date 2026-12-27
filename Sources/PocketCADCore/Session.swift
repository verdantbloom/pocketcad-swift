/// What the app keeps for itself, so that it can go on where it was after the system or the user ended it.
public struct Session: Equatable, Sendable {
    public var document: Document
    public var hasChanges: Bool
    /// How the system finds the document's file again. Text that only the app understands.
    public var file: String?

    public init(document: Document, hasChanges: Bool, file: String?) {
        self.document = document
        self.hasChanges = hasChanges
        self.file = file
    }

    public func serialized() -> String {
        var o = JSONObject()
        o.append("document", .string(document.serialized()))
        o.append("hasChanges", .bool(hasChanges))
        if let file { o.append("file", .string(file)) }
        return JSON.object(o).formatted()
    }

    /// Nil when the text is damaged.
    public init?(parsing bytes: [UInt8]) {
        guard case .object(let o)? = try? JSON(parsing: bytes), let text = o["document"]?.string,
            let document = try? Document(parsing: Array(text.utf8))
        else { return nil }
        self.init(document: document, hasChanges: o["hasChanges"] != .bool(false), file: o["file"]?.string)
    }
}
