import Foundation
import PocketCADKernel
import Testing

@testable import PocketCADCore

private func box(_ id: String, _ x: Double, _ y: Double, _ z: Double) -> Feature {
    Feature(id: id, kind: .box(x: x, y: y, z: z))
}
private func move(_ id: String, _ input: String, _ to: Vec3, rotate: Vec3 = .zero) -> Feature {
    Feature(id: id, kind: .transform(input: input, translate: to, rotate: rotate))
}
private func boolean(_ id: String, _ operation: BooleanOperation, _ inputs: String...) -> Feature {
    Feature(id: id, kind: .boolean(operation, inputs: inputs))
}

/// The last feature is the root.
private func evaluate(_ features: Feature...) throws -> EvaluatedModel {
    try Document(name: nil, features: features, root: features.last!.id).evaluate(with: ManifoldKernel())
}

private func check(_ model: EvaluatedModel, volume: Double, _ lo: Vec3, _ hi: Vec3) {
    #expect(model.mesh.isClosed)
    #expect(isClose(model.volume, volume), "volume \(model.volume), expected \(volume)")
    #expect(isClose(model.bounds.min, lo) && isClose(model.bounds.max, hi), "\(model.bounds)")
}

@Suite struct EvaluatorTests {
    @Test func overlappingAndSeparateBoxes() throws {
        let a = box("a", 10, 10, 10), b = move("b", "a", Vec3(4, 3, 2)), far = move("b", "a", Vec3(30, 0, 0))
        // They share a box of 6 x 7 x 8.
        check(try evaluate(a, b, boolean("r", .union, "a", "b")), volume: 1664, Vec3(-5, -5, 0), Vec3(9, 8, 12))
        check(try evaluate(a, b, boolean("r", .subtract, "a", "b")), volume: 664, Vec3(-5, -5, 0), Vec3(5, 5, 10))
        check(try evaluate(a, b, boolean("r", .intersect, "a", "b")), volume: 336, Vec3(-1, -2, 2), Vec3(5, 5, 10))
        check(try evaluate(a, far, boolean("r", .union, "a", "b")), volume: 2000, Vec3(-5, -5, 0), Vec3(35, 5, 10))
    }

    @Test func nestedBooleansWithThreeTools() throws {
        let hole = 16.0 / 2 * 9 * sin(.pi / 8)
        let model = try evaluate(
            box("plate", 60, 20, 5),
            Feature(id: "rod", kind: .cylinder(r: 3, h: 20, segments: 16)),
            move("one", "rod", Vec3(-20, 0, -5)), move("two", "rod", Vec3(20, 0, -5)),
            box("block", 6, 6, 20), move("low", "block", Vec3(0, 0, -5)),
            move("core", "one", Vec3(20, 0, 0)),
            // A square hole in the plate that keeps a round pin in its middle.
            boolean("frame", .subtract, "low", "core"),
            boolean("part", .subtract, "plate", "one", "two", "frame"))
        check(model, volume: 6000 - 5 * (hole * 2 + 36 - hole), Vec3(-30, -10, 0), Vec3(30, 10, 5))
    }

