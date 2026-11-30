import Foundation
import CryptoKit
import AVFoundation

struct StudioOfflineError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    static let cancelled = Self(message: "Album operation cancelled. Your saved albums were not changed.")
}

struct StudioAlbumIdentity: Codable, Equatable {
    let server: String
    let library: String
    let album: String
    var id: String {
        let data = try! JSONEncoder().encode([server, library, album])
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    func validate() throws {
        guard server.range(of: "^[A-Za-z0-9._-]{1,200}\\z", options: .regularExpression) != nil,
              library.range(of: "^[0-9]{1,20}\\z", options: .regularExpression) != nil,
              album.range(of: "^[0-9]{1,20}\\z", options: .regularExpression) != nil else {
            throw StudioOfflineError(message: "The album's server or library identity is invalid.")
        }
    }
}

struct StudioOfflineTrack: Codable {
    let id: String
    let disc: Int
    let number: Int
    let title: String
    let duration: Double?
    let file: String
    let bytes: Int64
    let sha256: String
    let codec: String
    let bitDepth: Int?
    let sampleRate: Int?
}

struct StudioOfflineEntry: Codable, Identifiable {
    let version: Int
    let identity: StudioAlbumIdentity
    let originalTitle: String
    let canonicalTitle: String?
    let artist: String
    let albumArtist: String
    let savedAt: Date
    let tracks: [StudioOfflineTrack]
    var id: String { identity.id }
    var title: String { canonicalTitle ?? originalTitle }
    var bytes: Int64 { tracks.reduce(0) { $0 + $1.bytes } }
}

struct StudioOfflineInput {
    let id: String
    let disc: Int
    let number: Int
    let title: String
    let duration: Double?
    let expectedBytes: Int64?
    let url: URL // Ephemeral, native only. Never encoded in a manifest or UI payload.
    let codec: String
    let bitDepth: Int?
    let sampleRate: Int?
}

struct StudioOfflineRequest {
    let identity: StudioAlbumIdentity
    let originalTitle: String
    let canonicalTitle: String?
    let artist: String
    let albumArtist: String
    let tracks: [StudioOfflineInput]
}

protocol StudioTrackFetching: AnyObject {
    func fetch(_ url: URL, to target: URL, maximumBytes: Int64, progress: @escaping (Int64, Int64) -> Void) throws
    func cancel()
}

// A transfer owns its cancellation state, including cancellation between tracks.
final class StudioOfflineTransfer {
    private let lock = NSLock()
    private var cancelled = false
    let fetcher: StudioTrackFetching
    init(fetcher: StudioTrackFetching = StudioNativeFetcher()) { self.fetcher = fetcher }
    func cancel() { lock.lock(); cancelled = true; lock.unlock(); fetcher.cancel() }
    func check() throws {
        lock.lock(); let value = cancelled; lock.unlock()
        if value { throw StudioOfflineError.cancelled }
    }
}

final class StudioNativeFetcher: NSObject, StudioTrackFetching, URLSessionDownloadDelegate {
    private let lock = NSLock()
    private let configuration: URLSessionConfiguration
    init(configuration: URLSessionConfiguration = .ephemeral) { self.configuration = configuration; super.init() }
    private var task: URLSessionDownloadTask?
    private var cancelled = false
    private var target: URL?
    private var failure: Error?
    private var maximumBytes: Int64 = 0
    private var completion: DispatchSemaphore?
    private var progress: ((Int64, Int64) -> Void)?

