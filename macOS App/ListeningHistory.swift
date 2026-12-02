import CoreFoundation
import Darwin
import Foundation

struct ListeningHistoryEntry: Codable, Equatable {
    let id: String
    let kind: Kind
    let title: String
    let context: String
    let playedAt: Int
    let seconds: Int

    enum Kind: String, Codable { case live, studio }

    fileprivate static let maximumTimestamp = 253_402_300_799_999
    fileprivate static let maximumSeconds = 86_400
    private static let identity = try! NSRegularExpression(pattern: #"\A[A-Za-z0-9_-]{1,100}\z"#)
    private static let privateText = try! NSRegularExpression(
        pattern: #"(?i)://|\b(?:file:|www\.|x[-_ ]plex[-_ ]token\b|bearer\s+\S|(?:\w*token|api[-_ ]?key|authorization|password)\s*[:=])|\\|(?:^|[\s(])(?:~|\.{1,2})?/\S|\b[^\s/]+/[^\s/]+\.(?:flac|wav|m4a|mp3|aif|aiff|ogg|opus|shn|zip)\b"#
    )

    private init(id: String, kind: Kind, title: String, context: String, playedAt: Int, seconds: Int) {
        self.id = id; self.kind = kind; self.title = title; self.context = context
        self.playedAt = playedAt; self.seconds = seconds
    }

    init?(_ value: [String: Any]) {
        guard let id = value["id"] as? String,
              let rawKind = value["kind"] as? String, let kind = Kind(rawValue: rawKind),
              let title = value["title"] as? String, let context = value["context"] as? String,
              let playedAt = Self.integer(value["playedAt"], within: 1...Self.maximumTimestamp),
              let seconds = Self.integer(value["seconds"], within: 1...Self.maximumSeconds) else { return nil }
        self.init(id: id, kind: kind, title: title, context: context, playedAt: playedAt, seconds: seconds)
        guard valid else { return nil }
    }

    fileprivate var valid: Bool {
        id.utf8.count <= 100 && Self.identity.firstMatch(in: id, range: NSRange(id.startIndex..., in: id)) != nil &&
        (1...Self.maximumTimestamp).contains(playedAt) && (1...Self.maximumSeconds).contains(seconds) &&
        Self.validText(title, maximum: 200, allowEmpty: false) && Self.validText(context, maximum: 240, allowEmpty: true)
    }

    private static func validText(_ source: String, maximum: Int, allowEmpty: Bool) -> Bool {
        guard source.utf16.count <= maximum,
              allowEmpty || !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              source.rangeOfCharacter(from: .controlCharacters) == nil else { return false }
        return privateText.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)) == nil
    }

    private static func integer(_ value: Any?, within range: ClosedRange<Int>) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let integer = Int(exactly: number.doubleValue), range.contains(integer) else { return nil }
        return integer
    }

    fileprivate func extendingTime(to seconds: Int) -> Self {
        Self(id: id, kind: kind, title: title, context: context, playedAt: playedAt, seconds: seconds)
    }

    var summary: [String: Any] {
        ["id": id, "kind": kind.rawValue, "title": title, "context": context,
         "playedAt": playedAt, "seconds": seconds]
    }
}

struct ListeningHistoryState: Codable {
    var version = 1
    var enabled = false
    var epoch = UUID().uuidString
    var entries = [ListeningHistoryEntry]()

    var summary: [String: Any] {
        ["enabled": enabled, "epoch": epoch, "entries": entries.map(\.summary)]
    }
}

// The nil file location is used only by the app's isolated self-test.
final class ListeningHistoryStore {
    static let maximumEntries = 2_000
    private static let maximumFileSize = 8 * 1024 * 1024
    private let file: URL?
    private let manager: FileManager
    private(set) var state = ListeningHistoryState()

    init(file: URL?, manager: FileManager = .default) {
        self.file = file
        self.manager = manager
    }

    @discardableResult
    func refresh() throws -> ListeningHistoryState {
        if let file = file { try load(file) }
        return state
    }

    func setEnabled(_ enabled: Bool) throws {
        _ = try change { state in
            guard state.enabled != enabled else { return false }
            state.enabled = enabled
            state.epoch = UUID().uuidString
            return true
        }
    }

