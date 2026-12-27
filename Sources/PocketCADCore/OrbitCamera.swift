/// An orthographic turntable camera with Z up. Screen distances have y pointing down, as touches do, and
/// may be points or pixels as long as the view size uses the same unit.
public struct OrbitCamera: Equatable, Sendable {
    public var target = Vec3.zero
    /// Degrees around Z, and degrees above the ground.
    public var yaw = -60.0
    public var pitch = 30.0
    /// Half of the visible height in millimetres.
    public var halfHeight = 50.0

    public init() {}

    public var toViewer: Vec3 {
        Vec3(cosDegrees(pitch) * cosDegrees(yaw), cosDegrees(pitch) * sinDegrees(yaw), sinDegrees(pitch))
    }
    public var right: Vec3 { Vec3(-sinDegrees(yaw), cosDegrees(yaw), 0) }
    public var up: Vec3 {
        Vec3(-sinDegrees(pitch) * cosDegrees(yaw), -sinDegrees(pitch) * sinDegrees(yaw), cosDegrees(pitch))
    }

    public mutating func orbit(by d: Vec2, viewSize: Vec2) {
        let degrees = 240 / viewSize.y
        yaw = (yaw - d.x * degrees).truncatingRemainder(dividingBy: 360)
        pitch = min(90, max(-90, pitch + d.y * degrees))
    }

    public mutating func pan(by d: Vec2, viewSize: Vec2) {
        let mm = 2 * halfHeight / viewSize.y
        let x: Double = -d.x * mm, y: Double = d.y * mm
        target += right * x
        target += up * y
    }

    /// Zooms and keeps whatever is under `point` where it is.
    public mutating func zoom(by factor: Double, at point: Vec2, viewSize: Vec2) {
        guard factor > 0, factor.isFinite else { return }
        let next = min(1e7, max(1e-3, halfHeight / factor))
        let change = 2 * (halfHeight - next) / viewSize.y
        let x: Double = (point.x - viewSize.x / 2) * change
        let y: Double = (viewSize.y / 2 - point.y) * change
        target += right * x
        target += up * y
        halfHeight = next
    }

    /// Shows all of `bounds` with a 10% margin. The direction stays, and any later orbit still fits.
    public mutating func fit(_ bounds: Bounds, viewSize: Vec2) {
        target = bounds.center
        halfHeight = max(1e-3, bounds.diagonal / 2 * 1.1 / min(1, viewSize.x / viewSize.y))
    }

    /// The columns of a matrix to Metal clip space (z from 0 to 1) for points given relative to `origin`.
    /// Things up to `depth` in front of and behind the target are drawn.
    public func clipMatrix(origin: Vec3, depth: Double, viewSize: Vec2) -> [SIMD4<Float>] {
        let x = right * (viewSize.y / (halfHeight * viewSize.x))
        let y = up * (1 / halfHeight)
        let z = toViewer * (-0.5 / depth)
        let o = origin - target
        return [
            SIMD4(Float(x.x), Float(y.x), Float(z.x), 0),
            SIMD4(Float(x.y), Float(y.y), Float(z.y), 0),
            SIMD4(Float(x.z), Float(y.z), Float(z.z), 0),
            SIMD4(Float(x.dot(o)), Float(y.dot(o)), Float(0.5 + z.dot(o)), 1),
        ]
    }
}

extension OrbitCamera {
    /// Follows fingers from where they were to where they are: one turns the view, two move and zoom it.
    public mutating func drag(from old: [Vec2], to new: [Vec2], viewSize: Vec2) {
        guard old.count == new.count, viewSize.x > 0, viewSize.y > 0 else { return }
        if new.count == 1 {
            orbit(by: new[0] - old[0], viewSize: viewSize)
        } else if new.count == 2 {
            let middle = (new[0] + new[1]) / 2
            pan(by: middle - (old[0] + old[1]) / 2, viewSize: viewSize)
            let before = old[1] - old[0], after = new[1] - new[0]
            let spans = ((before * before).sum().squareRoot(), (after * after).sum().squareRoot())
            // Fingers that almost touch give no usable distance.
            if min(spans.0, spans.1) > 10 { zoom(by: spans.1 / spans.0, at: middle, viewSize: viewSize) }
        }
    }
}
