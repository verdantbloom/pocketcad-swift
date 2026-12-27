import Foundation
import PocketCADKernel
import Testing

@testable import PocketCADCore

extension Dice {
    fileprivate mutating func number(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &self) }
}

/// Version 2 around features that are written as JSON.
func document2(_ features: String..., root: String, requires: String = #"["sketch"]"#, more: String = "") -> String {
    #"{"format":"pocketcad","version":2,"requires":\#(requires),\#(more)"features":["#
        + features.joined(separator: ",") + #"],"root":"\#(root)"}"#
}

private func point(_ id: String, _ x: Double, _ y: Double) -> SketchEntity { SketchEntity(id: id, shape: .point(Vec2(x, y))) }
private func line(_ id: String, _ a: String, _ b: String) -> SketchEntity { SketchEntity(id: id, shape: .line(a: a, b: b)) }

private func constraint(_ id: String, _ type: ConstraintType, _ refs: String..., value: Double? = nil) -> SketchConstraint {
    SketchConstraint(id: id, type: type, refs: refs, value: value)
}

private let square = #"{"id":"a","type":"point","x":0,"y":0},{"id":"b","type":"point","x":10,"y":0},"#
    + #"{"id":"c","type":"point","x":10,"y":10},{"id":"d","type":"point","x":0,"y":10},"#
    + #"{"id":"ab","type":"line","a":"a","b":"b"},{"id":"bc","type":"line","a":"b","b":"c"},"#
    + #"{"id":"cd","type":"line","a":"c","b":"d"},{"id":"da","type":"line","a":"d","b":"a"}"#

@Suite struct SketchFileTests {
    private let box = #"{"id":"box","type":"box","x":1,"y":1,"z":1}"#
    private let pad = #"{"id":"p","type":"pad","sketch":"s","h":5}"#

    private func sketch(_ entities: String, _ constraints: String = "") -> String {
        #"{"id":"s","type":"sketch","plane":"XY","entities":[\#(entities)],"constraints":[\#(constraints)]}"#
    }

