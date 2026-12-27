/// The kinds of feature of the shared format, in the order in which the app offers them.
public enum FeatureType: String, CaseIterable, Sendable {
    case box, cylinder, sphere, extrude, sketch, pad, round, bevel, transform, union, subtract, intersect
}

public enum Axis: Int, CaseIterable, Sendable {
    case x, y, z

    public var name: String { ["X", "Y", "Z"][rawValue] }
}

/// One number of a feature that can be edited.
public enum NumberField: Hashable, Sendable {
    case size(Axis)
    case radius, height, segments
    /// How far a pad reaches below the plane of its sketch, and where that plane is.
    case heightBelow, offset
    /// How far a bevel goes into the end face, and along the wall.
    case inward, alongWall
    case translate(Axis), rotate(Axis)
    /// Points of an extrusion are counted from 0. They have no Z.
    case point(Int, Axis)

    public var name: String {
        switch self {
        case .size(let axis): "Size \(axis.name)"
        case .radius: "Radius"
        case .height: "Height"
        case .heightBelow: "Height below"
        case .offset: "Offset"
        case .inward: "Into the face"
        case .alongWall: "Along the wall"
        case .segments: "Segments"
        case .translate(let axis): "Move \(axis.name)"
        case .rotate(let axis): "Turn \(axis.name)"
        case .point(let i, let axis): "Point \(i + 1) \(axis.name)"
        }
    }

    public enum Unit: Sendable { case millimetres, degrees, none }

    public var unit: Unit {
        switch self {
        case .rotate: .degrees
        case .segments: .none
        default: .millimetres
        }
    }
}

/// Why a change was not made: a full sentence. Names of features are always between double quotes.
public struct Refusal: Error, Equatable, Sendable {
    public let message: String

    /// Constraints of the sketch that stand in the way.
    public let constraints: [String]

    init(_ message: String, constraints: [String] = []) {
        self.message = message
        self.constraints = constraints
    }
}

extension Feature {
    public var type: FeatureType {
        switch kind {
        case .box: .box
        case .cylinder: .cylinder
        case .sphere: .sphere
        case .extrude: .extrude
        case .transform: .transform
        case .boolean(.union, _): .union
        case .boolean(.subtract, _): .subtract
        case .boolean(.intersect, _): .intersect
        case .sketch: .sketch
        case .pad: .pad
        case .rim(let rim):
            switch rim.shape {
            case .round: .round
            case .bevel: .bevel
            }
        }
    }

    /// The numbers to edit, except those of points.
    public var numberFields: [NumberField] {
        switch kind {
        case .box: Axis.allCases.map { .size($0) }
        case .cylinder: [.radius, .height, .segments]
        case .sphere: [.radius, .segments]
        case .extrude: [.height]
        case .transform: Axis.allCases.map { .translate($0) } + Axis.allCases.map { .rotate($0) }
        case .boolean: []
        case .sketch: [.offset]
        case .pad: [.height, .heightBelow]
        case .rim: type == .round ? [.radius, .segments] : [.inward, .alongWall]
        }
    }

    /// The outline of an extrusion.
    public var points: [Vec2]? {
        guard case .extrude(let points, _) = kind else { return nil }
        return points
    }

    /// Nil when this feature has no such number.
    public func value(of field: NumberField) -> Double? {
        switch (kind, field) {
        case (.rim(let rim), _):
            switch (rim.shape, field) {
            case (.round(let r, _), .radius): r
            case (.round(_, let n), .segments): Double(n)
            case (.bevel(let d, _), .inward): d
            case (.bevel(let d, let d2), .alongWall): d2 ?? d
            default: nil
            }
        case (.box(let x, let y, let z), .size(let axis)): Vec3(x, y, z)[axis.rawValue]
        case (.cylinder(let r, _, _), .radius), (.sphere(let r, _), .radius): r
        case (.cylinder(_, let h, _), .height), (.extrude(_, let h), .height), (.pad(_, let h, _), .height): h
        case (.pad(_, _, let h2), .heightBelow): h2
        case (.sketch(let sketch), .offset): sketch.offset
        case (.cylinder(_, _, let n), .segments), (.sphere(_, let n), .segments): Double(n)
        case (.transform(_, let translate, _), .translate(let axis)): translate[axis.rawValue]
        case (.transform(_, _, let rotate), .rotate(let axis)): rotate[axis.rawValue]
        case (.extrude(let points, _), .point(let i, let axis)):
            points.indices.contains(i) && axis != .z ? points[i][axis.rawValue] : nil
        default: nil
        }
    }