    static func request(for url: URL) throws -> URLRequest {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), parts.scheme == "https",
              let host = parts.host, host == "plex.direct" || host.hasSuffix(".plex.direct"),
              parts.user == nil, parts.password == nil, parts.fragment == nil,
              parts.percentEncodedPath.range(of: "^/library/parts/[0-9]{1,20}/", options: .regularExpression) != nil,
              !parts.percentEncodedPath.contains("%"), !parts.path.contains("\\"), !parts.path.contains("//"),
              !parts.path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }),
              let query = parts.queryItems, query.count == 1, query[0].name == "X-Plex-Token",
              let token = query[0].value, !token.isEmpty, token.count <= 8192,
              token.utf8.allSatisfy({ $0 >= 33 && $0 <= 126 }) else {
            throw StudioOfflineError(message: "This album's direct download link is invalid.")
        }
        parts.query = nil
        guard let clean = parts.url else { throw StudioOfflineError(message: "Invalid album download address.") }
        var request = URLRequest(url: clean, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue(token, forHTTPHeaderField: "X-Plex-Token")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        return request
    }

    func fetch(_ url: URL, to target: URL, maximumBytes: Int64, progress: @escaping (Int64, Int64) -> Void) throws {
        let request = try Self.request(for: url)
        let semaphore = DispatchSemaphore(value: 0)
        lock.lock()
        if cancelled { lock.unlock(); throw StudioOfflineError.cancelled }
        self.target = target; self.maximumBytes = maximumBytes; self.progress = progress
        self.failure = nil; self.completion = semaphore
        let config = configuration.copy() as! URLSessionConfiguration
        config.httpCookieStorage = nil; config.httpShouldSetCookies = false; config.urlCredentialStorage = nil; config.urlCache = nil
        config.timeoutIntervalForResource = 3600
        let queue = OperationQueue(); queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
        let task = session.downloadTask(with: request); self.task = task
        lock.unlock()
        task.resume(); semaphore.wait()
        session.finishTasksAndInvalidate()
        lock.lock(); let error = failure; let wasCancelled = cancelled
        self.task = nil; self.completion = nil; self.progress = nil; lock.unlock()
        if wasCancelled { throw StudioOfflineError.cancelled }
        if let error = error { throw error }
    }
    func cancel() { lock.lock(); cancelled = true; let current = task; lock.unlock(); current?.cancel() }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil) // Never forward the server credential to a redirected address.
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        lock.lock(); let limit = maximumBytes; let report = progress
        if totalBytesWritten > limit || totalBytesExpectedToWrite > limit {
            failure = StudioOfflineError(message: "A track exceeds the offline download size limit.")
            lock.unlock(); downloadTask.cancel(); return
        }
        lock.unlock(); report?(totalBytesWritten, totalBytesExpectedToWrite)
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        lock.lock()
        let destination = target, allowed = failure == nil && !cancelled, limit = maximumBytes
        lock.unlock()
        guard allowed, let target = destination else { return }
        do {
            guard let response = downloadTask.response as? HTTPURLResponse, response.statusCode == 200,
                  let size = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size > 0, Int64(size) <= limit else {
                throw StudioOfflineError(message: "The server did not provide a complete audio track.")
            }
            try FileManager.default.moveItem(at: location, to: target)
        } catch {
            lock.lock(); failure = StudioOfflineError(message: "The audio track could not be saved. Check available storage and retry."); lock.unlock()
        }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        if error != nil && failure == nil { failure = StudioOfflineError(message: "The album transfer failed. Check the server connection and available storage.") }
        let done = completion; lock.unlock(); done?.signal()
    }
}

struct StudioOfflineSnapshot {
    let entries: [StudioOfflineEntry]
    let unavailableIDs: Set<String>
    let invalidFolders: Int
    let storedBytes: Int64?
}

