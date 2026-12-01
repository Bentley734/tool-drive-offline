import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@main
struct ArtworkChecks {
    static func main() throws {
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent("iTool-artwork-test-" + UUID().uuidString)
        defer { try? fm.removeItem(at: scratch) }
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        var count = 0
        func check(_ value: Bool, _ text: String) { precondition(value, text); count += 1 }
        func rejects(_ text: String, _ work: () throws -> Void) { do { try work(); preconditionFailure(text) } catch { count += 1 } }
        let context = CGContext(data: nil, width: 1200, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1200, height: 600))
        let image = context.makeImage()!, source = NSMutableData()
        let encoder = CGImageDestinationCreateWithData(source, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(encoder, image, [kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "private-original-metadata"]] as CFDictionary)
        precondition(CGImageDestinationFinalize(encoder))
        let original = source as Data
        let external = scratch.appendingPathComponent("original.png")
        try original.write(to: external)
        let root = scratch.appendingPathComponent("StudioArtwork")
        let store = StudioArtworkStore(root: root)
        let key = StudioArtworkKey(server: "server-one", library: "7", title: "Ænima")
        check(try store.read(key) == nil, "Missing cover uses placeholder without creating data")
        check(key.id.count == 64 && key.id != StudioArtworkKey(server: "server-two", library: "7", title: "Ænima").id, "Server-scoped identity")
        check(key.id != StudioArtworkKey(server: "server-one", library: "8", title: "Ænima").id, "Library-scoped identity")
        check(StudioArtworkKey(server: "server-one", library: "7", title: "Opiate").id != StudioArtworkKey(server: "server-one", library: "7", title: "Opiate²").id, "Opiate² remains separate")
        rejects("Unsafe server refused") { _ = try store.read(StudioArtworkKey(server: "../outside", library: "7", title: "Salival")) }
        let saved = try store.save(original, sourceName: "/private/original.png", for: key)
        check(saved.sourceName == "original.png" && saved.key == key, "Only basename provenance and original scope stored")
        check(saved.image.count <= StudioArtworkStore.imageLimit && saved.image != original, "Bounded normalized copy")
        let decoded = CGImageSourceCreateWithData(saved.image as CFData, nil)!
        let props = CGImageSourceCopyPropertiesAtIndex(decoded, 0, nil) as! [CFString: Any]
        check(props[kCGImagePropertyPixelWidth] as? Int == 512 && props[kCGImagePropertyPixelHeight] as? Int == 256, "Thumbnail preserves aspect ratio")
        check(CGImageSourceGetType(decoded) as String? == UTType.jpeg.identifier, "Normalized JPEG")
        check(!String(describing: props).contains("private-original-metadata"), "Original image metadata stripped")
        check(try Data(contentsOf: external) == original, "Imported original untouched")
        let reopened = StudioArtworkStore(root: root)
        check(try reopened.read(key)?.image == saved.image, "Cover survives relaunch without network")
        rejects("Unsupported image refused") { _ = try store.save(Data("not an image".utf8), sourceName: "bad", for: key) }
        rejects("Oversize input refused") { _ = try store.save(Data(repeating: 0, count: 20 * 1024 * 1024 + 1), sourceName: "bad", for: key) }
        check(try store.read(key)?.image == saved.image, "Failed replacement keeps chosen cover")
        let file = root.appendingPathComponent(key.id + ".json"), record = try Data(contentsOf: file)
        var future = try JSONSerialization.jsonObject(with: record) as! [String: Any]
        future["version"] = 99
        let futureData = try JSONSerialization.data(withJSONObject: future)
        try futureData.write(to: file)
        rejects("Future record not read") { _ = try store.read(key) }
        rejects("Future record not overwritten") { _ = try store.save(original, sourceName: "new.png", for: key) }
        rejects("Future record not removed") { try store.remove(key) }
        check(try Data(contentsOf: file) == futureData, "Future bytes retained")
        try record.write(to: file)
        var tampered = try JSONSerialization.jsonObject(with: record) as! [String: Any]
        tampered["digest"] = String(repeating: "0", count: 64)
        try JSONSerialization.data(withJSONObject: tampered).write(to: file)
        rejects("Changed bytes rejected by digest") { _ = try store.read(key) }
        try fm.removeItem(at: file)
        try fm.createSymbolicLink(at: file, withDestinationURL: external)
        rejects("Linked record cannot authorize replacement") { _ = try store.save(original, sourceName: "bad.png", for: key) }
        rejects("Linked record cannot authorize removal") { try store.remove(key) }
        try fm.removeItem(at: file)
        try fm.createSymbolicLink(at: file, withDestinationURL: scratch.appendingPathComponent("missing"))
        rejects("Dangling linked record preserved") { _ = try store.save(original, sourceName: "bad.png", for: key) }
        try fm.removeItem(at: file)
        try record.write(to: file)
        let unknown = root.appendingPathComponent("future-unknown.bin")
        try Data("keep me".utf8).write(to: unknown)
        try store.remove(key)
        check(try store.read(key) == nil && String(contentsOf: unknown, encoding: .utf8) == "keep me", "Explicit removal touches only validated selected override")
        let salival = StudioArtworkKey(server: "server-one", library: "7", title: "Salival")
        _ = try store.save(original, sourceName: "Salival.png", for: salival)
        check(try store.read(salival)?.key.title == "Salival", "Salival canonical cover supported")
        let oversized = root.appendingPathComponent("unrecognized-large.bin")
        fm.createFile(atPath: oversized.path, contents: nil)
        let handle = try FileHandle(forWritingTo: oversized)
        try handle.truncate(atOffset: UInt64(StudioArtworkStore.storeLimit)); try handle.close()
        rejects("Global artwork cap counts unknown files without deleting them") { _ = try store.save(original, sourceName: "cover.png", for: key) }
        check(fm.fileExists(atPath: oversized.path), "Unknown data preserved at cap")
        print("Studio artwork: \(count) checks passed")
    }
}
