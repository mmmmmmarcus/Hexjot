import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Immutable files are shared by active notes and local clear history.
/// Only identifiers go into notes.json. Never depend on a CloudKit staging URL.
struct NoteImages: Sendable {
    let directory: URL
    static let maximumBytes = 20 * 1024 * 1024

    enum Failure: LocalizedError {
        case invalid, tooLarge, unavailable, missingPage
        var errorDescription: String? {
            switch self {
            case .invalid: "Choose a readable image file."
            case .tooLarge: "Choose an image smaller than 20 MiB."
            case .unavailable: "An image is unavailable. Sync again before editing its attachments."
            case .missingPage: "The original page has changed. Please add the image again."
            }
        }
    }

    static func isID(_ id: String) -> Bool {
        id.utf8.count == 64 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    func file(_ id: String) -> URL? {
        guard Self.isID(id) else { return nil }
        let url = directory.appendingPathComponent(id)
        return FileManager.default.isReadableFile(atPath: url.path) ? url : nil
    }

    func save(_ data: Data, expected: String? = nil) throws -> String {
        guard data.count <= Self.maximumBytes else { throw Failure.tooLarge }
        let id = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard expected == nil || expected == id else { throw Failure.unavailable }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source), UTType(type as String)?.conforms(to: .image) == true,
              Self.thumbnail(source, pixels: 64) != nil else { throw Failure.invalid }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent(id), options: .atomic)
        return id
    }

    func save(file url: URL, expected: String? = nil) throws -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard url.isFileURL else { throw Failure.invalid }
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > Self.maximumBytes {
            throw Failure.tooLarge
        }
        return try save(Data(contentsOf: url, options: .mappedIfSafe), expected: expected)
    }

    func thumbnail(_ id: String, pixels: Int) -> CGImage? {
        guard let url = file(id), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return Self.thumbnail(source, pixels: pixels)
    }

    private static func thumbnail(_ source: CGImageSource, pixels: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }

    /// Run only after loading a valid archive, never while an upload/import is in progress.
    func prune(keeping live: Set<String>, before cutoff: Date) {
        let urls = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
        for url in urls ?? [] where Self.isID(url.lastPathComponent) && !live.contains(url.lastPathComponent) {
            if let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
               date < cutoff { try? FileManager.default.removeItem(at: url) }
        }
    }
}
