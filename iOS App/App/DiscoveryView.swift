import SwiftUI

@MainActor
private final class NativeDiscovery: ObservableObject {
    @Published private(set) var index = DiscoveryIndex(shows: [])
    @Published private(set) var picks = [DiscoveryPick]()
    private(set) var concerts = [Int: Concert]()

    func load(_ shows: [Concert], saved: Set<Int>) {
        concerts = Dictionary(shows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        index = DiscoveryIndex(shows: shows.map { show in
            DiscoveryShow(id: show.id, date: show.date, venue: show.venue,
                songs: show.songs + show.setlist.map(\.title),
                sources: show.sources.map { DiscoverySource(status: $0.status, rating: $0.rating) })
        })
        recommend(saved)
    }
    func recommend(_ saved: Set<Int>) { picks = index.recommendations(savedIDs: saved) }
}

struct DiscoveryView<Detail: View>: View {
    @EnvironmentObject private var archive: ArchiveStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var discovery = NativeDiscovery()
    @State private var query = ""
    @State private var songLimit = 50
    @State private var homeVisible = false
    let detail: (Concert) -> Detail

    private var matchingSongs: [DiscoverySong] {
        let value = DiscoveryIndex.key(query)
        return discovery.index.songs.filter { value.isEmpty || DiscoveryIndex.matches($0.title, query: query) }
    }

    var body: some View {
        List {
                #if os(tvOS)
                Section { Button("Done") { dismiss() }.accessibilityIdentifier("discover.done") }
                #endif
                Section {
                    Text("Suggestions use your saved shows and the offline catalog. Audio requires a download or an available source.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }.listRowBackground(ArchiveRowBackground())
                Section("Suggested recordings") {
                    if archive.isLoading && archive.shows.isEmpty { ProgressView("Loading archive") }
                    else if discovery.picks.isEmpty {
                        Text("No unsaved on-drive recordings are available in this catalog. Saved shows and filters in the main catalog are unchanged.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(discovery.picks) { pick in
                        if let show = discovery.concerts[pick.id] {
                            NavigationLink { detail(show) } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    Text(show.date + " · " + show.venue).font(.headline)
                                    ForEach(pick.reasons, id: \.self) { reason in
                                        Text(reason).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                }.padding(.vertical, 6)
                            }.accessibilityIdentifier("discover.show.\(pick.id)")
                        }
                    }
                }.listRowBackground(ArchiveRowBackground())
                Section("Song explorer") {
                    TextField("Find a song", text: $query)
                        .padding(12).archiveField(.search)
                        .accessibilityLabel("Search known song titles")
                        .accessibilityIdentifier("discover.song-search")
                    Text("\(matchingSongs.count) known song titles. Counts reflect documented setlists, not a complete performance history.")
                        .font(.footnote).foregroundStyle(.secondary)
                    ForEach(Array(matchingSongs.prefix(songLimit))) { song in
                        NavigationLink {
                            SongPerformancesView(discovery: discovery, song: song, detail: detail)
                        } label: {
                            HStack {
                                Text(song.title)
                                Spacer()
                                Text("\(song.count)").monospacedDigit().foregroundStyle(.secondary)
                            }
                        }.accessibilityLabel("\(song.title), \(song.count) documented performances")
                        .accessibilityIdentifier("discover.song.\(song.id)")
                    }
                    if matchingSongs.count > songLimit {
                        Button("Show more songs") { songLimit += 50 }
                    } else if matchingSongs.isEmpty && !archive.isLoading {
                        Text("No documented songs match this search.").foregroundStyle(.secondary)
                    }
                }.listRowBackground(ArchiveRowBackground())
            }
            .navigationTitle("Discover")
            .archivePage(wallpaperID: archive.wallpaperID)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            #endif
            .onChange(of: query) { _, _ in songLimit = 50 }
            .onReceive(archive.$shows) { discovery.load($0, saved: archive.savedIDs) }
            .onReceive(archive.$savedIDs) { if homeVisible { discovery.recommend($0) } }
            .onAppear { homeVisible = true; discovery.recommend(archive.savedIDs) }
            .onDisappear { homeVisible = false }
    }
}

private struct SongPerformancesView<Detail: View>: View {
    @ObservedObject var discovery: NativeDiscovery
    let song: DiscoverySong
    let detail: (Concert) -> Detail
    @State private var limit = 40
    @EnvironmentObject private var archive: ArchiveStore
    private var performances: [DiscoveryShow] { discovery.index.performances(of: song.title) }

    var body: some View {
        List {
            Section {
                Text("\(performances.count) documented performances").font(.headline)
                if let first = performances.first, let last = performances.last {
                    Text(first.date + " to " + last.date).foregroundStyle(.secondary)
                }
                Text("Case, accents and explicitly listed spelling aliases are normalized; other titles match exactly. Missing setlists are not evidence that a song was never played.")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("Catalog spellings: " + discovery.index.spellings(of: song.title).joined(separator: " / "))
                    .font(.footnote).foregroundStyle(.secondary)
            }.listRowBackground(ArchiveRowBackground())
            Section("Documented shows") {
                ForEach(Array(performances.prefix(limit))) { record in
                    if let show = discovery.concerts[record.id] {
                        NavigationLink { detail(show) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(show.date).monospacedDigit()
                                Text(show.venue).font(.headline)
                                Text(show.location).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }.accessibilityIdentifier("discover.performance.\(record.id)")
                    }
                }
                if performances.count > limit { Button("Show more performances") { limit += 40 } }
                if performances.isEmpty { Text("No performances remain in the current catalog.") }
            }.listRowBackground(ArchiveRowBackground())
        }
        .navigationTitle(song.title)
        .archivePage(wallpaperID: archive.wallpaperID)
    }
}