final class StudioOfflineStore {
    static let formats: Set<String> = ["mp3","flac","alac","m4a","mp4","aac","aiff","aif","wav","wave","caf"]
    static let trackLimit: Int64 = 2 * 1024 * 1024 * 1024
    static let albumLimit: Int64 = 20 * 1024 * 1024 * 1024
    let root: URL
    private let fm = FileManager.default
    private static let registryLock = NSLock()
    private static var rootLocks = [String: NSRecursiveLock]()
    private let lock: NSRecursiveLock
    init(root: URL) {
        let resolved = root.standardizedFileURL.resolvingSymlinksInPath()
        self.root = resolved
        Self.registryLock.lock(); defer { Self.registryLock.unlock() }
        let shared = Self.rootLocks[resolved.path] ?? NSRecursiveLock()
        Self.rootLocks[resolved.path] = shared; self.lock = shared
    }
    // Logical regular-file bytes, including manifests, unknown folders and abandoned
    // staging files. Never follow links or delete files to satisfy a budget.
    func storedBytes() throws -> Int64 {
        lock.lock(); defer { lock.unlock() }
        guard fm.fileExists(atPath: root.path) else { return 0 }
        var failed = false
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: keys, errorHandler: { _, _ in failed = true; return false }) else { throw fail("Saved album storage could not be measured.") }
        var total: Int64 = 0, count = 0
        for case let file as URL in walker {
            count += 1
            guard count <= 100_000 else { throw fail("Saved album storage contains too many files to measure safely.") }
            let values = try file.resourceValues(forKeys: Set(keys))
            guard values.isSymbolicLink != true else { throw fail("Saved album storage contains a link and cannot be measured safely.") }
            if values.isRegularFile == true {
                let size = Int64(values.fileSize ?? -1)
                guard size >= 0, total <= Int64.max - size else { throw fail("Saved album storage could not be measured.") }
                total += size
            } else if values.isDirectory != true { throw fail("Saved album storage contains an unsupported file.") }
        }
        guard !failed else { throw fail("Some saved album storage could not be read.") }
        return total
    }
    private func fail(_ message: String) -> StudioOfflineError { StudioOfflineError(message: message) }
    private func folder(_ id: String) throws -> URL {
        guard id.range(of: "^[a-f0-9]{64}\\z", options: .regularExpression) != nil else { throw fail("Invalid offline album identity.") }
        let path = root.appendingPathComponent(id, isDirectory: true)
        if fm.fileExists(atPath: path.path), try path.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
            throw fail("The offline album folder is not a regular directory.")
        }
        return path
    }
    private func read(_ path: URL) throws -> StudioOfflineEntry {
        let file = path.appendingPathComponent("album.json")
        let values = try file.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey])
        guard values.isSymbolicLink != true, (values.fileSize ?? 0) <= 2 * 1024 * 1024 else { throw fail("Invalid offline album manifest.") }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let entry = try decoder.decode(StudioOfflineEntry.self, from: Data(contentsOf: file))
        try entry.identity.validate()
        guard entry.version == 1, entry.id == path.lastPathComponent, !entry.originalTitle.isEmpty, entry.originalTitle.count <= 300,
              entry.canonicalTitle == nil || entry.canonicalTitle!.count <= 300,
              entry.artist.count <= 300, entry.albumArtist.count <= 300,
              [entry.artist, entry.albumArtist].contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare("TOOL") == .orderedSame }),
              !entry.tracks.isEmpty, entry.tracks.count <= 250 else { throw fail("Invalid offline album metadata.") }
        var ids = Set<String>(), positions = Set<String>()
        var total: Int64 = 0
        for (index, track) in entry.tracks.enumerated() {
            let ext = URL(fileURLWithPath: track.file).pathExtension.lowercased()
            guard track.id.range(of: "^[0-9]{1,20}\\z", options: .regularExpression) != nil, ids.insert(track.id).inserted,
                  track.disc > 0, track.number > 0, positions.insert("\(track.disc):\(track.number)").inserted,
                  !track.title.isEmpty, track.title.count <= 300,
                  track.file == String(format: "%03d", index + 1) + "." + ext, Self.formats.contains(ext),
                  track.bytes > 0, track.bytes <= Self.trackLimit,
                  track.sha256.range(of: "^[a-f0-9]{64}\\z", options: .regularExpression) != nil,
                  track.codec.count <= 30,
                  track.duration == nil || (track.duration!.isFinite && (0...86400).contains(track.duration!)) else { throw fail("Invalid offline track metadata.") }
            total += track.bytes
            guard total <= Self.albumLimit else { throw fail("Offline album exceeds the size limit.") }
        }
        return entry
    }
    private func file(_ track: StudioOfflineTrack, in folder: URL) throws -> URL {
        let file = folder.appendingPathComponent(track.file)
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isSymbolicLink != true, values.isRegularFile == true, Int64(values.fileSize ?? 0) == track.bytes else { throw fail("An offline album track is missing or incomplete. The original files have not been changed.") }
        return file
    }
    func scan() throws -> StudioOfflineSnapshot {
        lock.lock(); defer { lock.unlock() }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        var entries = [StudioOfflineEntry](), unavailable = Set<String>(), invalid = 0
        for path in try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) where !path.lastPathComponent.hasPrefix(".") {
            do {
                let checked = try folder(path.lastPathComponent)
                let entry = try read(checked); entries.append(entry)
                if entry.tracks.contains(where: { (try? file($0, in: checked)) == nil }) { unavailable.insert(entry.id) }
            } catch { invalid += 1 }
        }
        return StudioOfflineSnapshot(entries: entries.sorted { $0.savedAt == $1.savedAt ? $0.id < $1.id : $0.savedAt > $1.savedAt }, unavailableIDs: unavailable, invalidFolders: invalid, storedBytes: try? storedBytes())
    }
    static func digest(_ file: URL, check: () throws -> Void = {}) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let bytes = try handle.read(upToCount: 1024 * 1024), !bytes.isEmpty { try check(); hash.update(data: bytes) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    static func validateAudio(_ url: URL) throws {
        let asset = AVURLAsset(url: url)
        guard asset.isPlayable, !asset.tracks(withMediaType: .audio).isEmpty else {
            throw StudioOfflineError(message: "The downloaded file contains no supported audio. No partial album was added.")
        }
    }
    func save(_ request: StudioOfflineRequest, transfer: StudioOfflineTransfer, maximumStoredBytes: Int64? = nil,
              progress: @escaping (Int, Int, Int64, Int64) -> Void) throws -> StudioOfflineEntry {
        lock.lock(); defer { lock.unlock() }
        try request.identity.validate(); try transfer.check()
        guard !request.originalTitle.isEmpty, request.originalTitle.count <= 300,
              request.canonicalTitle == nil || request.canonicalTitle!.count <= 300,
              request.artist.count <= 300, request.albumArtist.count <= 300, !request.tracks.isEmpty, request.tracks.count <= 250,
              [request.artist, request.albumArtist].contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare("TOOL") == .orderedSame }) else { throw fail("Choose a complete TOOL album for offline saving.") }
        let destination = try folder(request.identity.id)
        guard !fm.fileExists(atPath: destination.path) else { throw fail("This edition is already stored on this device. The existing copy was kept.") }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        var allowance = Int64.max
        if let budget = maximumStoredBytes {
            guard budget > 0 else { throw fail("Choose a positive storage budget or No limit.") }
            let used = try storedBytes()
            guard used < budget else { throw fail("The studio storage budget is full. Remove a saved copy or raise the limit; no albums were deleted.") }
            allowance = budget - used
        }
        var knownBytes: Int64 = 0
        for track in request.tracks {
            if let expected = track.expectedBytes {
                guard expected > 0, expected <= Self.trackLimit else { throw fail("The track exceeds the offline download size limit.") }
                guard expected <= allowance - knownBytes else { throw fail("This album would exceed the studio storage budget. No partial album was added.") }
                knownBytes += expected
            }
        }
        let staging = root.appendingPathComponent(".staging-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        var saved = [StudioOfflineTrack](), total: Int64 = 0, ids = Set<String>(), positions = Set<String>()
        for (index, track) in request.tracks.enumerated() {
            try transfer.check()
            let ext = track.url.pathExtension.lowercased()
            guard Self.formats.contains(ext), track.id.range(of: "^[0-9]{1,20}\\z", options: .regularExpression) != nil,
                  ids.insert(track.id).inserted, track.disc > 0, track.number > 0,
                  positions.insert("\(track.disc):\(track.number)").inserted,
                  !track.title.isEmpty, track.title.count <= 300, track.codec.count <= 30,
                  track.duration == nil || (track.duration!.isFinite && (0...86400).contains(track.duration!)) else { throw fail("The album contains invalid or duplicate track metadata.") }
            _ = try StudioNativeFetcher.request(for: track.url)
            let name = String(format: "%03d", index + 1) + "." + ext
            let target = staging.appendingPathComponent(name)
            if let expected = track.expectedBytes, expected <= 0 || expected > Self.trackLimit || expected + total > Self.albumLimit { throw fail("The track exceeds the offline download size limit.") }
            guard total < allowance, track.expectedBytes == nil || track.expectedBytes! <= allowance - total else { throw fail("This album would exceed the studio storage budget. No partial album was added.") }
            progress(index, request.tracks.count, 0, 0)
            try transfer.fetcher.fetch(track.url, to: target, maximumBytes: min(allowance - total, min(Self.trackLimit, min(Self.albumLimit - total, track.expectedBytes ?? Self.trackLimit)))) { bytes, expected in
                progress(index, request.tracks.count, bytes, expected)
            }
            try transfer.check()
            let values = try target.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey, .isRegularFileKey])
            let size = Int64(values.fileSize ?? 0)
            guard values.isSymbolicLink != true, values.isRegularFile == true, size > 0, size <= Self.trackLimit, total + size <= Self.albumLimit, size <= allowance - total else { throw fail("The downloaded audio size is invalid.") }
            if let expected = track.expectedBytes, expected != size { throw fail("The server returned an incomplete track. No partial album was added.") }
            try Self.validateAudio(target)
            saved.append(StudioOfflineTrack(id: track.id, disc: track.disc, number: track.number, title: track.title,
                duration: track.duration, file: name, bytes: size, sha256: try Self.digest(target, check: { try transfer.check() }),
                codec: track.codec, bitDepth: track.bitDepth, sampleRate: track.sampleRate))
            total += size
        }
        let entry = StudioOfflineEntry(version: 1, identity: request.identity, originalTitle: request.originalTitle,
            canonicalTitle: request.canonicalTitle, artist: request.artist, albumArtist: request.albumArtist,
            savedAt: Date(), tracks: saved)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.sortedKeys]
        let manifest = try encoder.encode(entry)
        guard manifest.count <= 2 * 1024 * 1024 else { throw fail("The album metadata exceeds the offline manifest limit.") }
        guard Int64(manifest.count) <= allowance - total else { throw fail("The completed album would exceed the studio storage budget. No partial album was added.") }
        try manifest.write(to: staging.appendingPathComponent("album.json"), options: .atomic)
        var excluded = staging
        var backup = URLResourceValues(); backup.isExcludedFromBackup = true
        try? excluded.setResourceValues(backup)
        try transfer.check()
        // Commit the complete directory once; never replace a working copy or any live-library data.
        try fm.moveItem(at: staging, to: destination)
        return entry
    }
    func directory(id: String) throws -> URL { try folder(id) }
    func remove(id: String) throws {
        lock.lock(); defer { lock.unlock() }
        let directory = try folder(id)
        _ = try read(directory) // Only remove a valid studio manifest in its own identity directory.
        try fm.removeItem(at: directory)
    }
    func playbackFiles(id: String, transfer: StudioOfflineTransfer? = nil) throws -> (StudioOfflineEntry, [URL]) {
        lock.lock(); defer { lock.unlock() }
        let directory = try folder(id); let entry = try read(directory)
        let files = try entry.tracks.map { track -> URL in
            try transfer?.check()
            let url = try file(track, in: directory)
            guard try Self.digest(url, check: { try transfer?.check() }) == track.sha256 else { throw fail("An offline track has changed. Playback was stopped; the stored files were not modified.") }
            try Self.validateAudio(url)
            return url
        }
        return (entry, files)
    }
}
