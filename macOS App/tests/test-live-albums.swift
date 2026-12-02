import Foundation

@main
struct LiveAlbumsChecks {
    private static let firstDate = "2001-01-02"
    private static let secondDate = "2002-01-02"
    private static let thirdDate = "2003-01-02"
    private static let requestID = 1_784_600_000_123

    private static func check(_ value: @autoclosure () -> Bool, _ message: String) {
        precondition(value(), message)
    }

    private static func row(_ title: String, _ aliases: [String] = [], _ sources: [[String: Any]] = []) -> [String: Any] {
        ["title": title, "aliases": aliases, "sources": sources]
    }

    private static func source(_ show: Int, _ id: Int, _ date: String, _ version: Int = 1) -> [String: Any] {
        ["showId": show, "sourceId": id, "date": date, "version": version]
    }

    private static func request(_ tracks: [[String: Any]]) -> [String: Any] {
        ["requestId": requestID, "albumTitle": "Ænima", "tracks": tracks]
    }

    private static func catalogSource(_ id: Int, _ status: String = "OTD") -> [String: Any] {
        ["id": id, "status": status, "version": "V.01"]
    }

    private static var catalog: [String: Any] {
        ["shows": [
            ["id": 11, "date": firstDate, "songs": ["Aenema", "Jerk-Off"], "sources": [catalogSource(101), catalogSource(102, "Unconfirmed")]],
            ["id": 21, "date": secondDate, "setlist": [["title": "Ænema"], ["title": "Jerk Off"]], "sources": [catalogSource(201)]],
            ["id": 31, "date": thirdDate, "songs": ["Aenema"], "sources": [catalogSource(301)]]
        ]]
    }

    private static func audio(_ title: String, _ track: Int, _ date: String = secondDate) -> LiveTrack {
        LiveTrack(number: track, title: title, duration: 300,
                  url: URL(string: "https://tooldriveproject.net/mp3_2.0/\(date.prefix(4))/tool\(date).v1/tool\(date).v1.t\(track).mp3")!)
    }

    private static func parse(_ rows: [[String: Any]]) -> LiveAlbumRequest {
        LiveAlbumRequest.parse(request(rows), catalog: catalog)!
    }