    @Test func emptySolidsAreFineUntilTheRoot() throws {
        let a = box("a", 10, 10, 10), far = move("far", "a", Vec3(50, 0, 0))
        let none = boolean("none", .intersect, "a", "far")
        check(try evaluate(a, far, none, boolean("r", .subtract, "a", "none")), volume: 1000, Vec3(-5, -5, 0), Vec3(5, 5, 10))
        check(try evaluate(a, far, none, boolean("r", .union, "none", "a")), volume: 1000, Vec3(-5, -5, 0), Vec3(5, 5, 10))
        for last in [none, move("r", "none", Vec3(1, 2, 3)), boolean("r", .subtract, "none", "a")] {
            #expect {
                _ = try last == none ? evaluate(a, far, none) : evaluate(a, far, none, last)
            } throws: { ($0 as? CADError)?.code == .emptyResult && ($0 as? CADError)?.feature == last.id }
        }
    }

    @Test func facesKeepTheirNamesThroughABoolean() throws {
        let model = try evaluate(
            box("plate", 40, 30, 10), Feature(id: "rod", kind: .cylinder(r: 5, h: 20, segments: 32)),
            move("drill", "rod", Vec3(3, 0, -5)), boolean("part", .subtract, "plate", "drill"))
        var used: Set<FaceName> = []
        for (t, face) in zip(model.mesh.triangles, model.mesh.faces) {
            let name = model.faces[Int(face)]
            used.insert(name)
            let (a, b, c) = model.mesh.corners(t)
            for p in [a, b, c] {
                switch (name.feature, name.face) {
                case ("plate", "x-"): #expect(p.x == -20)
                case ("plate", "x+"): #expect(p.x == 20)
                case ("plate", "y-"): #expect(p.y == -15)
                case ("plate", "y+"): #expect(p.y == 15)
                case ("plate", "z-"): #expect(p.z == 0)
                case ("plate", "z+"): #expect(p.z == 10)
                case ("rod", "side"): #expect(isClose(Vec3(p.x - 3, p.y, 0).length, 5))
                default: Issue.record("unexpected face \(name)")
                }
            }
        }
        #expect(used.count == 7)
    }

    @Test func onlyWhatTheRootNeedsIsBuilt() throws {
        // Unused features may even be impossible to compute.
        let model = try Document(
            name: nil,
            features: [box("a", 1, 1, 1), box("huge", 1e300, 1e300, 1e300), move("m", "huge", Vec3(1e308, 0, 0))],
            root: "a"
        ).evaluate(with: ManifoldKernel())
        #expect(model.faces.allSatisfy { $0.feature == "a" })
    }

    @Test func sizesBeyondDoublesAreAnErrorNotACrash() {
        for features in [
            [box("a", 1e200, 1e200, 1e200)],
            [box("a", 1e308, 1, 1), move("b", "a", Vec3(1.7e308, 0, 0))],
            [box("a", 1e200, 1e200, 1e200), box("b", 1, 1, 1), boolean("c", .union, "a", "b")],
        ] {
            #expect(throws: CADError.self) {
                try Document(name: nil, features: features, root: features.last!.id).evaluate(with: ManifoldKernel())
            }
        }
    }

    @Test func canBeCancelled() throws {
        let document = Document(name: nil, features: [box("a", 1, 1, 1), move("b", "a", .zero)], root: "b")
        var asked = 0
        #expect(throws: CancellationError.self) {
            try document.evaluate(with: ManifoldKernel()) {
                asked += 1
                return asked == 2
            }
        }
    }

    @Test func theKernelRejectsAnOpenMesh() {
        var mesh = Tessellator.box(x: 1, y: 1, z: 1).mesh
        mesh.triangles.removeLast()
        mesh.faces.removeLast()
        #expect(throws: KernelError.self) { try ManifoldKernel().solid(from: mesh) }
    }

    /// Run with the address sanitizer, this shows that no native solid leaks or is freed twice.
    @Test func tenThousandBooleans() throws {
        let kernel = ManifoldKernel()
        let a = try kernel.solid(from: Tessellator.box(x: 10, y: 10, z: 10).mesh)
        let b = try kernel.solid(
            from: Tessellator.transform(Tessellator.box(x: 10, y: 10, z: 10).mesh, translate: Vec3(4, 3, 2), rotate: .zero))
        let operations: [(BooleanOperation, Double)] = [(.union, 1664), (.subtract, 664), (.intersect, 336)]
        for i in 0..<10_000 {
            let (operation, volume) = operations[i % 3]
            let mesh = try kernel.mesh(from: try kernel.combine(operation, [a, b]))
            if !isClose(mesh.volume, volume) { Issue.record("round \(i): volume \(mesh.volume)") }
        }
    }
}

@Suite struct STLTests {
    /// Written for the test alone: joins corners by exact position.
    private func read(_ bytes: [UInt8]) throws -> (mesh: Mesh, normals: [Vec3]) {
        func integer(_ at: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(bytes[at + $1]) << (8 * UInt32($1)) } }
        func vector(_ at: Int) -> Vec3 {
            let v = (0..<3).map { Double(Float(bitPattern: integer(at + 4 * $0))) }
            return Vec3(v[0], v[1], v[2])
        }
        let count = Int(integer(80))
        try #require(bytes.count == 84 + 50 * count)
        var mesh = Mesh(), normals: [Vec3] = [], known: [Vec3: UInt32] = [:]
        for t in 0..<count {
            let at = 84 + 50 * t
            normals.append(vector(at))
            var triangle = SIMD3<UInt32>()
            for i in 0..<3 {
                let p = vector(at + 12 + 12 * i)
                if known[p] == nil {
                    known[p] = UInt32(mesh.positions.count)
                    mesh.positions.append(p)
                }
                triangle[i] = known[p]!
            }
            mesh.triangles.append(triangle)
            mesh.faces.append(0)
        }
        return (mesh, normals)
    }

    @Test func readsBackAsTheSameSolid() throws {
        for file in ["subtract-hole", "sphere-32", "transform"] {
            let bytes = Array(try Data(contentsOf: sharedFixtures.appendingPathComponent(file + ".pcad")))
            let model = try Document(parsing: bytes).evaluate(with: ManifoldKernel())
            let stl = STL.binary(model.mesh)
            #expect(stl.count == 84 + 50 * model.mesh.triangles.count)
            #expect(stl.starts(with: "pocketcad".utf8))
            let (mesh, normals) = try read(stl)
            #expect(mesh.isClosed)
            #expect(isClose(mesh.volume, model.volume, relative: 1e-6))
            for (t, normal) in zip(mesh.triangles, normals) {
                let (a, b, c) = mesh.corners(t)
                #expect(isClose((b - a).cross(c - a).normalized, normal, within: 1e-4))
            }
        }
    }
}
