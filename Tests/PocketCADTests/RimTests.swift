import Feedback
import Foundation
import PocketCADKernel
import Testing

@testable import PocketCADCore

private func rectangle(_ id: String, _ w: Double, _ d: Double, extra: String = "", plane: String = "XY", offset: Double = 0) -> String {
    let points = [(0.0, 0.0), (w, 0), (w, d), (0, d)].enumerated().map { i, p in
        #"{"id":"p\#(i)","type":"point","x":\#(p.0),"y":\#(p.1)}"#
    }
    let lines = (0..<4).map { #"{"id":"l\#($0)","type":"line","a":"p\#($0)","b":"p\#(($0 + 1) % 4)"}"# }
    return #"{"id":"\#(id)","type":"sketch","plane":"\#(plane)","offset":\#(offset),"entities":["#
        + (points + lines).joined(separator: ",") + extra + #"],"constraints":[]}"#
}

private let hole = #",{"id":"m","type":"point","x":20,"y":15},{"id":"c","type":"circle","center":"m","r":5,"segments":4}"#
private let box = #"{"id":"box","type":"box","x":40,"y":30,"z":10}"#

private func evaluate(_ d: Document) throws -> EvaluatedModel { try d.evaluate(with: ManifoldKernel()) }

@Suite struct RimTests {
    @Test func everyWayOfSavingListsWhatTheFileNeeds() throws {
        func needs(_ d: Document) throws -> [String]? {
            guard case .object(let o) = try JSON(parsing: Array(d.serialized().utf8)) else { return nil }
            #expect(try parse(d.serialized()) == d)
            guard case .array(let list)? = o["requires"] else {
                #expect(o["version"]?.double == 1)
                return nil
            }
            #expect(o["version"]?.double == 2)
            return list.compactMap(\.string)
        }
        var e = Editor()
        #expect(try needs(e.document) == nil)
        e.add(.round)
        #expect(e.refused == nil)
        #expect(try needs(e.document) == ["rims"])
        e.newSketch(on: .xy)
        e.closeSketch()
        #expect(try needs(e.document) == ["sketch", "rims"])
        // What the app keeps when it is ended.
        let session = Session(document: e.document, hasChanges: true, file: nil)
        let again = try #require(Session(parsing: Array(session.serialized().utf8)))
        #expect(again.document == e.document)
        #expect(try needs(again.document) == ["sketch", "rims"])
        e.delete("round1")
        #expect(try needs(e.document) == ["sketch"])
        e.undo()
        #expect(try needs(e.document) == ["sketch", "rims"])
        e.delete("round1")
        e.delete("sketch1")
        #expect(try needs(e.document) == nil)
        // A capability that nothing needs any more goes, unknown keys stay.
        let text = #"{"format":"pocketcad","version":2,"requires":["rims","sketch"],"ext":{"a":1},"features":[\#(box)],"root":"box"}"#
        let plain = try parse(text)
        #expect(try needs(plain) == nil)
        #expect(plain.serialized().contains("\"ext\""))
    }

    @Test func faultsOfSizeAndEdgesOpenAndCanBeRepaired() throws {
        let round = #"{"id":"r","type":"round","input":"pad","at":"top","r":50,"segments":8,"sides":["l0","gone"]}"#
        let text = document2(
            rectangle("s", 40, 30), #"{"id":"pad","type":"pad","sketch":"s","h":10}"#, round, root: "r", requires: #"["sketch", "rims"]"#)
        var e = Editor(try parse(text))
        func code() -> CADError.Code? {
            do { _ = try evaluate(e.document); return nil } catch { return (error as? CADError)?.code }
        }
        #expect(code() == .brokenReference)
        #expect(e.document.rimOptions(of: "r")?.lost == 1)
        e.dropLostEdges(of: "r")
        #expect(e.document.feature("r")?.rim?.edges == .sides(["l0"]) && code() == .rim)
        e.type("3", in: .radius, of: "r", start: 50)
        #expect(code() == nil)
        // Only what the result needs counts.
        e.type("50", in: .radius, of: "r", start: 3)
        e.setRoot("pad")
        #expect(code() == nil)
    }

    @Test func pocketsAndBossesAreTreatedBelowTheBoolean() throws {
        let text = document2(
            box, rectangle("s", 10, 8, offset: 10), root: "box", requires: #"["sketch"]"#)
        var e = Editor(try parse(text))
        func volume() throws -> Double {
            let solid = try evaluate(e.document)
            e.finishBuild(of: e.step, .success(solid))
            #expect(solid.mesh.isClosed)
            return solid.volume
        }
        _ = try volume()
        e.addPocket(of: "s")
        #expect(try isClose(volume(), 12000 - 400))
        let plain = e.document
        e.addRim(.bevel, on: "pocket1")
        #expect(e.selected == "bevel1" && e.document.root == "pocket1" && e.refused == nil)
        #expect(e.document.feature("bevel1")?.rim?.input == "pad1" && e.document.feature("bevel1")?.rim?.place == .mouth)
        #expect(e.document.feature("pocket1")?.inputs == ["box", "bevel1"])
        #expect(e.document.rimOptions(of: "bevel1")?.place == "Pocket opening")
        // 2 mm around the opening: three rectangles by the rule of Simpson.
        let sections: Double = 80 + 4 * 12 * 10 + 14 * 12
        let opening = sections / 3 - 160
        #expect(try isClose(volume(), 12000 - 400 - opening))
        e.addRim(.round, on: "pocket1")
        let options = try #require(e.document.rimOptions(of: "round1"))
        #expect(options.place == "Pocket floor" && options.places.map(\.words) == ["Pocket opening", "Pocket floor"])
        #expect(e.document.feature("round1")?.rim?.input == "bevel1")
        #expect(try volume() > 12000 - 400 - opening)
        #expect(e.document.pocketTool(of: "pocket1")?.id == "pad1")
        // The other way round, both stay where they were on the pocket.
        e.flip("pad1")
        #expect(e.document.feature("bevel1")?.rim?.place == .foot && e.document.feature("round1")?.rim?.place == .top)
        #expect(e.document.rimOptions(of: "round1")?.place == "Pocket floor")
        e.undo()
        // The pocket goes with everything on it.
        #expect(e.alsoDeleted(with: "pocket1") == [])
        e.delete("pocket1")
        #expect(e.document.features.map(\.id) == ["box", "s"] && e.document.root == "box")
        while e.document != plain { e.undo() }

        // A boss: its foot gets wider.
        e = Editor(try parse(text))
        e.addPad(of: "s")
        e.add(.union)
        #expect(try isClose(volume(), 12000 + 800))
        e.select("pad1")
        e.addRim(.round, on: "pad1")
        #expect(e.document.rimOptions(of: "round1")?.places.map(\.words) == ["Top", "Foot of the boss", "Bottom"])
        e.addRim(.round, on: "pad1")
        #expect(e.document.rimOptions(of: "round2")?.place == "Foot of the boss" && e.document.root == "union1")
        #expect(e.document.feature("union1")?.inputs == ["box", "round2"])
        #expect(try evaluate(e.document).mesh.isClosed)
    }

    @Test func loopsAndSidesAreChosen() throws {
        let text = document2(
            rectangle("s", 40, 30, extra: hole), #"{"id":"pad","type":"pad","sketch":"s","h":10}"#, root: "pad", requires: #"["sketch"]"#)
        var e = Editor(try parse(text))
        e.addRim(.bevel, on: "pad")
        let id = try #require(e.selected)
        var options: Document.RimOptions { e.document.rimOptions(of: id)! }
        #expect(options.choice == .all && options.loops.map(\.words) == ["Outline, 40 × 30 mm", "Hole 1, 10 × 10 mm"])
        #expect(options.loops.allSatisfy { $0.isChosen } && options.sides.count == 5)
        e.toggleEdge("l3", of: id)
        #expect(e.document.feature(id)?.rim?.edges == .loops(["c"]))
        e.toggleEdge("c", of: id)
        #expect(e.refused?.feature == id && e.document.feature(id)?.rim?.edges == .loops(["c"]))
        e.toggleEdge("l2", of: id)
        #expect(e.document.feature(id)?.rim?.edges == .loops(["c", "l0"]) && e.refused == nil)
        e.setEdgeChoice(.sides, of: id)
        #expect(options.sides.allSatisfy { $0.isChosen })
        e.toggleEdge("c", of: id)
        for l in ["l1", "l3"] { e.toggleEdge(l, of: id) }
        #expect(e.document.feature(id)?.rim?.edges == .sides(["l0", "l2"]))
        let solid = try evaluate(e.document)
        let left: Double = 11500 - 160
        #expect(solid.mesh.isClosed && isClose(solid.volume, left))
        #expect(options.sides[0].words == "1: Line 40 mm" && options.sides[4].words == "5: Circle R 5")
        // The words are for pictures that others see, too.
        for words in options.loops.map(\.words) + options.sides.map(\.words) { #expect(!words.contains("l0")) }
        #expect(try parse(e.document.serialized()) == e.document)
    }

    @Test func whatCannotBeRoundedSaysSo() throws {
        var e = Editor()
        e.add(.sphere)
        let before = e.document
        e.add(.round)
        #expect(e.document == before && e.refused?.message == "A sphere has no edge that could be rounded or bevelled.")
        #expect(e.problem(at: "sphere1") != nil)
        // A second one on the same edges goes to the other end, a third one has no place.
        e = Editor()
        e.add(.round)
        e.add(.bevel)
        #expect(e.document.features.compactMap(\.rim).map(\.place) == [.top, .bottom])
        e.add(.round)
        #expect(e.refused?.message.hasPrefix("No round of 0.1 mm or more fits here.") == true)
        e.setPlace(.mouth, of: "round1")
        #expect(e.refused?.feature == "round1" && e.document.features.compactMap(\.rim).map(\.place) == [.top, .bottom])
        e.setInput(0, of: "round1", to: "bevel1")
        #expect(e.refused?.message.contains("above it") == true)
        #expect(e.document.freeInputs(of: "round1").isEmpty)
    }

    @Test func numbersFollowTheRules() {
        var e = Editor()
        e.add(.bevel)
        func set(_ text: String, _ field: NumberField) { e.type(text, in: field, of: "bevel1", start: 2) }
        set("3", .inward)
        #expect(e.document.feature("bevel1")?.rim?.shape == .bevel(d: 3, d2: nil))
        set("4", .alongWall)
        #expect(e.document.feature("bevel1")?.rim?.shape == .bevel(d: 3, d2: 4))
        set("0", .inward)
        #expect(e.refused?.message == "Into the face must be greater than 0.")
        set("3", .alongWall)
        #expect(e.document.feature("bevel1")?.rim?.shape == .bevel(d: 3, d2: nil))
        e.add(.round)
        e.type("1025", in: .segments, of: "round1", start: 8)
        #expect(e.refused?.message == "Segments must be a whole number from 1 to 1024.")
    }

    /// Every message of the shared faulty files, with all names in them made recognisable.
    @Test func messagesLoseTheirNames() throws {
        let folder = sharedFixtures.deletingLastPathComponent().appendingPathComponent("cad-v2-rims/invalid")
        var count = 0
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where file.pathExtension == "pcad" {
            var text = try String(contentsOf: file, encoding: .utf8)
            guard case .object(let o) = try JSON(parsing: Array(text.utf8)), case .array(let features)? = o["features"] else { continue }
            var ids: [String] = []
            for case .object(let feature) in features {
                if let id = feature["id"]?.string { ids.append(id) }
                guard case .array(let entities)? = feature["entities"] else { continue }
                for case .object(let entity) in entities { if let id = entity["id"]?.string { ids.append(id) } }
            }
            // Names that are also words of the format would break the file.
            let words: Set = ["box", "cylinder", "extrude", "pad", "round", "bevel", "sketch", "top", "x", "y", "z", "h", "r", "d"]
            for id in Set(ids).subtracting(words) {
                text = text.replacingOccurrences(of: "\"\(id)\"", with: "\"secret\(id)\"")
            }
            var messages = problems(text).map(\.message)
            if messages.isEmpty {
                do { _ = try evaluate(parse(text)) } catch { messages.append(try #require(error as? CADError).message) }
            }
            #expect(!messages.isEmpty, "\(file.lastPathComponent)")
            for message in messages {
                count += message.contains("secret") ? 1 : 0
                #expect(!FeedbackReport.withoutNames(message).contains("secret"), "\(message)")
            }
        }
        #expect(count > 10)
    }

    // MARK: Tapping

    /// Taps at the places in space, seen as on an iPhone.
    private func tap(_ p: Vec3, _ e: inout Editor) throws {
        let solid = try evaluate(e.document)
        e.finishBuild(of: e.step, .success(solid))
        var camera = OrbitCamera()
        let size = Vec2(402, 400)
        camera.fit(solid.bounds, viewSize: size)
        e.pick(solid.hit(at: camera.project(p, viewSize: size).at, camera: camera, viewSize: size))
    }

    @Test func tapsFindTheEdge() throws {
        let text = document2(
            #"{"id":"box","type":"box","x":60,"y":60,"z":20}"#, rectangle("s", 20, 20, offset: 20), root: "box", requires: #"["sketch"]"#)
        var e = Editor(try parse(text))
        try tap(Vec3(0, -30, 19.9), &e)
        #expect(e.selected == "box" && e.picked == Document.PickedEdge(prism: "box", place: .top, wall: "y-"))
        #expect(e.pickedWords == "Tapped: Top")
        e.addRim(.round, on: "box")
        #expect(e.document.feature("round1")?.rim?.place == .top && e.picked == nil)
        // Now the round is selected, and the other edge moves it.
        try tap(Vec3(0, -30, 0.1), &e)
        #expect(e.document.feature("round1")?.rim?.place == .bottom && e.selected == "round1")
        // In the middle of a wall nothing changes.
        let step = e.step
        try tap(Vec3(0, -30, 10), &e)
        #expect(e.step == step && e.selected == "round1")
        e.undo()
        e.undo()

        e.finishBuild(of: e.step, .success(try evaluate(e.document)))
        e.addPocket(of: "s")
        e.select(nil)
        // On the far wall of the pocket, close to its opening, and then at its floor.
        try tap(Vec3(10, 20, 19.8), &e)
        #expect(e.selected == "pocket1" && e.pickedWords == "Tapped: Pocket opening")
        e.addRim(.bevel, on: "pocket1")
        #expect(e.document.feature("bevel1")?.rim?.place == .mouth && e.document.feature("bevel1")?.rim?.input == "pad1")
        #expect(e.document.root == "pocket1")
        // On the slope itself.
        e.select(nil)
        try tap(Vec3(10, 21, 19), &e)
        #expect(e.selected == "bevel1")

        e = Editor()
        e.add(.sphere)
        try tap(Vec3(5, -5, 7), &e)
        #expect(e.selected == "sphere1" && e.pickedWords == "A sphere has no edge that could be rounded or bevelled.")
        e.pick(nil)
        #expect(e.selected == "sphere1")
    }

    /// Where two solids cross, there is an edge that belongs to neither.
    @Test func edgesBetweenSolidsAreRefused() throws {
        let text = document(
            #"{"id":"a","type":"box","x":60,"y":60,"z":10}"#, #"{"id":"b","type":"cylinder","r":10,"h":40,"segments":32}"#,
            #"{"id":"u","type":"union","inputs":["a","b"]}"#, root: "u")
        var e = Editor(try parse(text))
        try tap(Vec3(5, -8.7, 10.5), &e)
        #expect(e.pickedWords?.hasPrefix("This edge was made by combining two solids") == true)
        let before = e.document
        let selected = try #require(e.selected)
        e.addRim(.round, on: selected)
        #expect(e.document == before && e.refused?.message.hasPrefix("This edge was made by combining") == true)
    }

    // MARK: Meshes

    /// Writing changes nothing, and the numbers are those of the fixtures almost to the last digit.
    @Test func sharedFixturesSurviveSaving() throws {
        let folder = sharedFixtures.deletingLastPathComponent().appendingPathComponent("cad-v2-rims")
        var count = 0
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where file.pathExtension == "pcad" {
            let d = try Document(parsing: Array(try Data(contentsOf: file)))
            #expect(try parse(d.serialized()) == d, "\(file.lastPathComponent)")
            let expected = file.deletingPathExtension().appendingPathExtension("expected.json")
            guard case .object(let o) = try JSON(parsing: Array(try Data(contentsOf: expected))),
                let volume = o["volume"]?.double, let area = o["area"]?.double
            else {
                #expect(throws: CADError.self) { try evaluate(d) }
                continue
            }
            let solid = try evaluate(d)
            #expect(isClose(solid.volume, volume, relative: 1e-9), "\(file.lastPathComponent)")
            #expect(isClose(solid.mesh.area, area, relative: 1e-9), "\(file.lastPathComponent)")
            count += 1
        }
        #expect(count >= 40)
    }

    @Test func namesOfFacesSayWhereTheyComeFrom() throws {
        var e = Editor()
        e.add(.round)
        let solid = try evaluate(e.document)
        #expect(Set(solid.faces.map { "\($0.feature) \($0.face)" }).isSuperset(of: ["box1 z+", "box1 z-", "box1 x-", "round1 rim:x-"]))
        #expect(isClose(solid.bounds.max.z, 20))
    }

    /// Random sizes and choices: either refused in words, or a closed solid.
    @Test func randomRimsAreClosedOrRefused() throws {
        var dice = Dice(state: 11)
        let text = document2(
            rectangle("s", 40, 30, extra: hole), #"{"id":"pad","type":"pad","sketch":"s","h":10,"h2":4}"#, root: "pad",
            requires: #"["sketch"]"#)
        let start = try parse(text)
        var good = 0
        for _ in 0..<300 {
            var d = start
            for i in 0..<Int.random(in: 1...3, using: &dice) {
                let names = ["l0", "l1", "l2", "l3", "c"].shuffled(using: &dice).prefix(Int.random(in: 1...4, using: &dice))
                let r = Double(Int.random(in: 1...70, using: &dice)) / 10
                let edges: Rim.Edges = [.all, .loops([names[0]]), .sides(Array(names))].randomElement(using: &dice)!
                let shape: Rim.Shape = Bool.random(using: &dice) ? .round(r: r, segments: 5) : .bevel(d: r, d2: r / 2)
                let place = Rim.Place.allCases.randomElement(using: &dice)!
                d.features.append(
                    Feature(id: "x\(i)", kind: .rim(Rim(input: d.root, place: place, shape: shape, edges: edges))))
                d.root = "x\(i)"
            }
            // Places that do not go together are no document at all.
            guard let d = try? parse(d.serialized()) else { continue }
            do {
                let solid = try evaluate(d)
                #expect(solid.mesh.isClosed && solid.volume > 0)
                good += 1
            } catch {
                let error = try #require(error as? CADError)
                #expect(error.code == .rim, "\(error)")
            }
        }
        #expect(good > 60)
    }

    // MARK: Corners

    @Test func cornersAreCutInTheEditor() throws {
        var h = Hand()
        h.drawPlate()
        // By its point.
        h.tap(40, 0)
        #expect(h.e.hasChosenCorner)
        h.e.cutCorner(isRound: true)
        let radius = try #require(h.e.mode?.chosen.first)
        #expect(h.e.refused == nil && h.e.sketch?.constraint(radius)?.value == 5 && h.e.mode?.freedom?.count == 0)
        #expect(h.e.mode?.fault == nil && h.e.mode?.freedom?.redundant == [])
        h.e.enter("4", as: .value, of: radius)
        #expect(h.e.refused == nil && h.e.mode?.fault == nil)
        // By two lines, away from their middles.
        h.e.choose(nil)
        h.tap(6, 20)
        #expect(!h.e.hasChosenCorner)
        h.tap(0, 14)
        h.e.cutCorner(isRound: false)
        #expect(h.e.refused == nil && h.e.mode?.chosen.count == 2)
        h.e.closeSketch()
        h.e.addPad(of: "sketch1")
        try h.build()
        // The polygons of the hole with 64 corners and of a quarter with 16 steps.
        let circle: Double = 800 * sinDegrees(360.0 / 64)
        let rounded: Double = 16 - 128 * sinDegrees(90.0 / 16)
        let area: Double = 800 - circle - rounded - 12.5
        #expect(isClose(h.e.solid!.volume, 10 * area))
        let again = try parse(h.e.document.serialized())
        #expect(again == h.e.document)

        // The hole and the lines do not make a corner.
        h.e.openSketch("sketch1")
        h.e.choose("l1")
        h.e.choose("l3")
        h.e.cutCorner(isRound: true)
        #expect(h.e.refused?.message.hasPrefix("Only a corner where exactly two straight lines meet") == true)
    }

    @Test(arguments: [500.0, 45, 21]) func aRadiusThatIsTooLargeIsExplained(r: Double) throws {
        var h = Hand()
        h.drawPlate()
        h.tap(40, 0)
        h.e.cutCorner(isRound: true)
        let radius = try #require(h.e.mode?.chosen.first)
        h.e.enter("\(r)", as: .value, of: radius)
        #expect(h.e.refused?.message.hasPrefix("This size does not fit: a line next to a rounded") == true)
        #expect(h.e.sketch?.constraint(radius)?.value == 5 && h.e.mode?.fault == nil)
        // The same when the plate gets too small for it.
        let width = try #require(h.e.sketch?.constraints.first { $0.value == 40 })
        h.e.enter("4", as: .value, of: width.id)
        #expect(h.e.refused != nil && h.e.sketch?.constraint(width.id)?.value == 40)
        h.e.enter("30", as: .value, of: width.id)
        #expect(h.e.refused == nil)
    }

    /// The same steps as `RimUITests`.
    @Test(arguments: [Vec2(402, 400), Vec2(402, 300), Vec2(402, 250), Vec2(500, 340), Vec2(760, 1000)])
    func theStepsOfTheUITests(viewSize: Vec2) throws {
        let start = #"{"id":"box1","type":"box","x":20,"y":20,"z":20}"#
        var h = Hand(Editor(try parse(document(start, root: "box1"))))
        h.canvas.camera.center = .zero
        h.canvas.camera.scale = (min(viewSize.x, viewSize.y) - 104) / 80.0
        h.canvas.camera.viewSize = viewSize
        h.e.newSketch(on: .xy)
        h.e.setTool(.rectangle)
        h.tap(0, 0)
        h.tap(40, -30)
        h.e.setTool(.select)
        h.tap(20, 0)
        h.constrain("Distance 40 mm")
        h.e.choose(nil)
        h.tap(0, -15)
        h.constrain("Distance 30 mm")
        h.e.choose(nil)
        h.tap(40, -30)
        h.e.cutCorner(isRound: true)
        let radius = try #require(h.e.mode?.chosen.first)
        #expect(h.e.sketch.map { $0.describe($0.constraint(radius)!) } == "Radius 5 mm")
        h.e.enter("8", as: .value, of: radius)
        #expect(h.e.refused == nil)
        h.e.enter("100", as: .value, of: radius)
        #expect(h.e.refused?.message.hasPrefix("This size does not fit: ") == true)
        h.e.undo()
        #expect(h.e.sketch?.constraint(radius)?.value == 5 && h.e.mode?.chosen == [radius])
        h.e.redo()
        #expect(h.e.sketch?.constraint(radius)?.value == 8)
        h.e.choose(nil)
        h.tap(0, -15)
        h.tap(20, -30)
        #expect(h.e.mode?.chosen.count == 2)
        h.e.cutCorner(isRound: false)
        #expect(h.e.mode?.chosen.count == 2 && h.e.refused == nil && h.e.mode?.freedom?.count == 0)
        // The sizes of the plate stay outside, although those of the corners are there as well.
        let labels = h.canvas.picture(h.e).labels
        let corner = h.canvas.camera.screen(.zero)
        #expect(try #require(labels.first { $0.text == "30" }).at.x < corner.x)
        #expect(try #require(labels.first { $0.text == "40" }).at.y < corner.y)
        h.e.closeSketch()

        func expect(_ volume: Double, line: Int = #line) throws {
            try h.build()
            #expect(h.volume == volume, "line \(line)")
        }
        h.e.addPad(of: "sketch1")
        try expect(11736.8)
        h.e.addRim(.round, on: "pad1")
        #expect(h.e.selected == "round1" && h.e.document.root == "round1")
        try expect(11622.3)
        h.e.type("3", in: .radius, of: "round1", start: 2)
        h.e.endTyping()
        try expect(11482.4)
        h.e.type("40", in: .radius, of: "round1", start: 3)
        h.e.endTyping()
        try expect(11482.4)
        #expect(h.e.buildError?.message.hasPrefix("Feature \"round1\" does not fit: ") == true)
        h.e.undo()
        try expect(11482.4)
        #expect(h.e.buildError == nil)

        h.e.newSketch(on: .xy)
        h.e.type("10", in: .offset, of: "sketch2", start: 0)
        h.e.setTool(.rectangle)
        h.tap(10, -10)
        h.tap(20, -20)
        h.e.closeSketch()
        h.e.addPocket(of: "sketch2")
        try expect(10982.4)
        h.e.addRim(.bevel, on: "pocket1")
        #expect(h.e.selected == "bevel1" && h.e.document.rimOptions(of: "bevel1")?.place == "Pocket opening")
        try expect(10891.7)
        h.e.undo()
        try expect(10982.4)
        h.e.redo()
        try expect(10891.7)
        #expect(h.e.document.root == "pocket1")
        #expect(try parse(h.e.document.serialized()) == h.e.document)

        // By tapping on a new document.
        h = Hand()
        try tap(Vec3(0, -10, 19.8), &h.e)
        #expect(h.e.pickedWords == "Tapped: Top" && h.e.selected == "box1")
        h.e.addRim(.round, on: "box1")
        try expect(7932.9)
        h.e.setEdgeChoice(.sides, of: "round1")
        h.e.toggleEdge("y-", of: "round1")
        try expect(7948.9)
        #expect(h.e.document.rimOptions(of: "round1")?.sides.map(\.words) == ["1: Front", "2: Right", "3: Back", "4: Left"])
        // The front edge is sharp now. A tap at the bottom moves the round there.
        try tap(Vec3(0, -10, 0.2), &h.e)
        #expect(h.e.document.rimOptions(of: "round1")?.place == "Bottom")
        try expect(7948.9)
    }

    // MARK: Labels

    /// Numbers and signs stand beside the plate and beside each other.
    @Test func labelsCoverNothing() throws {
        var h = Hand()
        h.drawPlate()
        h.canvas.fit(h.e.sketch!, behind: [])
        let picture = h.canvas.picture(h.e)
        let labels = picture.labels
        #expect(labels.count >= 9)
        func half(_ l: SketchPicture.Label) -> Vec2 { Vec2(Double(l.text.count) * 4, 8) }
        for (i, a) in labels.enumerated() {
            #expect(a.at.x > 0 && a.at.y > 0 && a.at.x < 390 && a.at.y < 400, "\(a)")
            for b in labels[(i + 1)...] {
                let d = b.at - a.at, room = half(a) + half(b)
                #expect(abs(d.x) >= room.x || abs(d.y) >= room.y, "\(a.text) covers \(b.text)")
            }
            for curve in picture.curves where curve.style != .dimension {
                let p = curve.points
                for (u, v) in zip(p, p.dropFirst()) {
                    #expect(Profile.gap(a.at, u, v) > 8, "\(a.text) covers a curve")
                }
            }
        }
    }
}
