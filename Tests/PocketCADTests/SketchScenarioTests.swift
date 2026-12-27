import PocketCADKernel
import Testing

@testable import PocketCADCore

/// Draws with fingers on a canvas of the size of an iPhone, as the UI tests of the app do.
private struct Hand {
    var e: Editor
    var canvas = SketchCanvas()

    init(_ e: Editor = Editor()) {
        self.e = e
        canvas.camera.viewSize = Vec2(390, 400)
        canvas.camera.scale = 4
        canvas.camera.center = Vec2(20, 10)
    }

    mutating func tap(_ x: Double, _ y: Double) {
        let s = canvas.camera.screen(Vec2(x, y))
        canvas.began(s, isFirst: true, &e)
        canvas.ended(&e)
    }

    mutating func drag(_ from: Vec2, _ to: Vec2, steps: Int = 10) {
        let a = canvas.camera.screen(from), b = canvas.camera.screen(to)
        canvas.began(a, isFirst: true, &e)
        var last = a
        for i in 1...steps {
            let next = a + (b - a) * (Double(i) / Double(steps))
            canvas.moved(from: [last], to: [next], &e)
            last = next
        }
        canvas.ended(&e)
    }

    /// Adds the constraint that a button with these words stands for.
    mutating func constrain(_ words: String) {
        guard let sketch = e.sketch, let mode = e.mode,
            let offer = sketch.offers(for: mode.chosen).first(where: { sketch.describe($0) == words })
        else {
            let offers = e.sketch.map { s in s.offers(for: e.mode?.chosen ?? []).map(s.describe) } ?? []
            Issue.record("\(words) is not among \(offers)")
            return
        }
        e.add(offer)
    }

    mutating func build() throws {
        let step = e.step
        do {
            e.finishBuild(of: step, .success(try e.document.evaluate(with: ManifoldKernel())))
        } catch let error as CADError {
            e.finishBuild(of: step, .failure(error))
        }
    }

    var volume: Double { ((e.solid?.volume ?? 0) * 10).rounded() / 10 }

    /// A plate of 40 by 20 with a hole in the middle, with every size given.
    mutating func drawPlate() {
        e.newSketch(on: .xy)
        e.setTool(.rectangle)
        tap(0, 0)
        tap(40, 20)
        e.setTool(.circle)
        tap(20, 10)
        tap(25, 10)
        e.setTool(.select)
        tap(10, 0)
        constrain("Distance 40 mm")
        e.choose(nil)
        tap(40, 5)
        constrain("Distance 20 mm")
        e.choose(nil)
        tap(20, 5)
        constrain("Radius 5 mm")
        e.choose(nil)
        tap(0, 0)
        tap(20, 10)
        constrain("Horizontal distance 20 mm")
        e.choose(nil)
        tap(0, 0)
        tap(20, 10)
        constrain("Vertical distance 10 mm")
        e.choose(nil)
    }
}

@Suite struct SketchScenarioTests {
    @Test func aPlateWithAHoleAndAPocket() throws {
        var h = Hand()
        h.drawPlate()
        #expect(h.e.refused == nil && h.e.mode?.fault == nil)
        #expect(h.e.mode?.freedom?.count == 0 && h.e.mode?.freedom?.redundant == [])
        #expect(h.e.mode?.freedom?.words == "0 degrees of freedom: fully constrained")
        h.e.closeSketch()
        h.e.addPad(of: "sketch1")
        try h.build()
        #expect(h.e.selected == "pad1" && h.volume == 7215.9)

        // Changing the earlier sketch rebuilds the solid.
        h.e.openSketch("sketch1")
        h.tap(10, 0)
        let width = try #require(h.e.sketch?.constraints.first { $0.type == .distance && $0.value == 40 })
        h.e.choose(width.id)
        h.e.enter("50", as: .value, of: width.id)
        #expect(h.e.refused == nil && h.e.mode?.freedom?.count == 0)
        try h.build()
        #expect(h.volume == 9215.9)
        h.e.closeSketch()

        h.e.newSketch(on: .xy)
        h.e.type("10", in: .offset, of: "sketch2", start: 0)
        h.e.endTyping()
        h.e.setTool(.circle)
        h.tap(35, 10)
        h.tap(40, 10)
        h.e.closeSketch()
        h.e.addPocket(of: "sketch2")
        try h.build()
        // A polygon with 64 corners, 5 deep.
        #expect(h.e.selected == "pocket1" && h.volume == 8823.8)
        #expect(h.e.document.pocketTool(of: "pocket1")?.id == "pad2")
        h.e.undo()
        try h.build()
        #expect(h.volume == 9215.9)
        h.e.redo()
        try h.build()
        #expect(h.volume == 8823.8)
        let again = try parse(h.e.document.serialized())
        #expect(again == h.e.document)
        #expect(h.e.alsoDeleted(with: "sketch2").count >= 1)
        h.e.delete("pocket1")
        try h.build()
        #expect(h.volume == 9215.9 && h.e.document.feature("pad2") == nil && h.e.document.feature("sketch2") != nil)
    }

