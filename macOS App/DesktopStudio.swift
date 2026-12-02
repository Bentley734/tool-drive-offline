import Foundation

protocol DesktopStudioService: AnyObject {
    var status: PlexStatus { get }
    @discardableResult func cancelSearch() -> Bool
    func refreshServers(_ completion: @escaping (Result<[PlexServer], Error>) -> Void)
    func selectServer(id: String) throws
    func refreshLibraries(_ completion: @escaping (Result<[PlexLibrary], Error>) -> Void)
    func selectLibrary(id: String) throws
    func studioAlbums(completion: @escaping (Result<[StudioEdition], Error>) -> Void)
    func studioAlbumDetails(edition: StudioEdition, completion: @escaping (Result<StudioAlbumDetails, Error>) -> Void)
    func studioCover(edition: StudioEdition, serverID: String, libraryID: String, operation: PlexRequestOperation) throws -> Data
}

extension PlexService: DesktopStudioService {}

struct DesktopArtworkTarget {
    let reference: String
    let server: String
    let library: String
    let title: String
}

// A separate native session: album choices never select or cancel the Live library.
final class DesktopStudio {
    private let defaults: UserDefaults
    private let makeService: () -> DesktopStudioService
    private var service: DesktopStudioService
    private let offline: StudioOfflineLibrary?
    var playOffline: ((StudioOfflineEntry, [LiveTrack]) -> Void)?
    var beforeRemoveOffline: ((URL) -> Void)?
    private var servers = [PlexServer]()
    private var libraries = [PlexLibrary]()
    private var editions = [StudioEdition]()
    private var detail: [String: Any] = [:]
    private var scanComplete = false
    private var coverRevision = 0
    private var coverRequests = [String: (editionID: String, operation: PlexRequestOperation)]()
    private let coverWork: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .utility
        return queue
    }()
    private var generation = 0
    private var busy = false
    private var message = "Sign in through Plex, then refresh album servers."
    var publish: (([String: Any]) -> Void)?
    var publishCover: (([String: String]) -> Void)?
    var play: ((PlexSearchResult, Int) -> Void)?
    private(set) var playbackArtworkTarget: DesktopArtworkTarget?

    init(defaults: UserDefaults = .standard, makeService: @escaping () -> DesktopStudioService = {
        PlexService(version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "3.0.0",
                    libraryPreferencePrefix: "iTool.studio.library.")
    }, offline: StudioOfflineLibrary? = nil) {
        self.offline = offline
        self.defaults = defaults; self.makeService = makeService; service = makeService()
        offline?.onChange = { [weak self] in self?.state() }
    }
    private func key(_ item: String, _ kind: String) -> String {
        StudioDiscography.preferenceKey(server: service.status.selectedServerID ?? "",
            library: service.status.selectedLibraryID ?? "", item: item, kind: kind)
    }
    private func canonical(_ edition: StudioEdition) -> String? {
        defaults.string(forKey: key(edition.id, "match")) ?? StudioDiscography.canonicalTitle(edition.originalTitle)
    }
    private func preferred(_ title: String) -> String? {
        let group = editions.filter { canonical($0) == title }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
        let remembered = defaults.string(forKey: key(title, "preferred"))
        return group.first { $0.id == remembered }?.id ?? group.first?.id
    }
    func artworkTargets() -> [DesktopArtworkTarget] {
        var targets = [DesktopArtworkTarget]()
        if let server = service.status.selectedServerID, let library = service.status.selectedLibraryID {
            for title in StudioDiscography.titles where editions.contains(where: { canonical($0) == title }) {
                targets.append(DesktopArtworkTarget(reference: "online:" + server + ":" + library + ":" + title, server: server, library: library, title: title))
            }
        }
        for entry in offline?.entries ?? [] {
            if let title = entry.canonicalTitle {
                targets.append(DesktopArtworkTarget(reference: "offline:" + entry.id, server: entry.identity.server, library: entry.identity.library, title: title))
            }
        }
        return targets
    }
    func state() {
        let status = service.status
        publish?(["connected": status.connected, "scanComplete": scanComplete, "coverRevision": coverRevision,
            "busy": busy || (offline?.busy ?? false), "message": message, "detail": detail,
            "offlineSupported": offline != nil,
            "offlineBudgetGiB": offline?.budgetGiB ?? 0,
            "offlineStoredBytes": offline?.storedBytes ?? -1,
            "offlineBusy": offline?.busy ?? false, "offlineProgress": offline?.progress ?? 0,
            "offlineMessage": offline?.message ?? "", "offlineActivity": offline?.activity ?? "",
            "offlineCanCancel": offline?.canCancel ?? false,
            "offlineEntries": offline?.entries.map { entry -> [String: Any] in
                ["id": entry.id, "title": entry.title, "originalTitle": entry.originalTitle,
                 "tracks": entry.tracks.count, "bytes": entry.bytes,
                 "available": !(offline?.unavailableIDs.contains(entry.id) ?? true)]
            } ?? [],
            "serverId": status.selectedServerID ?? "", "libraryId": status.selectedLibraryID ?? "",
            "servers": servers.map { ["id": $0.id, "name": $0.name] },
            "libraries": libraries.map { ["id": $0.id, "name": $0.name] },
            "editions": editions.map { edition -> [String: Any] in
                let title = canonical(edition)
                return ["id": edition.id, "originalTitle": edition.originalTitle, "canonical": title ?? "",
                        "hasCover": edition.coverPath != nil,
                        "preferred": title.map { preferred($0) == edition.id } ?? false,
                        "downloaded": offline?.entries.contains(where: { $0.identity.server == status.selectedServerID && $0.identity.library == status.selectedLibraryID && $0.identity.album == edition.id }) ?? false]
            }])
    }
    private func begin(_ text: String) -> Int {
        generation += 1; service.cancelSearch(); busy = true; message = text; state(); return generation
    }
    private func finish<T>(_ result: Result<T, Error>, _ id: Int, _ success: (T) throws -> Void) {
        guard id == generation else { return }
        busy = false
        do { try success(result.get()) } catch { message = error.localizedDescription }
        state()
    }
    private func clearAlbumScan() {
        editions = []; detail = [:]; scanComplete = false
        invalidateCovers()
    }
    private func invalidateCovers() {
        coverRevision += 1
        cancelCovers()
    }
    private func cancelCovers() {
        let canceled = coverRequests
        coverRequests.removeAll()
        coverWork.cancelAllOperations()
        for (requestID, cover) in canceled {
            cover.operation.cancel()
            publishCover?(["editionId": cover.editionID, "requestId": requestID, "image": ""])
        }
    }
    private func loadCover(_ request: [String: Any]) {
        guard let requestID = request["requestId"] as? String, (1...12).contains(requestID.utf8.count),
              requestID.utf8.allSatisfy({ (48...57).contains($0) }),
              let editionID = request["editionId"] as? String, (1...20).contains(editionID.utf8.count),
              editionID.utf8.allSatisfy({ (48...57).contains($0) }), coverRequests[requestID] == nil else { return }
        let status = service.status
        guard coverRequests.count < coverWork.maxConcurrentOperationCount, scanComplete, status.connected,
              let server = status.selectedServerID, let library = status.selectedLibraryID,
              let edition = editions.first(where: { $0.id == editionID && $0.coverPath != nil }) else {
            publishCover?(["editionId": editionID, "requestId": requestID, "image": ""])
            return
        }
        let operation = PlexRequestOperation()
        coverRequests[requestID] = (editionID, operation)
        let service = self.service
        coverWork.addOperation { [weak self] in
            let thumbnail = try? StudioArtworkStore.thumbnail(service.studioCover(
                edition: edition, serverID: server, libraryID: library, operation: operation), remote: true)
            let image = thumbnail.map { "data:image/jpeg;base64," + $0.base64EncodedString() } ?? ""
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.coverRequests[requestID]?.operation === operation else { return }
                self.coverRequests.removeValue(forKey: requestID)
                self.publishCover?(["editionId": editionID, "requestId": requestID, "image": image])
            }
        }
    }
    private func loadLibraries() {
        libraries = []; clearAlbumScan()
        let id = begin("Finding album music libraries…")
        service.refreshLibraries { [weak self] result in
            self?.finish(result, id) { list in
                self?.libraries = list; self?.message = list.isEmpty ? "No music libraries found." : "Choose an album library, then refresh albums."
            }
        }
    }
    func handle(_ request: [String: Any]) {
        guard let action = request["action"] as? String else { return }
        if action == "studioReset" {
            offline?.cancelDownload()
            generation += 1; service.cancelSearch(); service = makeService()
            busy = false; servers = []; libraries = []; clearAlbumScan()
            message = "Refresh album servers after signing in through Plex."; state(); return
        }
        if action == "studioCover" { loadCover(request); return }
        if action == "studioCancel" { cancelCovers(); offline?.cancelVerification(); generation += 1; service.cancelSearch(); busy = false; state(); return }
        if action == "studioStatus" { offline?.refresh(); state(); return }
        if action == "studioBudget", let value = request["budgetGiB"] as? Int { offline?.setBudgetGiB(value); return }
        if action == "studioCancelDownload" { offline?.cancel(); return }
        guard !busy, offline?.busy != true else { return }
        if action == "studioPlayOffline", let id = request["editionId"] as? String {
            let requestGeneration = generation
            offline?.play(id) { [weak self] result in
                guard let self = self, self.generation == requestGeneration else { return }
                if case .success(let (entry, tracks)) = result { self.playOffline?(entry, request["shuffle"] as? Bool == true ? StudioDiscography.shuffledQueue(tracks) : tracks) }
            }
            return
        }
        if action == "studioRemoveOffline", let id = request["editionId"] as? String {
            offline?.remove(id) { [weak self] directory in self?.beforeRemoveOffline?(directory) }
            return
        }
        do {
            switch action {
            case "studioServers":
                generation += 1; service.cancelSearch(); service = makeService()
                servers = []; libraries = []; clearAlbumScan()
                guard service.status.connected else { message = "Sign in through Plex first, then refresh album servers."; state(); return }
                let id = begin("Finding album servers…")
                service.refreshServers { [weak self] result in
                    guard let self = self else { return }
                    self.finish(result, id) { list in
                        self.servers = list
                        let preferred = self.defaults.string(forKey: "iTool.studio.preferredServer")
                        if let server = list.first(where: { $0.id == preferred }) ?? list.first {
                            try self.service.selectServer(id: server.id)
                            self.loadLibraries()
                        } else { self.message = "No Plex servers found." }
                    }
                }
            case "studioServer":
                guard let server = request["serverId"] as? String, server != service.status.selectedServerID,
                      servers.contains(where: { $0.id == server }) else { return }
                try service.selectServer(id: server)
                defaults.set(server, forKey: "iTool.studio.preferredServer")
                loadLibraries()
            case "studioLibrary":
                guard let library = request["libraryId"] as? String, library != service.status.selectedLibraryID,
                      libraries.contains(where: { $0.id == library }) else { return }
                try service.selectLibrary(id: library); clearAlbumScan(); message = "Album library selected. Refresh albums."; state()
            case "studioRefresh":
                let id = begin("Reading TOOL albums and Salival…")
                service.studioAlbums { [weak self] result in
                    self?.finish(result, id) { list in
                        self?.editions = list; self?.detail = [:]; self?.scanComplete = true
                        self?.invalidateCovers()
                        self?.message = "\(list.count) TOOL editions found."
                    }
                }
            case "studioMatch", "studioPrefer", "studioPlay", "studioTracks", "studioDownload":
                guard let editionID = request["editionId"] as? String, let edition = editions.first(where: { $0.id == editionID }) else { return }
                let title = request["title"] as? String ?? ""
                if action == "studioMatch" {
                    guard title.isEmpty || StudioDiscography.titles.contains(title) else { return }
                    defaults.set(title.isEmpty ? nil : title, forKey: key(edition.id, "match")); state()
                } else if action == "studioPrefer" {
                    guard canonical(edition) == title else { return }
                    defaults.set(edition.id, forKey: key(title, "preferred")); state()
                } else {
                    if request["trackIndex"] != nil && request["trackIndex"] as? Int == nil { throw PlexServiceError("Choose a valid album track.") }
                    let shuffle = request["shuffle"] as? Bool == true
                    guard !shuffle || request["trackIndex"] == nil else { throw PlexServiceError("Choose shuffle or a starting track.") }
                    let requestedIndex = request["trackIndex"] as? Int ?? 0
                    guard requestedIndex >= 0 else { throw PlexServiceError("Choose a valid album track.") }
                    detail = [:]
                    let id = begin(action == "studioTracks" ? "Reading \(edition.originalTitle)…" : "Opening \(edition.originalTitle)…")
                    service.studioAlbumDetails(edition: edition) { [weak self] result in
                        guard let self = self, id == self.generation else { return }
                        if action == "studioTracks", case let .failure(error) = result {
                            self.detail = ["editionId": edition.id, "title": edition.originalTitle,
                                           "error": error.localizedDescription]
                        }
                        self.finish(result, id) { [weak self] details in
                            guard details.tracks.indices.contains(requestedIndex) else { throw PlexServiceError("That album track is no longer available. Refresh the tracklist.") }
                            if request["trackIndex"] != nil && details.tracks[requestedIndex].id != request["trackId"] as? String {
                                throw PlexServiceError("That tracklist has changed. Refresh the album tracks before playing.")
                            }
                            self?.detail = details.summary(editionID: edition.id)
                            if action == "studioDownload" {
                                guard let self = self, let server = self.service.status.selectedServerID,
                                      let library = self.service.status.selectedLibraryID, let offline = self.offline else { throw PlexServiceError("Choose a studio server and library first.") }
                                let input = try details.offlineRequest(identity: StudioAlbumIdentity(server: server, library: library, album: edition.id), edition: edition, canonicalTitle: self.canonical(edition))
                                offline.download(input)
                            } else if action == "studioTracks" { self?.message = "\(details.tracks.count) tracks · \(edition.originalTitle)" }
                            else {
                                if let self = self, let server = self.service.status.selectedServerID, let library = self.service.status.selectedLibraryID, let title = self.canonical(edition) {
                                    self.playbackArtworkTarget = DesktopArtworkTarget(reference: "", server: server, library: library, title: title)
                                } else { self?.playbackArtworkTarget = nil }
                                let playback = try shuffle ? details.shuffledPlayback() : details.playback()
                                self?.message = "Playing \(edition.originalTitle)."
                                self?.play?(playback, requestedIndex)
                            }
                        }
                    }
                }
            default: break
            }
        } catch { busy = false; message = error.localizedDescription; state() }
    }
}
