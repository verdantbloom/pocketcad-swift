import CoreTransferable
import Foundation
import PocketCADCore
import UniformTypeIdentifiers

/// The part as an STL file. The file is only written once somebody picks where to send it.
struct STLFile: Transferable {
    let name: String
    let mesh: Mesh

    static let type = UTType(filenameExtension: "stl") ?? .data
    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Export")

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: type) { SentTransferredFile(try $0.write()) }
            .suggestedFileName { $0.name + ".stl" }
    }

    func write() throws -> URL {
        // A folder of its own, because an earlier file may still be on its way somewhere.
        let folder = STLFile.folder.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name + ".stl")
        try Data(STL.binary(mesh)).write(to: url, options: .atomic)
        return url
    }

    /// Removes the files of earlier runs.
    static func cleanUp() { try? FileManager.default.removeItem(at: folder) }
}
