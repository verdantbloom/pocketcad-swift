import Feedback
import PocketCADCore
import SwiftUI

/// The list of features, and the numbers of the selected one. Both at once where there is room for it.
struct FeaturePanel: View {
    let store: EditorStore
    let showsBoth: Bool
    /// For a picture that others will see.
    let hidesNames: Bool

    var body: some View {
        let selected = store.editor.selectedFeature
        VStack(spacing: 0) {
            StatusRow(store: store)
            Divider()
            if showsBoth || selected == nil { FeatureList(store: store, hidesNames: hidesNames) }
            if let selected {
                if showsBoth { Divider() }
                FeatureDetail(store: store, feature: selected, hasBackButton: !showsBoth, hidesNames: hidesNames)
                    // Fresh fields for each feature, so that half a number never moves to another one.
                    .id(selected.id)
            }
        }
    }
}

extension FeatureType {
    fileprivate var words: String {
        switch self {
        case .box: "Box"
        case .cylinder: "Cylinder"
        case .sphere: "Sphere"
        case .extrude: "Extrude"
        case .sketch: "Sketch"
        case .pad: "Pad"
        case .round: "Round"
        case .bevel: "Bevel"
        case .transform: "Move / turn"
        case .union: "Union"
        case .subtract: "Subtract"
        case .intersect: "Intersect"
        }
    }

    fileprivate var image: String {
        switch self {
        case .box: "cube"
        case .cylinder: "cylinder"
        case .sphere: "globe"
        case .extrude: "square.stack.3d.up"
        case .sketch: "pencil.and.outline"
        case .pad: "square.3.layers.3d"
        case .round: "app"
        case .bevel: "octagon"
        case .transform: "arrow.up.and.down.and.arrow.left.and.right"
        case .union: "plus.circle"
        case .subtract: "minus.circle"
        case .intersect: "circle.lefthalf.filled"
        }
    }
}

private let warning = Color(red: 1, green: 0.5, blue: 0.45)

/// A problem in plain words, in red.
struct ProblemText: View {
    let text: String
    let hidesNames: Bool

    var body: some View {
        Text(hidesNames ? FeedbackReport.withoutNames(text) : text)
            .font(.callout)
            .foregroundStyle(warning)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("problem")
    }
}

