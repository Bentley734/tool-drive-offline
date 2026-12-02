import Foundation

private struct ShuffleFixture: RandomNumberGenerator {
    var state: UInt64 = 42
    mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state }
}

@main
struct StudioChecks {
    static func main() throws {
        var checks = 0
        func check(_ condition: Bool, _ message: String) {
            precondition(condition, message); checks += 1
        }
        for (raw, canonical) in [("Ænima (pbthal)", "Ænima"), ("Aenima [FLAC]", "Ænima"),
                                 ("Lateralus (Vinyl Rip)", "Lateralus"), ("10,000 Days [FLAC]", "10,000 Days"),
                                 ("Salival (HDCD)", "Salival"), ("Opiate²", "Opiate²"), ("Opiate2 (2022)", "Opiate²"), ("Opiate", "Opiate")] {
            check(StudioDiscography.canonicalTitle(raw) == canonical, raw)
        }
        check(StudioDiscography.canonicalTitle("Opiate 2") == nil, "Ambiguous title needs manual matching")
        check(StudioDiscography.canonicalTitle("Undertow live") == nil, "Do not guess unrelated releases")
        check(StudioDiscography.canonicalTitle("Ænima (unfinished") == nil, "Malformed suffix")
        let key = StudioDiscography.preferenceKey(server: "a", library: "b", item: "c", kind: "preferred")
        check(key != StudioDiscography.preferenceKey(server: "b", library: "a", item: "c", kind: "preferred"), "Server scoping")
        check(key != StudioDiscography.preferenceKey(server: "a", library: "d", item: "c", kind: "preferred"), "Library scoping")
        func data(_ rows: [[String: Any]], section: String = "7") throws -> Data {
            try JSONSerialization.data(withJSONObject: ["MediaContainer": ["librarySectionID": section, "Metadata": rows]])
        }
        let rows: [[String: Any]] = [
            ["type": "album", "ratingKey": "1", "parentTitle": "TOOL", "title": "Ænima (pbthal)"],
            ["type": "album", "ratingKey": "2", "parentTitle": "Other", "albumArtist": "Tool", "title": "Ænima [CD]"],
            ["type": "album", "ratingKey": "3", "parentTitle": "Puscifer", "title": "Ænima"],
            ["type": "album", "ratingKey": "4", "parentTitle": "TOOL tribute", "title": "Lateralus"],
            ["type": "album", "ratingKey": "5", "parentTitle": "TOOL", "title": "Unknown edition"],
            ["type": "album", "ratingKey": "6", "parentTitle": "TOOL", "title": "Opiate²", "librarySectionID": "8"]]
        let editions = try PlexParser.studioEditions(data(rows), sectionID: "7")
        check(editions.map(\.id) == ["1", "2", "5"], "Exact TOOL artist/album artist and section filtering")
        check(editions[0].originalTitle == "Ænima (pbthal)", "Original title")
        check(editions[0].originalMetadata["ratingKey"] as? String == "1", "Original metadata")
        let thumb = "/library/metadata/1/thumb"
        check(PlexParser.studioCoverPath(thumb, editionID: "1") == thumb, "Unversioned Plex thumbnail path")
        check(PlexParser.studioCoverPath(thumb + "/1731253000", editionID: "1") == thumb + "/1731253000",
              "Versioned Plex thumbnail path")
        for invalid in ["/library/metadata/2/thumb", "https://fixture.plex.direct" + thumb, "//fixture.plex.direct" + thumb,
                        thumb + "?X-Plex-Token=fixture", thumb + "#fragment", thumb + "/..",
                        thumb + "/%31", thumb + "/١", thumb + "/", thumb + "/1/2", thumb + "/123456789012345678901"] {
            check(PlexParser.studioCoverPath(invalid, editionID: "1") == nil, "Reject noncanonical Plex cover path")
        }
        check(PlexParser.studioCoverPath("/library/metadata/١/thumb", editionID: "١") == nil, "Plex cover IDs are ASCII decimal")
        let foreign = try PlexParser.studioEditions(data(rows, section: "8"), sectionID: "7")
        check(foreign.isEmpty, "Container section")
        let edition = editions[0]
        func track(_ id: String, disc: Int, number: Int, parent: String = "1", path: String = "/library/parts/42/1/audio.flac") -> [String: Any] {
            ["type": "track", "ratingKey": id, "parentRatingKey": parent, "parentIndex": disc, "index": number,
             "title": id, "Media": [["Part": [["key": path]]]]]
        }
        let base = URL(string: "https://example.plex.direct:32400")!
        let result = try PlexParser.studioPlayback(data([track("11", disc: 2, number: 1), track("10", disc: 1, number: 1)]), edition: edition, sectionID: "7", serverURL: base, token: "test-token")
        check(result.tracks.map(\.title) == ["10", "11"], "Multi-disc order")
        check(result.tracks.map(\.number) == [1, 2], "Unique queue positions")
        check(!String(describing: result.summary).contains("test-token"), "Credentials stay native")
        for bad in [[track("10", disc: 1, number: 1, parent: "99")],
                    [track("10", disc: 1, number: 1, path: "/../secret.flac")],
                    [track("10", disc: 1, number: 1), track("11", disc: 1, number: 1)],
                    [track("10", disc: 0, number: 1)]] {
            do {
                _ = try PlexParser.studioPlayback(data(bad), edition: edition, sectionID: "7", serverURL: base, token: "test-token")
                preconditionFailure("Invalid studio tracks accepted")
            } catch { checks += 1 }
        }
        var foreignTrack = track("10", disc: 1, number: 1)
        foreignTrack["librarySectionID"] = "8"
        do {
            _ = try PlexParser.studioPlayback(data([track("11", disc: 1, number: 2), foreignTrack]), edition: edition, sectionID: "7", serverURL: base, token: "test-token")
            preconditionFailure("Partial album accepted after filtering a foreign-library track")
        } catch { checks += 1 }
        let details = try PlexParser.studioDetails(data([track("11", disc: 2, number: 1), track("10", disc: 1, number: 1)]), edition: edition, sectionID: "7", serverURL: base, token: "private-details-token")
        check(details.tracks.map(\.id) == ["10", "11"], "Original track IDs follow disc order")
        check(details.tracks.map(\.disc) == [1, 2] && details.tracks.map(\.number) == [1, 1], "Original disc/track positions preserved alongside queue positions")
        check(details.tracks[1].originalMetadata["ratingKey"] as? String == "11", "Original track metadata retained")
        let summary = String(data: try JSONSerialization.data(withJSONObject: details.summary(editionID: edition.id)), encoding: .utf8)!
        check(!summary.contains("private-details-token") && !summary.contains("plex.direct") && !summary.contains("/library/parts"), "Details never serialize credentials or media paths")
        var quality = track("12", disc: 1, number: 1)
        quality["Media"] = [["audioCodec": "flac", "bitDepth": 24, "audioSampleRate": 96000,
                             "Part": [["key": "/library/parts/42/1/audio.flac"]]]]
        let qualityDetails = try PlexParser.studioDetails(data([quality]), edition: edition, sectionID: "7", serverURL: base, token: "private-details-token")
        check(qualityDetails.tracks[0].codec == "flac" && qualityDetails.tracks[0].bitDepth == 24 && qualityDetails.tracks[0].sampleRate == 96000, "Audio quality metadata preserved")
        check(qualityDetails.tracks[0].summary(index: 0)["durationSeconds"] == nil, "Unknown duration stays unknown")
        let fear = StudioEdition(id: "12", originalTitle: "Fear Inoculum", artist: "TOOL", albumArtist: "", originalMetadata: [:])
        var interlude = track("23", disc: 1, number: 0, parent: fear.id)
        interlude["title"] = "Litanie contre la Peur"
        interlude.removeValue(forKey: "index")
        let digitalEdition = try data([interlude, track("22", disc: 1, number: 2, parent: fear.id),
                                       track("21", disc: 1, number: 1, parent: fear.id)])
        let digitalDetails = try PlexParser.studioDetails(digitalEdition, edition: fear, sectionID: "7", serverURL: base, token: "fixture")
        check(digitalDetails.tracks.map(\.id) == ["21", "22", "23"], "Inspection shows tracks with missing positions after numbered tracks")
        check(digitalDetails.tracks.last?.title == "Litanie contre la Peur" && digitalDetails.playbackIssue != nil,
              "Viewing a digital edition remains available when playback metadata is incomplete")
        let unsupportedEdition = try data([track("21", disc: 1, number: 1, parent: fear.id, path: "/library/parts/32/1/audio.unknown")])
        let unsupportedDetails = try PlexParser.studioDetails(unsupportedEdition, edition: fear, sectionID: "7", serverURL: base, token: "fixture")
        check(unsupportedDetails.tracks.first?.id == "21" && unsupportedDetails.playbackIssue != nil, "Unsupported audio remains visible during inspection")
        for details in [digitalDetails, unsupportedDetails] {
            do { _ = try details.playback(); preconditionFailure("Invalid studio playback accepted") }
            catch { checks += 1 }
        }
        let selectedIndex = try details.validatedStartIndex(1, trackID: "11")
        check(selectedIndex == 1, "Selected original track starts at requested queue position")
        for (index, id) in [(1, "10"), (-1, "10"), (2, "11")] {
            do { _ = try details.validatedStartIndex(index, trackID: id); preconditionFailure("Stale selection accepted") }
            catch { checks += 1 }
        }
        var rng = ShuffleFixture()
        let originals = (0..<12).map { LiveTrack(number: $0 + 1, title: "Track \($0)", duration: Double($0), url: URL(fileURLWithPath: "/fixture/\($0).flac")) }
        let shuffled = StudioDiscography.shuffledQueue(originals, using: &rng)
        check(Set(shuffled.map(\.url)) == Set(originals.map(\.url)) && shuffled.count == originals.count, "Shuffle keeps each original audio URL exactly once")
        check(shuffled.map(\.number) == Array(1...12), "Shuffled queue positions remain sequential")
        check(shuffled.map(\.title) != originals.map(\.title), "Seeded fixture exercises reordered playback")
        check(shuffled.allSatisfy { item in originals.contains { $0.url == item.url && $0.title == item.title && $0.duration == item.duration } }, "Shuffle keeps title and duration paired with audio")
        check(originals.map(\.number) == Array(1...12) && originals[0].title == "Track 0", "Original queue untouched")
        check(StudioDiscography.shuffledQueue([], using: &rng).isEmpty && StudioDiscography.shuffledQueue([originals[0]], using: &rng).count == 1, "Empty and single-track shuffle")
        let shuffledResult = try details.shuffledPlayback()
        let originalPlayback = try details.playback()
        check(shuffledResult.tracks.map(\.title).sorted() == originalPlayback.tracks.map(\.title).sorted(), "Plex shuffle retains every track")
        check(details.tracks.map(\.id) == ["10", "11"], "Plex shuffle leaves original discography metadata intact")
        print("Studio: \(checks) checks passed")
    }
}
