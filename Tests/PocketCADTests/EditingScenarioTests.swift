import PocketCADKernel
import Testing

@testable import PocketCADCore

/// The same steps as the UI tests of the app, so that a wrong expectation shows up here first.
@Suite struct EditingScenarioTests {
    private func build(_ e: inout Editor) throws {
        let step = e.step
        do {
            e.finishBuild(of: step, .success(try e.document.evaluate(with: ManifoldKernel())))
        } catch let error as CADError {
            e.finishBuild(of: step, .failure(error))
        }
    }

    /// Types one character after the other, as the app does.
    private func type(_ text: String, _ field: String, in e: inout Editor) throws {
        let feature = try #require(e.selectedFeature)
        var fields = feature.numberFields
        for i in (feature.points ?? []).indices { fields += [.point(i, .x), .point(i, .y)] }
        let found = try #require(fields.first { $0.name == field })
        let before = try #require(feature.value(of: found))
        for n in 1...text.count { e.type(String(text.prefix(n)), in: found, of: feature.id, start: before) }
        e.endTyping()
        try build(&e)
    }

    private func isClose(_ e: Editor, _ volume: Double) -> Bool { abs((e.solid?.volume ?? 0) - volume) < 0.06 }

    @Test func aPlateWithAHole() throws {
        var e = Editor()
        e.select("box1")
        try type("60", "Size X", in: &e)
        try type("10", "Size Z", in: &e)
        #expect(isClose(e, 12000))
        e.add(.cylinder)
        try build(&e)
        #expect(e.selected == "cylinder1" && isClose(e, 2341.1))
        e.add(.subtract)
        try build(&e)
        #expect(e.selected == "subtract1" && isClose(e, 11219.6))
        e.select("cylinder1")
        try type("7.5", "Radius", in: &e)
        #expect(isClose(e, 10244.2))
        e.undo()
        try build(&e)
        #expect(isClose(e, 11219.6))
        e.redo()
        try build(&e)
        #expect(isClose(e, 10244.2) && !e.canRedo)
    }

    @Test func mistakesKeepTheShape() throws {
        var e = Editor()
        e.add(.cylinder)
        try build(&e)
        try type("0", "Radius", in: &e)
        #expect(e.problem(at: "cylinder1") == "Radius must be greater than 0.")
        #expect(isClose(e, 2341.1))
        try type("6", "Radius", in: &e)
        #expect(e.refused == nil && isClose(e, 3371.2))
        e.add(.transform)
        try build(&e)
        try type("500", "Move X", in: &e)
        e.add(.intersect)
        try build(&e)
        #expect(e.problem(at: "intersect1") == "The result \"intersect1\" is empty: nothing is left of the solid.")
        #expect(!e.isCurrent && isClose(e, 3371.2))
        e.select("transform1")
        try type("0", "Move X", in: &e)
        #expect(e.buildError == nil && isClose(e, 2247.4))
    }

    @Test func namesOrderAndDeleting() throws {
        var e = Editor()
        e.add(.cylinder)
        e.rename("cylinder1", to: "drill")
        #expect(e.selected == "drill")
        e.add(.subtract)
        try build(&e)
        #expect(isClose(e, 6439.3))
        e.select("drill")
        e.moveDown("drill")
        #expect(e.problem(at: "drill") == "\"subtract1\" uses \"drill\", so \"drill\" must stay above it.")
        e.moveUp("drill")
        try build(&e)
        #expect(e.refused == nil && isClose(e, 6439.3))
        #expect(e.alsoDeleted(with: "box1") == ["subtract1"])
        e.delete("box1")
        try build(&e)
        #expect(isClose(e, 2341.1) && e.document.feature("subtract1") == nil)
        e.undo()
        try build(&e)
        #expect(isClose(e, 6439.3))
        #expect(e.alsoDeleted(with: "drill").isEmpty)
        e.delete("drill")
        try build(&e)
        #expect(isClose(e, 8000))
    }

    @Test func anOutline() throws {
        var e = Editor()
        e.add(.extrude)
        try build(&e)
        #expect(isClose(e, 4000))
        try type("40", "Point 2 X", in: &e)
        #expect(isClose(e, 4500))
        try type("0", "Point 2 X", in: &e)
        #expect(e.problem(at: "extrude1") == "The outline repeats point 1.")
        #expect(isClose(e, 4500))
        e.addPoint(after: 0, of: "extrude1")
        try build(&e)
        #expect(e.selectedFeature?.points?[1] == Vec2(20, 0) && isClose(e, 4500))
    }
}
