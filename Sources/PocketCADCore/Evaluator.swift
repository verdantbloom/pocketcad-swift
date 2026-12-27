/// The engine that does booleans. Solids may hold native memory and stay with the task that made them.
public protocol Kernel {
    associatedtype Solid

    func solid(from mesh: Mesh) throws(KernelError) -> Solid
    /// For `.subtract` the first solid is the base and the rest are removed from it.
    func combine(_ operation: BooleanOperation, _ solids: [Solid]) throws(KernelError) -> Solid
    /// Each triangle keeps the face of the input triangle it came from.
    func mesh(from solid: Solid) throws(KernelError) -> Mesh
}

public struct KernelError: Error, Equatable, Sendable {
    public let message: String

    public init(_ message: String) { self.message = message }
}

/// A face, named after the feature that made it. Transforms and booleans keep the name.
public struct FaceName: Hashable, Sendable {
    public let feature: String
    public let face: String

    public init(feature: String, face: String) {
        self.feature = feature
        self.face = face
    }
}

public struct EvaluatedModel: Sendable {
    public let mesh: Mesh
    /// `mesh.faces` indexes this.
    public let faces: [FaceName]
    public let bounds: Bounds
    /// In cubic millimetres.
    public let volume: Double
}

extension Document {
    /// Builds the solid of `root` in one pass over the features. Throws `CADError`, or `CancellationError`
    /// when `isCancelled`, which is asked before each feature, says so.
    public func evaluate(
        with kernel: some Kernel, isCancelled: () -> Bool = { false }
    ) throws -> EvaluatedModel {
        var evaluation = Evaluation(kernel: kernel)
        let needed = reachable()
        for feature in features where needed.contains(feature.id) {
            if isCancelled() { throw CancellationError() }
            if let sketch = feature.sketch {
                evaluation.sketches[feature.id] = sketch
                continue
            }
            try evaluation.add(feature)
        }
        guard let mesh = evaluation.values[root]?.mesh else {
            throw CADError(.invalid, "The root \"\(root)\" is not a feature in this document.")
        }
        guard let bounds = mesh.bounds else {
            throw CADError(
                .emptyResult, feature: root, "The result \"\(root)\" is empty: nothing is left of the solid.")
        }
        let volume = mesh.volume
        guard volume.isFinite else { throw tooLarge(root) }
        return EvaluatedModel(mesh: mesh, faces: evaluation.faces, bounds: bounds, volume: volume)
    }

    /// The root and everything it uses. Inputs come first, so one backwards pass finds them all.
    private func reachable() -> Set<String> {
        var needed: Set = [root]
        for feature in features.reversed() where needed.contains(feature.id) { needed.formUnion(feature.inputs) }
        return needed
    }
}

private func tooLarge(_ id: String) -> CADError {
    CADError(.invalid, feature: id, "Feature \"\(id)\" is too large to compute.")
}

private struct Evaluation<K: Kernel> {
    struct Value {
        let mesh: Mesh
        var solid: K.Solid?
    }

    let kernel: K
    var values: [String: Value] = [:]
    var sketches: [String: Sketch] = [:]
    var faces: [FaceName] = []

    init(kernel: K) { self.kernel = kernel }

    mutating func add(_ feature: Feature) throws {
        let value = try value(of: feature)
        guard value.mesh.isFinite else { throw tooLarge(feature.id) }
        values[feature.id] = value
    }

    private mutating func value(of feature: Feature) throws -> Value {
        switch feature.kind {
        case .box(let x, let y, let z):
            return primitive(feature.id, Tessellator.box(x: x, y: y, z: z))
        case .cylinder(let r, let h, let segments):
            return primitive(feature.id, Tessellator.cylinder(r: r, h: h, segments: segments))
        case .sphere(let r, let segments):
            return primitive(feature.id, Tessellator.sphere(r: r, segments: segments))
        case .extrude(let points, let h):
            return primitive(feature.id, Tessellator.extrude(points: points, h: h))
        case .sketch: preconditionFailure("a sketch has no solid")
        case .pad(let id, let h, let h2):
            guard let sketch = sketches[id] else {
                throw CADError(
                    .invalid, feature: feature.id, "Feature \"\(feature.id)\" uses \"\(id)\", which is not an earlier sketch.")
            }
            do throws(ProfileFault) {
                let regions = try sketch.profile().regions()
                return primitive(feature.id, Tessellator.pad(regions, of: sketch, h: h, h2: h2))
            } catch {
                throw CADError(
                    .profile, feature: feature.id,
                    "Feature \"\(feature.id)\" cannot use the sketch \"\(id)\": \(error.message(names: true)).")
            }
        case .transform(let id, let translate, let rotate):
            let mesh = try input(id, of: feature).mesh
            return Value(mesh: Tessellator.transform(mesh, translate: translate, rotate: rotate))
        case .boolean(let operation, let inputs):
            // One input is the identity.
            if inputs.count == 1 { return try input(inputs[0], of: feature) }
            do {
                var solids: [K.Solid] = []
                for id in inputs { solids.append(try solid(id, of: feature)) }
                let result = try kernel.combine(operation, solids)
                return Value(mesh: try kernel.mesh(from: result), solid: result)
            } catch let error as KernelError {
                throw CADError(
                    .kernel, feature: feature.id,
                    "Feature \"\(feature.id)\" could not be computed: \(error.message).")
            }
        }
    }

    private mutating func primitive(_ id: String, _ solid: Tessellator.Solid) -> Value {
        var mesh = solid.mesh
        let first = UInt32(faces.count)
        for i in mesh.faces.indices { mesh.faces[i] += first }
        faces += solid.faces.map { FaceName(feature: id, face: $0) }
        return Value(mesh: mesh)
    }

    private func input(_ id: String, of feature: Feature) throws -> Value {
        guard let value = values[id] else {
            throw CADError(
                .invalid, feature: feature.id,
                "Feature \"\(feature.id)\" uses \"\(id)\", which is not an earlier feature.")
        }
        return value
    }

    /// The kernel's copy of an input, made once however often it is used.
    private mutating func solid(_ id: String, of feature: Feature) throws -> K.Solid {
        let value = try input(id, of: feature)
        if let solid = value.solid { return solid }
        let solid = try kernel.solid(from: value.mesh)
        values[id]?.solid = solid
        return solid
    }
}
