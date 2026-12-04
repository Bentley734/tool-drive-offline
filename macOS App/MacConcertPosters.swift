import AppKit
import UniformTypeIdentifiers

final class MacConcertPosters {
    typealias Pick = (_ folder: Bool, _ completion: @escaping ([URL]?) -> Void) -> Void
    typealias Publish = ([String: Any]) -> Void

    private let store: ConcertPosterStore
    private let queue = DispatchQueue(label: "net.bentley734.iTool.concert-posters", qos: .userInitiated)
    private let choose: Pick
    private let validTarget: (Int, Int?) -> Bool
    private let publish: Publish
    private var pickerOpen = false
    // The map and security scopes belong to the serial queue. Only opaque tokens leave it.
    private var files = [String: URL]()
    private var scopes = [URL]()

    init(directory: URL, choose: @escaping Pick, validTarget: @escaping (Int, Int?) -> Bool, publish: @escaping Publish) {
        self.store = ConcertPosterStore(directory: directory)
        self.choose = choose
        self.validTarget = validTarget
        self.publish = publish
    }

    static func pick(in window: NSWindow, folder: Bool, completion: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = !folder
        panel.canChooseDirectories = folder
        panel.allowsMultipleSelection = !folder
        if !folder { panel.allowedContentTypes = [.jpeg, .png] }
        panel.prompt = folder ? "Choose poster folder" : "Choose posters"
        panel.beginSheetModal(for: window) { response in
            completion(response == .OK ? panel.urls : nil)
        }
    }

    private func finish() {
        files.removeAll()
        for url in scopes { url.stopAccessingSecurityScopedResource() }
        scopes.removeAll()
    }

    private func collect(_ urls: [URL], folder: Bool) throws -> [String: Any] {
        finish()
        var items = [[String: String]]()
        var skipped = 0
        var visited = 0
        var truncated = false
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey]
        func add(_ url: URL) {
            guard ["jpg", "jpeg", "png"].contains(url.pathExtension.lowercased()) else { return }
            guard items.count < 2000, let info = try? url.resourceValues(forKeys: Set(keys)),
                  info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize,
                  (1...20 * 1024 * 1024).contains(size) else { skipped += 1; return }
            let token = UUID().uuidString
            files[token] = url
            items.append(["token": token, "filename": url.lastPathComponent])
        }
        for url in urls {
            if url.startAccessingSecurityScopedResource() { scopes.append(url) }
            if folder {
                guard let children = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys,
                          options: [.skipsHiddenFiles, .skipsPackageDescendants],
                          errorHandler: { _, _ in skipped += 1; return true }) else { throw ConcertPosterError.selection }
                for case let child as URL in children {
                    visited += 1
                    if visited > 100_000 { truncated = true; skipped += 1; break }
                    add(child)
                }
                if truncated { break }
            } else { add(url) }
        }
        items.sort { ($0["filename"] ?? "").localizedStandardCompare($1["filename"] ?? "") == .orderedAscending }
        return ["event": "picked", "items": items, "skipped": skipped, "truncated": truncated]
    }

    func handle(_ request: [String: Any]) {
        guard let action = request["action"] as? String else { return }
        let requestId = request["requestId"]
        func emit(_ message: [String: Any]) {
            var response = message
            response["requestId"] = requestId
            publish(response)
        }
        func fail(_ error: Error) {
            emit(["event": "error", "message": (error as? ConcertPosterError)?.localizedDescription ?? ConcertPosterError.store.localizedDescription])
        }
        func run(_ operation: @escaping () throws -> [String: Any]) {
            queue.async {
                let result = Result { try operation() }
                DispatchQueue.main.async {
                    switch result {
                    case .success(let message): emit(message)
                    case .failure(let error): fail(error)
                    }
                }
            }
        }

        switch action {
        case "pick":
            guard !pickerOpen else { fail(ConcertPosterError.selection); return }
            pickerOpen = true
            let folder = request["folder"] as? Bool == true
            choose(folder) { [weak self] selection in
                guard let self = self else { return }
                self.pickerOpen = false
                guard let urls = selection else { emit(["event": "cancelled"]); return }
                run { try self.collect(urls, folder: folder) }
            }
        case "finish":
            queue.async { self.finish() }
        case "list":
            run { ["event": "list", "items": try self.store.list().map(\.fields)] }
        case "preview":
            run {
                guard let token = request["token"] as? String, let file = self.files[token] else { throw ConcertPosterError.selection }
                let image = try ConcertPosterStore.thumbnail(at: file)
                return ["event": "image", "token": token, "dataURL": "data:image/jpeg;base64," + image.base64EncodedString()]
            }
        case "image", "assign", "prefer", "remove":
            guard let showId = request["showId"] as? Int, showId > 0 else { fail(ConcertPosterError.catalog); return }
            var sourceId: Int?
            if let requested = request["sourceId"], !(requested is NSNull) {
                guard let id = requested as? Int, id >= 0 else { fail(ConcertPosterError.catalog); return }
                if id > 0 { sourceId = id }
            }
            if action == "assign" || action == "prefer" {
                guard validTarget(showId, sourceId) else { fail(ConcertPosterError.catalog); return }
            }
            run {
                switch action {
                case "image":
                    let image = try self.store.image(showId)
                    return ["event": "image", "showId": showId, "dataURL": "data:image/jpeg;base64," + image.base64EncodedString()]
                case "remove":
                    try self.store.remove(showId)
                    return ["event": "removed", "showId": showId]
                default:
                    let saved: ConcertPosterItem
                    if action == "assign" {
                        guard let token = request["token"] as? String, let file = self.files[token] else { throw ConcertPosterError.selection }
                        saved = try self.store.save(showId, filename: file.lastPathComponent, sourceId: sourceId,
                            image: ConcertPosterStore.thumbnail(at: file))
                    } else {
                        saved = try self.store.prefer(showId, sourceId: sourceId)
                    }
                    var result = saved.fields
                    result["event"] = "saved"
                    return result
                }
            }
        default:
            fail(ConcertPosterError.selection)
        }
    }
}