    /// The same steps as `SketchingUITests`, so that a wrong expectation shows up here first.
    @Test func theStepsOfTheUITests() throws {
        func plate(_ h: inout Hand) throws {
            h.canvas.camera.center = .zero
            h.canvas.camera.scale = 402 * 0.84 / 80
            h.canvas.camera.viewSize = Vec2(402, 400)
            h.e.newSketch(on: .xy)
            h.e.setTool(.rectangle)
            h.tap(0, 0)
            h.tap(40, -40)
            #expect(h.e.mode?.freedom?.count == 2)
            h.e.setTool(.circle)
            h.tap(20, -20)
            h.tap(30, -20)
            #expect(h.e.mode?.freedom?.count == 5)
            h.e.setTool(.select)
            h.tap(10, 0)
            h.constrain("Distance 40 mm")
            let width = try #require(h.e.mode?.chosen.first)
            h.e.enter("50", as: .value, of: width)
            h.e.choose(nil)
            h.tap(0, -20)
            h.constrain("Distance 40 mm")
            h.e.choose(nil)
            h.tap(20, -10)
            h.constrain("Radius 10 mm")
            #expect(h.e.mode?.freedom?.count == 2)
            for words in ["Horizontal distance 20 mm", "Vertical distance 20 mm"] {
                h.e.choose(nil)
                h.tap(0, 0)
                h.tap(20, -20)
                h.constrain(words)
            }
            h.e.choose(nil)
            #expect(h.e.mode?.freedom?.count == 0)
        }
        var h = Hand()
        try plate(&h)
        h.e.closeSketch()
        h.e.addPad(of: "sketch1")
        try h.build()
        #expect(h.volume == 16863.5)
        h.e.openSketch("sketch1")
        let width = try #require(h.e.sketch?.constraints.first { $0.value == 50 })
        h.e.enter("60", as: .value, of: width.id)
        h.e.closeSketch()
        try h.build()
        #expect(h.volume == 20863.5)
        h.e.newSketch(on: .xy)
        h.e.type("10", in: .offset, of: "sketch2", start: 0)
        h.e.setTool(.rectangle)
        h.tap(40, -10)
        h.tap(50, -30)
        h.e.closeSketch()
        h.e.addPocket(of: "sketch2")
        try h.build()
        #expect(h.volume == 19863.5)

        h = Hand()
        try plate(&h)
        h.tap(10, -40)
        h.constrain("Distance 50 mm")
        let extra = try #require(h.e.mode?.chosen.first)
        #expect(h.e.mode?.freedom?.redundant.isEmpty == false)
        h.e.enter("45", as: .value, of: extra)
        #expect(h.e.refused?.message.hasPrefix("These constraints cannot all hold together: ") == true)
        h.e.deleteInSketch()
        #expect(h.e.mode?.freedom?.redundant == [] && h.e.mode?.freedom?.count == 0)

        h = Hand()
        h.e.newSketch(on: .xy)
        h.e.setTool(.line)
        for (x, y) in [(0.0, 0.0), (30.0, 0.0), (30.0, 20.0), (30.0, 20.0)] { h.tap(x, y) }
        #expect(h.e.mode?.fault?.message(names: false) == "the outline is open" && h.e.mode?.pending == [])
        h.e.setTool(.arc)
        for (x, y) in [(30.0, 20.0), (0.0, 0.0), (10.0, 20.0)] { h.tap(x, y) }
        #expect(h.e.mode?.fault == nil && h.e.mode?.freedom?.count == 3)
        h.e.setTool(.select)
        h.drag(Vec2(30, 20), Vec2(35, 30))
        #expect(h.e.mode?.freedom?.count == 3 && h.e.mode?.fault == nil)
        h.tap(10, 0)
        let sketch = try #require(h.e.sketch)
        let length = try #require(sketch.offers(for: h.e.mode?.chosen ?? []).first { $0.type == .distance })
        h.constrain(sketch.describe(length))
        #expect(h.e.mode?.freedom?.count == 2)
    }