    static func main() {
        let duplicate = source(11, 101, firstDate)
        let valid = source(21, 201, secondDate)
        let unconfirmed = source(11, 102, firstDate)
        let missing = source(31, 301, thirdDate)
        let titles = ["Ænema", "Useful Idiot", "Jerk-Off"]
        check(LiveAlbumRequest.key("  ÆNÉMA   (Pt. 1) ") == "aenema (pt. 1)", "Title folding preserves punctuation")
        check(LiveAlbumRequest.key("Jerk-Off") != LiveAlbumRequest.key("Jerk Off"), "Punctuation may differ only through an alias")
        check(LiveAlbumRequest.requestID(true) == nil && LiveAlbumRequest.requestID("11") == nil &&
              LiveAlbumRequest.requestID(9007199254740992) == nil && LiveAlbumRequest.requestID(2.5) == nil, "Strict bridge integers")
        check(LiveAlbumRequest.parse(request([]), catalog: catalog) == nil, "Empty request rejected")
        check(LiveAlbumRequest.parse(request(Array(repeating: row("Too many"), count: 26)), catalog: catalog) == nil, "Track count bounded")
        check(LiveAlbumRequest.parse(request([row("Too many", Array(repeating: "Alias", count: 9))]), catalog: catalog) == nil, "Alias count bounded")
        check(LiveAlbumRequest.parse(request([row("Too many", [], Array(repeating: valid, count: 7))]), catalog: catalog) == nil, "Candidate count bounded")
        check(parse([row("Wrong song", [], [valid])]).tracks[0].sources.isEmpty, "Candidate must have catalog evidence for the song")
        check(parse([row("Ænema", [], [unconfirmed, source(11, 201, firstDate), source(21, 201, firstDate), source(21, 201, secondDate, 2), valid, valid])])
            .tracks[0].sources.map(\.sourceID) == [201], "Catalog identity, date, version, availability and duplicates checked")
        let plexOnly = request([row("Ænema", [], [unconfirmed, source(11, 102, secondDate), source(11, 102, firstDate, 5)])])
        check(LiveAlbumRequest.parse(plexOnly, catalog: catalog, requireOnDrive: false)?.tracks[0].sources.map(\.sourceID) == [102],
              "Plex accepts a non-drive source while requiring its exact catalog date and version")

        let plan = parse([row(titles[0], [], [missing, duplicate, valid]), row(titles[1]), row(titles[2], ["Jerk Off"], [duplicate, valid])])
        var fetched = [Int](), events = [LiveAlbumUpdate](), stopped = 0
        let preparation = LiveAlbumPreparation(plan, resolve: { source, completion in
            fetched.append(source.sourceID)
            switch source.sourceID {
            case 101: completion(.success([audio("Ænema", 1, firstDate), audio("Aenema", 2, firstDate), audio("Jerk Off (live)", 3, firstDate)]))
            case 201: completion(.success([audio("Jerk Off", 8), audio(" ÆNÉMA ", 10), audio("Ænema (live)", 11)]))
            default: completion(.failure(UpdateError("fixture unavailable")))
            }
        }, stopResolver: { stopped += 1 }, publish: { events.append($0) })
        preparation.start()
        check(fetched == [301, 101, 201], "Try ranked sources and fetch each manifest once")
        check(events.first?.status == .preparing && events.last?.status == .ready && stopped == 1, "Ordered preparation has one terminal state")
        let ready = events.last!
        check(ready.completed == 3 && ready.total == 3 && ready.matches.map(\.index) == [0, 2], "Unverified slot skipped without reordering")
        check(ready.matches.map(\.track.number) == [1, 3] && ready.matches.map(\.track.title) == [titles[0], titles[2]], "Queue keeps canonical album titles and order")
        check(ready.matches.map(\.track.url) == [audio("Ænema", 10).url, audio("Jerk Off", 8).url], "Audio selected by verified title, not resolver numbers")
        check(ready.summary["entries"] as? [[String: Int]] == [
            ["index": 0, "showId": 21, "sourceId": 201], ["index": 2, "showId": 21, "sourceId": 201]
        ], "Only scoped catalog IDs reach the UI")

        var repeated = [LiveAlbumUpdate]()
        let reprise = LiveAlbumPreparation(parse([row("Ænema", [], [valid]), row("Ænema", [], [valid, missing])]),
            resolve: { source, callback in callback(.success([audio("Ænema", 8, source.manifest.date)])) },
            stopResolver: {}, publish: { repeated.append($0) })
        reprise.start()
        check(repeated.last?.matches.map(\.source.sourceID) == [201, 301], "A repeated stream falls back to a different performance")

        var limitedFetch = [Int](), limitedEvents = [LiveAlbumUpdate]()
        let limited = LiveAlbumPreparation(parse([row("Ænema", [], [missing, valid]), row("Ænema", [], [missing, valid])]),
            resolve: { source, callback in
                limitedFetch.append(source.sourceID)
                callback(.failure(UpdateError("bad manifest")))
            }, stopResolver: {}, manifestLimit: 1, publish: { limitedEvents.append($0) })
        limited.start()
        check(limitedFetch == [301] && limitedEvents.last?.status == .unavailable, "Unique fetch budget and failure caching")

        var pending: LiveMediaService.TrackCompletion?
        var cancelled = [LiveAlbumUpdate]()
        let cancellation = LiveAlbumPreparation(parse([row("Ænema", [], [valid])]), resolve: { _, callback in pending = callback },
                                                stopResolver: {}, publish: { cancelled.append($0) })
        cancellation.start()
        cancellation.cancel()
        pending?(.success([audio("Ænema", 8)]))
        check(cancelled.map(\.status) == [.preparing, .cancelled] && cancelled.last?.matches.isEmpty == true, "Cancellation ignores stale completion")

        var timedEvents = [LiveAlbumUpdate]()
        let timed = LiveAlbumPreparation(parse([row("Ænema", [], [valid]), row("Ænema", [], [missing])]),
            resolve: { source, callback in
                if source.sourceID == 201 { callback(.success([audio("Ænema", 8)])) }
                else { pending = callback }
            }, stopResolver: {}, timeout: 0.02, publish: { timedEvents.append($0) })
        timed.start()
        let until = Date().addingTimeInterval(1)
        while timedEvents.last?.status == .preparing && Date() < until {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        pending?(.success([audio("Ænema", 9, thirdDate)]))
        check(timedEvents.last?.status == .ready && timedEvents.last?.matches.map(\.index) == [0], "Deadline plays verified subset and drops late result")
        print("PASS macOS Live Albums: scope, titles, duplicate rejection, ordering, caching, bounds and cancellation")
    }
}
