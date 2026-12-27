/// Binary STL: an 80-byte header, a count, then 50 bytes for each triangle, all little-endian.
public enum STL {
    static let headerSize = 80

    public static func binary(_ mesh: Mesh) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(headerSize + 4 + mesh.triangles.count * 50)
        out += Array("pocketcad binary STL, millimetres".utf8)
        out += [UInt8](repeating: 0, count: headerSize - out.count)

        func append(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { out.append(contentsOf: $0) }
        }
        func append(_ v: Vec3) {
            for i in 0..<3 { append(Float(v[i]).bitPattern) }
        }
        append(UInt32(mesh.triangles.count))
        for t in mesh.triangles {
            let (a, b, c) = mesh.corners(t)
            append((b - a).cross(c - a).normalized)
            append(a)
            append(b)
            append(c)
            append(UInt16(0))
        }
        return out
    }
}
