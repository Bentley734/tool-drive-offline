import AppKit
import ImageIO
import UniformTypeIdentifiers

@main
struct MacArtworkChecks {
    static func main() throws {
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent("iTool-mac-artwork-" + UUID().uuidString)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }
        var checks = 0
        func check(_ value: Bool, _ text: String) { precondition(value, text); checks += 1 }
        func wait(_ ready: () -> Bool) {
            let deadline = Date().addingTimeInterval(8)
            while !ready() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            check(ready(), "Asynchronous artwork operation finished")
        }
        let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.3, green: 0.5, blue: 0.8, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        let bytes = NSMutableData(), encoder = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(encoder, context.makeImage()!, nil); precondition(CGImageDestinationFinalize(encoder))
        let original = scratch.appendingPathComponent("Cover <original>.png")
        try (bytes as Data).write(to: original)
        var chooseCalls = 0, choose: ((URL?) -> Void)?, confirm: ((Bool) -> Void)?
        let library = MacStudioArtwork(directory: scratch.appendingPathComponent("StudioArtwork"), choose: { chooseCalls += 1; choose = $0 }, confirm: { _, callback in confirm = callback })
        var state = [String: Any]()
        library.publish = { state = $0 }
        var mutations = [Data?]()
        library.onCoverChange = { _, data in mutations.append(data) }
        func covers() -> [String: [String: String]] { state["covers"] as? [String: [String: String]] ?? [:] }
        func refs() -> [String: String] { state["references"] as? [String: String] ?? [:] }
        let targets = [DesktopArtworkTarget(reference: "online:Ænima", server: "server-one", library: "7", title: "Ænima"), DesktopArtworkTarget(reference: "offline:fixture", server: "server-one", library: "7", title: "Ænima")]
        library.sync(targets)
        let id = refs()["online:Ænima"]!
        check(id == refs()["offline:fixture"], "Connected and offline references share canonical artwork")
        library.handle(["action":"studioArtworkChoose", "scopeId":"not-current"])
        check(chooseCalls == 0, "Unknown scope cannot open file picker")
        library.handle(["action":"studioArtworkChoose", "scopeId":id]); choose?(nil)
        check(covers().isEmpty && state["busy"] as? Bool == false, "Canceled picker preserves placeholder")
        library.handle(["action":"studioArtworkChoose", "scopeId":id]); choose?(original)
        wait { covers()[id] != nil && state["busy"] as? Bool == false }
        check(covers()[id]?["image"]?.hasPrefix("data:image/jpeg;base64,") == true, "Only normalized inline JPEG reaches page")
        check(covers()[id]?["sourceName"] == "Cover <original>.png", "Filename provenance retained")
        let serialized = String(data: try JSONSerialization.data(withJSONObject: state), encoding: .utf8)!
        check(!serialized.contains(scratch.path) && !serialized.contains("plex.direct"), "No local paths or remote URLs in page state")
        check(mutations.count == 1 && mutations[0] != nil, "Successful cover change notifies active playback")
        var playbackLoaded = false, playbackImage: Data?
        library.playbackCover(targets[0]) { playbackImage = $0; playbackLoaded = true }
        wait { playbackLoaded }
        check(playbackImage != nil, "Playback reads a verified stored image on worker")
        let selected = covers()[id]!["image"]!
        let invalid = scratch.appendingPathComponent("bad.png"); try Data("not an image".utf8).write(to: invalid)
        library.handle(["action":"studioArtworkChoose", "scopeId":id]); choose?(invalid)
        wait { state["busy"] as? Bool == false }
        check(covers()[id]?["image"] == selected, "Invalid replacement keeps previous cover")
        library.handle(["action":"studioArtworkRemove", "scopeId":id]); confirm?(false)
        check(covers()[id]?["image"] == selected, "Declined removal keeps cover")
        library.handle(["action":"studioArtworkChoose", "scopeId":id])
        library.sync([DesktopArtworkTarget(reference: "online:Ænima", server: "server-two", library: "8", title: "Ænima")])
        let otherID = refs()["online:Ænima"]!
        check(otherID != id, "Artwork scopes change across libraries/servers")
        choose?(original)
        wait { state["busy"] as? Bool == false }
        check(covers()[otherID] == nil && covers()[id] == nil, "Late import cannot expose old cover in new selection")
        let before = chooseCalls
        library.handle(["action":"studioArtworkChoose", "scopeId":id])
        check(chooseCalls == before, "Stale scope requests are rejected")
        library.sync(targets)
        wait { covers()[id] != nil }
        library.handle(["action":"studioArtworkRemove", "scopeId":id]); confirm?(true)
        wait { state["busy"] as? Bool == false && covers()[id] == nil }
        check(try Data(contentsOf: original) == bytes as Data, "Confirmed removal preserves imported original")
        check(mutations.last! == nil, "Confirmed cover removal notifies active playback")
        check(refs().count == 2, "Removal keeps reference mappings and album choices")
        print("Mac studio artwork: \(checks) checks passed")
    }
}
