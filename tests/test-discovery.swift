import Foundation

@main
struct DiscoveryChecks {
    struct Fixture: Decodable {
        let name: String
        let shows: [DiscoveryShow]
        let savedIDs: [Int]
        let expectedIDs: [Int]
    }
    struct Catalog: Decodable { let shows: [DiscoveryShow] }
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        var checks = 0
        func check(_ value: Bool, _ label: String) { precondition(value, label); checks += 1 }
        let fixtures = try JSONDecoder().decode([Fixture].self, from: Data(contentsOf: root.appendingPathComponent("tests/discovery-fixtures.json")))
        for fixture in fixtures {
            let index = DiscoveryIndex(shows: fixture.shows)
            check(index.recommendations(savedIDs: Set(fixture.savedIDs)).map(\.id) == fixture.expectedIDs, fixture.name)
        }
        let base = DiscoveryIndex(shows: fixtures[0].shows)
        check(base.performances(of: "aenema").map(\.id) == [1, 2], "Æ and case normalization")
        check(base.performances(of: "aen").isEmpty, "Exact titles, not substrings")
        check(base.recommendations(savedIDs: [1])[0].reasons.contains { $0.contains("Shares Aenema") }, "Shared-song explanation")
        check(base.recommendations(savedIDs: [1])[0].reasons.contains("From a year in your saved shows"), "Year explanation")
        check(base.recommendations(savedIDs: [1])[0].score == 11, "Deterministic score")
        check(base.recommendations(savedIDs: [], limit: 1).count == 1, "Limit")
        check(base.recommendations(savedIDs: [], limit: -1).isEmpty, "Invalid limit")
        check(DiscoveryIndex(shows: []).recommendations(savedIDs: []).isEmpty, "Empty catalog")
        check(DiscoveryIndex(shows: fixtures[0].shows + fixtures[0].shows).songs.first { $0.id == "aenema" }?.count == 2, "Duplicate show identity")
        let dup = DiscoveryIndex(shows: fixtures[4].shows)
        check(dup.performances(of: "sober").count == 2, "Repeated setlist entries count once per show")
        let wrongRating = DiscoveryShow(id: 9, date: "2000-01-01", venue: "Fixture", songs: [], sources: [DiscoverySource(status: "OTD", rating: nil), DiscoverySource(status: "Unknown", rating: 10)])
        let unrated = DiscoveryIndex(shows: [wrongRating]).recommendations(savedIDs: [])
        check(unrated[0].score == 0 && unrated[0].reasons[0].contains("unrated"), "Only on-drive ratings contribute")
        for (title, variants) in DiscoveryIndex.aliasGroups {
            let raw = [title] + variants
            let index = DiscoveryIndex(shows: raw.enumerated().map { offset, value in
                DiscoveryShow(id: 100 + offset, date: "2001-01-01", venue: "Aliases", songs: [value, title], sources: [DiscoverySource(status: "OTD", rating: 8)])
            })
            check(index.songs.count == 1 && index.songs[0].title == title, "Canonical display for \(title)")
            check(raw.allSatisfy { index.performances(of: $0).count == raw.count }, "Exact aliases and per-show deduplication for \(title)")
            check(Set(index.spellings(of: title)) == Set(raw), "Original spellings retained for \(title)")
            check(variants.allSatisfy { DiscoveryIndex.matches(title, query: $0) }, "Alias searches for \(title)")
        }
        check(DiscoveryIndex.matches("Forty Six & 2", query: "46 and"), "Partial alias search finds canonical song")
        check(DiscoveryIndex.key("Parabol") != DiscoveryIndex.key("Parabola") && DiscoveryIndex.key("Ænema") != DiscoveryIndex.key("Ænima"), "Distinct song and album titles remain distinct")
        check(DiscoveryIndex.key("Pushit (Salival)") != DiscoveryIndex.key("Pushit") && DiscoveryIndex.key("Opiate²") != DiscoveryIndex.key("Opiate"), "Edition/live suffixes and Opiate² remain distinct")
        let aliasSeeds = [DiscoveryShow(id: 100, date: "2001-01-01", venue: "Seed", songs: ["Jerk-Off", "Jerk Off"], sources: [DiscoverySource(status: "OTD", rating: 8)]), DiscoveryShow(id: 101, date: "2001-02-01", venue: "Pick", songs: ["Jerk Off", "Jerk-Off"], sources: [DiscoverySource(status: "OTD", rating: 8)])]
        check(DiscoveryIndex(shows: aliasSeeds).recommendations(savedIDs: [100])[0].score == 11, "Aliases do not inflate shared-song recommendation score")
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: root.appendingPathComponent("catalog.json")))
        let actual = DiscoveryIndex(shows: catalog.shows)
        check(catalog.shows.count == 1299 && !actual.songs.isEmpty, "Bundled catalog indexed")
        let seeds = [[], Array(catalog.shows.prefix(1).map(\.id)), Array(catalog.shows.prefix(10).map(\.id))]
        let scenarios = seeds.map { saved -> [String: Any] in
            let picks = actual.recommendations(savedIDs: Set(saved))
            return ["savedIDs": saved, "ids": picks.map(\.id), "scores": picks.map(\.score)]
        }
        let songQueries = ["Sober", "Ænema", "Aenema", "sóber", "Sober (live)"] + DiscoveryIndex.aliasGroups.flatMap { [$0.0] + $0.1 }
        let performances = Dictionary(uniqueKeysWithValues: songQueries.map { ($0, actual.performances(of: $0).map(\.id)) })
        if CommandLine.arguments.count > 2 {
            let output: [String: Any] = ["scenarios": scenarios, "performances": performances, "aliasGroups": DiscoveryIndex.aliasGroups.map { [$0.0, $0.1] as [Any] }, "spellings": Dictionary(uniqueKeysWithValues: songQueries.map { ($0, actual.spellings(of: $0)) })]
            try JSONSerialization.data(withJSONObject: output, options: [.sortedKeys]).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
        }
        check(actual.performances(of: "Sober").first?.date == actual.performances(of: "Sober").map(\.date).min(), "Performance date order")
        print("Native discovery: \(checks) checks passed; \(actual.songs.count) indexed song titles")
    }
}
