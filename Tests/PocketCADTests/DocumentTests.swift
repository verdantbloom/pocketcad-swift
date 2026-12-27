import Foundation
import Testing

@testable import PocketCADCore

private let box = #"{"id":"a","type":"box","x":1,"y":2,"z":3}"#

/// The same value whatever the member order and however numbers are written.
private func plain(_ json: JSON) -> JSON {
    switch json {
    case .number: return JSON(json.double!)
    case .array(let items): return .array(items.map(plain))
    case .object(let object):
        var sorted = JSONObject()
        for member in object.members.sorted(by: { $0.key < $1.key }) { sorted.append(member.key, plain(member.value)) }
        return .object(sorted)
    default: return json
    }
}

@Suite struct DocumentTests {
    @Test func everyFixtureSurvivesLoadAndSave() throws {
        var count = 0
        for folder in [sharedFixtures, ownFixtures] {
            for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            where file.pathExtension == "pcad" {
                let bytes = Array(try Data(contentsOf: file))
                let document = try Document(parsing: bytes)
                let saved = Array(document.serialized().utf8)
                #expect(plain(try JSON(parsing: saved)) == plain(try JSON(parsing: bytes)), "\(file.lastPathComponent)")
                let again = try Document(parsing: saved)
                #expect(again == document)
                #expect(Array(again.serialized().utf8) == saved)
                count += 1
            }
        }
        #expect(count >= 23)
    }

    /// Pins the saved form byte for byte, with every feature type and unknown members at each level.
    @Test func savedFormMatchesTheGoldenFile() throws {
        let golden = try String(contentsOf: ownFixtures.appendingPathComponent("golden/all-types.pcad"), encoding: .utf8)
        #expect(try parse(golden).serialized() == golden)
        let messy = try String(contentsOf: ownFixtures.appendingPathComponent("golden/all-types.input"), encoding: .utf8)
        #expect(try parse(messy).serialized() == golden)
    }

    @Test func numbersReadBackToTheSameDouble() throws {
        var random = SystemRandomNumberGenerator()
        var values: [Double] = [0.1, 1e15, 1e16, 123456789012345680, .leastNonzeroMagnitude, .greatestFiniteMagnitude, -0.0, 1 / 3]
        values += (0..<1000).map { _ in Double(bitPattern: random.next()) }.filter(\.isFinite)
        for value in values {
            let text = JSON(value).formatted()
            let back = try JSON(parsing: Array(text.utf8)).double
            #expect(back?.bitPattern == value.bitPattern, "\(text)")
        }
    }

    @Test func reportsEveryProblemAndNamesTheFeature() {
        let found = problems(document(
            #"{"id":"a","type":"box","x":0,"y":-1,"z":1}"#, #"{"id":"b","type":"teapot"}"#,
            #"{"id":"c","type":"union","inputs":["a","d"]}"#, #"{"id":"d","type":"transform","input":"nope"}"#,
            root: "e"))
        #expect(found.map(\.feature) == ["a", "a", "b", "c", "d", "d", "d", nil])
        #expect(found.allSatisfy { $0.code == .invalid })
        #expect(found[0].message == #"Feature "a" needs "x" to be greater than 0, but it is 0."#)
        #expect(found[2].message == #"Feature "b" has the unknown type "teapot"."#)
        #expect(found[3].message == #"Feature "c" uses the input "d", which comes later in the list."#)
        #expect(found[4].message == #"Feature "d" uses the input "nope", which does not exist."#)
    }

