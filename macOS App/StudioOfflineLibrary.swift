import Foundation
import Combine

// UI adapter shared by Mac and iPhone/iPad. File and network work stays off the main queue.
final class StudioOfflineLibrary: ObservableObject {
    @Published private(set) var entries = [StudioOfflineEntry]()
    @Published private(set) var unavailableIDs = Set<String>()
    static let budgetChoices = [0, 1, 2, 5, 10, 20, 50, 100]
    private static let budgetKey = "iTool.studio.storageBudgetGiB"
    @Published private(set) var budgetGiB: Int
    @Published private(set) var storedBytes: Int64?
    private let defaults: UserDefaults
    func setBudgetGiB(_ value: Int) {
        guard !busy, Self.budgetChoices.contains(value) else { return }
        budgetGiB = value; defaults.set(value, forKey: Self.budgetKey)
        message = "Studio storage budget updated. Existing albums were kept."; onChange?()
    }
    @Published private(set) var busy = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var message = ""
    @Published private(set) var activity = ""
    private(set) var downloading = false
    var canCancel: Bool { transfer != nil }
    var onChange: (() -> Void)?
    private let store: StudioOfflineStore
    private let makeTransfer: () -> StudioOfflineTransfer
    private let queue = DispatchQueue(label: "net.bentley734.tooldriveoffline.studio-offline", qos: .utility)
    private var transfer: StudioOfflineTransfer?
    private var operation = UUID()

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("StudioAlbums", isDirectory: true), defaults: UserDefaults = .standard, makeTransfer: @escaping () -> StudioOfflineTransfer = { StudioOfflineTransfer() }) {
        self.defaults = defaults
        let savedBudget = defaults.integer(forKey: Self.budgetKey)
        budgetGiB = Self.budgetChoices.contains(savedBudget) ? savedBudget : 0
        self.makeTransfer = makeTransfer
        store = StudioOfflineStore(root: directory)
        refresh()
    }
    private func apply(_ snapshot: StudioOfflineSnapshot) {
        entries = snapshot.entries; unavailableIDs = snapshot.unavailableIDs; storedBytes = snapshot.storedBytes
        if snapshot.invalidFolders > 0 { message = "Some saved album metadata could not be read. No files were removed." }
    }
    func refresh() {
        guard !busy else { return }
        let id = operation, store = self.store
        queue.async { [weak self] in
            let result = Result { try store.scan() }
            DispatchQueue.main.async {
                guard let self = self, self.operation == id else { return }
                switch result {
                case .success(let snapshot): self.apply(snapshot)
                case .failure: self.message = "The saved album folder could not be read. No existing files were changed."
                }
                self.onChange?()
            }
        }
    }
    func download(_ request: StudioOfflineRequest) {
        guard !busy else { message = "Finish or cancel the current album operation first."; onChange?(); return }
        let id = UUID(), transfer = makeTransfer(), store = self.store
        let budget: Int64? = budgetGiB == 0 ? nil : Int64(budgetGiB) * 1024 * 1024 * 1024
        operation = id; self.transfer = transfer; downloading = true; busy = true; progress = 0; activity = "Saving " + request.originalTitle
        message = "Keep iTool open until the album is saved."; onChange?()
        queue.async { [weak self] in
            var last = Date.distantPast
            let result = Result {
                try store.save(request, transfer: transfer, maximumStoredBytes: budget) { done, count, bytes, expected in
                    guard Date().timeIntervalSince(last) > 0.15 || bytes == 0 else { return }
                    last = Date()
                    let value = (Double(done) + (expected > 0 ? min(1, Double(bytes) / Double(expected)) : 0)) / Double(max(1, count))
                    DispatchQueue.main.async {
                        guard let self = self, self.operation == id, self.busy else { return }
                        self.progress = value; self.activity = "Saving " + request.originalTitle + " · track \(done + 1) of \(count)"; self.onChange?()
                    }
                }
            }
            let snapshot = try? store.scan()
            DispatchQueue.main.async {
                guard let self = self, self.operation == id else { return }
                self.busy = false; self.transfer = nil; self.downloading = false; self.activity = ""
                switch result {
                case .success: self.progress = 1; self.message = "Album saved for offline listening."
                case .failure(let error): self.message = (error as? StudioOfflineError)?.message ?? "The album could not be saved. Existing saved albums were kept."
                }
                if let snapshot = snapshot { self.apply(snapshot) }
                self.onChange?()
            }
        }
    }
    func cancelVerification() { if canCancel && !downloading { cancel() } }
    func cancelDownload() { if downloading { cancel() } }
    func cancel() { transfer?.cancel(); message = "Cancelling album operation…"; onChange?() }
    func remove(_ id: String, willRemove: (URL) -> Void) {
        guard !busy, entries.contains(where: { $0.id == id }) else { return }
        do {
            let directory = try store.directory(id: id)
            let id = UUID(), store = self.store
            operation = id; busy = true; activity = "Removing saved album"; onChange?()
            willRemove(directory)
            queue.async { [weak self] in
                let result = Result { try store.remove(id: directory.lastPathComponent); return try store.scan() }
                DispatchQueue.main.async {
                    guard let self = self, self.operation == id else { return }
                    self.busy = false; self.activity = ""
                    switch result {
                    case .success(let snapshot): self.message = "Saved album removed from this device."; self.apply(snapshot)
                    case .failure: self.message = "The saved album could not be removed. No other library items were changed."
                    }
                    self.onChange?()
                }
            }
        } catch { message = "Invalid saved album identity."; onChange?() }
    }
    func play(_ id: String, completion: @escaping (Result<(StudioOfflineEntry, [LiveTrack]), Error>) -> Void) {
        guard !busy else { message = "Finish or cancel the current album operation first."; onChange?(); return }
        let operationID = UUID(), transfer = makeTransfer(), store = self.store
        operation = operationID; self.transfer = transfer; busy = true; progress = 0; activity = "Checking saved audio"
        message = "Validating the complete offline album…"; onChange?()
        queue.async { [weak self] in
            let result = Result { () throws -> (StudioOfflineEntry, [LiveTrack]) in
                let (entry, files) = try store.playbackFiles(id: id, transfer: transfer)
                let tracks = zip(entry.tracks, files).enumerated().map { index, pair in
                    LiveTrack(number: index + 1, title: pair.0.title, duration: pair.0.duration, url: pair.1)
                }
                return (entry, tracks)
            }
            DispatchQueue.main.async {
                guard let self = self, self.operation == operationID else { return }
                let final = result.flatMap { value in Result { try transfer.check(); return value } }
                self.busy = false; self.transfer = nil; self.downloading = false; self.activity = ""
                switch final {
                case .success: self.message = "Playing saved album. No Plex connection is needed."
                case .failure(let error): self.message = (error as? StudioOfflineError)?.message ?? "The saved album could not be opened. No files were changed."
                }
                self.onChange?(); completion(final)
            }
        }
    }
}
