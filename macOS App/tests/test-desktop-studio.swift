import Foundation

private final class FixtureService: DesktopStudioService {
    var connected = true
    var server: String?
    var library: String?
    var deferred = false
    var pending: ((Result<StudioAlbumDetails, Error>) -> Void)?
    var details: StudioAlbumDetails!
    var failRefresh = false
    var emptyRefresh = false
    let coverGate = DispatchSemaphore(value: 0)
    let coverImage = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgYGD4DwABBAEAX+XDSwAAAABJRU5ErkJggg==")!
    private let coverLock = NSLock()
    private var coverCalls = [[String]]()
    var startedCovers: [[String]] {
        coverLock.lock(); defer { coverLock.unlock() }
        return coverCalls
    }
    var status: PlexStatus {
        PlexStatus(phase: connected ? "connected" : "disconnected", connected: connected, serverCount: 2,
            selectedServerID: server, selectedServerName: server, selectedLibraryID: library,
            selectedLibraryName: library, message: "")
    }
    func cancelSearch() -> Bool { true }
    func refreshServers(_ completion: @escaping (Result<[PlexServer], Error>) -> Void) {
        completion(.success([PlexServer(id: "one", name: "One", owned: true, connectionCount: 1),
                             PlexServer(id: "two", name: "Two", owned: true, connectionCount: 1)]))
    }
    func selectServer(id: String) throws { server = id; library = nil }
    func refreshLibraries(_ completion: @escaping (Result<[PlexLibrary], Error>) -> Void) {
        completion(.success([PlexLibrary(id: "7", name: "Music"), PlexLibrary(id: "8", name: "Other Music")]))
    }
    func selectLibrary(id: String) throws { library = id }
    func studioAlbums(completion: @escaping (Result<[StudioEdition], Error>) -> Void) {
        if failRefresh { completion(.failure(PlexServiceError("Fixture refresh failed"))); return }
        if emptyRefresh { completion(.success([])); return }
        completion(.success([
            StudioEdition(id: "101", originalTitle: "Ænima (pbthal)", artist: "TOOL", albumArtist: "", originalMetadata: ["thumb": "/library/metadata/101/thumb/123"]),
            StudioEdition(id: "102", originalTitle: "Ænima [CD]", artist: "TOOL", albumArtist: "", originalMetadata: ["thumb": "/library/metadata/102/thumb"]),
            StudioEdition(id: "103", originalTitle: "Salival (HDCD)", artist: "TOOL", albumArtist: "", originalMetadata: [:]),
            StudioEdition(id: "104", originalTitle: "Mystery HDCD", artist: "TOOL", albumArtist: "", originalMetadata: [:])]))
    }
    func studioAlbumDetails(edition: StudioEdition, completion: @escaping (Result<StudioAlbumDetails, Error>) -> Void) {
        if deferred { pending = completion } else { completion(.success(details)) }
    }
    func studioCover(edition: StudioEdition, serverID: String, libraryID: String, operation: PlexRequestOperation) throws -> Data {
        coverLock.lock(); coverCalls.append([edition.id, serverID, libraryID]); coverLock.unlock()
        guard coverGate.wait(timeout: .now() + 4) == .success else { throw PlexServiceError("Cover fixture timed out") }
        return coverImage
    }
}

private final class OfflineAudioFetcher: StudioTrackFetching {
    func cancel() {}
    func fetch(_ url: URL, to target: URL, maximumBytes: Int64, progress: @escaping (Int64, Int64) -> Void) throws {
        var bytes = Data([82,73,70,70,100,6,0,0,87,65,86,69,102,109,116,32,16,0,0,0,1,0,1,0,64,31,0,0,128,62,0,0,2,0,16,0,100,97,116,97,64,6,0,0]); bytes.append(Data(repeating: 0, count: 1600))
        try bytes.write(to: target); progress(Int64(bytes.count), Int64(bytes.count))
    }
}