    /// Undo goes back through every step of drawing, and each state in between can be written and read.
    @Test func undoInTheMiddleOfASketch() throws {
        var h = Hand()
        h.drawPlate()
        let end = h.e.document
        var count = 0
        while h.e.canUndo {
            h.e.undo()
            count += 1
            #expect(try parse(h.e.document.serialized()) == h.e.document)
        }
        // Sketch, a corner is there already, rectangle, centre, circle, five sizes.
        #expect(count == 9 && h.e.document == .new() && h.e.mode == nil)
        while h.e.canRedo { h.e.redo() }
        #expect(h.e.document == end)
    }

    @Test func anOpenSketchIsRestored() throws {
        var h = Hand()
        h.drawPlate()
        let session = Session(document: h.e.document, hasChanges: true, file: nil, sketch: h.e.mode?.id)
        let read = try #require(Session(parsing: Array(session.serialized().utf8)))
        #expect(read == session && read.sketch == "sketch1")
        let e = Editor(read.document, isSaved: false, sketch: read.sketch)
        #expect(e.mode?.id == "sketch1" && e.mode?.freedom?.count == 0 && e.hasChanges)
        #expect(Editor(read.document, sketch: "gone").mode == nil)
    }

    @Test func aLineChain() throws {
        var h = Hand()
        h.e.newSketch(on: .xz)
        h.e.setTool(.line)
        h.tap(0, 0)
        h.tap(30, 0)
        h.tap(30, 20)
        #expect(h.e.mode?.pending.count == 1)
        h.e.undo()
        // The chain goes on from the corner before.
        #expect(h.e.mode?.pending.first.flatMap { h.e.sketch?.position($0) } == Vec2(30, 0))
        h.tap(30, 20)
        #expect(h.e.mode?.fault?.reason == .open)
        h.tap(0, 0)
        #expect(h.e.mode?.fault == nil && h.e.mode?.pending == [])
        let kinds = h.e.sketch?.constraints.compactMap(\.type)
        #expect(kinds == [.fix, .horizontal, .vertical])
        h.e.closeSketch()
        h.e.addPad(of: "sketch1")
        try h.build()
        #expect(h.volume == 3000)
        #expect(h.e.solid?.bounds.min.y == -10 && h.e.solid?.bounds.max.z == 20)
        h.e.flip("pad1")
        try h.build()
        #expect(h.volume == 3000 && h.e.solid?.bounds.max.y == 10)
        h.e.setPlane(.yz, of: "sketch1")
        try h.build()
        #expect(h.volume == 3000 && h.e.solid?.bounds.max.y == 30)
    }

    /// A shape that was begun and then given up leaves nothing behind.
    @Test func givingUpLeavesNothing() {
        var h = Hand()
        h.e.newSketch(on: .xy)
        for tool in [SketchTool.rectangle, .circle, .line, .arc] {
            h.e.setTool(tool)
            h.tap(10, 10)
            #expect(h.e.sketch?.entities.count == 2)
            h.e.setTool(.select)
            #expect(h.e.sketch?.entities.count == 1, "\(tool)")
        }
        h.e.setTool(.point)
        h.tap(10, 10)
        h.e.setTool(.circle)
        h.tap(10, 10)
        h.e.closeSketch()
        #expect(h.e.document.feature("sketch1")?.sketch?.entities.count == 2, "a drawn point stays")
    }

    @Test func anArcAndConstruction() throws {
        var h = Hand()
        h.e.newSketch(on: .xy)
        h.e.setTool(.arc)
        h.tap(10, 0)
        h.tap(30, 0)
        h.tap(20, 10)
        let arc = try #require(h.e.sketch?.entities.last)
        #expect(arc.kind == .arc && isClose(h.e.sketch?.radius(of: arc) ?? 0, 10))
        #expect(arc.ends.compactMap { h.e.sketch?.position($0) } == [Vec2(30, 0), Vec2(10, 0)])
        h.e.setTool(.line)
        h.tap(10, 0)
        h.tap(30, 0)
        #expect(h.e.mode?.fault == nil)
        h.e.setTool(.select)
        h.tap(15, 0)
        h.e.toggleConstruction()
        #expect(h.e.mode?.fault?.reason == .open)
        h.e.toggleConstruction()
        #expect(h.e.mode?.fault == nil)
        h.e.deleteInSketch()
        #expect(h.e.sketch?.entities.contains { $0.kind == .line } == false && h.e.mode?.chosen == [])
        #expect(h.e.sketch?.entities.contains { $0.id == arc.id } == true)
    }

