import CoreFoundation
import Foundation

struct LiveAlbumRequest {
    struct Source {
        struct Manifest: Hashable {
            let date: String
            let version: Int
        }

        let showID: Int
        let sourceID: Int
        let manifest: Manifest
    }

    struct Track {
        let title: String
        let spellings: Set<String>
        let sources: [Source]
    }

    let id: Int
    let title: String
    let tracks: [Track]

    static func integer(_ value: Any?, in range: ClosedRange<Int>) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let value = number.doubleValue
        guard value.isFinite, value.rounded(.towardZero) == value,
              value >= Double(range.lowerBound), value <= Double(range.upperBound) else { return nil }
        return Int(value)
    }

    static func requestID(_ value: Any?) -> Int? { integer(value, in: 1...9_007_199_254_740_991) }

    static func key(_ value: String) -> String {
        value.replacingOccurrences(of: "Æ", with: "ae").replacingOccurrences(of: "æ", with: "ae")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func title(_ value: Any?) -> String? {
        guard let supplied = value as? String, supplied.count <= 300,
              supplied.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let trimmed = supplied.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func parse(_ request: [String: Any], catalog: [String: Any], requireOnDrive: Bool = true) -> LiveAlbumRequest? {
        guard let id = requestID(request["requestId"]), let album = title(request["albumTitle"]),
              let rows = request["tracks"] as? [[String: Any]], (1...25).contains(rows.count),
              let shows = catalog["shows"] as? [[String: Any]] else { return nil }
        var knownShows = [Int: [String: Any]]()
        for show in shows {
            if let id = requestID(show["id"]) { knownShows[id] = show }
        }

        var tracks = [Track]()
        for row in rows {
            guard let song = title(row["title"]), let aliases = row["aliases"] as? [String], aliases.count <= 8,
                  let proposed = row["sources"] as? [[String: Any]], proposed.count <= 6 else { return nil }
            let names = aliases.compactMap { title($0) }
            guard names.count == aliases.count else { return nil }
            let spellings = Set(([song] + names).map(key).filter { !$0.isEmpty })
            guard !spellings.isEmpty else { return nil }
            let sources: [Source] = proposed.compactMap { row in
                guard let showID = requestID(row["showId"]), let sourceID = requestID(row["sourceId"]),
                      let show = knownShows[showID], let date = row["date"] as? String, date == show["date"] as? String,
                      let version = integer(row["version"], in: 0...999),
                      let sources = show["sources"] as? [[String: Any]],
                      let source = sources.first(where: { requestID($0["id"]) == sourceID }),
                      !requireOnDrive || (source["status"] as? String)?.caseInsensitiveCompare("OTD") == .orderedSame,
                      let label = source["version"] as? String,
                      label.range(of: "^V\\.[0-9]{1,3}$", options: .regularExpression) != nil,
                      Int(label.dropFirst(2)) == version else { return nil }
                let songs = show["songs"] as? [String] ?? []
                let setlist = (show["setlist"] as? [[String: Any]] ?? []).compactMap { $0["title"] as? String }
                guard (songs + setlist).contains(where: { spellings.contains(key($0)) }) else { return nil }
                return Source(showID: showID, sourceID: sourceID, manifest: Source.Manifest(date: date, version: version))
            }
            var seen = Set<Source.Manifest>()
            tracks.append(Track(title: song, spellings: spellings,
                                sources: sources.filter { seen.insert($0.manifest).inserted }))
        }
        return LiveAlbumRequest(id: id, title: album, tracks: tracks)
    }
}

struct LiveAlbumUpdate {
    enum Status: String { case preparing, ready, unavailable, cancelled }

    struct Match {
        let index: Int
        let source: LiveAlbumRequest.Source
        let track: LiveTrack

        var summary: [String: Int] {
            ["index": index, "showId": source.showID, "sourceId": source.sourceID]
        }
    }

    let requestID: Int
    let status: Status
    let completed: Int
    let total: Int
    let matches: [Match]

    var summary: [String: Any] {
        ["requestId": requestID, "status": status.rawValue, "completed": completed,
         "total": total, "entries": matches.map(\.summary)]
    }
}

// The existing archive resolver completes on the main queue, as do UI requests.
// This preparation owns its resolver and caches both successful and failed lookups.
final class LiveAlbumPreparation {
    typealias Resolver = (LiveAlbumRequest.Source, @escaping LiveMediaService.TrackCompletion) -> Void
    private let request: LiveAlbumRequest
    private let resolve: Resolver
    private let stopResolver: () -> Void
    private let publish: (LiveAlbumUpdate) -> Void
    private let manifestLimit: Int
    private let timeout: TimeInterval
    private var timer: DispatchWorkItem?
    private var manifests = [LiveAlbumRequest.Source.Manifest: [LiveTrack]]()
    private var matches = [LiveAlbumUpdate.Match]()
    private var usedStreams = Set<URL>()
    private var trackIndex = 0
    private var sourceIndex = 0
    private var finished = false

    var requestID: Int { request.id }

    init(_ request: LiveAlbumRequest, resolve: @escaping Resolver, stopResolver: @escaping () -> Void,
         manifestLimit: Int = 48, timeout: TimeInterval = 75, publish: @escaping (LiveAlbumUpdate) -> Void) {
        self.request = request
        self.resolve = resolve
        self.stopResolver = stopResolver
        self.manifestLimit = manifestLimit
        self.timeout = timeout
        self.publish = publish
    }

    func start() {
        guard timer == nil, !finished else { return }
        let timer = DispatchWorkItem { [weak self] in self?.finish() }
        self.timer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: timer)
        update(.preparing)
        advance()
    }

    func cancel(notify: Bool = true) { finish(cancelled: true, notify: notify) }

    private func advance() {
        while !finished, request.tracks.indices.contains(trackIndex) {
            let track = request.tracks[trackIndex]
            guard track.sources.indices.contains(sourceIndex) else {
                nextTrack()
                continue
            }
            let source = track.sources[sourceIndex]
            sourceIndex += 1
            if let cached = manifests[source.manifest] {
                queueVerifiedTrack(in: cached, for: track, source: source)
            } else if manifests.count < manifestLimit {
                resolve(source) { [weak self] result in
                    guard let self = self, !self.finished else { return }
                    let tracks = (try? result.get()) ?? []
                    self.manifests[source.manifest] = tracks
                    self.queueVerifiedTrack(in: tracks, for: track, source: source)
                    self.advance()
                }
                return
            }
        }
        finish()
    }

    private func queueVerifiedTrack(in tracks: [LiveTrack], for song: LiveAlbumRequest.Track, source: LiveAlbumRequest.Source) {
        guard let actual = Self.verifiedTrack(in: tracks, spellings: song.spellings),
              usedStreams.insert(actual.url).inserted else { return }
        let queued = LiveTrack(number: trackIndex + 1, title: song.title, duration: actual.duration, url: actual.url)
        matches.append(.init(index: trackIndex, source: source, track: queued))
        nextTrack()
    }

    private static func verifiedTrack(in tracks: [LiveTrack], spellings: Set<String>) -> LiveTrack? {
        var found: LiveTrack?
        for track in tracks where spellings.contains(LiveAlbumRequest.key(track.title)) {
            if found != nil { return nil }
            found = track
        }
        return found
    }

    private func nextTrack() {
        trackIndex += 1
        sourceIndex = 0
        if trackIndex < request.tracks.count { update(.preparing) }
    }

    private func finish(cancelled: Bool = false, notify: Bool = true) {
        guard !finished else { return }
        finished = true
        timer?.cancel()
        timer = nil
        stopResolver()
        if notify { update(cancelled ? .cancelled : matches.isEmpty ? .unavailable : .ready) }
    }

    private func update(_ status: LiveAlbumUpdate.Status) {
        publish(.init(requestID: request.id, status: status, completed: trackIndex, total: request.tracks.count,
                      matches: status == .cancelled ? [] : matches))
    }
}
