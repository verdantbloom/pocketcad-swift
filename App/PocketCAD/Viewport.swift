import MetalKit
import PocketCADCore
import SwiftUI

/// The 3D view. One finger orbits, two fingers pan and zoom, a tap chooses a surface or an edge, a double tap
/// fits the part.
struct Viewport: UIViewRepresentable {
    let shown: EditorStore.Shown?
    /// Drawn in grey, because the document describes something else that could not be built.
    let isStale: Bool
    /// A change asks for the whole part to be shown.
    let fitRequests: Int
    /// A tap: where it was, and how the part is seen.
    let onTap: (_ place: Vec2, _ camera: OrbitCamera, _ viewSize: Vec2) -> Void

    func makeUIView(context: Context) -> ViewportView { ViewportView() }

    func updateUIView(_ view: ViewportView, context: Context) {
        view.onTap = onTap
        view.show(shown, isStale: isStale, fitRequests: fitRequests)
    }
}

final class ViewportView: MTKView, MTKViewDelegate, DrawsItself {
    private var renderer: Renderer?
    private var shown: EditorStore.Shown?
    private var isStale = false
    private var fitRequests = 0
    private var camera = OrbitCamera()
    /// While nobody has moved the view, the part is fitted again when it or the view changes its size.
    private var isFitted = true
    private var fingers: [UITouch] = []
    var onTap: ((Vec2, OrbitCamera, Vec2) -> Void)?

    init() {
        super.init(frame: .zero, device: nil)
        colorPixelFormat = Renderer.colorFormat
        depthStencilPixelFormat = Renderer.depthFormat
        sampleCount = Renderer.sampleCount
        clearColor = Renderer.background
        // Draw only when something changed.
        isPaused = true
        enableSetNeedsDisplay = true
        isMultipleTouchEnabled = true
        do {
            let renderer = try Renderer()
            device = renderer.device
            delegate = self
            self.renderer = renderer
        } catch {
            show(message: (error as? Renderer.Failure)?.message ?? error.localizedDescription)
        }

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(fit))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        addGestureRecognizer(doubleTap)
        let singleTap = UITapGestureRecognizer(target: self, action: #selector(tap))
        singleTap.cancelsTouchesInView = false
        singleTap.require(toFail: doubleTap)
        addGestureRecognizer(singleTap)

        isAccessibilityElement = true
        accessibilityIdentifier = "viewport"
        accessibilityLabel = "3D view"
        accessibilityHint = "Drag to turn. Use two fingers to move and zoom. Tap an edge to round it. Double tap to show the whole part."
        accessibilityTraits = [.image, .allowsDirectInteraction]
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("not used") }

    func show(_ shown: EditorStore.Shown?, isStale: Bool, fitRequests: Int) {
        self.isStale = isStale
        if shown?.id != self.shown?.id {
            self.shown = shown
            do {
                try renderer?.load(shown?.buffers)
            } catch {
                show(message: (error as? Renderer.Failure)?.message ?? error.localizedDescription)
            }
            if isFitted { fit() }
        }
        if fitRequests != self.fitRequests {
            self.fitRequests = fitRequests
            fit()
        }
        setNeedsDisplay()
    }

    private func show(message: String) {
        let label = UILabel()
        label.text = message
        label.textColor = .white
        label.textAlignment = .center
        label.numberOfLines = 0
        label.frame = bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(label)
    }

    // MARK: Camera

    private var viewSize: Vec2 { Vec2(Double(bounds.width), Double(bounds.height)) }

    @objc private func fit() {
        isFitted = true
        guard let shown, bounds.width > 0, bounds.height > 0 else { return }
        camera.fit(shown.bounds, viewSize: viewSize)
        setNeedsDisplay()
    }

    @objc private func tap(_ recognizer: UITapGestureRecognizer) {
        // A number that is being typed is done with this.
        window?.endEditing(true)
        onTap?(point(recognizer.location(in: self)), camera, viewSize)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if isFitted { fit() }
    }

    override var accessibilityValue: String? {
        get {
            let yaw = Int((camera.yaw + 360).truncatingRemainder(dividingBy: 360).rounded())
            return "Seen from \(yaw) degrees around, \(Int(camera.pitch.rounded())) degrees up, "
                + "\((camera.halfHeight * 2).formatted(.number.precision(.significantDigits(1...3)))) millimetres high"
        }
        set {}
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        fingers += touches
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        // Asking the touches themselves means that adding or lifting a finger never makes the view jump.
        let used = fingers.prefix(2)
        let new = used.map { point($0.location(in: self)) }
        let old = used.map { point(touches.contains($0) ? $0.previousLocation(in: self) : $0.location(in: self)) }
        if old == new { return }
        camera.drag(from: old, to: new, viewSize: viewSize)
        isFitted = false
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        fingers.removeAll(where: touches.contains)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        fingers.removeAll(where: touches.contains)
    }

    private func point(_ p: CGPoint) -> Vec2 { Vec2(Double(p.x), Double(p.y)) }

    // MARK: Drawing

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { setNeedsDisplay() }

    func draw(in view: MTKView) {
        guard let renderer, let pass = currentRenderPassDescriptor, let drawable = currentDrawable else { return }
        renderer.draw(
            camera: camera, dimmed: isStale, size: Vec2(Double(drawableSize.width), Double(drawableSize.height)),
            scale: Float(contentScaleFactor), to: pass
        ) { $0.present(drawable) }
    }

    func still() -> UIImage? {
        renderer?.image(
            camera: camera, dimmed: isStale, size: Vec2(Double(drawableSize.width), Double(drawableSize.height)),
            scale: Float(contentScaleFactor)
        ).map { UIImage(cgImage: $0) }
    }
}
