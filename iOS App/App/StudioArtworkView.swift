import SwiftUI
import UniformTypeIdentifiers

final class StudioArtworkLibrary: ObservableObject {
    @Published private(set) var records = [StudioArtworkKey: StudioArtworkRecord]()
    @Published private(set) var busy = false
    @Published private(set) var message = ""
    private let store = StudioArtworkStore(root: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("StudioArtwork", isDirectory: true))
    private let worker = DispatchQueue(label: "net.bentley734.tooldriveoffline.studio-artwork", qos: .utility)
    private var loaded = Set<StudioArtworkKey>()
    private weak var playbackPlayer: AudioPlayer?
    private var playbackKey: StudioArtworkKey?
    private var playbackIdentity: UUID?
    func load(_ key: StudioArtworkKey) {
        guard loaded.insert(key).inserted else { return }
        let store = self.store
        worker.async {
            let result = Result { try store.read(key) }
            DispatchQueue.main.async {
                switch result {
                case .success(let record): self.records[key] = record
                case .failure: self.message = "Some local artwork could not be read. Existing files were kept."
                }
            }
        }
    }
    func importImage(_ url: URL, key: StudioArtworkKey) {
        change(key) { store in
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let properties = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard url.isFileURL, properties.isRegularFile == true, let size = properties.fileSize, size > 0, size <= 20 * 1024 * 1024 else { throw StudioArtworkError.unsupported }
            return try store.save(Data(contentsOf: url), sourceName: url.lastPathComponent, for: key)
        }
    }
    @MainActor func attach(_ key: StudioArtworkKey, to player: AudioPlayer) {
        let identity = player.artworkIdentity, store = self.store
        playbackPlayer = player; playbackKey = key; playbackIdentity = identity
        worker.async {
            let data = (try? store.read(key))?.image
            DispatchQueue.main.async { player.setArtwork(data, for: identity) }
        }
    }
    func remove(_ key: StudioArtworkKey) { change(key) { store in try store.remove(key); return nil } }
    private func change(_ key: StudioArtworkKey, work: @escaping (StudioArtworkStore) throws -> StudioArtworkRecord?) {
        guard !busy else { return }
        busy = true; message = "Updating local cover…"
        let store = self.store
        worker.async {
            let result = Result { try work(store) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let record):
                    self.records[key] = record
                    if self.playbackKey == key, let identity = self.playbackIdentity { self.playbackPlayer?.setArtwork(record?.image, for: identity) }
                    self.message = record == nil ? "Local cover removed." : "Local cover saved. Original image and Plex artwork were kept."
                case .failure(let error): self.message = (error as? StudioArtworkError)?.localizedDescription ?? "The cover could not be changed. Existing files were kept."
                }
            }
        }
    }
}

struct StudioArtworkView: View {
    @EnvironmentObject private var artwork: StudioArtworkLibrary
    let key: StudioArtworkKey
    @State private var importing = false
    @State private var importingKey: StudioArtworkKey?
    @State private var removing = false
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let data = artwork.records[key]?.image, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFit()
                } else { Image(systemName: "opticaldisc").resizable().scaledToFit().padding(12).foregroundStyle(.secondary) }
            }.frame(width: 72, height: 72).accessibilityLabel("Local cover for " + key.title)
            VStack(alignment: .leading, spacing: 6) {
                Button(artwork.records[key] == nil ? "Choose local cover" : "Replace local cover") { importingKey = key; importing = true }
                    .disabled(artwork.busy)
                if let record = artwork.records[key] {
                    Text("Local image · " + record.sourceName).font(.caption).foregroundStyle(.secondary)
                    Button("Remove local cover", role: .destructive) { removing = true }.disabled(artwork.busy)
                }
                Text("Shared by this release’s editions in this server and library.").font(.caption).foregroundStyle(.secondary)
            }
        }.buttonStyle(.borderless)
        .task(id: key) { artwork.load(key) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image]) { result in
            if let target = importingKey, case .success(let url) = result { artwork.importImage(url, key: target) }
            importingKey = nil
        }
        .confirmationDialog("Remove the local cover for " + key.title + "?", isPresented: $removing) {
            Button("Remove local cover", role: .destructive) { artwork.remove(key) }
            Button("Keep cover", role: .cancel) {}
        } message: { Text("Only this local artwork choice is removed. Images, saved audio and Plex metadata are unchanged.") }
    }
}