    @Test func theVersionIsAsLowAsPossible() throws {
        var d = try parse(document2(box, sketch(square), root: "box"))
        #expect(d.serialized().contains("\"version\": 2") && d.serialized().contains("requires"))
        d = try d.deleting("s").document
        #expect(d.serialized().contains("\"version\": 1") && !d.serialized().contains("requires"))
        // "ext" and "label" mean nothing in version 1, where unknown members are kept as well.
        let plain = try parse(document2(#"{"id":"box","type":"box","x":1,"y":1,"z":1,"label":"L"}"#, root: "box", more: #""ext":{"a":[1]},"#))
        #expect(plain.serialized().contains("\"version\": 1") && plain.serialized().contains("\"label\": \"L\""))
        #expect(plain.serialized().contains("\"ext\""))
    }

    @Test func unknownThingsArePreserved() throws {
        let strange = #"{"id":"k1","type":"magic","refs":7,"value":"x","driving":"maybe","note":{"a":[1,2]}}"#
        let measured = #"{"id":"k2","type":"distance","refs":["a","b"],"value":"old","driving":false,"color":"red"}"#
        let text = document2(
            sketch(square.replacingOccurrences(of: #""b":"b"}"#, with: #""b":"b","tag":5}"#), strange + "," + measured), pad, root: "p",
            more: #""ext":{"us":1},"#)
        let first = try parse(text)
        let written = first.serialized()
        let second = try parse(written)
        #expect(first == second && second.serialized() == written)
        let s = try #require(second.feature("s")?.sketch)
        #expect(s.entity("ab")?.extra["tag"] == JSON(5))
        #expect(s.constraints[0].type == nil && s.constraints[0].extra["refs"] == JSON(7))
        #expect(s.constraints[0].extra["driving"] == .string("maybe") && s.constraints[0].extra["note"] != nil)
        #expect(s.constraints[1].value == nil && s.constraints[1].extra["value"] == .string("old"))
        #expect(second.extra["ext"] != nil && s.hasUnknownConstraint && s.freedom() == nil)
        #expect(isClose(try second.evaluate(with: ManifoldKernel()).volume, 500))
    }

    /// The kinds of error in the order of the format.
    @Test func errorsComeInOrder() throws {
        func code(_ text: String) -> CADError.Code? {
            do {
                _ = try parse(text).evaluate(with: ManifoldKernel())
                return nil
            } catch {
                return (error as? InvalidDocument)?.problems.first?.code ?? (error as? CADError)?.code
            }
        }
        let broken = #"{"id":"s","type":"sketch","plane":"QQ"}"#
        #expect(code(document2(broken, root: "s", requires: #"["sketch","warp"]"#)) == .unsupported)
        #expect(code(document2(broken, root: "s", requires: #"["warp"]"#).replacingOccurrences(of: ":2,", with: ":3,")) == .invalid)
        #expect(code(document2(broken, box, root: "box")) == .invalid)
        #expect(code(document2(sketch(square), box, root: "box", requires: #"[4]"#)) == .invalid)
        let open = sketch(#"{"id":"a","type":"point","x":0,"y":0},{"id":"b","type":"point","x":1,"y":0},{"id":"l","type":"line","a":"a","b":"b"}"#)
        #expect(code(document2(open, pad, box, root: "box")) == nil)
        #expect(code(document2(open, pad, box, root: "p")) == .profile)
    }

    @Test func profileErrorsNameThePadTheSketchAndThePlace() throws {
        let open = sketch(#"{"id":"a","type":"point","x":0,"y":0},{"id":"b","type":"point","x":1,"y":0},{"id":"l","type":"line","a":"a","b":"b"}"#)
        let d = try parse(document2(open, pad, root: "p"))
        #expect {
            try d.evaluate(with: ManifoldKernel())
        } throws: { error in
            let error = error as? CADError
            return error?.feature == "p"
                && error?.message == #"Feature "p" cannot use the sketch "s": the outline is open at "a"."#
        }
    }

    @Test func facesAreNamedAfterCurves() throws {
        let solid = try parse(document2(sketch(square), pad, root: "p")).evaluate(with: ManifoldKernel())
        #expect(Set(solid.faces.map(\.face)) == ["bottom", "top", "side:ab", "side:bc", "side:cd", "side:da"])
        // Every triangle of a side lies on the edge it is named after.
        for (t, face) in zip(solid.mesh.triangles, solid.mesh.faces) where solid.faces[Int(face)].face == "side:bc" {
            let (a, b, c) = solid.mesh.corners(t)
            #expect(a.x == 10 && b.x == 10 && c.x == 10)
        }
    }
}

@Suite struct ProfileTests {
    /// Random outlines with many random holes: the solid must be closed and have the volume of its polygons.
    @Test func manyHolesFillCorrectly() throws {
        var dice = Dice(state: 1)
        for _ in 0..<150 {
            var s = Sketch()
            var expected = 0.0
            // A star around holes on a grid, so that nothing touches.
            let corners = Int.random(in: 4...40, using: &dice)
            var ids: [String] = []
            var star: [Vec2] = []
            for k in 0..<corners {
                let r = dice.number(150...260), a = 360 * Double(k) / Double(corners)
                star.append(Vec2(r * cosDegrees(a), r * sinDegrees(a)))
            }
            for p in star { ids.append(s.addPoint(at: p)) }
            for k in ids.indices { s.entities.append(line("e\(k)", ids[k], ids[(k + 1) % corners])) }
            if corners < 6 { s.entities.removeAll { $0.kind == .line || $0.kind == .point }; star = [] }
            if star.isEmpty {
                let q = [Vec2(-200, -200), Vec2(200, -200), Vec2(200, 200), Vec2(-200, 200)]
                star = q
                let own = q.map { s.addPoint(at: $0) }
                for k in 0..<4 { s.entities.append(line("e\(k)", own[k], own[(k + 1) % 4])) }
            }
            for k in star.indices {
                let a = star[k], b = star[(k + 1) % star.count]
                expected += (a.x * b.y - a.y * b.x) / 2
            }
            for i in -3...3 {
                for j in -3...3 where Bool.random(using: &dice) {
                    let c = Vec2(Double(i) * 28, Double(j) * 28)
                    if length(c) > 100 { continue }
                    let n = Int.random(in: 3...24, using: &dice), r = dice.number(1...13.9)
                    let center = s.addPoint(at: c)
                    s.entities.append(
                        SketchEntity(id: "c\(i)_\(j)", shape: .circle(center: center, r: r, segments: n)))
                    expected -= Double(n) / 2 * r * r * sinDegrees(360 / Double(n))
                }
            }
            let mesh = Tessellator.pad(try s.profile().regions(), of: s, h: 2, h2: 1).mesh
            #expect(mesh.isClosed)
            #expect(isClose(mesh.volume, expected * 3, relative: 1e-9), "\(mesh.volume) \(expected * 3)")
        }
    }

    @Test func holesInLineAndIslands() throws {
        // Circles whose vertices line up exactly, and an island in one of them.
        var s = Sketch()
        let corners = [Vec2(0, 0), Vec2(100, 0), Vec2(100, 20), Vec2(0, 20)].map { s.addPoint(at: $0) }
        for k in 0..<4 { s.entities.append(line("e\(k)", corners[k], corners[(k + 1) % 4])) }
        for i in 0..<9 {
            let c = s.addPoint(at: Vec2(10 + 10 * Double(i), 10))
            s.entities.append(SketchEntity(id: "h\(i)", shape: .circle(center: c, r: 4, segments: 4)))
            if i == 4 { s.entities.append(SketchEntity(id: "island", shape: .circle(center: c, r: 2, segments: 4))) }
        }
        let profile = try s.profile()
        #expect(profile.loops.map(\.depth).sorted() == [0] + [Int](repeating: 1, count: 9) + [2])
        let mesh = Tessellator.pad(profile.regions(), of: s, h: 1, h2: 0).mesh
        #expect(mesh.isClosed && isClose(mesh.volume, 2000 - 9 * 32 + 8))
    }

    @Test func faultsSayWhere() throws {
        var s = Sketch(entities: [point("a", 0, 0), point("b", 10, 0), point("c", 10, 10), line("ab", "a", "b"), line("bc", "b", "c")])
        func fault() -> ProfileFault? {
            do { _ = try s.profile() } catch { return error }
            return nil
        }
        #expect(fault()?.reason == .open && fault()?.place == Vec2(0, 0))
        s.entities.append(line("ca", "c", "a"))
        #expect(fault() == nil)
        s.entities += [point("d", 20, 20), line("cd", "c", "d")]
        #expect(fault()?.reason == .branch(3) && fault()?.entities == ["c"])
        s.entities.removeLast()
        s.entities.append(SketchEntity(id: "o", shape: .circle(center: "d", r: 15, segments: 64)))
        #expect(fault()?.reason == .contact)
        for i in s.entities.indices { s.entities[i].isConstruction = true }
        #expect(fault()?.reason == .empty)
    }
}

@Suite struct SolverTests {
    /// A sketch with every kind of entity and every form of every constraint. It need not be solvable.
    private func everything(_ dice: inout Dice) -> Sketch {
        var s = Sketch()
        for i in 0..<8 { s.entities.append(point("p\(i)", dice.number(-20...20), dice.number(-20...20))) }
        s.entities += [line("l1", "p0", "p1"), line("l2", "p2", "p3")]
        s.entities.append(SketchEntity(id: "c1", shape: .circle(center: "p4", r: dice.number(1...9), segments: 8)))
        s.entities.append(SketchEntity(id: "a1", shape: .arc(center: "p5", start: "p6", end: "p7", segments: 8)))
        let forms: [(ConstraintType, [String])] = [
            (.coincident, ["p0", "p2"]), (.pointOn, ["p2", "l1"]), (.pointOn, ["p2", "c1"]), (.pointOn, ["p2", "a1"]),
            (.horizontal, ["l1"]), (.horizontal, ["p1", "p2"]), (.vertical, ["l1"]), (.vertical, ["p1", "p2"]),
            (.parallel, ["l1", "l2"]), (.perpendicular, ["l1", "l2"]), (.equal, ["l1", "l2"]), (.equal, ["c1", "a1"]),
            (.tangent, ["l1", "c1"]), (.tangent, ["l1", "a1"]), (.tangent, ["c1", "a1"]), (.tangent, ["l1", "a1", "p6"]),
            (.tangent, ["c1", "a1", "p7"]), (.symmetric, ["p2", "p3", "l1"]), (.symmetric, ["p2", "p3", "p4"]),
            (.midpoint, ["p4", "l1"]), (.fix, ["p3"]), (.distance, ["p0", "p3"]), (.distance, ["p3", "l1"]),
            (.distanceX, ["p0", "p3"]), (.distanceY, ["p0", "p3"]), (.radius, ["a1"]), (.diameter, ["c1"]), (.angle, ["l1", "l2"]),
        ]
        for (i, form) in forms.enumerated() {
            s.constraints.append(
                SketchConstraint(id: "k\(i)", type: form.0, refs: form.1, value: form.0.isDimension ? 7 : nil))
        }
        return s
    }

    @Test func derivativesMatchSmallSteps() {
        var dice = Dice(state: 1)
        for _ in 0..<50 {
            let system = SketchSystem(everything(&dice))
            // Away from the start, where every residual of "fix" is 0.
            let q = system.start.map { $0 + dice.number(0.01...0.5) }
            let rows = system.rows(q)
            #expect(rows.count == 34 && Set(system.equations.compactMap(\.constraint)).count == 28)
            for i in q.indices {
                var up = q, down = q
                up[i] += 1e-5
                down[i] -= 1e-5
                for ((row, a), b) in zip(zip(rows, system.rows(up)), system.rows(down)) {
                    let slope = row.slopes.reduce(0) { $1.0 == i ? $0 + $1.1 : $0 }
                    // An angle may jump from pi to -pi between the two.
                    let change = (a.value - b.value).remainder(dividingBy: 2 * .pi)
                    let measured = (abs(a.value - b.value) > 6 ? change : a.value - b.value) / 2e-5
                    #expect(abs(slope - measured) < 1e-4 * max(1, abs(slope)), "\(slope) \(measured)")
                }
            }
        }
    }

    /// What is reported as redundant must be what the definition says: remove it, and the rank stays.
    @Test func redundantIsWhatCanGo() throws {
        var dice = Dice(state: 1)
        var found = 0
        for _ in 0..<200 {
            var s = Sketch()
            // Corners of a grid, so that many constraints hold by themselves.
            for i in 0..<6 { s.entities.append(point("p\(i)", Double(i % 3) * 10, Double(i / 3) * 10)) }
            s.entities += [line("a", "p0", "p1"), line("b", "p1", "p2"), line("c", "p3", "p4"), line("d", "p0", "p3"), line("e", "p1", "p4")]
            let ids = s.entities.map(\.id)
            while s.constraints.count < 14 {
                let count = Int.random(in: 1...3, using: &dice)
                let chosen = Array(ids.shuffled(using: &dice).prefix(count))
                guard var offer = s.offers(for: chosen).randomElement(using: &dice) else { continue }
                offer.id = "k\(s.constraints.count)"
                var next = s
                next.constraints.append(offer)
                if next.freedom()?.isSolved == true { s = next }
            }
            let all = try #require(s.freedom())
            for constraint in s.constraints {
                var rest = s
                rest.constraints.removeAll { $0.id == constraint.id }
                let isSpare = rest.freedom()?.count == all.count
                #expect(isSpare == all.redundant.contains(constraint.id), "\(constraint)")
                if isSpare { found += 1 }
            }
        }
        #expect(found > 200)
    }

    @Test func aSolvedSketchDoesNotMove() {
        var s = Sketch(entities: [point("a", 0.1, 0.2), point("b", 3.3, 0.2), line("l", "a", "b")])
        s.constraints = [constraint("h", .horizontal, "l")]
        #expect(s.solved() == .solved(s))
    }

    @Test func aCollapseIsRefused() {
        var s = Sketch(entities: [point("a", 0, 0), point("b", 5, 0), line("l", "a", "b")])
        s.constraints = [constraint("k", .coincident, "a", "b")]
        #expect(s.solved() == .conflicting([]))
    }

    @Test func draggingFollowsAsFarAsItMay() throws {
        var s = Sketch(entities: [point("a", 0, 0), point("b", 10, 0), line("l", "a", "b")])
        s.constraints = [constraint("f", .fix, "a"), constraint("d", .distance, "a", "b", value: 10)]
        let turned = try #require(s.pulled(points: ["b": Vec2(0, 30)]))
        let b = try #require(turned.position("b"))
        #expect(isClose(length(b), 10, relative: 1e-8) && b.y > 9, "\(b)")
        let held = try #require(s.pulled(points: ["a": Vec2(5, 5)]))
        #expect(length(try #require(held.position("a"))) <= 1e-8)
        s.constraints = []
        let free = try #require(s.pulled(points: ["b": Vec2(-4, 7)]))
        #expect(length(try #require(free.position("b")) - Vec2(-4, 7)) < 1e-6 && free.position("a") == Vec2(0, 0))
    }
}