/// How large the part is, whether it is up to date, and the button for adding. Shows no names.
private struct StatusRow: View {
    let store: EditorStore

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                if let solid = store.editor.solid {
                    HStack {
                        Text("\(number(solid.volume)) mm³").accessibilityIdentifier("volume")
                        if store.editor.hasChanges {
                            Text("Not saved").foregroundStyle(.secondary).accessibilityIdentifier("unsaved")
                        }
                    }
                    if store.editor.buildError == nil {
                        let size = solid.bounds.size
                        Text("\(number(size.x)) × \(number(size.y)) × \(number(size.z)) mm")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("size")
                    }
                }
                if let error = store.editor.buildError {
                    Button {
                        store.edit { $0.select(error.feature) }
                    } label: {
                        Text(store.editor.solid == nil ? "No shape yet. See why" : "This is the last shape that worked. See why")
                            .multilineTextAlignment(.leading)
                    }
                    .tint(warning)
                    .accessibilityIdentifier("see-why")
                }
            }
            .font(.callout.monospacedDigit())
            Spacer()
            if store.editor.needsBuild { ProgressView() }
            Menu {
                Menu("New sketch", systemImage: FeatureType.sketch.image) {
                    ForEach(SketchPlane.allCases, id: \.self) { plane in
                        Button("On \(plane.words)") { store.edit { $0.newSketch(on: plane) } }
                    }
                }
                // Pads are made from a sketch that is selected.
                ForEach(FeatureType.allCases.filter { $0 != .sketch && $0 != .pad }, id: \.self) { type in
                    Button(type.words, systemImage: type.image) { store.edit { $0.add(type) } }
                }
            } label: {
                Label("Add", systemImage: "plus").frame(minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("add")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func number(_ value: Double) -> String {
        value.formatted(abs(value) < 100 ? .number.precision(.significantDigits(1...4)) : .number.precision(.fractionLength(0...1)))
    }
}

// MARK: - List

private struct FeatureList: View {
    let store: EditorStore
    let hidesNames: Bool

    var body: some View {
        let document = store.editor.document
        List {
            ForEach(document.features, id: \.id) { feature in
                row(feature, isRoot: feature.id == document.root)
                    .listRowBackground(store.editor.selected == feature.id ? Color.accentColor.opacity(0.25) : Color.clear)
                    .swipeActions {
                        // Without the role "destructive", which takes the row away before it is known to go.
                        Button("Delete") { store.delete(feature.id) }.tint(.red)
                    }
            }
            .onMove { from, to in
                guard let from = from.first else { return }
                let id = document.features[from].id
                store.edit { $0.move(id, to: to > from ? to - 1 : to) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func row(_ feature: Feature, isRoot: Bool) -> some View {
        Button {
            store.edit { $0.select(feature.id) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Image(systemName: feature.type.image).frame(width: 28).foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(hidesNames ? feature.type.words : feature.id).lineLimit(1)
                    if isRoot {
                        Text("Result")
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.4), in: .capsule)
                    }
                    Spacer()
                    if !hidesNames { Text(feature.type.words).font(.caption).foregroundStyle(.secondary) }
                }
                if let problem = store.editor.problem(at: feature.id) { ProblemText(text: problem, hidesNames: hidesNames) }
            }
            .frame(minHeight: 32)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("feature-\(feature.id)")
    }
}

// MARK: - One feature

private struct FeatureDetail: View {
    let store: EditorStore
    let feature: Feature
    let hasBackButton: Bool
    let hidesNames: Bool

    private var id: String { feature.id }

    /// What is wrong with the feature as a whole. Wrong numbers are explained at their field.
    private var problem: String? {
        if let refused = store.editor.refused, refused.feature == id { return refused.field == nil ? refused.message : nil }
        return store.editor.problem(at: id)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if let problem { ProblemText(text: problem, hidesNames: hidesNames) }
                    if !feature.inputs.isEmpty { InputRows(store: store, feature: feature, hidesNames: hidesNames) }
                    if let sketch = feature.sketch { SketchActions(store: store, id: id, sketch: sketch) }
                    ForEach(feature.numberFields, id: \.self) { NumberRow(store: store, feature: feature, field: $0) }
                    if feature.rim != nil {
                        if let options = store.editor.document.rimOptions(of: id) { RimRows(store: store, id: id, options: options) }
                    } else if feature.isSolid {
                        EdgeButtons(store: store, id: id, hidesNames: hidesNames)
                    }
                    if feature.type == .pad {
                        Button("Other direction", systemImage: "arrow.up.arrow.down") { store.edit { $0.flip(id) } }
                            .frame(minHeight: 44)
                    }
                    // The depth of a pocket is in its pad, but this is where one looks for it.
                    if let tool = store.editor.document.pocketTool(of: id) {
                        Text("Cut from the plane of the sketch").font(.headline)
                        ForEach(tool.numberFields, id: \.self) { NumberRow(store: store, feature: tool, field: $0) }
                        Button("Other direction", systemImage: "arrow.up.arrow.down") { store.edit { $0.flip(tool.id) } }
                            .frame(minHeight: 44)
                    }
                    if let points = feature.points {
                        ForEach(points.indices, id: \.self) { PointRow(store: store, feature: feature, index: $0) }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
        }
    }

    private var header: some View {
        HStack {
            if hasBackButton {
                Button("Features", systemImage: "chevron.left") { store.edit { $0.select(nil) } }
                    .labelStyle(.titleAndIcon)
                    .frame(minHeight: 44)
            }
            Spacer(minLength: 4)
            Text(hidesNames ? feature.type.words : id).font(.headline).lineLimit(1).accessibilityIdentifier("selected")
            Spacer(minLength: 4)
            Menu {
                if feature.isSolid && store.editor.document.root != id {
                    Button("Show as result", systemImage: "eye") { store.edit { $0.setRoot(id) } }
                }
                Button("Rename…", systemImage: "pencil") { store.askName(of: id) }
                Button("Move up", systemImage: "arrow.up") { store.edit { $0.moveUp(id) } }
                    .disabled(store.editor.document.features.first?.id == id)
                Button("Move down", systemImage: "arrow.down") { store.edit { $0.moveDown(id) } }
                    .disabled(store.editor.document.features.last?.id == id)
                Button("Delete", systemImage: "trash", role: .destructive) { store.delete(id) }
            } label: {
                Label("Feature actions", systemImage: "ellipsis.circle").labelStyle(.iconOnly).frame(width: 44, height: 44)
            }
            .accessibilityIdentifier("feature-actions")
        }
        .padding(.horizontal)
    }
}

/// What to do with a sketch: draw in it, and make a solid from it.
private struct SketchActions: View {
    let store: EditorStore
    let id: String
    let sketch: Sketch

    var body: some View {
        HStack {
            Button("Edit sketch") { store.edit { $0.openSketch(id) } }.accessibilityIdentifier("edit-sketch")
            Button("Pad") { store.edit { $0.addPad(of: id) } }.accessibilityIdentifier("pad")
            Button("Pocket") { store.edit { $0.addPocket(of: id) } }.accessibilityIdentifier("pocket")
        }
        .buttonStyle(.borderedProminent)
        Text("A pad fills the sketch. A pocket cuts it out of the result.").font(.callout).foregroundStyle(.secondary)
        HStack {
            Text("Plane").foregroundStyle(.secondary)
            Spacer()
            Menu(sketch.plane.words) {
                ForEach(SketchPlane.allCases, id: \.self) { plane in
                    Button(plane.words) { store.edit { $0.setPlane(plane, of: id) } }
                }
            }
            .accessibilityIdentifier("plane")
        }
        .frame(minHeight: 44)
    }
}

/// Rounds or bevels edges of the selected feature: those that were tapped, or the most usual ones.
private struct EdgeButtons: View {
    let store: EditorStore
    let id: String
    let hidesNames: Bool

    var body: some View {
        let targets = store.editor.document.rimTargets(of: id)
        let tapped = store.editor.pickedWords
        VStack(alignment: .leading, spacing: 4) {
            if let tapped {
                Text(hidesNames ? FeedbackReport.withoutNames(tapped) : tapped)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("tapped")
            }
            HStack {
                button(.round, "Round edges", tapped == nil ? targets : [])
                button(.bevel, "Bevel edges", tapped == nil ? targets : [])
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
    }

    /// With several solids in the feature, a menu asks for one of them.
    @ViewBuilder private func button(_ type: FeatureType, _ words: String, _ targets: [String]) -> some View {
        if targets.count > 1 {
            Menu(words) {
                ForEach(targets, id: \.self) { target in Button(target) { store.edit { $0.addRim(type, on: target) } } }
            }
            .accessibilityIdentifier("\(type.rawValue)-edges")
        } else {
            Button(words) { store.edit { $0.addRim(type, on: id) } }.accessibilityIdentifier("\(type.rawValue)-edges")
        }
    }
}

extension Document.EdgeChoice {
    fileprivate var words: String {
        switch self {
        case .all: "All"
        case .loops: "Whole outlines"
        case .sides: "Single sides"
        }
    }
}

/// Where a round or bevel is and on which edges. None of these words are names from the document.
private struct RimRows: View {
    let store: EditorStore
    let id: String
    let options: Document.RimOptions

    var body: some View {
        HStack {
            Text("Where").foregroundStyle(.secondary)
            Spacer()
            Menu(options.place) {
                ForEach(options.places, id: \.place) { place in
                    Button(place.words) { store.edit { $0.setPlace(place.place, of: id) } }
                }
            }
            .accessibilityIdentifier("rim-place")
        }
        .frame(minHeight: 44)
        if options.lost > 0 {
            Text(options.lost == 1 ? "One chosen edge is gone." : "\(options.lost) chosen edges are gone.").foregroundStyle(.orange)
            Button("Go on without them") { store.edit { $0.dropLostEdges(of: id) } }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("rim-drop-lost")
        }
        if options.sides.count > 1 {
            HStack {
                Text("Edges").foregroundStyle(.secondary)
                Spacer()
                Menu(options.choice.words) {
                    ForEach(choices, id: \.self) { choice in
                        Button(choice.words) { store.edit { $0.setEdgeChoice(choice, of: id) } }
                    }
                }
                .accessibilityIdentifier("rim-choice")
            }
            .frame(minHeight: 44)
        }
        if options.choice == .sides {
            rows(options.sides, "rim-side")
        } else if options.loops.count > 1 {
            rows(options.loops, "rim-loop")
        }
        Text("You can also tap an edge in the 3D view.").font(.callout).foregroundStyle(.secondary)
    }

    private var choices: [Document.EdgeChoice] {
        Document.EdgeChoice.allCases.filter { $0 != .loops || options.loops.count > 1 || options.choice == .loops }
    }

    private func rows(_ edges: [Document.RimOptions.Edge], _ name: String) -> some View {
        ForEach(edges.indices, id: \.self) { i in
            let edge = edges[i]
            Button { store.edit { $0.toggleEdge(edge.names[0], of: id) } } label: {
                HStack {
                    Image(systemName: edge.isChosen ? "checkmark.circle.fill" : "circle").accessibilityHidden(true)
                    Text(edge.words)
                    Spacer()
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(edge.isChosen ? .isSelected : [])
            .accessibilityIdentifier("\(name)-\(i)")
        }
    }
}

/// What a move or a boolean works on.
private struct InputRows: View {
    let store: EditorStore
    let feature: Feature
    let hidesNames: Bool

    var body: some View {
        let free = store.editor.document.freeInputs(of: feature.id)
        let id = feature.id
        ForEach(Array(feature.inputs.enumerated()), id: \.element) { i, input in
            HStack {
                Text(label(i)).foregroundStyle(.secondary)
                Spacer()
                Menu {
                    // Another input of the same feature changes places with this one.
                    ForEach(feature.inputs.filter { $0 != input } + free, id: \.self) { other in
                        Button(other) { store.edit { $0.setInput(i, of: id, to: other) } }
                    }
                } label: {
                    HStack {
                        Text(hidesNames ? "…" : input).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("input-\(i)")
                if hasManyInputs {
                    Button("Remove input", systemImage: "minus.circle") { store.edit { $0.removeInput(i, of: id) } }
                        .labelStyle(.iconOnly)
                        .frame(width: 44, height: 44)
                        .disabled(feature.inputs.count == 1)
                }
            }
        }
        if hasManyInputs && !free.isEmpty {
            Menu {
                ForEach(free, id: \.self) { other in
                    Button(other) { store.edit { $0.addInput(other, to: id) } }
                }
            } label: {
                Label("Add input", systemImage: "plus").frame(minHeight: 44)
            }
        }
    }

    private var hasManyInputs: Bool { ![.transform, .pad, .round, .bevel].contains(feature.type) }

    private func label(_ i: Int) -> String {
        switch feature.type {
        case .pad: "Fills"
        case .transform: "Moves"
        case .round, .bevel: "On"
        case .subtract: i == 0 ? "Base" : "Cut away"
        default: "Input \(i + 1)"
        }
    }
}

struct NumberRow: View {
    let store: EditorStore
    let feature: Feature
    let field: NumberField

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(field.name).foregroundStyle(.secondary)
                Spacer()
                NumberInput(store: store, feature: feature, field: field).frame(width: 130)
                Text(unit).foregroundStyle(.secondary).frame(width: 32, alignment: .leading)
            }
            .frame(minHeight: 44)
            if let refused = store.editor.refused, refused.feature == feature.id, refused.field == field {
                ProblemText(text: refused.message, hidesNames: false)
            }
        }
    }

    private var unit: String {
        switch field.unit {
        case .millimetres: "mm"
        case .degrees: "°"
        case .none: ""
        }
    }
}

private struct PointRow: View {
    let store: EditorStore
    let feature: Feature
    let index: Int

    var body: some View {
        let id = feature.id
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Point \(index + 1)").foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                NumberInput(store: store, feature: feature, field: .point(index, .x)).frame(maxWidth: 90)
                NumberInput(store: store, feature: feature, field: .point(index, .y)).frame(maxWidth: 90)
                Menu {
                    Button("Add point after this", systemImage: "plus") { store.edit { $0.addPoint(after: index, of: id) } }
                    Button("Remove point", systemImage: "minus", role: .destructive) {
                        store.edit { $0.removePoint(index, of: id) }
                    }
                } label: {
                    Label("Point \(index + 1) actions", systemImage: "ellipsis").labelStyle(.iconOnly).frame(width: 44, height: 44)
                }
            }
            if let refused = store.editor.refused, refused.feature == id,
                refused.field == .point(index, .x) || refused.field == .point(index, .y)
            {
                ProblemText(text: refused.message, hidesNames: false)
            }
        }
    }
}

/// A number to type. Every digit takes effect at once, and all digits together are one step for undo.
private struct NumberInput: View {
    let store: EditorStore
    let feature: Feature
    let field: NumberField

    @State private var text = ""
    /// The number from before typing.
    @State private var start = 0.0
    @FocusState private var isTyping: Bool

    private var value: Double { feature.value(of: field) ?? 0 }
    private var isRefused: Bool {
        store.editor.refused?.feature == feature.id && store.editor.refused?.field == field
    }
    private func shown(_ value: Double) -> String { JSON(value).formatted() }

    var body: some View {
        // Empty while typing starts, with the old number in grey, so that nothing has to be deleted first.
        TextField(field.name, text: $text, prompt: Text(shown(start)))
            .keyboardType(.numbersAndPunctuation)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .multilineTextAlignment(.trailing)
            .textFieldStyle(.roundedBorder)
            .font(.body.monospacedDigit())
            .focused($isTyping)
            .accessibilityLabel(field.name)
            .accessibilityIdentifier("number-\(field.name)")
            .onAppear {
                text = shown(value)
                start = value
            }
            .onChange(of: isTyping) {
                if isTyping {
                    start = value
                    text = ""
                } else {
                    // A number that was refused stays, together with the reason.
                    if !isRefused { text = shown(value) }
                    store.edit { $0.endTyping() }
                }
            }
            .onChange(of: text) { if isTyping { type() } }
            .onChange(of: value) {
                if !isTyping {
                    text = shown(value)
                } else if Editor.number(text) != value {
                    // Not from typing here, so it was undo or redo.
                    start = value
                    if !text.isEmpty { text = shown(value) }
                }
            }
    }

    private func type() {
        let (text, field, id, start) = (text, field, feature.id, start)
        store.edit { $0.type(text, in: field, of: id, start: start) }
    }
}