    /// Changes one number, by the same rules as those for reading a file.
    mutating func set(_ field: NumberField, to value: Double) throws(Refusal) {
        guard value.isFinite else { throw Refusal("\(field.name) is too large.") }
        func size() throws(Refusal) -> Double {
            if value > 0 { return value }
            throw Refusal("\(field.name) must be greater than 0.")
        }
        func count(_ range: ClosedRange<Int> = Feature.segmentRange) throws(Refusal) -> Int {
            if let n = Int(exactly: value), range.contains(n) { return n }
            throw Refusal("\(field.name) must be a whole number from \(range.lowerBound) to \(range.upperBound).")
        }
        switch (kind, field) {
        case (.box(let x, let y, let z), .size(let axis)):
            var sizes = Vec3(x, y, z)
            sizes[axis.rawValue] = try size()
            kind = .box(x: sizes.x, y: sizes.y, z: sizes.z)
        case (.cylinder(_, let h, let n), .radius): kind = .cylinder(r: try size(), h: h, segments: n)
        case (.cylinder(let r, _, let n), .height): kind = .cylinder(r: r, h: try size(), segments: n)
        case (.cylinder(let r, let h, _), .segments): kind = .cylinder(r: r, h: h, segments: try count())
        case (.sphere(_, let n), .radius): kind = .sphere(r: try size(), segments: n)
        case (.sphere(let r, _), .segments): kind = .sphere(r: r, segments: try count())
        case (.extrude(let points, _), .height): kind = .extrude(points: points, h: try size())
        case (.transform(let input, var translate, let rotate), .translate(let axis)):
            translate[axis.rawValue] = value
            kind = .transform(input: input, translate: translate, rotate: rotate)
        case (.transform(let input, let translate, var rotate), .rotate(let axis)):
            rotate[axis.rawValue] = value
            kind = .transform(input: input, translate: translate, rotate: rotate)
        case (.extrude(var points, _), .point(let i, let axis)) where points.indices.contains(i) && axis != .z:
            points[i][axis.rawValue] = value
            try setPoints(points)
        case (.pad(let sketch, _, let h2), .height): try setPad(sketch, value, h2)
        case (.pad(let sketch, let h, _), .heightBelow): try setPad(sketch, h, value)
        case (.rim(var rim), _):
            switch (rim.shape, field) {
            case (.round(_, let n), .radius): rim.shape = .round(r: try size(), segments: n)
            case (.round(let r, _), .segments): rim.shape = .round(r: r, segments: try count(Feature.arcSegmentRange))
            case (.bevel(_, let d2), .inward): rim.shape = .bevel(d: try size(), d2: d2)
            // The same again means that both follow each other.
            case (.bevel(let d, _), .alongWall): rim.shape = .bevel(d: d, d2: try size() == d ? nil : value)
            default: throw Refusal("This feature has no \(field.name).")
            }
            kind = .rim(rim)
        case (.sketch(var sketch), .offset):
            sketch.offset = value
            kind = .sketch(sketch)
        default: throw Refusal("This feature has no \(field.name).")
        }
    }

    private mutating func setPad(_ sketch: String, _ h: Double, _ h2: Double) throws(Refusal) {
        if h < 0 || h2 < 0 { throw Refusal("The heights of a pad must not be negative.") }
        guard h + h2 > 0 else { throw Refusal("One of the two heights must be greater than 0.") }
        kind = .pad(sketch: sketch, h: h, h2: h2)
    }

    mutating func setPoints(_ points: [Vec2]) throws(Refusal) {
        guard case .extrude(_, let h) = kind else { throw Refusal("This feature has no points.") }
        if let problem = Polygon.problem(points) { throw Refusal("The outline \(problem).") }
        kind = .extrude(points: points, h: h)
    }

    mutating func setInputs(_ inputs: [String]) {
        switch kind {
        case .transform(_, let translate, let rotate):
            kind = .transform(input: inputs[0], translate: translate, rotate: rotate)
        case .boolean(let operation, _): kind = .boolean(operation, inputs: inputs)
        case .pad(_, let h, let h2): kind = .pad(sketch: inputs[0], h: h, h2: h2)
        case .rim(var rim):
            rim.input = inputs[0]
            kind = .rim(rim)
        default: break
        }
    }

    static let segmentRange = 3...1024
    static let arcSegmentRange = 1...1024

    /// Checks bytes, because Swift treats some non-ASCII letters as equal to ASCII ones.
    static func isID(_ s: String) -> Bool {
        (1...64).contains(s.utf8.count)
            && s.utf8.allSatisfy { c in
                switch c {
                case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
                    UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "_"), UInt8(ascii: "."), UInt8(ascii: "-"):
                    true
                default: false
                }
            }
    }
}