    func clear() throws {
        _ = try change(recoverCorrupt: true) { state in
            state.epoch = UUID().uuidString
            state.entries = []
            return true
        }
    }

    func record(_ entry: ListeningHistoryEntry, epoch: String) throws -> Bool {
        guard entry.valid, UUID(uuidString: epoch) != nil else { return false }
        return try change { state in
            guard state.enabled, epoch == state.epoch else { return false }
            if let index = state.entries.firstIndex(where: { $0.id == entry.id }) {
                let original = state.entries[index]
                guard original.kind == entry.kind, entry.seconds > original.seconds else { return false }
                state.entries[index] = original.extendingTime(to: entry.seconds)
            } else {
                if state.entries.count == Self.maximumEntries, let oldest = state.entries.last,
                   (entry.playedAt, entry.id) <= (oldest.playedAt, oldest.id) { return false }
                state.entries.append(entry)
                state.entries.sort { ($0.playedAt, $0.id) > ($1.playedAt, $1.id) }
                if state.entries.count > Self.maximumEntries { state.entries.removeLast(state.entries.count - Self.maximumEntries) }
            }
            return true
        }
    }

    func exportData() throws -> Data {
        struct Export: Encodable { let version = 1; let entries: [ListeningHistoryEntry] }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Export(entries: refresh().entries))
    }

    func export(to destination: URL) throws {
        if let file = file {
            let source = file.standardizedFileURL.resolvingSymlinksInPath().path
            let output = destination.standardizedFileURL.resolvingSymlinksInPath().path
            guard source.caseInsensitiveCompare(output) != .orderedSame else { throw StoreError.unwritable }
        }
        try write(exportData(), to: destination, in: destination.deletingLastPathComponent())
    }

    private func load(_ file: URL) throws {
        do { state = try read(file) }
        catch StoreError.unreadable {
            state = ListeningHistoryState(epoch: state.epoch)
            throw StoreError.unreadable
        }
    }

    private func read(_ file: URL) throws -> ListeningHistoryState {
        let values: URLResourceValues
        do {
            values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        } catch let error as NSError where error.domain == NSCocoaErrorDomain &&
            [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) {
            return ListeningHistoryState(epoch: state.epoch)
        } catch {
            throw StoreError.unreadable
        }
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size <= Self.maximumFileSize else { throw StoreError.unreadable }
        var saved: ListeningHistoryState
        do { saved = try JSONDecoder().decode(ListeningHistoryState.self, from: Data(contentsOf: file)) }
        catch { throw StoreError.unreadable }
        guard saved.version == 1, UUID(uuidString: saved.epoch) != nil,
              saved.entries.count <= Self.maximumEntries, saved.entries.allSatisfy(\.valid),
              Set(saved.entries.map(\.id)).count == saved.entries.count else { throw StoreError.unreadable }
        saved.entries.sort { ($0.playedAt, $0.id) > ($1.playedAt, $1.id) }
        return saved
    }

    private func change(recoverCorrupt: Bool = false, _ apply: (inout ListeningHistoryState) -> Bool) throws -> Bool {
        guard let file = file else {
            return apply(&state)
        }
        let directory = file.deletingLastPathComponent()
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        // Read and replace under one lock so a second instance cannot replay a stale snapshot after a clear.
        let path = directory.appendingPathComponent(".listening-history.lock").path
        let descriptor = open(path, O_WRONLY | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw StoreError.unwritable }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw StoreError.unwritable }
        defer { flock(descriptor, LOCK_UN) }
        var next: ListeningHistoryState
        do {
            try load(file)
            next = state
        }
        catch StoreError.unreadable where recoverCorrupt { next = ListeningHistoryState() }
        let changed = apply(&next)
        if changed { try write(JSONEncoder().encode(next), to: file, in: directory) }
        state = next
        return changed
    }

    private func write(_ data: Data, to file: URL, in directory: URL) throws {
        let staging = directory.appendingPathComponent(".listening-history-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: staging) }
        let stagedFile = staging.appendingPathComponent(file.lastPathComponent)
        try data.write(to: stagedFile)
        guard chmod(stagedFile.path, 0o600) == 0, rename(stagedFile.path, file.path) == 0 else {
            throw StoreError.unwritable
        }
    }

    private enum StoreError: Error { case unreadable, unwritable }
}