    @Test func draggingIsOneStepAndObeys() throws {
        var h = Hand()
        h.e.newSketch(on: .xy)
        h.e.setTool(.rectangle)
        h.tap(0, 0)
        h.tap(40, 20)
        h.e.setTool(.select)
        let before = h.e.document
        // To the nearest place on the grid of 5 mm.
        h.drag(Vec2(40, 20), Vec2(31, 27))
        #expect(h.e.sketch?.entities.contains { distance(h.e.sketch?.position($0.id) ?? .zero, Vec2(30, 25)) < 1e-5 } == true)
        h.e.undo()
        h.canvas.usesGrid = false
        h.drag(Vec2(40, 20), Vec2(31, 27))
        let corners = h.e.sketch?.entities.compactMap { $0.kind == .point ? h.e.sketch?.position($0.id) : nil } ?? []
        for corner in [Vec2(0, 0), Vec2(31, 0), Vec2(31, 27), Vec2(0, 27)] {
            #expect(corners.contains { distance($0, corner) < 1e-5 }, "\(corner) \(corners)")
        }
        #expect(h.e.mode?.freedom?.isSolved == true && !h.e.isDragging && h.canvas.focus == nil)
        h.e.undo()
        #expect(h.e.document == before)
        // The fixed point stays where it is.
        h.drag(Vec2(0, 0), Vec2(9, 9))
        #expect(length(h.e.sketch?.position("origin") ?? Vec2(9, 9)) < 1e-7)
        // Beside everything a finger moves the view.
        let camera = h.canvas.camera, step = h.e.step
        h.drag(Vec2(20, 10), Vec2(25, 10))
        #expect(h.canvas.camera != camera && h.e.step == step)
    }

    @Test func conflictsAndRedundancyAreExplained() throws {
        var h = Hand()
        h.drawPlate()
        // The opposite side is as long already.
        h.tap(10, 20)
        h.constrain("Distance 40 mm")
        #expect(h.e.refused == nil && h.e.mode?.freedom?.count == 0)
        #expect(h.e.mode?.freedom?.redundant.count ?? 0 >= 2)
        let id = try #require(h.e.mode?.chosen.first)
        let before = h.e.document
        h.e.enter("45", as: .value, of: id)
        #expect(h.e.document == before)
        let refused = try #require(h.e.refused)
        #expect(refused.message.hasPrefix("These constraints cannot all hold together: "), "\(refused.message)")
        #expect(refused.message.contains("Distance 40 mm") && refused.message.contains("Distance 45 mm"))
        #expect(refused.constraints.contains(id))
        #expect(h.canvas.picture(h.e).labels.contains { $0.style == .wrong })
        h.e.setDriving(false, of: id)
        #expect(h.e.refused == nil && h.e.mode?.freedom?.redundant == [])
        h.e.enter("abc", as: .value, of: id)
        #expect(h.e.refused?.message == "Value must be a number, such as 12.5.")
        h.e.deleteInSketch(id)
        #expect(h.e.sketch?.constraint(id) == nil && h.e.mode?.freedom?.count == 0)
    }

    /// Every type of the format is offered for a fitting choice, and can be added.
    @Test func everyConstraintCanBeAdded() throws {
        func p(_ id: String, _ x: Double, _ y: Double) -> SketchEntity { SketchEntity(id: id, shape: .point(Vec2(x, y))) }
        let sketch = Sketch(entities: [
            p("a", 0, 0), p("b", 10, 1), p("c", 1, 12), p("d", 14, 15), p("e", 30, 0), p("f", 35, 2), p("g", 50, 0),
            SketchEntity(id: "l1", shape: .line(a: "a", b: "b")), SketchEntity(id: "l2", shape: .line(a: "c", b: "d")),
            SketchEntity(id: "c1", shape: .circle(center: "e", r: 4, segments: 64)),
            SketchEntity(id: "c2", shape: .circle(center: "g", r: 6, segments: 64)),
        ])
        let choices: [ConstraintType: [String]] = [
            .coincident: ["a", "c"], .pointOn: ["f", "c1"], .horizontal: ["l1"], .vertical: ["l2"], .parallel: ["l1", "l2"],
            .perpendicular: ["l1", "l2"], .equal: ["c1", "c2"], .tangent: ["l1", "c1"], .symmetric: ["a", "b", "l2"],
            .midpoint: ["f", "l1"], .fix: ["a"], .distance: ["f", "l1"], .distanceX: ["a", "d"], .distanceY: ["a", "d"],
            .radius: ["c1"], .diameter: ["c2"], .angle: ["l1", "l2"],
        ]
        for type in ConstraintType.allCases {
            let chosen = try #require(choices[type])
            var e = Editor(Document.new())
            e.newSketch(on: .xy)
            var document = e.document
            try document.setSketch(sketch, of: "sketch1")
            e = Editor(document, sketch: "sketch1")
            // The order of choosing must not matter for whether it is offered.
            for order in [chosen, chosen.reversed()] {
                #expect(e.sketch?.offers(for: order).contains { $0.type == type } == true, "\(type) \(order)")
            }
            let offer = try #require(e.sketch?.offers(for: chosen).first { $0.type == type })
            e.add(offer)
            #expect(e.refused == nil && e.sketch?.constraints.count == 1, "\(type) \(e.refused?.message ?? "")")
            #expect(e.mode?.freedom?.isSolved == true)
            #expect(try parse(e.document.serialized()) == e.document)
        }
    }

