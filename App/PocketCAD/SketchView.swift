import PocketCADCore
import SwiftUI
import UIKit

/// The open sketch, seen straight from above. One finger uses the tool, two fingers move and zoom. All rules of what a
/// finger does are in `SketchCanvas`.
struct SketchView: UIViewRepresentable {
    let store: EditorStore
    /// Passed on its own, so that the view is updated when only this changes.
    let editor: Editor
    let usesGrid: Bool

    func makeUIView(context: Context) -> SketchCanvasView { SketchCanvasView(store: store) }

    func updateUIView(_ view: SketchCanvasView, context: Context) {
        view.show(editor, usesGrid: usesGrid, fitRequests: store.fitRequests, solid: store.shown)
    }
}

final class SketchCanvasView: UIView {
    private let store: EditorStore
    private var editor = Editor()
    private var canvas = SketchCanvas()
    /// While nobody has moved the view, the sketch is fitted again when the view changes its size.
    private var isFitted = true
    private var fitRequests: Int?
    private var fingers: [UITouch] = []
    /// The edges of the solid behind the sketch, and which solid and plane they belong to.
    private var behind: [(Vec2, Vec2)] = []
    private var behindSolid: Int?
    private var behindPlane: SketchPlane?

    init(store: EditorStore) {
        self.store = store
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        isOpaque = true
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityIdentifier = "sketch"
        accessibilityLabel = "Sketch"
        accessibilityHint = "Use the chosen tool with one finger. Use two fingers to move and zoom."
        accessibilityTraits = [.image, .allowsDirectInteraction]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ editor: Editor, usesGrid: Bool, fitRequests: Int, solid: EditorStore.Shown?) {
        self.editor = editor
        canvas.usesGrid = usesGrid
        if let plane = editor.sketch?.plane, solid?.id != behindSolid || plane != behindPlane {
            behind = solid?.buffers.edges(on: plane) ?? []
            behindSolid = solid?.id
            behindPlane = plane
        }
        if fitRequests != self.fitRequests {
            self.fitRequests = fitRequests
            fit()
        }
        setNeedsDisplay()
    }

    private func fit() {
        isFitted = true
        guard bounds.width > 0, bounds.height > 0, let sketch = editor.sketch else { return }
        canvas.camera.viewSize = Vec2(Double(bounds.width), Double(bounds.height))
        canvas.fit(sketch, behind: behind)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        canvas.camera.viewSize = Vec2(Double(bounds.width), Double(bounds.height))
        if isFitted { fit() }
        setNeedsDisplay()
    }

    /// Where the view is, for VoiceOver and for tests.
    override var accessibilityValue: String? {
        get {
            let camera = canvas.camera
            return "Middle at \(camera.center.x), \(camera.center.y), \(camera.scale) points per millimetre"
        }
        set {}
    }

    // MARK: Touches

