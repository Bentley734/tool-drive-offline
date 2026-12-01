import SafariServices
import SwiftUI

@MainActor
final class MobilePlex: ObservableObject {
    enum Activity { case idle, signingIn, servers, libraries, searching }
    struct SignInPage: Identifiable {
        let url: URL
        let id = UUID()
    }

    @Published private(set) var connected: Bool
    @Published private(set) var activity: Activity = .idle
    @Published private(set) var servers: [PlexServer] = []
    @Published private(set) var libraries: [PlexLibrary] = []
    @Published private(set) var serverID: String?
    @Published private(set) var libraryID: String?
    @Published private(set) var match: PlexSearchResult?
    @Published private(set) var message: String?
    @Published var signInPage: SignInPage?

    private let service: PlexService
    private let defaults: UserDefaults
    private let serverKey: String
    let studioMode: Bool
    @Published private(set) var editions: [StudioEdition] = []
    @Published private(set) var studioDetails: [String: StudioAlbumDetails] = [:]
    @Published private(set) var studioScanComplete = false
    private var task: Task<Void, Never>?
    private var operationID = UUID()
    private var signInURL: URL?
    private var loadedServers = false

    init(defaults: UserDefaults = .standard, service: PlexService? = nil, studioMode: Bool = false) {
        self.studioMode = studioMode
        self.serverKey = studioMode ? "iTool.studio.preferredServer" : "mobilePreferredPlexServer"
        self.defaults = defaults
        let actual = service ?? PlexService(version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0", libraryPreferencePrefix: studioMode ? "iTool.studio.library." : "PlexMusicLibrary.")
        self.service = actual
        connected = actual.status.connected
    }

    func open() {
        if connected && !loadedServers && activity == .idle { refresh() }
    }

    func signIn() {
        run(.signingIn) {
            let authorization = try await self.request(self.service.beginConnection)
            self.signInURL = authorization.authorizationURL
            self.signInPage = SignInPage(url: authorization.authorizationURL)
            let deadline = ContinuousClock.now.advanced(by: .seconds(300))
            while ContinuousClock.now < deadline {
                try await Task.sleep(for: .seconds(2))
                guard ContinuousClock.now < deadline else { break }
                let state = try await self.request { self.service.pollConnection(pinID: authorization.pinID, completion: $0) }
                if state == .connected {
                    self.connected = true
                    self.signInURL = nil
                    self.signInPage = nil
                    try await self.loadServers()
                    return
                }
            }
            throw PlexServiceError("Plex sign-in expired. Start again to get a new sign-in link.")
        }
    }

    func reopenSignIn() {
        if let signInURL { signInPage = SignInPage(url: signInURL) }
    }

    func refresh() {
        run(.servers) { try await self.loadServers() }
    }

    private func loadServers() async throws {
        activity = .servers
        loadedServers = false
        servers = []
        libraries = []
        serverID = nil
        libraryID = nil
        match = nil
        let found = try await request(service.refreshServers)
        connected = service.status.connected
        loadedServers = true
        servers = found
        guard !found.isEmpty else {
            message = "No Plex servers are available to this account."
            return
        }
        let preferred = defaults.string(forKey: serverKey)
        if let selected = found.first(where: { $0.id == preferred }) ?? found.first {
            try await loadLibraries(on: selected.id, remember: preferred == nil)
        }
    }

    func selectServer(_ id: String) {
        guard servers.contains(where: { $0.id == id }) else { return }
        run(.libraries) { try await self.loadLibraries(on: id, remember: true) }
    }

    private func loadLibraries(on id: String, remember: Bool) async throws {
        activity = .libraries
        libraryID = nil
        editions = []
        studioDetails = [:]
        studioScanComplete = false
        libraries = []
        match = nil
        try service.selectServer(id: id)
        serverID = id
        if remember { defaults.set(id, forKey: serverKey) }
        libraries = try await request(service.refreshLibraries)
        libraryID = service.status.selectedLibraryID
        if libraries.isEmpty { message = "This server has no music libraries available to your account." }
    }

    func selectLibrary(_ id: String) {
        guard !id.isEmpty else { return }
        cancel()
        editions = []
        studioDetails = [:]
        studioScanComplete = false
        match = nil
        do {
            try service.selectLibrary(id: id)
            libraryID = service.status.selectedLibraryID
        } catch { message = error.localizedDescription }
    }

    func search(date: String, version: Int?) {
        guard connected, libraryID != nil else { return }
        match = nil
        run(.searching) {
            self.match = try await self.request { self.service.search(showDate: date, preferredVersion: version, completion: $0) }
        }
    }

    func loadStudio() {
        guard libraryID != nil else { return }
        run(.searching) {
            let found = try await self.request(self.service.studioAlbums)
            self.editions = found
            self.studioDetails = [:]
            self.studioScanComplete = true
            if found.isEmpty { self.message = "No albums with TOOL artist or album artist metadata were found." }
        }
    }

    private func studioKey(_ item: String, kind: String) -> String {
        StudioDiscography.preferenceKey(server: serverID ?? "", library: libraryID ?? "", item: item, kind: kind)
    }

    func canonical(_ edition: StudioEdition) -> String? {
        defaults.string(forKey: studioKey(edition.id, kind: "match")) ?? StudioDiscography.canonicalTitle(edition.originalTitle)
    }

    func matchStudio(_ edition: StudioEdition, to title: String) {
        guard title.isEmpty || StudioDiscography.titles.contains(title) else { return }
        defaults.set(title.isEmpty ? nil : title, forKey: studioKey(edition.id, kind: "match"))
        objectWillChange.send()
    }

    func preferred(_ title: String) -> StudioEdition? {
        let available = editions.filter { canonical($0) == title }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
        let id = defaults.string(forKey: studioKey(title, kind: "preferred"))
        return available.first { $0.id == id } ?? available.first
    }

    func prefer(_ edition: StudioEdition, title: String) {
        defaults.set(edition.id, forKey: studioKey(title, kind: "preferred"))
        objectWillChange.send()
    }

    func downloadStudio(_ edition: StudioEdition, to offline: StudioOfflineLibrary) {
        guard let server = serverID, let library = libraryID else { return }
        run(.searching) {
            let details = try await self.request { self.service.studioAlbumDetails(edition: edition, completion: $0) }
            let input = try details.offlineRequest(identity: StudioAlbumIdentity(server: server, library: library, album: edition.id), edition: edition, canonicalTitle: self.canonical(edition))
            offline.download(input)
        }
    }

    func inspectStudio(_ edition: StudioEdition) {
        guard activity == .idle else { return }
        run(.searching) {
            let details = try await self.request { self.service.studioAlbumDetails(edition: edition, completion: $0) }
            self.studioDetails[edition.id] = details
        }
    }

    func playStudioTrack(_ edition: StudioEdition, index: Int, trackID: String, with player: AudioPlayer, artwork: StudioArtworkLibrary) {
        guard activity == .idle else { return }
        run(.searching) {
            let fresh = try await self.request { self.service.studioAlbumDetails(edition: edition, completion: $0) }
            let start = try fresh.validatedStartIndex(index, trackID: trackID)
            self.studioDetails[edition.id] = fresh
            self.play(fresh.playback, index: start, with: player)
            self.attachArtwork(edition, player: player, artwork: artwork)
        }
    }

    func playStudio(_ edition: StudioEdition, with player: AudioPlayer, artwork: StudioArtworkLibrary, shuffle: Bool = false) {
        run(.searching) {
            let details = try await self.request { self.service.studioAlbumDetails(edition: edition, completion: $0) }
            self.play(shuffle ? details.shuffledPlayback() : details.playback, index: 0, with: player)
            self.attachArtwork(edition, player: player, artwork: artwork)
        }
    }

    private func attachArtwork(_ edition: StudioEdition, player: AudioPlayer, artwork: StudioArtworkLibrary) {
        if let server = serverID, let library = libraryID, let title = canonical(edition) {
            artwork.attach(StudioArtworkKey(server: server, library: library, title: title), to: player)
        }
    }
    func play(_ result: PlexSearchResult, index: Int, with player: AudioPlayer) {
        result.withNativePlaybackTracks { tracks in
            do {
                let validated = try PlexParser.validatedPlaybackTracks(tracks)
                guard validated.indices.contains(index) else { return }
                player.play(tracks: validated, title: result.collection, context: "Plex · \(result.showDate)",
                            startIndex: index, expandPlayer: false)
            } catch { message = error.localizedDescription }
        }
    }

    func disconnect() {
        cancel()
        do {
            try service.disconnect()
        } catch { message = error.localizedDescription }
        connected = service.status.connected
        loadedServers = false
        editions = []
        studioDetails = [:]
        studioScanComplete = false
        match = nil
        servers = []
        libraries = []
        serverID = nil
        libraryID = nil
        defaults.removeObject(forKey: serverKey)
    }

    func cancel() {
        if activity == .servers || activity == .libraries { loadedServers = false }
        operationID = UUID()
        task?.cancel()
        task = nil
        _ = service.cancelSearch()
        activity = .idle
        signInURL = nil
        signInPage = nil
        message = nil
    }

    private func run(_ activity: Activity, _ work: @escaping @MainActor () async throws -> Void) {
        cancel()
        self.activity = activity
        let id = operationID
        task = Task {
            do {
                try Task.checkCancellation()
                try await work()
            } catch {
                guard id == operationID, !Task.isCancelled else { return }
                message = error.localizedDescription
            }
            guard id == operationID else { return }
            connected = service.status.connected
            signInURL = nil
            signInPage = nil
            self.activity = .idle
            task = nil
        }
    }

    private func request<T>(_ start: (@escaping (Result<T, Error>) -> Void) -> Void) async throws -> T {
        try Task.checkCancellation()
        let value = try await withCheckedThrowingContinuation { continuation in
            start { continuation.resume(with: $0) }
        }
        try Task.checkCancellation()
        return value
    }
}

struct PlexView: View {
    @EnvironmentObject private var archive: ArchiveStore
    @EnvironmentObject private var plex: MobilePlex
    @EnvironmentObject private var player: AudioPlayer
    @EnvironmentObject private var offline: StudioOfflineLibrary
    @EnvironmentObject private var artwork: StudioArtworkLibrary
    @Environment(\.dismiss) private var dismiss
    private let initialDate: String
    private let version: Int?
    @State private var date: String
    @State private var searchOnOpen: Bool
    @State private var confirmDisconnect = false
    @State private var showsPlayer = false
    @State private var removingOffline: StudioOfflineEntry?
    @AppStorage("iTool.studio.showMissingReleases") private var showMissingReleases = false

