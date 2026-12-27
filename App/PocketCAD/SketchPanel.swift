import PocketCADCore
import SwiftUI

extension SketchPlane {
    var words: String {
        switch self {
        case .xy: "XY, seen from above"
        case .xz: "XZ, seen from the front"
        case .yz: "YZ, seen from the right"
        }
    }
}

extension SketchTool {
    fileprivate var words: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    fileprivate var image: String {
        switch self {
        case .select: "hand.point.up.left"
        case .point: "smallcircle.filled.circle"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .circle: "circle"
        case .arc: "point.topleft.down.to.point.bottomright.curvepath"
        }
    }

    /// What to do next, when `count` points are there.
    fileprivate func hint(_ count: Int) -> String {
        switch (self, count) {
        case (.select, _): "Tap curves and points to choose them, for example a corner to round it. Drag to move them."
        case (.point, _): "Tap where the point goes."
        case (.line, 0): "Tap where the line starts."
        case (.line, _): "Tap the next corner. Tap the last one again to stop."
        case (.rectangle, 0): "Tap the first corner."
        case (.rectangle, _): "Tap the opposite corner."
        case (.circle, 0): "Tap the centre."
        case (.circle, _): "Tap a place on the circle."
        case (.arc, 0): "Tap where the arc starts."
        case (.arc, 1): "Tap where the arc ends."
        case (.arc, _): "Tap a place on the arc."
        }
    }
}

/// Everything about the open sketch except the drawing itself. Shows no names of points, curves or constraints, so
/// nothing has to be hidden for a picture.
struct SketchPanel: View {
    let store: EditorStore
    @Binding var usesGrid: Bool

    var body: some View {
        if let mode = store.editor.mode, let sketch = store.editor.sketch, let feature = store.editor.document.feature(mode.id) {
            VStack(spacing: 0) {
                SketchStatus(store: store, mode: mode, sketch: sketch)
                SketchTools(store: store, mode: mode, usesGrid: $usesGrid)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        SketchProblems(store: store, mode: mode, sketch: sketch)
                        if mode.chosen.isEmpty {
                            Text(mode.tool.hint(mode.pending.count))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("hint")
                        } else {
                            ChosenRows(store: store, mode: mode, sketch: sketch)
                                // Fresh fields for each thing that can be chosen.
                                .id(mode.chosen)
                        }
                        if mode.chosen.isEmpty && mode.pending.isEmpty {
                            NumberRow(store: store, feature: feature, field: .offset)
                            ConstraintList(store: store, mode: mode, sketch: sketch)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }
            }
        }
    }
}

private struct SketchStatus: View {
    let store: EditorStore
    let mode: SketchMode
    let sketch: Sketch

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(mode.freedom?.words ?? "Degrees of freedom are unknown")
                    .foregroundStyle(mode.freedom?.count == 0 ? Color.green : Color.primary)
                    .accessibilityIdentifier("freedom")
                Text("On \(sketch.plane.rawValue)").foregroundStyle(.secondary)
            }
            .font(.callout.monospacedDigit())
            Spacer()
            ShowAllButton(store: store)
            Button("Finish") { store.edit { $0.closeSketch() } }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("finish")
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
    }
}

private struct SketchTools: View {
    let store: EditorStore
    let mode: SketchMode
    @Binding var usesGrid: Bool

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SketchTool.allCases, id: \.self) { tool in
                Button { store.edit { $0.setTool(tool) } } label: {
                    icon(tool.image, isOn: mode.tool == tool)
                }
                .accessibilityLabel(tool.words)
                .accessibilityAddTraits(mode.tool == tool ? .isSelected : [])
                .accessibilityIdentifier("tool-\(tool.rawValue)")
            }
            Button { usesGrid.toggle() } label: { icon("grid", isOn: usesGrid) }
                .accessibilityLabel("Snap to grid")
                .accessibilityValue(usesGrid ? "On" : "Off")
                .accessibilityIdentifier("grid")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
    }

    private func icon(_ name: String, isOn: Bool) -> some View {
        Image(systemName: name)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isOn ? Color.accentColor.opacity(0.45) : Color.white.opacity(0.06), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
    }
}

/// What is wrong, in plain words: a change that was refused, constraints that repeat others, an open outline.
private struct SketchProblems: View {
    let store: EditorStore
    let mode: SketchMode
    let sketch: Sketch

    var body: some View {
        if let refused = store.editor.refused, refused.field == nil {
            ProblemText(text: refused.message, hidesNames: false)
        }
        if let freedom = mode.freedom, !freedom.isSolved {
            Text("The drawing does not satisfy its constraints. The next change will try to solve them.")
                .foregroundStyle(.orange)
        }
        if let redundant = mode.freedom?.redundant, !redundant.isEmpty {
            let words = redundant.compactMap(sketch.constraint).map(sketch.describe).joined(separator: ", ")
            Text("Said more than once: \(words). One of these can go without changing anything.")
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("redundant")
        }
        if let fault = mode.fault, mode.pending.isEmpty, sketch.entities.contains(where: { $0.kind != .point }) {
            Text("Cannot be filled yet: \(fault.message(names: false)).")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("fault")
        }
    }
}

/// Numbers and actions for what is chosen, and the constraints that would fit it.
private struct ChosenRows: View {
    let store: EditorStore
    let mode: SketchMode
    let sketch: Sketch