    /// `change` gets a copy of the canvas, because the store must not be read while it changes.
    private func use(_ change: (inout SketchCanvas, inout Editor) -> Void) {
        var canvas = canvas
        store.edit { change(&canvas, &$0) }
        if canvas.camera != self.canvas.camera { isFitted = false }
        self.canvas = canvas
        editor = store.editor
        setNeedsDisplay()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // A number that is being typed is done with this.
        window?.endEditing(true)
        for touch in touches {
            fingers.append(touch)
            let at = point(touch.location(in: self)), isFirst = fingers.count == 1
            use { $0.began(at, isFirst: isFirst, &$1) }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        let new = fingers.map { point($0.location(in: self)) }
        let old = fingers.map { point(touches.contains($0) ? $0.previousLocation(in: self) : $0.location(in: self)) }
        if old == new { return }
        use { $0.moved(from: old, to: new, &$1) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let before = fingers.count
        fingers.removeAll(where: touches.contains)
        if before > 0 && fingers.isEmpty { use { $0.ended(&$1) } }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        fingers.removeAll(where: touches.contains)
        use { $0.cancel(&$1) }
    }

    private func point(_ p: CGPoint) -> Vec2 { Vec2(Double(p.x), Double(p.y)) }
    private func point(_ p: Vec2) -> CGPoint { CGPoint(x: p.x, y: p.y) }

    // MARK: Drawing

    private static let ground = UIColor(red: 0.10, green: 0.11, blue: 0.13, alpha: 1)

    private func color(_ style: SketchPicture.Style) -> UIColor {
        switch style {
        case .normal: .white
        case .settled: UIColor(red: 0.45, green: 0.90, blue: 0.55, alpha: 1)
        case .construction: UIColor(red: 0.55, green: 0.65, blue: 0.80, alpha: 1)
        case .chosen: UIColor(red: 1, green: 0.65, blue: 0.15, alpha: 1)
        case .wrong: UIColor(red: 1, green: 0.45, blue: 0.40, alpha: 1)
        case .dimension: UIColor(red: 0.45, green: 0.75, blue: 1, alpha: 1)
        case .preview: UIColor(red: 1, green: 0.85, blue: 0.45, alpha: 1)
        }
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let picture = canvas.picture(editor)
        paint(picture, context)
        drawGlass(picture, context)
    }

    private func paint(_ picture: SketchPicture, _ context: CGContext) {
        context.setFillColor(SketchCanvasView.ground.cgColor)
        context.fill(bounds)
        drawGrid(context)

        let edges = CGMutablePath()
        for (a, b) in behind {
            edges.move(to: point(canvas.camera.screen(a)))
            edges.addLine(to: point(canvas.camera.screen(b)))
        }
        context.setStrokeColor(UIColor(white: 0.55, alpha: 0.6).cgColor)
        context.setLineWidth(1)
        context.addPath(edges)
        context.strokePath()

        for curve in picture.curves {
            context.saveGState()
            context.setStrokeColor(color(curve.style).cgColor)
            context.setLineWidth(curve.style == .dimension ? 1 : 2.5)
            context.setLineJoin(.round)
            if curve.style == .construction || curve.style == .preview { context.setLineDash(phase: 0, lengths: [7, 5]) }
            context.addLines(between: curve.points.map { point($0) })
            if curve.isClosed { context.closePath() }
            context.strokePath()
            context.restoreGState()
        }
        for dot in picture.dots {
            context.setFillColor(color(dot.style).cgColor)
            context.fillEllipse(in: CGRect(x: dot.at.x - 4, y: dot.at.y - 4, width: 8, height: 8))
        }
        if let fault = picture.fault {
            context.setStrokeColor(color(.wrong).cgColor)
            context.setLineWidth(2)
            context.strokeEllipse(in: CGRect(x: fault.x - 13, y: fault.y - 13, width: 26, height: 26))
        }
        for label in picture.labels { draw(label.text, at: label.at, color(label.style)) }
    }

    private func draw(_ text: String, at place: Vec2, _ color: UIColor) {
        let font = UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        let words = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let size = words.size()
        let box = CGRect(x: place.x - size.width / 2, y: place.y - size.height / 2, width: size.width, height: size.height)
        SketchCanvasView.ground.withAlphaComponent(0.8).setFill()
        UIBezierPath(roundedRect: box.insetBy(dx: -3, dy: -1), cornerRadius: 4).fill()
        words.draw(in: box)
    }

    private func drawGrid(_ context: CGContext) {
        let camera = canvas.camera
        let step = camera.gridStep
        let low = camera.sketch(Vec2(0, camera.viewSize.y)), high = camera.sketch(Vec2(camera.viewSize.x, 0))
        // The view can be moved so far away that numbers get coarse.
        guard step > 0, (high.x - low.x) / step < 1000, (high.y - low.y) / step < 1000 else { return }
        func lines(_ low: Double, _ high: Double, _ draw: (Double, UIColor) -> Void) {
            var k = (low / step).rounded(.up)
            for _ in 0..<1000 where k * step <= high {
                draw(k * step, UIColor(white: 1, alpha: k == 0 ? 0.45 : k.remainder(dividingBy: 5) == 0 ? 0.16 : 0.07))
                k += 1
            }
        }
        context.setLineWidth(1)
        func stroke(_ a: Vec2, _ b: Vec2, _ color: UIColor) {
            context.setStrokeColor(color.cgColor)
            context.move(to: point(a))
            context.addLine(to: point(b))
            context.strokePath()
        }
        lines(low.x, high.x) { x, color in
            let s = camera.screen(Vec2(x, 0)).x
            stroke(Vec2(s, 0), Vec2(s, camera.viewSize.y), color)
        }
        lines(low.y, high.y) { y, color in
            let s = camera.screen(Vec2(0, y)).y
            stroke(Vec2(0, s), Vec2(camera.viewSize.x, s), color)
        }
    }

    /// A magnifying glass beside the finger, with a cross where the point goes and its coordinates.
    private func drawGlass(_ picture: SketchPicture, _ context: CGContext) {
        guard let focus = canvas.focus else { return }
        let middle = canvas.aim.map { canvas.camera.screen($0.at) } ?? focus
        let radius = 56.0, zoom = 2.0
        var glass = Vec2(focus.x, focus.y - 105)
        if glass.y < radius + 4 {
            glass = Vec2(focus.x + (focus.x < canvas.camera.viewSize.x / 2 ? 110 : -110), max(radius + 4, focus.y))
        }
        glass.x = min(max(glass.x, radius + 4), max(radius + 4, canvas.camera.viewSize.x - radius - 4))
        let circle = CGRect(x: glass.x - radius, y: glass.y - radius, width: 2 * radius, height: 2 * radius)

        context.saveGState()
        context.addEllipse(in: circle)
        context.clip()
        context.setFillColor(SketchCanvasView.ground.cgColor)
        context.fill(circle)
        context.translateBy(x: glass.x, y: glass.y)
        context.scaleBy(x: zoom, y: zoom)
        context.translateBy(x: -middle.x, y: -middle.y)
        paint(picture, context)
        context.restoreGState()

        context.setStrokeColor(UIColor(white: 1, alpha: 0.8).cgColor)
        context.setLineWidth(2)
        context.strokeEllipse(in: circle)
        context.setLineWidth(1)
        context.move(to: CGPoint(x: glass.x - 14, y: glass.y))
        context.addLine(to: CGPoint(x: glass.x + 14, y: glass.y))
        context.move(to: CGPoint(x: glass.x, y: glass.y - 14))
        context.addLine(to: CGPoint(x: glass.x, y: glass.y + 14))
        context.strokePath()
        let at = canvas.aim?.at ?? canvas.camera.sketch(focus)
        draw("\(Sketch.text(of: at.x)), \(Sketch.text(of: at.y))", at: glass + Vec2(0, radius - 14), color(.preview))
    }
}
