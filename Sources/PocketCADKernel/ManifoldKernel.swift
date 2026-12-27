import CManifold
import PocketCADCore

/// Booleans by Manifold, through its C API.
public struct ManifoldKernel: Kernel, Sendable {
    /// Owns one native solid.
    public final class Solid {
        fileprivate let handle: OpaquePointer

        fileprivate init(_ handle: OpaquePointer) throws(KernelError) {
            self.handle = handle
            // Manifold works lazily. Asking for the status does the work, so errors surface here.
            let status = manifold_status(handle)
            if status != MANIFOLD_NO_ERROR {
                throw KernelError(String(cString: manifold_error_string(status)))
            }
        }

        deinit { manifold_delete_manifold(handle) }
    }

    public init() {}

    public func solid(from mesh: Mesh) throws(KernelError) -> Solid {
        if mesh.isEmpty { return try Solid(manifold_empty()) }
        let positions = mesh.positions.flatMap { [$0.x, $0.y, $0.z] }
        let triangles = mesh.triangles.flatMap { [UInt64($0.x), UInt64($0.y), UInt64($0.z)] }
        let faces = mesh.faces.map(UInt64.init)
        let native = faces.withUnsafeBufferPointer { faces in
            var options = manifold_meshgl64_options_init()
            options.face_id = faces.baseAddress
            return manifold_meshgl64_w_options(
                positions, mesh.positions.count, 3, triangles, mesh.triangles.count, &options)!
        }
        defer { manifold_delete_meshgl64(native) }
        return try Solid(manifold_of_meshgl64(native))
    }

    public func combine(_ operation: BooleanOperation, _ solids: [Solid]) throws(KernelError) -> Solid {
        let list = manifold_manifold_empty_vec()!
        defer { manifold_delete_manifold_vec(list) }
        for solid in solids { manifold_manifold_vec_push_back(list, solid.handle) }
        let native =
            switch operation {
            case .union: MANIFOLD_ADD
            case .subtract: MANIFOLD_SUBTRACT
            case .intersect: MANIFOLD_INTERSECT
            }
        return try Solid(manifold_batch_boolean(list, native))
    }

    public func mesh(from solid: Solid) throws(KernelError) -> Mesh {
        let native = manifold_get_meshgl64(solid.handle)!
        defer { manifold_delete_meshgl64(native) }
        let triangleCount = manifold_meshgl64_num_tri(native)
        if triangleCount == 0 { return Mesh() }
        let vertexCount = manifold_meshgl64_num_vert(native)
        let stride = manifold_meshgl64_num_prop(native)
        guard vertexCount < Int(UInt32.max), manifold_meshgl64_face_id_length(native) == triangleCount,
            let properties = manifold_meshgl64_vert_properties(native),
            let corners = manifold_meshgl64_tri_verts(native),
            let faces = manifold_meshgl64_face_id(native)
        else { throw KernelError("the boolean engine returned an unusable mesh") }

        // A vertex can be stored more than once. The merge lists bring the copies back to one.
        var target = Array(0..<vertexCount)
        let merges = manifold_meshgl64_merge_length(native)
        if merges > 0, let from = manifold_meshgl64_merge_from_vert(native),
            let to = manifold_meshgl64_merge_to_vert(native)
        {
            for i in 0..<merges { target[Int(from[i])] = Int(to[i]) }
        }
        var index = [UInt32](repeating: .max, count: vertexCount)
        var mesh = Mesh()
        mesh.triangles.reserveCapacity(triangleCount)
        for t in 0..<triangleCount {
            var triangle = SIMD3<UInt32>()
            for i in 0..<3 {
                let v = target[Int(corners[t * 3 + i])]
                if index[v] == .max {
                    index[v] = UInt32(mesh.positions.count)
                    let p = properties + v * stride
                    mesh.positions.append(Vec3(p[0], p[1], p[2]))
                }
                triangle[i] = index[v]
            }
            mesh.triangles.append(triangle)
        }
        mesh.faces = (0..<triangleCount).map { UInt32(faces[$0]) }
        return mesh
    }
}