    @Test(arguments: [
        ("[]", "not a pocketcad document"),
        (#"{"format":"pocketcad","version":"1"}"#, "no valid \"version\""),
        (#"{"format":"pocketcad","version":2,"features":[],"root":"a"}"#, "Version 2 is not supported"),
        (#"{"format":"pocketcad","version":1,"root":"a"}"#, "no \"features\" list"),
        (document("1", root: "a"), "Feature number 1 is not an object"),
        (document(#"{"type":"box"}"#, root: "a"), "Feature number 1 has no \"id\""),
        (document(#"{"id":"a"}"#, root: "a"), "has no \"type\""),
        (document(#"{"id":"a","type":"box","x":1,"y":1}"#, root: "a"), "has no \"z\""),
        (document(#"{"id":"a","type":"box","x":1,"y":1,"z":true}"#, root: "a"), "to be a number, not true"),
        (document(#"{"id":"a","type":"box","x":1,"y":1,"z":1e999}"#, root: "a"), "too large"),
        (document(#"{"id":"a","type":"sphere","r":1,"segments":1e300}"#, root: "a"), "whole number"),
        (document(#"{"id":"a","type":"union","inputs":["a"]}"#, root: "a"), "uses itself"),
        (document(#"{"id":"a","type":"union","inputs":"b"}"#, root: "a"), "to be a list"),
        (document(#"{"id":"a","type":"extrude","h":1,"points":[[0,0],[1,0],[1]]}"#, root: "a"), "point 3"),
        (document(box, #"{"id":"t","type":"transform","input":"a","translate":[1,2],"rotate":[0,0,0]}"#, root: "t"),
         "\"translate\" to be a list of 3 numbers"),
    ])
    func explainsWhatIsWrong(text: String, expected: String) {
        let found = problems(text)
        #expect(found.contains { $0.message.contains(expected) }, "\(found)")
    }

    @Test func idsAreComparedAsBytes() {
        // Swift calls the Kelvin sign equal to the letter K. The file format does not.
        let k = #"{"id":"K","type":"box","x":1,"y":1,"z":1}"#
        #expect(problems(document(k, root: "K")).isEmpty)
        #expect(!problems(document(k, root: "\u{212A}")).isEmpty)
        #expect(!problems(document(k, #"{"id":"u","type":"union","inputs":["\#u{212A}"]}"#, root: "u")).isEmpty)
        #expect(problems(document(#"{"id":"\#(String(repeating: "x", count: 64))","type":"box","x":1,"y":1,"z":1}"#, root: String(repeating: "x", count: 64))).isEmpty)
        #expect(!problems(document(#"{"id":"\#(String(repeating: "x", count: 65))","type":"box","x":1,"y":1,"z":1}"#, root: String(repeating: "x", count: 65))).isEmpty)
    }

    @Test func aNameThatIsNotTextIsKept() throws {
        let read = try parse(#"{"format":"pocketcad","version":1.0,"name":[1],"features":[\#(box)],"root":"a"}"#)
        #expect(read.name == nil)
        #expect(read.serialized().contains(#""name": [1]"#))
    }

    @Test func fileNamesAreSafe() throws {
        func name(_ name: String?) -> String { Document(name: name, features: [], root: "a").fileName }
        #expect(name("Wall bracket") == "Wall bracket")
        #expect(name("../a/b:c\\d\n") == "-a-b-c-d-")
        #expect(name(nil) == "model" && name("  ") == "model" && name("..") == "model")
        #expect(name(String(repeating: "é", count: 500)).count == 80)
    }
}

@Suite struct JSONTests {
    private func read(_ text: String) throws -> JSON { try JSON(parsing: Array(text.utf8)) }

    @Test func readsEveryKindOfValue() throws {
        var object = JSONObject()
        object.append("a", .array([.null, .bool(true), .bool(false), .number("-1.50e+3")]))
        object.append("b", .string("\"\\/\u{8}\u{C}\n\r\té😀\u{FFFD}x"))
        #expect(try read(#" {"a":[null,true,false,-1.50e+3], "b":"\"\\\/\b\f\n\r\t\u00e9\ud83d\ude00\ud83dx"} "#) == .object(object))
        #expect(try read(JSON.object(object).formatted()) == .object(object))
    }

    @Test func theLastOfTwoEqualNamesWins() throws {
        #expect(try read(#"{"a":1,"b":2,"a":3}"#).formatted() == "{\n  \"a\": 3,\n  \"b\": 2\n}")
    }

    @Test(arguments: [
        "", " ", "{", "[1,]", "{\"a\":1,}", "{a:1}", "01", "1.", ".5", "+1", "-", "1e", "nul", "NaN", "Infinity",
        "\"", "\"\\x\"", "\"\\u12g4\"", "\"\n\"", "1 2", "[1 2]", "{\"a\" 1}", "\u{FEFF}{}", "// c\n1",
    ])
    func rejects(text: String) {
        #expect(throws: JSONSyntaxError.self) { try JSON(parsing: Array(text.utf8)) }
    }

    @Test func rejectsBrokenUTF8AndDeepNesting() {
        #expect(throws: JSONSyntaxError.self) { try JSON(parsing: [0x22, 0xFF, 0x22]) }
        let deep = [UInt8](repeating: UInt8(ascii: "["), count: 1_000_000)
        #expect(throws: JSONSyntaxError.self) { try JSON(parsing: deep) }
    }

    @Test func saysWhichLine() {
        #expect(throws: JSONSyntaxError(line: 3, reason: "a colon is missing")) {
            try JSON(parsing: Array("{\n\"a\": 1,\n\"b\" 2}".utf8))
        }
    }
}