    var body: some View {
        let entities = mode.chosen.compactMap(sketch.entity)
        let constraints = mode.chosen.compactMap(sketch.constraint)
        if !constraints.isEmpty {
            // More than one only for the sizes of a bevel.
            ForEach(constraints, id: \.id) { constraintRows($0) }
        } else if entities.count == 1 {
            entityRows(entities[0])
        } else {
            Text("\(entities.count) chosen").font(.headline)
        }
        HStack {
            if entities.contains(where: { $0.kind != .point }) {
                let isOn = entities.allSatisfy { $0.kind == .point || $0.isConstruction }
                Button(isOn ? "Make normal" : "Construction") { store.edit { $0.toggleConstruction() } }
                    .accessibilityIdentifier("construction")
            }
            Button("Delete", role: .destructive) { store.edit { $0.deleteInSketch() } }.accessibilityIdentifier("delete-chosen")
            Button("Choose nothing") { store.edit { $0.choose(nil) } }.accessibilityIdentifier("choose-nothing")
        }
        .buttonStyle(.bordered)
        if store.editor.hasChosenCorner {
            HStack {
                Button("Round corner") { store.edit { $0.cutCorner(isRound: true) } }.accessibilityIdentifier("corner-round")
                Button("Bevel corner") { store.edit { $0.cutCorner(isRound: false) } }.accessibilityIdentifier("corner-bevel")
            }
            .buttonStyle(.borderedProminent)
        }
        if !entities.isEmpty {
            let offers = sketch.offers(for: mode.chosen)
            if offers.isEmpty {
                Text("No constraint fits this choice.").foregroundStyle(.secondary)
            } else {
                Text("Add a constraint").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)], alignment: .leading, spacing: 6) {
                    ForEach(offers, id: \.type) { offer in
                        Button { store.edit { $0.add(offer) } } label: {
                            Text(sketch.describe(offer)).frame(maxWidth: .infinity, minHeight: 30)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("constrain-\(offer.type?.rawValue ?? "")")
                    }
                }
            }
        }
    }

    @ViewBuilder private func constraintRows(_ constraint: SketchConstraint) -> some View {
        Text(sketch.describe(constraint)).font(.headline).accessibilityIdentifier("chosen")
        if constraint.type?.isDimension == true {
            SketchNumberRow(store: store, number: .value, id: constraint.id, unit: constraint.type == .angle ? "°" : "mm")
        }
        if constraint.type != nil {
            // Off, a dimension only measures.
            Button(constraint.isDriving ? "Only measure" : "Make it a rule") {
                let isDriving = !constraint.isDriving
                store.edit { $0.setDriving(isDriving, of: constraint.id) }
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("driving")
        }
    }

    @ViewBuilder private func entityRows(_ entity: SketchEntity) -> some View {
        Text(words(entity)).font(.headline).accessibilityIdentifier("chosen")
        switch entity.kind {
        case .point:
            SketchNumberRow(store: store, number: .x, id: entity.id, unit: "mm")
            SketchNumberRow(store: store, number: .y, id: entity.id, unit: "mm")
        case .circle:
            SketchNumberRow(store: store, number: .radius, id: entity.id, unit: "mm")
            SketchNumberRow(store: store, number: .segments, id: entity.id, unit: "")
        case .arc: SketchNumberRow(store: store, number: .segments, id: entity.id, unit: "")
        case .line: EmptyView()
        }
    }

    private func words(_ entity: SketchEntity) -> String {
        let kind = entity.kind.rawValue
        return entity.isConstruction ? "Construction \(kind)" : kind.prefix(1).uppercased() + kind.dropFirst()
    }
}

private struct ConstraintList: View {
    let store: EditorStore
    let mode: SketchMode
    let sketch: Sketch

    var body: some View {
        if !sketch.constraints.isEmpty {
            let redundant = Set(mode.freedom?.redundant ?? [])
            let refused = Set(store.editor.refused?.constraints ?? [])
            Text("Constraints").font(.headline)
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(sketch.constraints, id: \.id) { constraint in
                    Button { store.edit { $0.choose(constraint.id) } } label: {
                        HStack {
                            Text(sketch.describe(constraint))
                            Spacer()
                            if refused.contains(constraint.id) {
                                Text("In conflict").foregroundStyle(.red)
                            } else if redundant.contains(constraint.id) {
                                Text("Repeats others").foregroundStyle(.orange)
                            }
                        }
                        .frame(minHeight: 40)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// A number of the sketch. It counts when it is complete, because solving for every digit would let the shape jump.
private struct SketchNumberRow: View {
    let store: EditorStore
    let number: Editor.SketchNumber
    let id: String
    let unit: String

    @State private var text = ""
    @FocusState private var isTyping: Bool

    private var value: Double { store.editor.value(of: number, of: id) ?? 0 }

    var body: some View {
        HStack {
            Text(number.name).foregroundStyle(.secondary)
            Spacer()
            TextField(number.name, text: $text, prompt: Text(Sketch.text(of: value)))
                .keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .font(.body.monospacedDigit())
                .frame(width: 130)
                .focused($isTyping)
                .accessibilityLabel(number.name)
                .accessibilityIdentifier("sketch-\(number.name)")
            Text(unit).foregroundStyle(.secondary).frame(width: 32, alignment: .leading)
        }
        .frame(minHeight: 44)
        .onAppear { text = Sketch.text(of: value) }
        .onChange(of: value) { if !isTyping { text = Sketch.text(of: value) } }
        .onChange(of: isTyping) {
            if isTyping { text = "" } else { finish() }
        }
    }

    private func finish() {
        let (text, number, id) = (text, number, id)
        if !text.isEmpty { store.edit { $0.enter(text, as: number, of: id) } }
        // What was refused is explained above. The field shows what counts.
        self.text = Sketch.text(of: value)
    }
}
