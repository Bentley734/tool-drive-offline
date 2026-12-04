import Foundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

struct StudioArtworkKey: Codable, Equatable, Hashable {
    let server: String
    let library: String
    let title: String
    var id: String {
        let data = try! JSONEncoder().encode([server, library, title])
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    func validate() throws {
        guard server.range(of: "^[A-Za-z0-9._-]{1,200}\\z", options: .regularExpression) != nil,
              library.range(of: "^[0-9]{1,20}\\z", options: .regularExpression) != nil,
              !title.isEmpty, title.count <= 200, !title.contains(where: { $0.isNewline || $0.asciiValue.map { $0 < 32 } == true }) else { throw StudioArtworkError.invalid }
    }
}

struct StudioArtworkRecord: Codable {
    let version: Int
    let key: StudioArtworkKey
    let image: Data
    let digest: String
    let sourceName: String
    let importedAt: Date
}

enum StudioArtworkError: LocalizedError {
    case invalid, unsupported, unsafe, full
    var errorDescription: String? {
        switch self {
        case .invalid: return "The local cover could not be read. Existing artwork was kept."
        case .unsupported: return "Choose a still image up to 20 MiB and 100 megapixels. Existing artwork was kept."
        case .unsafe: return "The artwork file or version cannot be safely changed. Existing files were kept."
        case .full: return "The local artwork store has reached its 64 MiB limit. Remove a chosen cover before adding another."
        }
    }
}

// Separate local overrides. No Plex requests, token storage or edits to imported files.
final class StudioArtworkStore {
    static let imageLimit = 256 * 1024
    static let recordLimit = 512 * 1024
    static let storeLimit = 64 * 1024 * 1024
    let root: URL
    private let fm = FileManager.default
    private let lock = NSRecursiveLock()
    init(root: URL) { self.root = root.standardizedFileURL.resolvingSymlinksInPath() }
    private func file(_ key: StudioArtworkKey) throws -> URL {
        try key.validate()
        if fm.fileExists(atPath: root.path) {
            let values = try root.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            guard values.isSymbolicLink != true, values.isDirectory == true else { throw StudioArtworkError.unsafe }
        }
        let path = root.appendingPathComponent(key.id + ".json")
        if let attributes = try? fm.attributesOfItem(atPath: path.path) {
            guard attributes[.type] as? FileAttributeType == .typeRegular else { throw StudioArtworkError.unsafe }
        }
        return path
    }
    private func size(_ url: URL) throws -> Int {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, let count = values.fileSize, count >= 0 else { throw StudioArtworkError.unsafe }
        return count
    }
    static func thumbnail(_ data: Data, remote: Bool = false, maxPixelSize: Int = 512,
                          maxBytes: Int = imageLimit) throws -> Data {
        let maxDimension = remote ? 4096 : 30000
        let maxPixels: Int64 = remote ? 12 * 1024 * 1024 : 100_000_000
        guard !data.isEmpty, data.count <= 20 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              !remote || [UTType.jpeg.identifier, UTType.png.identifier].contains(CGImageSourceGetType(source) as String? ?? ""),
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= maxDimension, height <= maxDimension,
              Int64(width) * Int64(height) <= maxPixels,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { throw StudioArtworkError.unsupported }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { throw StudioArtworkError.unsupported }
        // Re-encode pixels without source metadata, filenames, GPS or EXIF fields.
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        guard CGImageDestinationFinalize(destination), output.length <= maxBytes else { throw StudioArtworkError.unsupported }
        return output as Data
    }
    func read(_ key: StudioArtworkKey) throws -> StudioArtworkRecord? {
        lock.lock(); defer { lock.unlock() }
        let path = try file(key)
        guard fm.fileExists(atPath: path.path) else { return nil }
        guard try size(path) <= Self.recordLimit else { throw StudioArtworkError.unsafe }
        let data = try Data(contentsOf: path)
        guard data.count <= Self.recordLimit else { throw StudioArtworkError.unsafe }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let value = try decoder.decode(StudioArtworkRecord.self, from: data)
        guard value.version == 1, value.key == key, !value.image.isEmpty, value.image.count <= Self.imageLimit,
              value.sourceName.count <= 160,
              value.digest == SHA256.hash(data: value.image).map({ String(format: "%02x", $0) }).joined(),
              let source = CGImageSourceCreateWithData(value.image as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...512).contains(width), (1...512).contains(height) else { throw StudioArtworkError.unsafe }
        return value
    }
    func save(_ data: Data, sourceName: String, for key: StudioArtworkKey) throws -> StudioArtworkRecord {
        lock.lock(); defer { lock.unlock() }
        let path = try file(key)
        _ = try read(key) // Unknown or malformed existing records are never overwritten.
        let image = try Self.thumbnail(data)
        let name = String(URL(fileURLWithPath: sourceName).lastPathComponent.filter { !$0.isNewline && $0.asciiValue.map { $0 < 32 } != true }.prefix(160))
        let value = StudioArtworkRecord(version: 1, key: key, image: image,
            digest: SHA256.hash(data: image).map { String(format: "%02x", $0) }.joined(), sourceName: name, importedAt: Date())
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.sortedKeys]
        let encoded = try encoder.encode(value)
        guard encoded.count <= Self.recordLimit else { throw StudioArtworkError.unsupported }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let children = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        guard children.count <= 1024 else { throw StudioArtworkError.full }
        var used = encoded.count
        for child in children where child.lastPathComponent != path.lastPathComponent {
            let bytes = try size(child)
            guard bytes <= Self.storeLimit - used else { throw StudioArtworkError.full }
            used += bytes
        }
        try encoded.write(to: path, options: .atomic)
        return value
    }
    func remove(_ key: StudioArtworkKey) throws {
        lock.lock(); defer { lock.unlock() }
        if try read(key) != nil { try fm.removeItem(at: file(key)) }
    }
}
