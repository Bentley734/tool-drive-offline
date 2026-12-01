import Foundation

private final class FixtureFetcher: StudioTrackFetching {
    let audio: Data
    var calls = 0
    var failAt: Int?
    var invalidAt: Int?
    var cancelAt: Int?
    var onCancel: (() -> Void)?
    init(_ audio: Data) { self.audio = audio }
    func cancel() {}
    func fetch(_ url: URL, to target: URL, maximumBytes: Int64, progress: @escaping (Int64, Int64) -> Void) throws {
        calls += 1
        if calls == failAt { throw StudioOfflineError(message: "Fixture transfer failed") }
        try (calls == invalidAt ? Data("<html>not audio</html>".utf8) : audio).write(to: target)
        progress(Int64(audio.count), Int64(audio.count))
        if calls == cancelAt { onCancel?() }
    }
}

private final class AudioProtocol: URLProtocol {
    static var body = Data()
    static var captured: URLRequest?
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "fixture.plex.direct" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.captured = request
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type":"audio/wav", "Content-Length":String(Self.body.count)])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class ConcurrentSaveResults: @unchecked Sendable {
    private let lock = NSLock()
    private var successes = 0
    func record() { lock.lock(); successes += 1; lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return successes }
}

@main
struct StudioOfflineChecks {
    static func main() throws {
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent("iTool-offline-tests-" + UUID().uuidString)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }
        var count = 0
        func check(_ value: Bool, _ label: String) { precondition(value, label); count += 1 }
        func rejects(_ label: String, _ run: () throws -> Void) {
            do { try run(); preconditionFailure(label) } catch { count += 1 }
        }
        var audio = Data()
        func text(_ value: String) { audio.append(contentsOf: value.utf8) }
        func u32(_ value: UInt32) { var n = value.littleEndian; withUnsafeBytes(of: &n) { audio.append(contentsOf: $0) } }
        func u16(_ value: UInt16) { var n = value.littleEndian; withUnsafeBytes(of: &n) { audio.append(contentsOf: $0) } }
        text("RIFF"); u32(36 + 1600); text("WAVEfmt "); u32(16); u16(1); u16(1); u32(8000); u32(16000); u16(2); u16(16); text("data"); u32(1600); audio.append(Data(repeating: 0, count: 1600))
        let secret = "private-studio-fixture-token"
        let url = URL(string: "https://fixture.plex.direct:32400/library/parts/77/1/file.wav?X-Plex-Token=" + secret)!
        let identity = StudioAlbumIdentity(server: "server-one", library: "7", album: "101")
        func request(_ album: String = "101", library: String = "7", server: String = "server-one", ids: [String] = ["501", "502"], expected: Int64? = nil) -> StudioOfflineRequest {
            StudioOfflineRequest(identity: StudioAlbumIdentity(server: server, library: library, album: album), originalTitle: "Ænima (pbthal)", canonicalTitle: "Ænima", artist: "TOOL", albumArtist: "Tool",
                tracks: ids.enumerated().map { index, id in StudioOfflineInput(id: id, disc: index + 1, number: 1, title: "Original \(id)", duration: nil, expectedBytes: expected, url: url, codec: "pcm", bitDepth: 16, sampleRate: 8000) })
        }
        let original = scratch.appendingPathComponent("LiveRecordings/sentinel.txt")
        try fm.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("existing live data".utf8).write(to: original)
        let store = StudioOfflineStore(root: scratch.appendingPathComponent("StudioAlbums"))
        AudioProtocol.body = audio
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [AudioProtocol.self]
        let native = StudioNativeFetcher(configuration: config)
        let fetched = scratch.appendingPathComponent("native.wav")
        try native.fetch(url, to: fetched, maximumBytes: 1024 * 1024) { _,_ in }
        check(try Data(contentsOf: fetched) == audio && AudioProtocol.captured?.url?.query == nil && AudioProtocol.captured?.value(forHTTPHeaderField: "X-Plex-Token") == secret, "Native URLSession transfer preserves audio and keeps token in header")
        let limited = StudioNativeFetcher(configuration: config)
        let tooLarge = scratch.appendingPathComponent("oversized.wav")
        rejects("Native transfer size cap is enforced") { try limited.fetch(url, to: tooLarge, maximumBytes: 10) { _,_ in } }
        check(!fm.fileExists(atPath: tooLarge.path), "Oversized native transfer never publishes a target file")
        let preCancelled = StudioNativeFetcher(configuration: config); preCancelled.cancel()
        rejects("Pre-cancelled native fetch never starts") { try preCancelled.fetch(url, to: scratch.appendingPathComponent("cancelled.wav"), maximumBytes: 10000) { _,_ in } }
        let session = URLSession(configuration: .ephemeral)
        let redirect = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location":"https://example.com/steal"])!
        var denied = false
        native.urlSession(session, task: session.dataTask(with: url), willPerformHTTPRedirection: redirect, newRequest: URLRequest(url: URL(string: "https://example.com/steal")!)) { denied = $0 == nil }
        session.invalidateAndCancel()
        check(denied, "Redirects cannot forward the server credential")
        let headers = try StudioNativeFetcher.request(for: url)
        check(headers.url?.query == nil && headers.value(forHTTPHeaderField: "X-Plex-Token") == secret, "Credentials moved to native header")
        rejects("Reject foreign download host") { _ = try StudioNativeFetcher.request(for: URL(string: "https://example.com/library/parts/1/file.wav?X-Plex-Token=x")!) }
        rejects("Reject path traversal") { _ = try StudioNativeFetcher.request(for: URL(string: "https://fixture.plex.direct/library/parts/1/../secret.wav?X-Plex-Token=x")!) }
        rejects("Reject extra query/token forwarding") { _ = try StudioNativeFetcher.request(for: URL(string: "https://fixture.plex.direct/library/parts/1/file.wav?X-Plex-Token=x&url=y")!) }
        check(identity.id != request(library: "8").identity.id && identity.id != request(server: "server-two").identity.id && identity.id != request("102").identity.id, "Server/library/edition identity isolation")
        rejects("Identity must not contain trailing control characters") { try request(server: "server\n").identity.validate() }
        let fetcher = FixtureFetcher(audio)
        let entry = try store.save(request(), transfer: StudioOfflineTransfer(fetcher: fetcher)) { _,_,_,_ in }
        check(entry.tracks.map(\.id) == ["501", "502"] && entry.tracks.map(\.disc) == [1,2] && entry.tracks.map(\.number) == [1,1], "Original track IDs and positions")
        check(entry.originalTitle == "Ænima (pbthal)" && entry.title == "Ænima", "Display overlay preserves original title")
        let directory = try store.directory(id: entry.id)
        let manifest = try Data(contentsOf: directory.appendingPathComponent("album.json"))
        let manifestString = String(data: manifest, encoding: .utf8)!
        check(!manifestString.contains(secret) && !manifestString.contains("plex.direct") && !manifestString.contains("/library/parts"), "No credentials or remote URLs persisted")
        let (saved, files) = try store.playbackFiles(id: entry.id)
        check(saved.id == entry.id && files.allSatisfy(\.isFileURL), "Offline playback needs local files only")
        check(try Data(contentsOf: files[0]) == audio, "Audio bytes are unchanged")
        check(try store.scan().entries.count == 1, "Complete album published atomically")
        let duplicate = FixtureFetcher(audio)
        rejects("Existing offline edition never overwritten") { _ = try store.save(request(), transfer: StudioOfflineTransfer(fetcher: duplicate)) { _,_,_,_ in } }
        check(try duplicate.calls == 0 && Data(contentsOf: files[0]) == audio, "No duplicate transfer or data replacement")
        let failed = FixtureFetcher(audio); failed.failAt = 2
        rejects("Failed transfer does not publish a partial album") { _ = try store.save(request("102"), transfer: StudioOfflineTransfer(fetcher: failed)) { _,_,_,_ in } }
        let invalid = FixtureFetcher(audio); invalid.invalidAt = 2
        rejects("HTML or unsupported content is rejected") { _ = try store.save(request("103"), transfer: StudioOfflineTransfer(fetcher: invalid)) { _,_,_,_ in } }
        let cancelled = FixtureFetcher(audio); cancelled.cancelAt = 1
        let transfer = StudioOfflineTransfer(fetcher: cancelled); cancelled.onCancel = { transfer.cancel() }
        rejects("Cancellation discards only this transfer's staging files") { _ = try store.save(request("104"), transfer: transfer) { _,_,_,_ in } }
        check(try store.scan().entries.count == 1, "Interrupted and invalid jobs leave working album intact")
        check(try fm.contentsOfDirectory(atPath: store.root.path).allSatisfy { !$0.hasPrefix(".staging-") }, "Owned staging directories cleaned")
        check(try String(contentsOf: original, encoding: .utf8) == "existing live data", "Live library untouched")
        rejects("Duplicate track IDs rejected") { _ = try store.save(request("105", ids: ["501","501"]), transfer: StudioOfflineTransfer(fetcher: FixtureFetcher(audio))) { _,_,_,_ in } }
        rejects("Known Plex file size must match downloaded bytes") { _ = try store.save(request("106", expected: Int64(audio.count + 1)), transfer: StudioOfflineTransfer(fetcher: FixtureFetcher(audio))) { _,_,_,_ in } }
        let external = scratch.appendingPathComponent("outside.wav"); try audio.write(to: external)
        let reopened = StudioOfflineStore(root: store.root)
        check(try reopened.scan().entries.first?.identity == identity, "Relaunch reads manifest identity")
        try fm.removeItem(at: files[1])
        let missing = try reopened.scan()
        check(missing.entries.count == 1 && missing.unavailableIDs.contains(entry.id), "Missing files are reported without erasing metadata")
        rejects("Incomplete offline album cannot play") { _ = try reopened.playbackFiles(id: entry.id) }
        try audio.write(to: files[1])
        var corrupt = audio; corrupt[corrupt.count - 1] = 1; try corrupt.write(to: files[0])
        rejects("Same-size tampering detected by SHA-256") { _ = try reopened.playbackFiles(id: entry.id) }
        check(try Data(contentsOf: files[0]) == corrupt, "Integrity failure never edits stored audio")
        try audio.write(to: files[0])
        try fm.removeItem(at: files[1]); try fm.createSymbolicLink(at: files[1], withDestinationURL: external)
        check(try reopened.scan().unavailableIDs.contains(entry.id), "Symlinked tracks unavailable")
        rejects("Symlinked track cannot escape album directory") { _ = try reopened.playbackFiles(id: entry.id) }
        try fm.removeItem(at: files[1]); try audio.write(to: files[1])
        var future = try JSONSerialization.jsonObject(with: manifest) as! [String: Any]; future["version"] = 2
        try JSONSerialization.data(withJSONObject: future).write(to: directory.appendingPathComponent("album.json"))
        rejects("Unknown future manifest version never authorizes deletion") { try reopened.remove(id: entry.id) }
        check(fm.fileExists(atPath: files[0].path), "Future-version audio retained")
        try manifest.write(to: directory.appendingPathComponent("album.json"))
        var bad = try JSONSerialization.jsonObject(with: manifest) as! [String: Any]
        var tracks = bad["tracks"] as! [[String: Any]]; tracks[0]["file"] = "../../LiveRecordings/sentinel.txt"; bad["tracks"] = tracks
        try JSONSerialization.data(withJSONObject: bad).write(to: directory.appendingPathComponent("album.json"))
        check(try reopened.scan().invalidFolders == 1, "Path traversal manifest quarantined, not repaired")
        rejects("Malformed manifest cannot authorize removal") { try reopened.remove(id: entry.id) }
        try manifest.write(to: directory.appendingPathComponent("album.json"))
        let raceID = request("107").identity.id
        let group = DispatchGroup(), outcomes = ConcurrentSaveResults()
        let raceRequest = request("107")
        for _ in 0..<2 {
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                defer { group.leave() }
                if (try? StudioOfflineStore(root: store.root).save(raceRequest, transfer: StudioOfflineTransfer(fetcher: FixtureFetcher(audio))) { _,_,_,_ in }) != nil {
                    outcomes.record()
                }
            }
        }
        let raceDone = group.wait(timeout: .now() + 5) == .success
        check(raceDone && outcomes.count == 1, "Concurrent saves publish exactly one complete edition")
        _ = try reopened.playbackFiles(id: raceID)
        try reopened.remove(id: raceID)
        try reopened.remove(id: entry.id)
        check(try reopened.scan().entries.isEmpty && String(contentsOf: original, encoding: .utf8) == "existing live data", "Explicit removal touches only the saved studio copy")
        // Quotas count every regular file in the studio namespace, including unknown
        // data and old staging. They never authorize automatic deletion.
        let budgetRoot = scratch.appendingPathComponent("Budget")
        let budgetStore = StudioOfflineStore(root: budgetRoot)
        let deniedFetcher = FixtureFetcher(audio)
        rejects("Known album rejected before transfer when budget is too small") {
            _ = try budgetStore.save(request(expected: Int64(audio.count)), transfer: StudioOfflineTransfer(fetcher: deniedFetcher), maximumStoredBytes: 3000) { _,_,_,_ in }
        }
        check(deniedFetcher.calls == 0, "Quota preflight avoids unnecessary known-size transfers")
        rejects("Manifest must fit along with the audio") {
            _ = try budgetStore.save(request(), transfer: StudioOfflineTransfer(fetcher: FixtureFetcher(audio)), maximumStoredBytes: Int64(audio.count * 2)) { _,_,_,_ in }
        }
        check(try budgetStore.scan().entries.isEmpty && fm.contentsOfDirectory(atPath: budgetRoot.path).isEmpty, "Quota failure cleans only its own staging")
        rejects("Unknown-size audio cannot exceed remaining budget") {
            _ = try budgetStore.save(request(), transfer: StudioOfflineTransfer(fetcher: FixtureFetcher(audio)), maximumStoredBytes: 1000) { _,_,_,_ in }
        }
        for invalid: Int64 in [0, -1] {
            rejects("Invalid core budget refused") { _ = try budgetStore.save(request(), transfer: StudioOfflineTransfer(fetcher: FixtureFetcher(audio)), maximumStoredBytes: invalid) { _,_,_,_ in } }
        }
        let budgetEntry = try budgetStore.save(request(), transfer: StudioOfflineTransfer(fetcher: FixtureFetcher(audio)), maximumStoredBytes: 10000) { _,_,_,_ in }
        let used = try budgetStore.storedBytes()
        check(try used > budgetEntry.bytes && budgetStore.scan().storedBytes == used, "Usage includes manifest plus exact audio file sizes")
        let unknown = budgetRoot.appendingPathComponent(".staging-retained")
        try fm.createDirectory(at: unknown, withIntermediateDirectories: false)
        try Data(repeating: 0, count: 128).write(to: unknown.appendingPathComponent("unknown.bin"))
        check(try budgetStore.storedBytes() == used + 128, "Abandoned staging contributes to usage")
        rejects("Lowered budget refuses new saves without deleting old data") {
            _ = try budgetStore.save(request("102"), transfer: StudioOfflineTransfer(fetcher: FixtureFetcher(audio)), maximumStoredBytes: used - 1) { _,_,_,_ in }
        }
        check(try budgetStore.playbackFiles(id: budgetEntry.id).1.count == 2 && fm.fileExists(atPath: unknown.path), "Over-budget copies remain playable and unknown data remains intact")
        let link = budgetRoot.appendingPathComponent("linked")
        try fm.createSymbolicLink(at: link, withDestinationURL: original)
        rejects("Usage never follows symlinks") { _ = try budgetStore.storedBytes() }
        check(try budgetStore.scan().storedBytes == nil && budgetStore.scan().entries.count == 1, "Unknown usage preserves readable album list")
        rejects("Limited save fails closed when usage cannot be measured") { _ = try budgetStore.save(request("102"), transfer: StudioOfflineTransfer(fetcher: FixtureFetcher(audio)), maximumStoredBytes: 10000) { _,_,_,_ in } }
        try fm.removeItem(at: link)
        let quotaRaceRoot = scratch.appendingPathComponent("BudgetRace")
        let quotaGroup = DispatchGroup(), quotaOutcomes = ConcurrentSaveResults()
        let quotaRequests = [request("101"), request("102")]
        for input in quotaRequests {
            quotaGroup.enter()
            DispatchQueue.global(qos: .utility).async {
                defer { quotaGroup.leave() }
                if (try? StudioOfflineStore(root: quotaRaceRoot).save(input, transfer: StudioOfflineTransfer(fetcher: FixtureFetcher(audio)), maximumStoredBytes: used + 128) { _,_,_,_ in }) != nil { quotaOutcomes.record() }
            }
        }
        check(quotaGroup.wait(timeout: .now() + 5) == .success && quotaOutcomes.count == 1, "Same-root saves across store instances share a quota lock")
        check(try StudioOfflineStore(root: quotaRaceRoot).storedBytes() <= used + 128, "Concurrent quota usage stays within budget")
        // The public UI adapter executes the same transaction on a worker queue.
        let suite = "iTool-budget-tests-" + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        let model = StudioOfflineLibrary(directory: scratch.appendingPathComponent("Adapter"), defaults: preferences, makeTransfer: { StudioOfflineTransfer(fetcher: FixtureFetcher(audio)) })
        func awaitUI(_ ready: () -> Bool) {
            let deadline = Date().addingTimeInterval(8)
            while !ready() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            check(ready(), "UI adapter operation completed")
        }
        model.setBudgetGiB(1)
        model.setBudgetGiB(999)
        check(model.budgetGiB == 1, "Adapter accepts only supported budgets")
        let restoredModel = StudioOfflineLibrary(directory: scratch.appendingPathComponent("Adapter"), defaults: preferences)
        check(restoredModel.budgetGiB == 1, "Budget survives adapter relaunch")
        model.download(request())
        model.setBudgetGiB(2)
        check(model.budgetGiB == 1, "Budget cannot change during an active save")
        awaitUI { !model.busy && model.entries.count == 1 }
        check(model.storedBytes != nil && model.storedBytes! > model.entries[0].bytes, "Adapter publishes measured storage")
        var played = false
        model.play(identity.id) { result in
            if case .success(let (saved, tracks)) = result { played = saved.id == identity.id && tracks.count == 2 && tracks.allSatisfy { $0.url.isFileURL } }
        }
        awaitUI { !model.busy && played }
        var cancelledPlay = false
        model.play(identity.id) { result in if case .failure = result { cancelledPlay = true } }
        model.cancelVerification()
        awaitUI { !model.busy && cancelledPlay }
        check(model.entries.count == 1, "Cancelled verification never plays late or removes audio")
        var removalFolder: URL?
        model.remove(identity.id) { removalFolder = $0 }
        awaitUI { !model.busy && model.entries.isEmpty }
        check(removalFolder?.lastPathComponent == identity.id, "Removal callback identifies only the selected album's queue")
        check(model.message.contains("removed"), "UI removal result")
        check(model.storedBytes == 0, "Removal refreshes storage usage")
        preferences.set(999, forKey: "iTool.studio.storageBudgetGiB")
        let invalidPreferenceModel = StudioOfflineLibrary(directory: scratch.appendingPathComponent("InvalidPreference"), defaults: preferences)
        check(invalidPreferenceModel.budgetGiB == 0, "Invalid saved budget falls back to no limit")
        print("Studio offline: \(count) checks passed")
    }
}
