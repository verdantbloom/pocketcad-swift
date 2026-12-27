import Feedback
import Foundation
import PocketCADKernel
import Testing

@testable import PocketCADCore

private func build(_ editor: inout Editor) {
    let result = Result { try editor.document.evaluate(with: ManifoldKernel()) }.mapError { $0 as! CADError }
    editor.finishBuild(of: editor.step, result)
}

private func type(_ text: String, _ field: NumberField, _ id: String, in editor: inout Editor) {
    let start = editor.document.feature(id)!.value(of: field)!
    for end in text.indices { editor.type(String(text[...end]), in: field, of: id, start: start) }
    editor.endTyping()
}

private func editor(_ features: String..., root: String) throws -> Editor {
    Editor(
        try parse(#"{"format":"pocketcad","version":1,"features":["# + features.joined(separator: ",") + #"],"root":"\#(root)"}"#))
}

private func cylinder(_ id: String) -> String { #"{"id":"\#(id)","type":"cylinder","r":5,"h":30,"segments":32}"# }
private func move(_ id: String, _ input: String) -> String {
    #"{"id":"\#(id)","type":"transform","input":"\#(input)","translate":[1,2,3],"rotate":[0,0,0]}"#
}
private func boolean(_ id: String, _ type: String, _ inputs: String...) -> String {
    #"{"id":"\#(id)","type":"\#(type)","inputs":[\#(inputs.map { "\"\($0)\"" }.joined(separator: ","))]}"#
}
private let plate = #"{"id":"plate","type":"box","x":60,"y":40,"z":10}"#

/// A plate with two holes made from one drill.
private func drilled() throws -> Editor {
    try editor(
        plate, cylinder("drill"), move("one", "drill"), move("two", "drill"),
        boolean("part", "subtract", "plate", "one", "two"), root: "part")
}

@Suite struct EditorTests {
    /// The steps of the UI test, with the volume from the formula in the shared specification.
    @Test func aPlateWithAHole() {
        var e = Editor()
        #expect(e.needsBuild && !e.hasChanges && !e.canUndo)
        type("60", .size(.x), "box1", in: &e)
        type("10", .size(.z), "box1", in: &e)
        e.add(.cylinder)
        #expect(e.selected == "cylinder1" && e.document.root == "cylinder1")
        e.add(.subtract)
        #expect(e.selectedFeature?.inputs == ["box1", "cylinder1"])
        func volume(_ r: Double) -> Double {
            let hole: Double = 16 * r * r * sin(Double.pi / 16)
            return (1200 - hole) * 10
        }
        build(&e)
        #expect(e.isCurrent && isClose(e.solid!.volume, volume(5)))
        type("7.5", .radius, "cylinder1", in: &e)
        #expect(e.needsBuild && !e.isCurrent)
        build(&e)
        #expect(isClose(e.solid!.volume, volume(7.5)))
        e.undo()
        build(&e)
        #expect(isClose(e.solid!.volume, volume(5)))
        e.redo()
        build(&e)
        #expect(isClose(e.solid!.volume, volume(7.5)))
        #expect(!e.canRedo && e.hasChanges)
    }

    @Test func everyTypeCanBeAdded() throws {
        var e = Editor()
        for type in FeatureType.allCases where type != .sketch && type != .pad {
            e.add(type)
            #expect(e.selectedFeature?.type == type && e.document.root == e.selected)
            build(&e)
            #expect(e.buildError == nil && e.solid?.mesh.isClosed == true, "\(type)")
            #expect(try parse(e.document.serialized()) == e.document)
        }
        #expect(e.document.features.map(\.id) == ["box1", "box2", "cylinder1", "sphere1", "extrude1", "round1", "bevel1", "transform1", "union1", "subtract1", "intersect1"])
    }

    @Test func everyNumberCanBeChanged() throws {
        var e = Editor()
        for type in FeatureType.allCases where type != .sketch && type != .pad {
            e.add(type)
            let id = e.selected!
            var fields = e.selectedFeature!.numberFields
            for i in (e.selectedFeature!.points ?? []).indices { fields += [.point(i, .x), .point(i, .y)] }
            for field in fields {
                let old = try #require(e.selectedFeature!.value(of: field))
                PocketCADTests.type("\(old + 1)", field, id, in: &e)
                #expect(e.refused == nil, "\(type) \(field.name)")
                #expect(e.document.feature(id)!.value(of: field) == old + 1)
                e.undo()
                #expect(e.document.feature(id)!.value(of: field) == old)
                e.redo()
            }
            #expect(e.selectedFeature?.value(of: .point(99, .x)) == nil)
        }
    }

    @Test func typingIsOneStep() {
        var e = Editor()
        let field = NumberField.size(.x)
        for text in ["", "4", "4x", "45", "45,", "45,5"] { e.type(text, in: field, of: "box1", start: 20) }
        #expect(e.document.features[0].value(of: field) == 45.5 && e.refused == nil)
        // Saving in the middle of typing must not make the next digit look saved.
        e.markSaved(e.step)
        #expect(!e.hasChanges)
        e.type("45,55", in: field, of: "box1", start: 20)
        #expect(e.hasChanges)
        e.endTyping()
        e.type("7", in: field, of: "box1", start: 45.55)
        e.undo()
        #expect(e.document.features[0].value(of: field) == 45.55)
        e.undo()
        #expect(e.document.features[0].value(of: field) == 45.5 && !e.hasChanges)
        e.undo()
        #expect(e.document == .new() && !e.canUndo)
        // An emptied field gets its old number back, and then there is nothing to undo.
        for text in ["", "9", ""] { e.type(text, in: field, of: "box1", start: 20) }
        #expect(e.document == .new() && !e.canUndo)
    }

    @Test(arguments: [
        (NumberField.radius, "0", "Radius must be greater than 0."), (.radius, "-2", "Radius must be greater than 0."),
        (.radius, "abc", "Radius must be a number, such as 12.5."), (.radius, "0x10", "Radius must be a number, such as 12.5."),
        (.radius, "inf", "Radius must be a number, such as 12.5."), (.radius, "1e999", "Radius is too large."),
        (.segments, "2", "Segments must be a whole number from 3 to 1024."),
        (.segments, "1025", "Segments must be a whole number from 3 to 1024."),
        (.segments, "8.5", "Segments must be a whole number from 3 to 1024."),
    ])
    func wrongNumbersAreRefusedAtTheField(field: NumberField, text: String, message: String) throws {
        var e = try editor(cylinder("drill"), root: "drill")
        let before = e.document
        e.type(text, in: field, of: "drill", start: 5)
        #expect(e.document == before && !e.hasChanges)
        #expect(e.refused == Editor.Problem(feature: "drill", field: field, message: message))
        #expect(e.problem(at: "drill") == message)
        e.type("6", in: field, of: "drill", start: 5)
        #expect(e.refused == nil && e.problem(at: "drill") == nil && e.hasChanges)
    }

    @Test func numbersAsPeopleTypeThem() {
        for (text, value) in [("1,5", 1.5), (" 12 ", 12), ("\u{2212}3", -3), ("-.5", -0.5), ("1e3", 1000), ("5.", 5)] {
            #expect(Editor.number(text) == value, "\(text)")
        }
        for text in ["-", "1.2.3", "nan", "1 mm", "٣"] { #expect(Editor.number(text) == nil, "\(text)") }
    }

    @Test func aFailedBuildKeepsTheLastSolid() throws {
        var e = try editor(plate, cylinder("drill"), boolean("part", "intersect", "plate", "drill"), root: "part")
        build(&e)
        let good = try #require(e.solid)
        e.add(.transform)
        type("500", .translate(.x), "transform1", in: &e)
        e.add(.intersect)
        e.setInput(0, of: "intersect1", to: "part")
        e.addInput("transform1", to: "intersect1")
        build(&e)
        #expect(e.buildError?.code == .emptyResult && !e.isCurrent && !e.needsBuild)
        #expect(e.problem(at: "intersect1") == "The result \"intersect1\" is empty: nothing is left of the solid.")
        #expect(e.problem(at: "part") == nil)
        #expect(e.solid?.volume == good.volume)
        type("1e300", .size(.x), "plate", in: &e)
        type("1e300", .size(.y), "plate", in: &e)
        try e.setRoot(#require(e.document.feature("plate")).id)
        build(&e)
        #expect(e.problem(at: "plate") == "Feature \"plate\" is too large to compute.")
        #expect(e.solid?.volume == good.volume)
        e.delete("intersect1")
        while e.canUndo { e.undo() }
        build(&e)
        #expect(e.isCurrent && e.solid?.volume == good.volume)
    }

    @Test func lateResultsAreDropped() throws {
        var e = Editor()
        let old = e.step, solid = try e.document.evaluate(with: ManifoldKernel())
        type("5", .size(.x), "box1", in: &e)
        e.finishBuild(of: old, .success(solid))
        #expect(e.solid == nil && e.needsBuild)
    }

    // MARK: Names, order and inputs

    @Test func renamingChangesEveryUse() throws {
        var e = try drilled()
        e.select("drill")
        e.rename("drill", to: "bit-6")
        #expect(e.selected == "bit-6")
        #expect(e.document.feature("one")?.inputs == ["bit-6"] && e.document.feature("two")?.inputs == ["bit-6"])
        e.rename("part", to: "lid")
        #expect(e.document.root == "lid")
        #expect(try parse(e.document.serialized()) == e.document)
        for wrong in ["", "a b", "é", "a\"b", String(repeating: "x", count: 65)] {
            e.rename("lid", to: wrong)
            #expect(e.refused?.message.hasPrefix("A name needs 1 to 64 letters") == true && e.refused?.feature == "lid")
        }
        e.rename("lid", to: "one")
        #expect(e.problem(at: "lid") == "Another feature is already called \"one\".")
        e.undo()
        e.undo()
        #expect(e.document == (try drilled()).document && !e.hasChanges)
    }

    @Test func orderFollowsUse() throws {
        var e = try drilled()
        e.move("plate", to: 3)
        #expect(e.document.features.map(\.id) == ["drill", "one", "two", "plate", "part"])
        e.moveDown("plate")
        #expect(e.problem(at: "plate") == "\"part\" uses \"plate\", so \"plate\" must stay above it.")
        e.move("two", to: 0)
        #expect(e.problem(at: "two") == "\"two\" uses \"drill\", so it must stay below it.")
        e.moveUp("two")
        #expect(e.document.features.map(\.id) == ["drill", "two", "one", "plate", "part"] && e.refused == nil)
        let before = e.step
        e.moveUp("drill")
        e.move("part", to: 99)
        #expect(e.step == before && e.refused == nil, "already at the end")
    }

    @Test func inputsCanBeChanged() throws {
        var e = try drilled()
        #expect(e.document.freeInputs(of: "part") == ["drill"] && e.document.freeInputs(of: "one") == ["plate"])
        e.setInput(0, of: "part", to: "two")
        #expect(e.document.feature("part")?.inputs == ["two", "one", "plate"], "they change places")
        e.setInput(1, of: "part", to: "drill")
        e.removeInput(0, of: "part")
        #expect(e.document.feature("part")?.inputs == ["drill", "plate"])
        e.addInput("one", to: "part")
        #expect(e.document.feature("part")?.inputs == ["drill", "plate", "one"])
        e.addInput("one", to: "part")
        #expect(e.problem(at: "part") == "\"part\" uses \"one\" already.")
        e.setInput(0, of: "one", to: "plate")
        #expect(e.document.feature("one")?.inputs == ["plate"] && e.refused == nil)
        e.setInput(0, of: "one", to: "part")
        #expect(e.problem(at: "one") == "\"one\" can only use features above it in the list.")
        e.removeInput(0, of: "one")
        #expect(e.problem(at: "one") == "\"one\" needs at least one input.")
    }

    @Test func pointsCanBeAddedAndRemoved() throws {
        var e = Editor()
        e.add(.extrude)
        build(&e)
        let volume = e.solid!.volume
        for i in [5, 0] { e.addPoint(after: i, of: "extrude1") }
        #expect(e.selectedFeature?.points?.count == 8 && e.selectedFeature?.points?[1] == Vec2(15, 0))
        build(&e)
        #expect(isClose(e.solid!.volume, volume))
        type("25", .point(3, .y), "extrude1", in: &e)
        #expect(e.refused == nil)
        type("-5", .point(4, .x), "extrude1", in: &e)
        #expect(e.problem(at: "extrude1") == "The outline crosses or touches itself.")
        while e.selectedFeature!.points!.count > 6 { e.undo() }
        for _ in 0..<3 { e.removePoint(3, of: "extrude1") }
        #expect(e.selectedFeature?.points == [Vec2(0, 0), Vec2(30, 0), Vec2(30, 10)] && e.refused == nil)
        e.removePoint(0, of: "extrude1")
        #expect(e.problem(at: "extrude1") == "The outline needs at least 3 points.")
    }

    // MARK: Deleting

    @Test func deletingLeavesAUsableDocument() throws {
        func after(_ id: String, _ start: Editor) throws -> Editor {
            var e = start
            e.delete(id)
            #expect(e.refused == nil)
            #expect(try parse(e.document.serialized()) == e.document)
            return e
        }
        let start = try drilled()
        // A tool goes from the list of the boolean.
        #expect(start.alsoDeleted(with: "one") == [])
        #expect(try after("one", start).document.feature("part")?.inputs == ["plate", "two"])
        // What is made of nothing else goes too, but the plate stays.
        #expect(start.alsoDeleted(with: "drill") == ["one", "two"])
        #expect(try after("drill", start).document.feature("part")?.inputs == ["plate"])
        // Without its base a subtraction makes no sense.
        #expect(start.alsoDeleted(with: "plate") == ["part"])
        #expect(try after("plate", start).document.root == "two")
        // The result falls back to what it was made from.
        #expect(start.alsoDeleted(with: "part") == [])
        #expect(try after("part", start).document.root == "plate")

        // A move in the middle hands on what it moved.
        let chain = try editor(
            plate, move("a", "plate"), move("b", "a"), cylinder("drill"), boolean("cut", "subtract", "a", "drill"),
            boolean("last", "union", "cut", "drill"), root: "last")
        #expect(try after("a", chain).document.feature("b")?.inputs == ["plate"])
        #expect(try after("a", chain).document.feature("cut")?.inputs == ["plate", "drill"])
        #expect(try after("cut", chain).document.feature("last")?.inputs == ["drill"])

        var one = Editor()
        one.select("box1")
        one.delete("box1")
        #expect(one.problem(at: "box1") == "\"box1\" cannot be deleted, because no other solid would be left.")
        one.add(.transform)
        one.delete("box1")
        #expect(one.refused != nil && one.document.features.count == 2)
        one.delete("transform1")
        #expect(one.document == .new() && one.selected == nil)
    }

    // MARK: Undo

    /// Whatever happens, the document can be saved and opened, and undo and redo lead to exactly the same documents.
    @Test(arguments: [1, 2, 3, 4]) func aThousandRandomChanges(seed: UInt64) throws {
        var random = Dice(state: seed)
        var e = Editor()
        var seen = [e.step: e.document]
        for _ in 0..<1000 {
            let id = e.document.features.randomElement(using: &random)!.id
            let feature = e.document.feature(id)!
            let n = Int.random(in: 0..<12, using: &random)
            switch n {
            case 0, 1:
                e.select(id)
                e.add(FeatureType.allCases.randomElement(using: &random)!)
            case 2: e.delete(id)
            case 3: e.rename(id, to: ["a", "b", "c", "x y", "part-\(n)"].randomElement(using: &random)!)
            case 4: e.move(id, to: Int.random(in: -1...12, using: &random))
            case 5: e.setRoot(id)
            case 6: e.setInput(Int.random(in: 0...2, using: &random), of: id, to: e.document.features.randomElement(using: &random)!.id)
            case 7: e.addInput(e.document.features.randomElement(using: &random)!.id, to: id)
            case 8: e.removeInput(0, of: id)
            case 9: e.addPoint(after: Int.random(in: 0...6, using: &random), of: id)
            case 10: e.removePoint(Int.random(in: 0...6, using: &random), of: id)
            default:
                let fields = feature.numberFields + (feature.points ?? []).indices.map { .point($0, .x) }
                if let field = fields.randomElement(using: &random) {
                    type("\(Int.random(in: -3...40, using: &random))", field, id, in: &e)
                }
            }
            if Int.random(in: 0..<10, using: &random) == 0 { e.undo() }
            #expect(seen[e.step] == nil || seen[e.step] == e.document, "one number for one document")
            seen[e.step] = e.document
            guard try parse(e.document.serialized()) == e.document else {
                Issue.record("change \(n) broke the document")
                return
            }
        }
        while e.canRedo { e.redo() }
        let end = e.document
        var count = 0
        while e.canUndo {
            e.undo()
            count += 1
            #expect(seen[e.step] == nil || seen[e.step] == e.document)
        }
        #expect(e.document == .new() && !e.hasChanges && count > 100)
        while e.canRedo { e.redo() }
        #expect(e.document == end)
    }

    @Test func undoHasALimit() {
        var e = Editor()
        for i in 1...1200 { type("\(i)", .size(.x), "box1", in: &e) }
        var count = 0
        while e.canUndo {
            e.undo()
            count += 1
        }
        #expect(count == 999 && e.hasChanges, "the saved document is out of reach")
    }

    // MARK: Files

    @Test func unknownKeysSurviveEditing() throws {
        let text = try String(contentsOf: ownFixtures.appendingPathComponent("golden/all-types.pcad"), encoding: .utf8)
        var e = Editor(try parse(text))
        let first = e.document.features[0]
        #expect(!first.extra.members.isEmpty && !e.document.extra.members.isEmpty)
        for field in first.numberFields { type("7", field, first.id, in: &e) }
        e.rename(first.id, to: "renamed")
        e.moveDown("renamed")
        e.add(.sphere)
        e.setName("New name")
        let again = try parse(e.document.serialized())
        #expect(again == e.document && again.name == "New name")
        #expect(again.feature("renamed")?.extra == first.extra)
        #expect(again.extra == (try parse(text)).extra)
    }

    @Test func aNameThatIsNotTextCanBeReplaced() throws {
        var e = Editor(try parse(#"{"format":"pocketcad","version":1,"name":[1],"features":[\#(plate)],"root":"plate"}"#))
        e.setName("Lid")
        #expect(try parse(e.document.serialized()).name == "Lid")
        #expect(!e.document.serialized().contains("[1]"))
        let step = e.step
        e.setName("Lid")
        #expect(e.step == step)
    }

    @Test func theSessionSurvives() throws {
        let document = try drilled().document
        for session in [
            Session(document: document, hasChanges: true, file: "Ym9v\"\n="), Session(document: document, hasChanges: false, file: nil),
        ] {
            #expect(Session(parsing: Array(session.serialized().utf8)) == session)
        }
        let whole = Array(Session(document: document, hasChanges: true, file: nil).serialized().utf8)
        #expect(Session(parsing: Array(whole.dropLast(20))) == nil && Session(parsing: []) == nil)
    }

    /// The feedback form shows messages to everybody, so it must be able to leave out every name.
    @Test func messagesCanLoseTheirNames() throws {
        for name in ["secret", #"my \"secret\" part"#, #"\"secret"#, "“secret", "secret” a/b", #"a \" “secret\nsecret"#,
            #"aaaaaaaaaaaaaaaaaaaaaaaaaaaa\"secret \"aaaaaaaaaaaaaaaaaaaa"#]
        {
            let wrong = document(
                #"{"id":"a","type":"\#(name)"}"#, #"{"id":"\#(name) ?","type":"box","x":1,"y":1,"z":1}"#,
                #"{"id":"b","type":"box","x":"\#(name)","y":1,"z":1}"#, #"{"id":"c","type":"union","inputs":["\#(name)"]}"#,
                root: name)
            let messages = problems(wrong).map(\.message)
            #expect(messages.count == 5)
            for message in messages + [messages.joined(separator: "\n")] {
                #expect(!FeedbackReport.withoutNames(message).contains("secret"), "\(message)")
            }
            #expect(messages.filter { $0.contains("secret") }.count == 4)
        }
        var e = try editor(
            plate.replacingOccurrences(of: "plate", with: "secret"), move("secret.2", "secret"),
            boolean("secret-3", "subtract", "secret", "secret.2"), root: "secret-3")
        var messages: [String] = []
        func note() { if let m = e.refused?.message { messages.append(m) } }
        e.rename("secret", to: "secret.2"); note()
        e.moveDown("secret"); note()
        e.moveUp("secret.2"); note()
        e.addInput("secret", to: "secret-3"); note()
        e.setInput(0, of: "secret", to: "secret"); note()
        e.setInput(0, of: "secret.2", to: "secret-3"); note()
        e.removeInput(0, of: "secret.2"); note()
        e.delete("secret"); note()
        e.setInput(1, of: "secret-3", to: "secret.2")
        e.type("0", in: .translate(.x), of: "secret.2", start: 1)
        e.type("0", in: .translate(.y), of: "secret.2", start: 1)
        e.type("0", in: .translate(.z), of: "secret.2", start: 1)
        build(&e)
        messages.append(try #require(e.buildError?.message))
        #expect(messages.count == 9)
        for message in messages {
            #expect(message.contains("secret"), "\(message)")
            #expect(!FeedbackReport.withoutNames(message).contains("secret"), "\(message)")
        }
    }
}

/// Random numbers that are the same in every run.
struct Dice: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
