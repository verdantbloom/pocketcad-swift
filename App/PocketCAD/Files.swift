import Foundation
import PocketCADCore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Declared in Info.plist.
    static let pocketcad = UTType(exportedAs: "bar.verdantbloom.pocketcad")
}

/// Reads and writes files of other apps and of iCloud, which need permission and may have to be downloaded first.
enum FileAccess {
    private struct TooLarge: LocalizedError {
        var errorDescription: String? { "This file is larger than 16 MB, which is too large to open." }
    }

    private static func withPermission<T>(for url: URL, _ work: () throws -> T) rethrows -> T {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try work()
    }

    static func read(_ url: URL) throws -> [UInt8] {
        try withPermission(for: url) {
            var problem: NSError?
            var result: Result<[UInt8], Error> = .failure(CocoaError(.fileReadUnknown))
            NSFileCoordinator().coordinate(readingItemAt: url, error: &problem) { url in
                result = Result {
                    if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 16 << 20 {
                        throw TooLarge()
                    }
                    return Array(try Data(contentsOf: url))
                }
            }
            if let problem { throw problem }
            return try result.get()
        }
    }

    static func write(_ data: Data, to url: URL) throws {
        try withPermission(for: url) {
            var problem: NSError?
            var result: Result<Void, Error> = .failure(CocoaError(.fileWriteUnknown))
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &problem) { url in
                result = Result { try data.write(to: url, options: .atomic) }
            }
            if let problem { throw problem }
            try result.get()
        }
    }

    /// With this the app may open the file again after it was ended.
    static func bookmark(for url: URL) throws -> String {
        try withPermission(for: url) { try url.bookmarkData().base64EncodedString() }
    }

    static func url(fromBookmark text: String) -> URL? {
        guard let data = Data(base64Encoded: text) else { return nil }
        var isStale = false
        return try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale)
    }
}

/// The document as the system's "save" window wants it.
struct DocumentFile: FileDocument {
    static let readableContentTypes: [UTType] = [.pocketcad]
    let document: Document

    init(_ document: Document) { self.document = document }

    /// Never used: files are opened by `EditorStore`, which explains what is wrong with them.
    init(configuration: ReadConfiguration) throws { throw CocoaError(.featureUnsupported) }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(document.serialized().utf8))
    }
}
