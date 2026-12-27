/// A problem to show to the user. `message` is a full sentence that names the feature, if there is one.
public struct CADError: Error, Equatable, Sendable, CustomStringConvertible {
    public enum Code: String, Sendable {
        case invalid = "E_INVALID"
        /// The file needs something that this app cannot do.
        case unsupported = "E_UNSUPPORTED"
        /// The curves of a sketch do not make a clean outline.
        case profile = "E_PROFILE"
        /// A round or bevel is on an edge that is gone.
        case brokenReference = "E_BROKEN_REF"
        /// A round or bevel does not fit on its solid.
        case rim = "E_RIM"
        case emptyResult = "E_EMPTY_RESULT"
        case kernel = "E_KERNEL"
    }

    public let code: Code
    public let feature: String?
    public let message: String

    public init(_ code: Code, feature: String? = nil, _ message: String) {
        self.code = code
        self.feature = feature
        self.message = message
    }

    public var description: String { "\(code.rawValue): \(message)" }
}

/// Everything wrong with a document, in file order. Never empty.
public struct InvalidDocument: Error, Equatable, Sendable, CustomStringConvertible {
    public let problems: [CADError]

    public var description: String { problems.map(\.description).joined(separator: "\n") }
}