    init(initialDate: String = "", version: Int? = nil) {
        self.initialDate = initialDate
        self.version = version
        _date = State(initialValue: initialDate)
        _searchOnOpen = State(initialValue: !initialDate.isEmpty)
    }

    private var trimmedDate: String { date.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var preferredVersion: Int? { trimmedDate == initialDate ? version : nil }
    private var validDate: Bool { (try? PlexParser.searchQueries(showDate: trimmedDate, preferredVersion: preferredVersion)) != nil }

    var body: some View {
        NavigationStack {
            List {
                if plex.studioMode { offlineAlbums }
                if plex.connected {
                    connection
                    if plex.libraryID != nil {
                        if plex.studioMode { studioAlbums } else { searchForm }
                    }
                    if let match = plex.match, match.showDate == trimmedDate, plex.libraryID != nil { recording(match) }
                } else {
                    Section {
                        if plex.activity == .signingIn {
                            ProgressView("Waiting for Plex sign-in")
                            Button("Open Plex sign-in") { plex.reopenSignIn() }
                            Button("Cancel sign-in", role: .cancel) { plex.cancel() }
                        } else {
                            Button("Sign in to Plex", systemImage: "person.crop.circle.badge.checkmark") { offline.cancelDownload(); plex.signIn() }
                                .accessibilityIdentifier("plex.signIn")
                        }
                    } footer: {
                        Text("Connect a Plex account to stream recordings from a music library on your server.")
                    }
                    .listRowBackground(ArchiveRowBackground())
                }
                if plex.studioMode && player.isVisible { Button("Now Playing", systemImage: "waveform") { showsPlayer = true } }
                if plex.studioMode && !artwork.message.isEmpty { Text(artwork.message).font(.footnote).foregroundStyle(.secondary) }
                if let message = plex.message {
                    Section { Text(message).foregroundStyle(.secondary) }
                        .listRowBackground(ArchiveRowBackground())
                }
            }
            .archivePage(wallpaperID: archive.wallpaperID)
            .navigationTitle(plex.studioMode ? "Studio Albums" : "Plex")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { close() } } }
            .sheet(item: $plex.signInPage) { page in
                PlexSignInBrowser(url: page.url) { plex.signInPage = nil }.ignoresSafeArea()
            }
            .sheet(isPresented: $showsPlayer) { PlayerView().presentationDragIndicator(.visible) }
            .confirmationDialog("Remove this saved album from the device?", isPresented: Binding(get: { removingOffline != nil }, set: { if !$0 { removingOffline = nil } })) {
                if let entry = removingOffline {
                    Button("Remove saved copy", role: .destructive) {
                        offline.remove(entry.id) { folder in if player.usesLocalFiles(in: folder) { player.stop() } }
                        removingOffline = nil
                    }
                }
                Button("Keep album", role: .cancel) { removingOffline = nil }
            } message: { Text("Only the saved studio copy is removed. Plex and live recordings are unchanged.") }
            .confirmationDialog("Disconnect from Plex?", isPresented: $confirmDisconnect) {
                Button("Disconnect", role: .destructive) {
                    if player.context.hasPrefix("Plex · ") { player.stop() }
                    offline.cancelDownload(); plex.disconnect()
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .onAppear {
            if !plex.studioMode { plex.open() }
            if plex.studioMode { offline.refresh() }
            performSuggestedSearch()
        }
        .onChange(of: plex.activity) { _, _ in performSuggestedSearch() }
        .onChange(of: plex.libraryID) { _, _ in performSuggestedSearch() }
        .onChange(of: player.isVisible) { _, visible in if !visible { showsPlayer = false } }
        .onDisappear {
            if plex.signInPage == nil { plex.cancel(); if plex.studioMode { offline.cancelVerification() } }
        }
    }

    private var connection: some View {
        Section("Connection") {
            if !plex.servers.isEmpty {
                Picker("Server", selection: Binding(get: { plex.serverID ?? "" }, set: plex.selectServer)) {
                    if plex.serverID == nil { Text("Choose server").tag("") }
                    ForEach(plex.servers, id: \.id) { Text($0.name).tag($0.id) }
                }
                .archiveField(.selection)
                .disabled(plex.activity != .idle)
                .accessibilityIdentifier("plex.server")
            }
            if !plex.libraries.isEmpty {
                Picker(plex.studioMode ? "Studio music library" : "Live music library", selection: Binding(get: { plex.libraryID ?? "" }, set: plex.selectLibrary)) {
                    if plex.libraryID == nil { Text("Choose library").tag("") }
                    ForEach(plex.libraries, id: \.id) { Text($0.name).tag($0.id) }
                }
                .archiveField(.selection)
                .disabled(plex.activity != .idle)
                .accessibilityIdentifier("plex.library")
            }
            if plex.activity == .servers || plex.activity == .libraries {
                ProgressView(plex.activity == .servers ? "Finding servers" : "Finding music libraries")
            }
            Button("Refresh servers", systemImage: "arrow.clockwise") { plex.refresh() }
                .disabled(plex.activity != .idle)
            if !plex.studioMode { Button("Disconnect", role: .destructive) { confirmDisconnect = true } }
        }
        .listRowBackground(ArchiveRowBackground())
    }

    @ViewBuilder
    private var studioAlbums: some View {
        Section("TOOL discography") {
            Text("Studio server and library choices are separate from Live. Original Plex titles remain available below each release.").font(.footnote)
            Button("Refresh studio albums") { plex.loadStudio() }.disabled(plex.activity != .idle)
            Toggle("Show releases absent from scan", isOn: $showMissingReleases)
            ForEach(StudioDiscography.titles, id: \.self) { title in
                if let selected = plex.preferred(title) {
                    DisclosureGroup {
                        if let server = plex.serverID, let library = plex.libraryID {
                            StudioArtworkView(key: StudioArtworkKey(server: server, library: library, title: title))
                        }
                        ForEach(plex.editions.filter { plex.canonical($0) == title }) { edition in
                            VStack(alignment: .leading) {
                                Text(edition.originalTitle)
                                studioTrackDetails(edition)
                                Button(edition.id == selected.id ? "Preferred edition" : "Use this edition") { plex.prefer(edition, title: title) }
                                Button("Play this edition") { plex.playStudio(edition, with: player, artwork: artwork) }.disabled(plex.activity != .idle)
                                Button("Shuffle tracks", systemImage: "shuffle") { plex.playStudio(edition, with: player, artwork: artwork, shuffle: true) }.disabled(plex.activity != .idle)
                                Button(savedOffline(edition) ? "Saved offline" : "Save offline", systemImage: "arrow.down.circle") { plex.downloadStudio(edition, to: offline) }
                                    .disabled(plex.activity != .idle || offline.busy || savedOffline(edition))
                            }.buttonStyle(.borderless)
                        }
                    } label: {
                        VStack(alignment: .leading) {
                            Button("Play \(title)") { plex.playStudio(selected, with: player, artwork: artwork) }.buttonStyle(.borderless).disabled(plex.activity != .idle)
                            Text(selected.originalTitle).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else if showMissingReleases && plex.studioScanComplete {
                    VStack(alignment: .leading) {
                        Text(title)
                        Text("No matched edition in the last completed scan. Review manual matching below.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        Section("Manual album matching") {
            ForEach(plex.editions) { edition in
                Picker(edition.originalTitle, selection: Binding(get: { plex.canonical(edition) ?? "" }, set: { plex.matchStudio(edition, to: $0) })) {
                    Text("Automatic / unmatched").tag("")
                    ForEach(StudioDiscography.titles, id: \.self) { Text($0).tag($0) }
                }
                .archiveField(.selection)
                studioTrackDetails(edition)
                Button(savedOffline(edition) ? "Saved offline" : "Save this edition offline") { plex.downloadStudio(edition, to: offline) }.disabled(plex.activity != .idle || offline.busy || savedOffline(edition))
            }
        }
    }

    @ViewBuilder
    private func studioTrackDetails(_ edition: StudioEdition) -> some View {
        DisclosureGroup("Tracks and audio quality") {
            Button(plex.studioDetails[edition.id] == nil ? "Load tracks" : "Refresh tracks") { plex.inspectStudio(edition) }
                .disabled(plex.activity != .idle)
            if let details = plex.studioDetails[edition.id] {
                ForEach(Array(details.tracks.enumerated()), id: \.element.id) { index, track in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Disc \(track.disc) · \(track.number). \(track.title)")
                        Text(studioQuality(track)).font(.caption).foregroundStyle(.secondary)
                        Button("Play from here") { plex.playStudioTrack(edition, index: index, trackID: track.id, with: player, artwork: artwork) }
                            .disabled(plex.activity != .idle)
                            .accessibilityLabel("Play from \(track.title), disc \(track.disc), track \(track.number)")
                    }
                }
            }
        }.buttonStyle(.borderless)
    }

    private func studioQuality(_ track: StudioTrackMetadata) -> String {
        var parts: [String] = []
        if let duration = track.duration { parts.append(String(format: "%d:%02d", Int(duration) / 60, Int(duration) % 60)) }
        let codec = track.codec.isEmpty ? track.format : track.codec
        if !codec.isEmpty { parts.append(codec.uppercased()) }
        if let depth = track.bitDepth { parts.append("\(depth)-bit") }
        if let rate = track.sampleRate { parts.append(String(format: "%g kHz", Double(rate) / 1000)) }
        return parts.isEmpty ? "Audio quality unavailable" : parts.joined(separator: " · ")
    }

    private func savedOffline(_ edition: StudioEdition) -> Bool {
        offline.entries.contains { $0.identity.server == plex.serverID && $0.identity.library == plex.libraryID && $0.identity.album == edition.id }
    }

    private var offlineAlbums: some View {
        Section("Saved studio albums on this device") {
            Picker("Studio storage budget", selection: Binding(get: { offline.budgetGiB }, set: offline.setBudgetGiB)) {
                ForEach(StudioOfflineLibrary.budgetChoices, id: \.self) { value in Text(value == 0 ? "No limit" : "\(value) GiB").tag(value) }
            }.archiveField(.selection).disabled(offline.busy)
            if let bytes = offline.storedBytes {
                Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) + " in studio files").font(.caption).foregroundStyle(.secondary)
            } else { Text("Storage usage unavailable. Files are preserved.").font(.caption).foregroundStyle(.secondary) }
            Text("The budget applies to new studio saves. Existing albums are never deleted automatically.").font(.footnote).foregroundStyle(.secondary)
            if offline.busy {
                Text(offline.activity)
                ProgressView(value: offline.progress).accessibilityLabel("Album operation progress")
                if offline.canCancel { Button("Cancel album operation") { offline.cancel() } }
            }
            if offline.entries.isEmpty { Text("Save an edition to play without Plex. Keep iTool open until saving finishes.").font(.footnote).foregroundStyle(.secondary) }
            ForEach(offline.entries) { entry in
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.title).font(.headline)
                    Text(entry.originalTitle).font(.caption).foregroundStyle(.secondary)
                    if let title = entry.canonicalTitle {
                        StudioArtworkView(key: StudioArtworkKey(server: entry.identity.server, library: entry.identity.library, title: title))
                    }
                    Text("\(entry.tracks.count) \(entry.tracks.count == 1 ? "track" : "tracks") · \(ByteCountFormatter.string(fromByteCount: entry.bytes, countStyle: .file))").font(.caption)
                    if offline.unavailableIDs.contains(entry.id) { Text("Some saved files are missing or incomplete.").foregroundStyle(.secondary) }
                    Button("Play offline", systemImage: "play.fill") {
                        offline.play(entry.id) { result in
                            if case .success(let (saved, tracks)) = result {
                                player.play(tracks: tracks, title: saved.title, context: "Offline album · " + saved.originalTitle, startIndex: 0, expandPlayer: false)
                                if let title = saved.canonicalTitle { artwork.attach(StudioArtworkKey(server: saved.identity.server, library: saved.identity.library, title: title), to: player) }
                            }
                        }
                    }.disabled(offline.busy || offline.unavailableIDs.contains(entry.id))
                    Button("Shuffle offline tracks", systemImage: "shuffle") {
                        offline.play(entry.id) { result in
                            if case .success(let (saved, tracks)) = result {
                                player.play(tracks: StudioDiscography.shuffledQueue(tracks), title: saved.title, context: "Offline album · " + saved.originalTitle, startIndex: 0, expandPlayer: false)
                                if let title = saved.canonicalTitle { artwork.attach(StudioArtworkKey(server: saved.identity.server, library: saved.identity.library, title: title), to: player) }
                            }
                        }
                    }.disabled(offline.busy || offline.unavailableIDs.contains(entry.id))
                    Button("Remove saved copy", role: .destructive) { removingOffline = entry }.disabled(offline.busy)
                }
            }
            if !offline.message.isEmpty { Text(offline.message).font(.footnote).foregroundStyle(.secondary) }
        }.buttonStyle(.borderless).listRowBackground(ArchiveRowBackground())
    }

    private var searchForm: some View {
        Section("Find a recording") {
            TextField("YYYY-MM-DD", text: $date)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .keyboardType(.numbersAndPunctuation)
                .accessibilityLabel("Show date").accessibilityIdentifier("plex.date")
                .submitLabel(.search).onSubmit { find() }
            if let preferredVersion { LabeledContent("Source version", value: String(preferredVersion)) }
            if plex.activity == .searching {
                ProgressView("Searching your library")
                Button("Cancel search") { plex.cancel() }
            } else {
                Button("Find recording", systemImage: "magnifyingglass") { find() }
                    .disabled(!validDate || plex.activity != .idle)
                    .accessibilityIdentifier("plex.search")
            }
        }
        .listRowBackground(ArchiveRowBackground())
    }

    private func recording(_ match: PlexSearchResult) -> some View {
        let active = player.isVisible && player.collection == match.collection && player.context == "Plex · \(match.showDate)"
        return Section {
            Button("Play recording", systemImage: "play.fill") { plex.play(match, index: 0, with: player) }
                .accessibilityIdentifier("plex.play")
            if active {
                Button("Now Playing", systemImage: "waveform") { showsPlayer = true }
            }
            ForEach(Array(match.tracks.enumerated()), id: \.offset) { index, track in
                Button {
                    plex.play(match, index: index, with: player)
                } label: {
                    HStack {
                        Text(String(track.number)).monospacedDigit().foregroundStyle(.secondary)
                        Text(track.title).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: active && player.index == index ? "waveform" : "play").foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("\(match.collection) · Version \(match.version)")
        }
        .listRowBackground(ArchiveRowBackground())
    }

    private func performSuggestedSearch() {
        guard searchOnOpen, plex.activity == .idle, plex.libraryID != nil, validDate else { return }
        find()
    }

    private func find() {
        guard validDate, plex.activity == .idle else { return }
        searchOnOpen = false
        plex.search(date: trimmedDate, version: preferredVersion)
    }

    private func close() { plex.cancel(); if plex.studioMode { offline.cancelVerification() }; dismiss() }
}

private struct PlexSignInBrowser: UIViewControllerRepresentable {
    let url: URL
    let finished: () -> Void
    @Environment(\.mobileTheme) private var theme
    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let finished: () -> Void
        init(_ finished: @escaping () -> Void) { self.finished = finished }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { finished() }
    }
    func makeCoordinator() -> Coordinator { Coordinator(finished) }
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {
        controller.preferredBarTintColor = UIColor(theme.panel)
        controller.preferredControlTintColor = UIColor(theme.accent)
    }
}


struct StudioLibraryView: View {
    @StateObject private var studio = MobilePlex(studioMode: true)
    var body: some View { PlexView().environmentObject(studio) }
}
