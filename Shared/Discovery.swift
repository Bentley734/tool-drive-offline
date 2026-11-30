import Foundation

// Pure catalog metadata: no playback URLs, account state, downloads or telemetry.
struct DiscoverySource: Codable {
    let status: String
    let rating: Double?
}

struct DiscoveryShow: Codable, Identifiable {
    let id: Int
    let date: String
    let venue: String
    let songs: [String]
    let sources: [DiscoverySource]
}

struct DiscoveryPick: Identifiable {
    let show: DiscoveryShow
    let score: Double
    let reasons: [String]
    var id: Int { show.id }
}

struct DiscoverySong: Identifiable {
    let id: String
    let title: String
    let count: Int
}

struct DiscoveryIndex {
    private let shows: [DiscoveryShow]
    private let showSongs: [Int: [String]]
    private let bySong: [String: [DiscoveryShow]]
    let songs: [DiscoverySong]
    private let spellingsBySong: [String: [String]]

    static func normalized(_ value: String) -> String {
        value.replacingOccurrences(of: "Æ", with: "ae").replacingOccurrences(of: "æ", with: "ae")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    // Explicit spelling variants only. No fuzzy matching, live/version suffix removal,
    // or inferred studio/live recording associations.
    static let aliasGroups: [(String, [String])] = [
        ("Forty Six & 2", ["Forty Six and 2", "Forty-Six & 2", "46 & 2", "46 and 2"]),
        ("Ticks & Leeches", ["Ticks and Leeches"]),
        ("Jerk-Off", ["Jerk Off"]),
        ("H.", ["H"]),
        ("4°", ["4 Degrees", "Four Degrees"]),
        ("Wings for Marie (Pt 1)", ["Wings for Marie (Pt. 1)", "Wings for Marie (Part 1)"]),
        ("10,000 Days (Wings, Pt 2)", ["10,000 Days (Wings, Pt. 2)", "10,000 Days (Wings, Part 2)"]),
        ("Maynard's Dick", ["Maynard’s Dick"]),
    ]
    private static let canonicalByKey: [String: String] = Dictionary(uniqueKeysWithValues:
        aliasGroups.flatMap { title, variants in ([title] + variants).map { (normalized($0), title) } })

    static func key(_ value: String) -> String {
        let normalized = normalized(value)
        return canonicalByKey[normalized].map(Self.normalized) ?? normalized
    }

    static func displayTitle(_ value: String) -> String { canonicalByKey[normalized(value)] ?? value }

    func spellings(of title: String) -> [String] { spellingsBySong[Self.key(title)] ?? [] }

    static func matches(_ title: String, query: String) -> Bool {
        let query = normalized(query)
        if query.isEmpty { return true }
        let canonical = key(title)
        let variants = aliasGroups.first { key($0.0) == canonical }.map { [$0.0] + $0.1 } ?? [title]
        return variants.contains { normalized($0).contains(query) } || normalized(title).contains(query)
    }

    init(shows supplied: [DiscoveryShow]) {
        var ids = Set<Int>()
        let shows = supplied.filter { ids.insert($0.id).inserted }
        self.shows = shows
        var songRows = [String: [DiscoveryShow]]()
        var titles = [String: String]()
        var known = [Int: [String]]()
        var spellings = [String: Set<String>]()
        for show in shows {
            for title in show.songs where !Self.key(title).isEmpty { spellings[Self.key(title), default: []].insert(title) }
            var seen = Set<String>()
            let unique = show.songs.filter { title in
                let id = Self.key(title)
                return !id.isEmpty && seen.insert(id).inserted
            }
            known[show.id] = unique
            for title in unique {
                let id = Self.key(title)
                titles[id] = titles[id] ?? Self.displayTitle(title)
                songRows[id, default: []].append(show)
            }
        }
        self.spellingsBySong = spellings.mapValues { $0.sorted() }
        self.showSongs = known
        self.bySong = songRows.mapValues { rows in rows.sorted(by: Self.chronological) }
        self.songs = titles.map { DiscoverySong(id: $0.key, title: $0.value, count: songRows[$0.key]?.count ?? 0) }
            .sorted { Self.key($0.title) < Self.key($1.title) }
    }

    private static func chronological(_ a: DiscoveryShow, _ b: DiscoveryShow) -> Bool {
        a.date == b.date ? String(a.id) < String(b.id) : a.date < b.date
    }

    func performances(of title: String) -> [DiscoveryShow] { bySong[Self.key(title)] ?? [] }

    func recommendations(savedIDs: Set<Int>, limit: Int = 6) -> [DiscoveryPick] {
        guard limit > 0 else { return [] }
        let seeds = shows.filter { savedIDs.contains($0.id) }
        let liked = Set(seeds.flatMap { showSongs[$0.id] ?? [] }.map(Self.key))
        let years = Set(seeds.map { String($0.date.prefix(4)) })
        return shows.filter { !savedIDs.contains($0.id) }.compactMap { show -> DiscoveryPick? in
            let available = show.sources.filter { $0.status == "OTD" }
            guard !available.isEmpty else { return nil }
            let rating = available.compactMap(\.rating).filter { $0.isFinite && $0 > 0 && $0 <= 10 }.max()
            let shared = (showSongs[show.id] ?? []).filter { liked.contains(Self.key($0)) }
            let sameYear = years.contains(String(show.date.prefix(4)))
            let score = (rating ?? 0) + Double(min(shared.count, 5) * 2) + (sameYear ? 1 : 0)
            var reasons = [String]()
            if !shared.isEmpty { reasons.append("Shares " + shared.prefix(3).joined(separator: ", ") + " with saved shows") }
            if sameYear { reasons.append("From a year in your saved shows") }
            if let rating {
                reasons.append(String(format: "Best on-drive sound rating: %.1f/10", locale: Locale(identifier: "en_US_POSIX"), rating))
            } else { reasons.append("Available in archive; sound quality unrated") }
            return DiscoveryPick(show: show, score: score, reasons: reasons)
        }.sorted {
            $0.score == $1.score ? Self.chronological($0.show, $1.show) : $0.score > $1.score
        }.prefix(limit).map { $0 }
    }
}
