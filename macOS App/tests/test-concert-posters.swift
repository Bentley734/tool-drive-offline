import AppKit
import ImageIO
import UniformTypeIdentifiers

@main
struct ConcertPosterChecks {
    static func main() throws {
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent("concert-poster-check-" + UUID().uuidString)
        defer { try? fm.removeItem(at: scratch) }
        let folder = scratch.appendingPathComponent("Import")
        let nested = folder.appendingPathComponent("Dallas")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        let file = nested.appendingPathComponent("2020-01-22 Dallas.png")
        let invalidFile = folder.appendingPathComponent("bad.png")
        try Data("invalid image".utf8).write(to: invalidFile)
        let canvas = CGContext(data: nil, width: 640, height: 1400, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        canvas.setFillColor(CGColor(red: 0.14, green: 0.1, blue: 0.9, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: 640, height: 1400))
        let bytes = NSMutableData()
        let writer = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(writer, canvas.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(writer))
        try (bytes as Data).write(to: file)
        try fm.createSymbolicLink(at: nested.appendingPathComponent("alias.png"), withDestinationURL: file)
        let directory = scratch.appendingPathComponent("ConcertPosters")
        var choose: (([URL]?) -> Void)?
        var result = [String: Any]()
        let service = MacConcertPosters(directory: directory, choose: { _, done in choose = done },
            validTarget: { $0 == 2020012201 && ($1 == nil || $1 == 2580) }, publish: { result = $0 })
        var requestId = 0
        func send(_ action: String, _ options: [String: Any] = [:], picker: (() -> Void)? = nil) -> [String: Any] {
            var value = options
            requestId += 1
            value["action"] = action
            value["requestId"] = requestId
            service.handle(value)
            picker?()
            let deadline = Date().addingTimeInterval(10)
            while result["requestId"] as? Int != requestId && Date() < deadline {
                RunLoop.current.run(until: .init(timeIntervalSinceNow: 0.005))
            }
            precondition(result["requestId"] as? Int == requestId, "No response to \(action)")
            return result
        }
        func data(_ response: [String: Any]) -> Data? {
            guard let url = response["dataURL"] as? String, url.hasPrefix("data:image/jpeg;base64,") else { return nil }
            return Data(base64Encoded: String(url.dropFirst("data:image/jpeg;base64,".count)))
        }
        precondition(send("pick", picker: { choose?(nil) })["event"] as? String == "cancelled")
        let pick = send("pick", ["folder": true], picker: { choose?([folder]) })
        let items = pick["items"] as! [[String: String]]
        precondition(items.count == 2 && pick["skipped"] as? Int == 1)
        let valid = items.first { $0["filename"] == file.lastPathComponent }!["token"]!
        let invalid = items.first { $0["filename"] == invalidFile.lastPathComponent }!["token"]!
        let preview = data(send("preview", ["token": valid]))!
        let image = CGImageSourceCreateWithData(preview as CFData, nil)!
        let metadata = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as! [CFString: Any]
        precondition(metadata[kCGImagePropertyPixelHeight] as? Int == 960)
        precondition((metadata[kCGImagePropertyPixelWidth] as! Int) < 960)
        let id = 2020012201
        precondition(send("assign", ["showId": id + 1, "token": valid])["event"] as? String == "error")
        precondition(send("assign", ["showId": id, "token": valid, "sourceId": 2580])["sourceId"] as? Int == 2580)
        precondition(send("assign", ["showId": id, "token": invalid])["event"] as? String == "error")
        precondition(send("assign", ["showId": id, "token": valid])["sourceId"] as? Int == 2580)
        let wall = send("list")["items"] as! [[String: Any]]
        precondition(wall.count == 1 && wall[0]["showId"] as? Int == id && wall[0]["filename"] as? String == file.lastPathComponent)
        precondition(wall[0]["dataURL"] == nil)
        precondition(data(send("image", ["showId": id])) == preview)
        precondition(send("prefer", ["showId": id, "sourceId": 888])["event"] as? String == "error")
        precondition(send("prefer", ["showId": id, "sourceId": 0])["event"] as? String == "saved")
        precondition(send("prefer", ["showId": id, "sourceId": NSNull()])["sourceId"] == nil)
        precondition(send("prefer", ["showId": id, "sourceId": 2580])["sourceId"] as? Int == 2580)
        let restored = ConcertPosterStore(directory: directory)
        let restoredItems = try restored.list()
        precondition(restoredItems.first?.sourceId == 2580)
        let restoredImage = try restored.image(id)
        precondition(restoredImage == preview)
        service.handle(["action": "finish"])
        precondition(send("preview", ["token": valid])["event"] as? String == "error")
        precondition(send("remove", ["showId": id])["event"] as? String == "removed")
        precondition((send("list")["items"] as! [[String: Any]]).isEmpty)
        precondition(send("image", ["showId": id])["event"] as? String == "error")
        let original = try Data(contentsOf: file)
        precondition(original == bytes as Data)
        print("Mac concert poster picker, review, assignment, preference and persistence checks passed")
    }
}
