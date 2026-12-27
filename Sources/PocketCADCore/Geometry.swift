#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public typealias Vec2 = SIMD2<Double>
public typealias Vec3 = SIMD3<Double>

extension SIMD3 where Scalar == Double {
    public func dot(_ o: Vec3) -> Double { x * o.x + y * o.y + z * o.z }

    public func cross(_ o: Vec3) -> Vec3 {
        Vec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x)
    }

    public var length: Double { dot(self).squareRoot() }

    /// Unit length, or zero when there is no direction.
    public var normalized: Vec3 {
        let l = length
        return l > 0 && l.isFinite ? self / l : .zero
    }

    public var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }
}

/// Sine in degrees, exact at multiples of 90 so that right-angle turns stay exact.
public func sinDegrees(_ degrees: Double) -> Double {
    let d = degrees.truncatingRemainder(dividingBy: 360)
    switch abs(d) {
    case 0, 180: return 0
    case 90: return d > 0 ? 1 : -1
    case 270: return d > 0 ? -1 : 1
    default: return sin(d * .pi / 180)
    }
}

/// Cosine in degrees, exact at multiples of 90.
public func cosDegrees(_ degrees: Double) -> Double {
    let d = abs(degrees.truncatingRemainder(dividingBy: 360))
    switch d {
    case 0: return 1
    case 90, 270: return 0
    case 180: return -1
    default: return cos(d * .pi / 180)
    }
}

/// The direction of a vector in radians, counter-clockwise from x.
func angle(of v: Vec2) -> Double { atan2(v.y, v.x) }

func sineAndCosine(_ radians: Double) -> (sine: Double, cosine: Double) { (sin(radians), cos(radians)) }

func arcCosine(_ x: Double) -> Double { acos(min(1, max(-1, x))) }

/// The power of ten at or below `x`.
func powerOfTen(below x: Double) -> Double { pow(10, floor(log10(x))) }

public struct Bounds: Equatable, Sendable {
    public var min: Vec3
    public var max: Vec3

    public init(min: Vec3, max: Vec3) {
        self.min = min
        self.max = max
    }

    public var size: Vec3 { max - min }
    public var center: Vec3 { min + (max - min) / 2 }
    public var diagonal: Double { size.length }
}