@main
struct DesktopStudioChecks {
    static func main() throws {
        let suite = "iTool.tests.desktop-studio." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var checks = 0
        func check(_ value: Bool, _ label: String) { precondition(value, label); checks += 1 }
        func waitFor(_ ready: () -> Bool) {
            let end = Date().addingTimeInterval(8)
            while !ready() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            check(ready(), "Asynchronous studio operation finished")
        }
        let service = FixtureService()
        let album = StudioEdition(id: "102", originalTitle: "Ænima [CD]", artist: "TOOL", albumArtist: "", originalMetadata: [:])
        let rows = (1...2).map { index -> [String: Any] in
            ["type": "track", "ratingKey": "t\(index)".replacingOccurrences(of: "t", with: "50"), "parentRatingKey": "102",
             "parentIndex": 1, "index": index, "title": "Song \(index)", "duration": 120000,
             "Media": [["audioCodec": "flac", "bitDepth": 24, "audioSampleRate": 96000,
                        "Part": [["key": "/library/parts/543/1/file.wav"]]]]]
        }
        let data = try JSONSerialization.data(withJSONObject: ["MediaContainer": ["librarySectionID": "7", "Metadata": rows]])
        service.details = try PlexParser.studioDetails(data, edition: album, sectionID: "7",
            serverURL: URL(string: "https://fixture.plex.direct:32400")!, token: "private-native-token")
        let controller = DesktopStudio(defaults: defaults, makeService: { service })
        var state = [String: Any]()
        controller.publish = { state = $0 }
        var plays = [Int]()
        controller.play = { _, index in plays.append(index) }
        func send(_ action: String, _ fields: [String: Any] = [:]) {
            controller.handle(fields.merging(["action": "studio" + action]) { _, new in new })
        }
        func editions() -> [[String: Any]] { state["editions"] as? [[String: Any]] ?? [] }
        func selected(_ id: String) -> [String: Any] { editions().first { $0["id"] as? String == id } ?? [:] }
        func scanComplete() -> Bool { state["scanComplete"] as? Bool == true }
        service.connected = false; send("Status")
        check(state["connected"] as? Bool == false && !scanComplete(), "Disconnected status exposes no completed scan")
        service.connected = true; send("Servers"); send("Library", ["libraryId": "7"])
        check(state["connected"] as? Bool == true && !scanComplete(), "Album library selection alone does not complete a scan")
        service.failRefresh = true; send("Refresh")
        check(editions().isEmpty && !scanComplete(), "First failed refresh does not complete a scan")
        service.failRefresh = false; send("Refresh")
        check(editions().count == 4 && scanComplete(), "Completed scan publishes loaded albums")
        check(selected("101")["hasCover"] as? Bool == true && selected("103")["hasCover"] as? Bool == false,
              "Only a validated Plex thumbnail sets the cover indicator")
        let initialCoverRevision = state["coverRevision"] as! Int
        send("Library", ["libraryId": "7"]); send("Server", ["serverId": "one"])
        check(editions().count == 4 && scanComplete(), "Reselecting the same library and server retains the completed scan")
        check(selected("103")["canonical"] as? String == "Salival", "Salival remains available")
        send("Prefer", ["editionId": "102", "title": "Ænima"])
        send("Match", ["editionId": "104", "title": "Salival"])
        check(selected("102")["preferred"] as? Bool == true, "Preferred edition")
        check(selected("104")["canonical"] as? String == "Salival", "Manual matching")
        check(state["coverRevision"] as? Int == initialCoverRevision, "Appearance and album choices do not invalidate the scan")
        var covers = [[String: String]]()
        controller.publishCover = { covers.append($0) }
        func cover(_ edition: String, _ id: String) {
            send("Cover", ["editionId": edition, "requestId": id])
        }
        cover("103", "1")
        cover("999", "2")
        cover("101", "1234567890123")
        check(covers.count == 2 && covers.allSatisfy { $0["image"] == "" } && service.startedCovers.isEmpty,
              "Unscanned, coverless and malformed requests cannot fetch")
        service.deferred = true
        send("Tracks", ["editionId": "102"])
        cover("101", "3"); cover("102", "4"); cover("101", "5")
        check(state["busy"] as? Bool == true && covers.last?["requestId"] == "5" && covers.last?["image"] == "",
              "Two cover requests can run independently of pending album details")
        waitFor { service.startedCovers.count == 2 }
        check(service.startedCovers.allSatisfy { $0.suffix(2).elementsEqual(["one", "7"]) }, "Cover requests stay in the selected Plex scope")
        service.coverGate.signal()
        waitFor { covers.contains { $0["image"]?.hasPrefix("data:image/jpeg;base64,") == true } }
        let successful = covers.last!
        let image = Data(base64Encoded: String(successful["image"]!.dropFirst("data:image/jpeg;base64,".count)))!
        check(image.starts(with: [0xff, 0xd8]) && image.count <= StudioArtworkStore.imageLimit, "Plex bytes are re-encoded into bounded JPEG")
        send("Cancel")
        let countAfterCancel = covers.count
        check(covers.last?["image"] == "" && covers.last?["requestId"] != successful["requestId"], "Leaving the studio cancels outstanding covers")
        service.coverGate.signal()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        check(covers.count == countAfterCancel, "Canceled cover completions cannot publish stale images")
        service.deferred = false
        cover("101", "6")
        waitFor { service.startedCovers.count == 3 }
        send("Refresh")
        check(state["coverRevision"] as! Int > initialCoverRevision && covers.last?["requestId"] == "6" && covers.last?["image"] == "",
              "A new completed scan cancels prior work and advances the cover revision")
        service.coverGate.signal()
        send("Tracks", ["editionId": "102"])
        let detail = state["detail"] as! [String: Any]
        let tracks = detail["tracks"] as! [[String: Any]]
        check(tracks.count == 2 && tracks[0]["sampleRate"] as? Int == 96000, "Track details and quality")
        check(plays.isEmpty, "Browsing tracks never starts playback")
        send("Play", ["editionId": "102", "trackIndex": 1, "trackId": "502"])
        check(plays == [1], "Play from original track ID and selected queue position")
        send("Play", ["editionId": "102", "trackIndex": 1, "trackId": "wrong"])
        send("Play", ["editionId": "102", "trackIndex": 9, "trackId": "502"])
        check(plays == [1], "Stale and invalid track selections rejected")
        var shuffledTitles: [String] = []
        controller.play = { result, index in plays.append(index); shuffledTitles = result.tracks.map(\.title) }
        send("Play", ["editionId": "102", "shuffle": true])
        check(plays.last == 0 && shuffledTitles.count == 2, "Shuffle starts a complete edition queue at zero")
        let countBeforeConflict = plays.count
        send("Play", ["editionId": "102", "shuffle": true, "trackIndex": 1, "trackId": "502"])
        check(plays.count == countBeforeConflict, "Shuffle cannot conflict with a selected starting track")
        send("Library", ["libraryId": "8"])
        check((state["detail"] as? [String: Any])?.isEmpty == true && editions().isEmpty && !scanComplete(), "Library switch clears details, albums and completed scan")
        service.emptyRefresh = true; send("Refresh")
        check(editions().isEmpty && scanComplete(), "An empty successful response completes a scan")
        service.emptyRefresh = false; send("Refresh")
        check(selected("104")["canonical"] as? String == "" && selected("101")["preferred"] as? Bool == true, "Library scopes manual matches and edition preferences")
        send("Library", ["libraryId": "7"]); send("Refresh")
        check(selected("104")["canonical"] as? String == "Salival" && selected("102")["preferred"] as? Bool == true, "Choices restored on original library")
        service.failRefresh = true; send("Refresh")
        check(editions().count == 4 && scanComplete(), "Failed refresh preserves successful catalog and scan status")
        service.failRefresh = false; service.deferred = true
        let playsBeforeCancel = plays.count
        send("Tracks", ["editionId": "102"]); send("Cancel")
        check(editions().count == 4 && scanComplete(), "Canceling metadata work keeps the last completed scan")
        send("Library", ["libraryId": "8"])
        service.pending?(.success(service.details))
        check((state["detail"] as? [String: Any])?.isEmpty == true && plays.count == playsBeforeCancel, "Cancelled stale completion cannot cross libraries")
        service.deferred = false
        send("Server", ["serverId": "two"])
        check(!scanComplete(), "Server switch clears completed scan")
        send("Library", ["libraryId": "7"]); send("Refresh")
        check(selected("104")["canonical"] as? String == "" && selected("101")["preferred"] as? Bool == true, "Server scopes manual matches and edition preferences")
        // Recreate the controller using the same isolated preferences, as on app relaunch.
        let reopened = DesktopStudio(defaults: defaults, makeService: { service })
        reopened.publish = { state = $0 }
        reopened.handle(["action": "studioServers"])
        check(state["serverId"] as? String == "two", "Remembered studio server")
        reopened.handle(["action": "studioServer", "serverId": "one"])
        reopened.handle(["action": "studioLibrary", "libraryId": "7"])
        reopened.handle(["action": "studioRefresh"])
        check(selected("104")["canonical"] as? String == "Salival" && selected("102")["preferred"] as? Bool == true, "Edition and matching preferences survive relaunch")
        reopened.handle(["action": "studioTracks", "editionId": "102"])
        let serialized = String(data: try JSONSerialization.data(withJSONObject: state), encoding: .utf8)!
        check(!serialized.contains("private-native-token") && !serialized.contains("plex.direct") &&
              !serialized.contains("/library/parts") && !serialized.contains("/library/metadata"), "Only safe track and cover summaries leave native code")
        service.deferred = true
        reopened.handle(["action": "studioTracks", "editionId": "102"])
        service.pending?(.failure(PlexServiceError("Fixture could not read the album.")))
        let trackError = state["detail"] as? [String: Any]
        check(trackError?["editionId"] as? String == "102" &&
              trackError?["error"] as? String == "Fixture could not read the album.",
              "Inspection errors stay attached to the requested album")
        service.deferred = false
        reopened.handle(["action": "studioReset"])
        check(editions().isEmpty && !scanComplete() && (state["detail"] as? [String: Any])?.isEmpty == true, "Account reset clears cached album access and completed scan")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("iTool-controller-offline-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let offline = StudioOfflineLibrary(directory: root, defaults: defaults, makeTransfer: { StudioOfflineTransfer(fetcher: OfflineAudioFetcher()) })
        service.connected = true
        let localController = DesktopStudio(defaults: defaults, makeService: { service }, offline: offline)
        localController.publish = { state = $0 }
        localController.handle(["action":"studioBudget", "budgetGiB":2])
        check(state["offlineBudgetGiB"] as? Int == 2, "Budget bridge publishes accepted selection")
        localController.handle(["action":"studioBudget", "budgetGiB":999])
        check(offline.budgetGiB == 2, "Budget bridge rejects unsupported choices")
        localController.handle(["action":"studioServers"])
        localController.handle(["action":"studioLibrary", "libraryId":"7"])
        localController.handle(["action":"studioRefresh"])
        localController.handle(["action":"studioDownload", "editionId":"102"])
        waitFor { !offline.busy && offline.entries.count == 1 }
        check(state["offlineSupported"] as? Bool == true && (state["offlineEntries"] as? [[String:Any]])?.count == 1, "Connected download appears in offline UI")
        check((state["offlineStoredBytes"] as? Int64 ?? -1) > 0, "Bridge publishes measured bytes without file paths")
        let offlineID = offline.entries[0].id
        service.connected = false
        localController.handle(["action":"studioReset"])
        var offlinePlayed = false
        localController.playOffline = { entry, tracks in offlinePlayed = entry.id == offlineID && tracks.allSatisfy { $0.url.isFileURL } }
        localController.handle(["action":"studioPlayOffline", "editionId":offlineID])
        waitFor { offlinePlayed && !offline.busy }
        check(state["connected"] as? Bool == false && !scanComplete() && (state["offlineEntries"] as? [[String:Any]])?.count == 1, "Disconnect clears scan status and preserves downloaded album")
        var removedFolder: URL?
        localController.beforeRemoveOffline = { removedFolder = $0 }
        localController.handle(["action":"studioRemoveOffline", "editionId":offlineID])
        waitFor { !offline.busy && offline.entries.isEmpty }
        check(removedFolder?.lastPathComponent == offlineID, "Remove callback targets only the selected saved copy")
        let localJSON = String(data: try JSONSerialization.data(withJSONObject: state), encoding: .utf8)!
        check(!localJSON.contains("private-native-token") && !localJSON.contains("/library/parts"), "Offline state never exposes remote credentials or paths")
        print("Desktop studio controller: \(checks) checks passed")
    }
}