    /// What is on screen while a sketch is open must hold no name when a picture is taken.
    @Test func sketchMessagesHaveNoNames() throws {
        let text = document2(
            #"{"id":"box","type":"box","x":1,"y":1,"z":1}"#,
            #"{"id":"secret","type":"sketch","plane":"XY","entities":[{"id":"secret-a","type":"point","x":0,"y":0},"#
                + #"{"id":"secret-b","type":"point","x":9,"y":0},{"id":"secret-l","type":"line","a":"secret-a","b":"secret-b"}],"#
                + #""constraints":[{"id":"secret-k","type":"secret-magic","refs":[]}]}"#,
            root: "box")
        var e = Editor(try parse(text), sketch: "secret")
        #expect(e.mode?.freedom == nil && e.mode?.fault?.message(names: false).contains("secret") == false)
        e.setTool(.point)
        e.place(Placement(at: Vec2(3, 3)))
        #expect(e.refused?.message.contains("Delete it") == true && e.refused?.message.contains("secret") == false)
        #expect(e.sketch.map { $0.describe($0.constraints[0]) } == "Unknown constraint")
        // Deleting it makes the sketch usable again.
        e.deleteInSketch("secret-k")
        #expect(e.mode?.freedom?.count == 4 && e.refused == nil)
        let line = SketchConstraint(id: "", type: .distance, refs: ["secret-a", "secret-b"], value: 9)
        e.add(line)
        e.add(SketchConstraint(id: "", type: .distance, refs: ["secret-b", "secret-a"], value: 8))
        #expect(e.refused != nil && e.refused?.message.contains("secret") == false)
        #expect(SketchCanvas().picture(e).labels.allSatisfy { !$0.text.contains("secret") })
    }

    /// Random taps and drags never break the document.
    @Test func randomDrawing() throws {
        var dice = Dice(state: 7)
        for _ in 0..<12 {
            var h = Hand()
            h.e.newSketch(on: .xy)
            for _ in 0..<60 {
                let p = Vec2(Double.random(in: -20...60, using: &dice), Double.random(in: -30...50, using: &dice))
                switch Int.random(in: 0..<12, using: &dice) {
                case 0...1: h.e.setTool(SketchTool.allCases.randomElement(using: &dice)!)
                case 2: h.e.undo()
                case 3: h.e.redo()
                case 4:
                    if let ids = h.e.sketch?.entities.map(\.id) {
                        h.e.choose(nil)
                        for id in ids.shuffled(using: &dice).prefix(2) { h.e.choose(id) }
                        if let offer = h.e.sketch?.offers(for: h.e.mode?.chosen ?? []).randomElement(using: &dice) { h.e.add(offer) }
                    }
                case 5: if h.e.mode?.tool == .select { h.e.deleteInSketch() }
                case 6:
                    h.drag(p, p + Vec2(Double.random(in: -20...20, using: &dice), Double.random(in: -20...20, using: &dice)), steps: 3)
                default: h.tap(p.x, p.y)
                }
                _ = h.canvas.picture(h.e)
                guard try parse(h.e.document.serialized()) == h.e.document else {
                    Issue.record("the document broke")
                    return
                }
                if h.e.mode == nil { h.e.redo(); h.e.openSketch("sketch1") }
                if let freedom = h.e.mode?.freedom { #expect(freedom.isSolved) }
            }
        }
    }
}
