import AppKit
import UniformTypeIdentifiers

// Native file selection and worker-backed local covers. The page receives only
// validated JPEG data and opaque scope IDs, never a local path or Plex credential.
final class MacStudioArtwork {
    typealias Choose = (@escaping (URL?) -> Void) -> Void
    typealias Confirm = (String, @escaping (Bool) -> Void) -> Void
    var onCoverChange: ((StudioArtworkKey, Data?) -> Void)?
    var publish: (([String: Any]) -> Void)?
    private let store: StudioArtworkStore
    private let choose: Choose
    private let confirm: Confirm
    private let worker = DispatchQueue(label: "net.bentley734.tooldriveoffline.mac-studio-artwork", qos: .utility)
    private var references = [String: StudioArtworkKey]()
    private var records = [String: StudioArtworkRecord]()
    private var signature = ""
    private var generation = 0
    private var busy = false
    private var message = ""

    init(directory: URL, choose: @escaping Choose, confirm: @escaping Confirm) {
        store = StudioArtworkStore(root: directory); self.choose = choose; self.confirm = confirm
    }
    func sync(_ targets: [DesktopArtworkTarget]) {
        let pairs = targets.map { ($0.reference, StudioArtworkKey(server: $0.server, library: $0.library, title: $0.title)) }
        let next = pairs.sorted { $0.0 < $1.0 }.map { $0.0 + ":" + $0.1.id }.joined(separator: "|")
        guard signature != next else { return }
        signature = next; references = Dictionary(pairs, uniquingKeysWith: { first, _ in first }); generation += 1
        let id = generation, keys = Set(pairs.map { $0.1 }), store = self.store
        records = [:]; state()
        worker.async {
            var loaded = [String: StudioArtworkRecord](), failed = false
            for key in keys {
                do { if let record = try store.read(key) { loaded[key.id] = record } }
                catch { failed = true }
            }
            DispatchQueue.main.async {
                guard self.generation == id else { return }
                self.records = loaded
                if failed { self.message = "Some local covers could not be read. Existing files were kept." }
                self.state()
            }
        }
    }
    func playbackCover(_ target: DesktopArtworkTarget, completion: @escaping (Data?) -> Void) {
        let key = StudioArtworkKey(server: target.server, library: target.library, title: target.title), store = self.store
        worker.async {
            let image = (try? store.read(key))?.image
            DispatchQueue.main.async { completion(image) }
        }
    }
    private func state() {
        let active = Set(references.values.map(\.id))
        publish?(["busy": busy, "message": message,
            "references": references.mapValues(\.id),
            "covers": records.filter { active.contains($0.key) }.mapValues { record in
                ["image": "data:image/jpeg;base64," + record.image.base64EncodedString(), "sourceName": record.sourceName]
            }])
    }
    func handle(_ request: [String: Any]) {
        guard !busy, let id = request["scopeId"] as? String,
              let key = references.values.first(where: { $0.id == id }),
              let action = request["action"] as? String else { return }
        if action == "studioArtworkChoose" {
            busy = true; message = "Choose a local cover image."; state()
            choose { [weak self] url in
                guard let self = self else { return }
                guard let url = url else { self.busy = false; self.message = "Cover choice canceled. Existing artwork was kept."; self.state(); return }
                self.change(key) { store in
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let properties = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                    guard url.isFileURL, properties.isRegularFile == true, let size = properties.fileSize, size > 0, size <= 20 * 1024 * 1024 else { throw StudioArtworkError.unsupported }
                    return try store.save(Data(contentsOf: url), sourceName: url.lastPathComponent, for: key)
                }
            }
        } else if action == "studioArtworkRemove" {
            busy = true; state()
            confirm(key.title) { [weak self] approved in
                guard let self = self else { return }
                guard approved else { self.busy = false; self.message = "Local cover kept."; self.state(); return }
                self.change(key) { store in try store.remove(key); return nil }
            }
        }
    }
    private func change(_ key: StudioArtworkKey, work: @escaping (StudioArtworkStore) throws -> StudioArtworkRecord?) {
        let store = self.store
        worker.async {
            let result = Result { try work(store) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let record): self.records[key.id] = record; self.onCoverChange?(key, record?.image); self.message = record == nil ? "Local cover removed." : "Local cover saved. Original image and Plex metadata were kept."
                case .failure(let error): self.message = (error as? StudioArtworkError)?.localizedDescription ?? "The cover could not be changed. Existing files were kept."
                }
                self.state()
            }
        }
    }
}
