import AppKit
import WebKit

struct CatalogSourceContext {
    let showID: Int
    let sourceID: Int
    let date: String
    let venue: String
    let city: String
    let versionLabel: String
    let taper: String
    let version: Int
    let isOnDrive: Bool

    var displayContext: String {
        [date, venue, versionLabel].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var libraryDescriptor: LibrarySourceDescriptor {
        LibrarySourceDescriptor(sourceID: sourceID, showID: String(showID), date: date,
                                venue: venue, version: versionLabel)
    }
}

private final class PlexLiveAlbumWork {
    let requestID: Int
    let serverID: String
    let libraryID: String
    let operation = PlexRequestOperation()
    var inventory: PlexLiveAlbumInventory?

    init(requestID: Int, serverID: String, libraryID: String) {
        self.requestID = requestID
        self.serverID = serverID
        self.libraryID = libraryID
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    var activeCatalog = [String: Any]()
    let launchCatalogRefresh = LaunchCatalogRefresh()
    let launchAppCheck = LaunchCatalogRefresh()
    var catalogOperation: UpdateOperation?
    lazy var appUpdater = makeAppUpdater()
    var updateAcknowledgment: URL?
    var cacheNotice = "Bundled catalog · available offline"
    var window: NSWindow!
    var web: WKWebView!
    var clearFieldView: NSView?
    var glassView: NSView?
    var glassFocusOnReturn: String?
    let glassWallpapers = GlassWallpaperPreferences(defaults: .standard, wallpaperIDs: GlassWallpaper.choices.map(\.id))
    let liveLinkService = LiveMediaService()
    let playerMediaService = LiveMediaService()
    lazy var playerController = PlayerController(media: playerMediaService)
    lazy var listeningHistory = ListeningHistoryStore(file: testing ? nil : dataURL.appendingPathComponent("listening-history.json"))
    lazy var plexService = PlexService(
        version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    )
    var activeStudioCover: (key: StudioArtworkKey, identity: UUID)?
    lazy var studioArtwork: MacStudioArtwork = {
        let library = MacStudioArtwork(directory: dataURL.appendingPathComponent("StudioArtwork", isDirectory: true), choose: { [weak self] completion in
            guard let window = self?.window else { completion(nil); return }
            let panel = NSOpenPanel(); panel.allowedContentTypes = [.image]
            panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
            panel.prompt = "Use local cover"
            panel.beginSheetModal(for: window) { result in completion(result == .OK ? panel.url : nil) }
        }, confirm: { [weak self] title, completion in
            guard let window = self?.window else { completion(false); return }
            let alert = NSAlert(); alert.messageText = "Remove the local cover for " + title + "?"
            alert.informativeText = "Only this local artwork choice is removed. Original images, saved audio and Plex metadata are unchanged."
            alert.addButton(withTitle: "Keep cover"); alert.addButton(withTitle: "Remove local cover")
            alert.beginSheetModal(for: window) { completion($0 == .alertSecondButtonReturn) }
        })
        library.publish = { [weak self] state in self?.evaluateCallback("macStudioArtworkState", state) }
        library.onCoverChange = { [weak self] key, data in
            guard let self = self, let active = self.activeStudioCover, active.key == key else { return }
            self.playerController.setArtwork(data, for: active.identity)
        }
        return library
    }()
    lazy var studioController: DesktopStudio = {
        let offline = StudioOfflineLibrary(directory: dataURL.appendingPathComponent("StudioAlbums", isDirectory: true))
        let controller = DesktopStudio(offline: offline)
        controller.publish = { [weak self] state in
            guard let self = self else { return }
            var value = state; value["artworkSupported"] = true
            self.evaluateCallback("macStudioState", value)
            self.studioArtwork.sync(self.studioController.artworkTargets())
        }
        controller.publishCover = { [weak self] cover in self?.evaluateCallback("itoolStudioCoverState", cover) }
        controller.play = { [weak self] match, index in
            guard let self = self else { return }
            self.playPlexMatch(match, context: "TOOL Albums · " + match.collection, startTrack: index, historyKind: .studio)
            if let target = self.studioController.playbackArtworkTarget { self.attachStudioCover(target) }
        }
        controller.playOffline = { [weak self] entry, tracks in
            guard let self = self else { return }
            self.cancelLiveAlbum()
            self.liveAlbumNotice = ""
            self.cancelPlexSearch(); self.resetRecordingEQ()
            self.playerClosed = false; self.playerUsesPlex = false
            self.playerContextLabel = "Offline album · " + entry.originalTitle
            self.playerTracks = []; self.lastPlayerState = ["status": "loading", "message": "Opening saved album…"]
            self.publishPlayerState()
            self.playerController.loadTracks(tracks, collection: entry.title, autoplay: true, historyKind: .studio)
            if let title = entry.canonicalTitle {
                self.attachStudioCover(DesktopArtworkTarget(reference: "", server: entry.identity.server, library: entry.identity.library, title: title))
            }
        }
        controller.beforeRemoveOffline = { [weak self] folder in
            guard let self = self, self.playerController.usesLocalFiles(in: folder) else { return }
            self.playerController.stop(); self.playerClosed = true; self.publishPlayerState(overrideStatus: "closed")
        }
        return controller
    }()
    var libraryController: LibraryController?
    var liveDownloadLinks = LiveMediaService.DownloadLinks()
    var downloadResolvers = [Int: LiveMediaService]()
    lazy var toolDriveAccountWindow = ToolDriveAccountWindow()
    var downloadBrowsers = [Int: AnyObject]()
    var playerTracks = [[String: Any]]()
    var lastPlayerState = [String: Any]()
    var playerContextLabel = ""
    var liveAlbumPreparation: LiveAlbumPreparation?
    private var plexLiveAlbumWork: PlexLiveAlbumWork?
    var liveAlbumNotice = ""
    var playerClosed = true
    var playerUsesPlex = false
    var plexServers = [PlexServer]()
    var plexLibraries = [PlexLibrary]()
    var plexLoadingLibraries = false
    var plexLibraryMessage = ""
    var plexLibraryGeneration = 0
    var plexMatches = [String: PlexSearchResult]()
    var plexMatchOrder = [String]()
    var plexSearching = false
    var plexCoverageRequest: (id: Int, server: String, library: String)?
    var plexAutoplaySearch = false
    var plexSearchGeneration = 0
    var plexAuthorizationGeneration = 0
    var plexAuthorizationDeadline = Date.distantPast
    let testing = CommandLine.arguments.contains("--self-test")
    var dataURL: URL {
        if let path = ProcessInfo.processInfo.environment["TOOL_DRIVE_DATA_DIR"] { return URL(fileURLWithPath: path, isDirectory: true) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tool Drive Offline", isDirectory: true)
    }
    var savedURL: URL { dataURL.appendingPathComponent("saved-shows.json") }
    func applicationDidFinishLaunching(_ notification: Notification) {
        if let index = CommandLine.arguments.firstIndex(of: "--update-ack"), CommandLine.arguments.indices.contains(index + 1) {
            let url = URL(fileURLWithPath: CommandLine.arguments[index + 1]).standardizedFileURL
            let updates = dataURL.appendingPathComponent("AppUpdates").standardizedFileURL.path + "/ack-"
            if url.path.hasPrefix(updates), url.deletingLastPathComponent() == dataURL.appendingPathComponent("AppUpdates").standardizedFileURL {
                updateAcknowledgment = url
                try? String(ProcessInfo.processInfo.processIdentifier).write(to: URL(fileURLWithPath: url.path + ".pid"), atomically: true, encoding: .utf8)
            }
        }
        NSApp.appearance = NSAppearance(named: .darkAqua)
        AppIconController.restore()
        makeMenu()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let controller = config.userContentController
        controller.add(self, name: "savedShows")
        controller.add(self, name: "clipboard")
        controller.add(self, name: "updates")
        controller.add(self, name: "theme")
        controller.add(self, name: "picture")
        controller.add(self, name: "showHero")
        controller.add(self, name: "logo")
        controller.add(self, name: "appIcon")
        controller.add(self, name: "fieldAppearance")
        controller.add(self, name: "liquidGlass")
        controller.add(self, name: "glassChrome")
        controller.add(self, name: "wallpaper")
        controller.add(self, name: "tracklistPosition")
        controller.add(self, name: "visualizer")
        controller.add(self, name: "equalizer")
        controller.add(self, name: "live")
        controller.add(self, name: "player")
        controller.add(self, name: "history")
        controller.add(self, name: "toolDriveAccount")
        controller.add(self, name: "download")
        controller.add(self, name: "library")
        controller.add(self, name: "plex")
        let bundled = try! Data(contentsOf: Bundle.main.url(forResource: "catalog", withExtension: "json")!)
        activeCatalog = try! JSONSerialization.jsonObject(with: bundled) as! [String: Any]
        let cachedURL = dataURL.appendingPathComponent("catalog-update.json")
        if FileManager.default.fileExists(atPath: cachedURL.path) {
            do {
                let data = try Data(contentsOf: cachedURL)
                guard data.count <= 64 * 1024 * 1024,
                      let cache = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let catalog = cache["catalog"] as? [String: Any] else { throw UpdateError("Invalid saved catalog.") }
                try CatalogUpdate.validate(catalog)
                try CatalogUpdate.protect(activeCatalog, catalog)
                activeCatalog = catalog
                cacheNotice = "Last checked " + (cache["checkedAt"] as? String ?? "previously")
            } catch { cacheNotice = "Saved catalog unreadable. Using the bundled snapshot." }
        }
        var saved = "[]"
        var storageWarning = false
        if FileManager.default.fileExists(atPath: savedURL.path) {
            do {
                let data = try Data(contentsOf: savedURL)
                guard let values = try JSONSerialization.jsonObject(with: data) as? [String] else { throw CocoaError(.fileReadCorruptFile) }
                saved = String(data: try JSONSerialization.data(withJSONObject: values), encoding: .utf8)!
            } catch { storageWarning = true }
        }
        let encoded = String(data: try! JSONSerialization.data(withJSONObject: [saved]), encoding: .utf8)!
        let theme = catalogThemes.effectiveTheme
        catalogThemes.select(theme)
        if exclusiveGlassActive { glassWallpapers.enterTheme() }
        let picture = UserDefaults.standard.string(forKey: "frontRowPicture") ?? "blue-silhouette"
        let showHero = UserDefaults.standard.object(forKey: "iTool.catalog.showHero") as? Bool ?? true
        let logo = UserDefaults.standard.string(forKey: "catalogLogo") ?? "classic"
        let headerLogo = UserDefaults.standard.string(forKey: "catalogHeaderLogo") ?? logo
        let heroLogo = UserDefaults.standard.string(forKey: "catalogHeroLogo") ?? logo
        let tracklistPosition = UserDefaults.standard.string(forKey: "tracklistPosition") ?? "bottom"
        let visualizerPreset = UserDefaults.standard.string(forKey: "visualizerPreset") ?? "ember"
        controller.addUserScript(WKUserScript(source: """
        (() => {
          let saved = (\(encoded))[0];
          window.toolMac = {
            theme: (\(javascriptJSON([theme])))[0],
            lastStandardTheme: (\(javascriptJSON([catalogThemes.lastStandardTheme])))[0],
            setTheme: id => window.webkit.messageHandlers.theme.postMessage(id),
            picture: (\(javascriptJSON([picture])))[0],
            setPicture: id => window.webkit.messageHandlers.picture.postMessage(id),
            showHero: \(showHero),
            setShowHero: visible => window.webkit.messageHandlers.showHero.postMessage(visible ? 'on' : 'off'),
            wallpaper: (\(javascriptJSON([glassWallpapers.wallpaper])))[0],
            wallpaperChoice: (\(javascriptJSON([glassWallpapers.choice])))[0],
            setWallpaper: id => window.webkit.messageHandlers.wallpaper.postMessage(id),
            searchStyle: (\(javascriptJSON([UserDefaults.standard.string(forKey: "iTool.fields.search") ?? "theme"])))[0],
            selectionStyle: (\(javascriptJSON([UserDefaults.standard.string(forKey: "iTool.fields.selection") ?? "theme"])))[0],
            ratingStyle: (\(javascriptJSON([UserDefaults.standard.string(forKey: "iTool.fields.rating") ?? "theme"])))[0],
            tableStyle: (\(javascriptJSON([UserDefaults.standard.string(forKey: "iTool.fields.table") ?? "theme"])))[0],
            panelStyle: (\(javascriptJSON([CatalogPanelColor.selection])))[0],
            borderStyle: (\(javascriptJSON([UserDefaults.standard.string(forKey: "iTool.fields.border") ?? "theme"])))[0],
            optionStyle: (\(javascriptJSON([UserDefaults.standard.string(forKey: "iTool.fields.option") ?? "theme"])))[0],
            selectedTabTextStyle: (\(javascriptJSON([CatalogTabTextColor.selected.selection])))[0],
            unselectedTabTextStyle: (\(javascriptJSON([CatalogTabTextColor.unselected.selection])))[0],
            glassTransparency: (\(javascriptJSON([CatalogGlassTransparency.saved])))[0],
            nativeClearFields: \(supportsNativeGlassToolbar),
            fieldReduceTransparency: \(NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency),
            fieldIncreaseContrast: \(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast),
            fieldAppearance: value => window.webkit.messageHandlers.fieldAppearance.postMessage(JSON.stringify(value)),
            previewGlassThemeTransparency: value => window.webkit.messageHandlers.fieldAppearance.postMessage(JSON.stringify({action:'previewThemeTransparency',value})),
            logo: (\(javascriptJSON([logo])))[0],
            headerLogo: (\(javascriptJSON([headerLogo])))[0],
            heroLogo: (\(javascriptJSON([heroLogo])))[0],
            setLogo: (position,id) => window.webkit.messageHandlers.logo.postMessage(JSON.stringify({position,id})),
            appIcon: (\(javascriptJSON([AppIconController.selectedID])))[0],
            appIconPreviews: \(javascriptJSON(AppIconController.previews())),
            setAppIcon: id => window.webkit.messageHandlers.appIcon.postMessage(id),
            liquidGlassAvailable: true,
            nativeGlassToolbar: \(supportsNativeGlassToolbar),
            liquidGlassEnabled: \(liquidGlassEnabled),
            setLiquidGlass: enabled => window.webkit.messageHandlers.liquidGlass.postMessage(enabled ? 'on' : 'off'),
            glassChrome: state => window.webkit.messageHandlers.glassChrome.postMessage(JSON.stringify(state)),
            tracklistPosition: (\(javascriptJSON([tracklistPosition])))[0],
            setTracklistPosition: id => window.webkit.messageHandlers.tracklistPosition.postMessage(id),
            visualizerPreset: (\(javascriptJSON([visualizerPreset])))[0],
            visualizerLowPower: \(UserDefaults.standard.bool(forKey: "iTool.visualizerLowPower")),
            visualizer: value => window.webkit.messageHandlers.visualizer.postMessage(JSON.stringify(value)),
            equalizer: value => window.webkit.messageHandlers.equalizer.postMessage(JSON.stringify(value)),
            catalog: \(javascriptJSON(activeCatalog)),
            load: () => saved,
            save: value => { saved = value; window.webkit.messageHandlers.savedShows.postMessage(value); },
            copy: value => window.webkit.messageHandlers.clipboard.postMessage(value),
            live: value => window.webkit.messageHandlers.live.postMessage(JSON.stringify(value)),
            player: value => window.webkit.messageHandlers.player.postMessage(JSON.stringify(value)),
            toolDriveAccount: value => window.webkit.messageHandlers.toolDriveAccount.postMessage(JSON.stringify(value)),
            history: value => window.webkit.messageHandlers.history.postMessage(JSON.stringify(value)),
            download: value => window.webkit.messageHandlers.download.postMessage(JSON.stringify(value)),
            library: value => window.webkit.messageHandlers.library.postMessage(JSON.stringify(value)),
            plex: value => window.webkit.messageHandlers.plex.postMessage(JSON.stringify(value))
          };
        })();
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 850), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "iTool"
        window.delegate = self
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.minSize = NSSize(width: 720, height: 520)
        installCatalogContent()
        applyExclusiveWindowAppearance(exclusiveGlassActive)
        window.setFrameAutosaveName("ToolDriveMainWindow")
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        do {
            libraryController = try LibraryController(baseURL: dataURL.appendingPathComponent("Library", isDirectory: true))
        } catch {
            DispatchQueue.main.async { self.alert("Library unavailable", "The catalog and streaming player still work, but the offline Library could not be opened. \(error.localizedDescription)") }
        }
        configurePlayerCallbacks()
        configurePlexCallbacks()
        guard let html = Bundle.main.url(forResource: "index", withExtension: "html") else { fatalError("Missing bundled catalog") }
        web.loadFileURL(html, allowingReadAccessTo: html.deletingLastPathComponent())
        if storageWarning {
            DispatchQueue.main.async { self.alert("Saved shows could not be read", "The catalog is still available. Your saved-shows file has not been changed.") }
        }
        if testing { DispatchQueue.main.asyncAfter(deadline: .now() + 30) { self.finish(false, "Timed out loading catalog") } }
    }
    func makeMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem(); menu.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        appMenu.addItem(withTitle: "About iTool", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settings = appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit iTool", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenuItem(); menu.addItem(edit); edit.submenu = NSMenu(title: "Edit")
        for (title, selector, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.submenu!.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        let find = edit.submenu!.addItem(withTitle: "Find", action: #selector(findShow), keyEquivalent: "f"); find.target = self
        let view = NSMenuItem(); menu.addItem(view); view.submenu = NSMenu(title: "View")
        for (title, action, key) in [("Zoom In", #selector(zoomIn), "+"), ("Zoom Out", #selector(zoomOut), "-"), ("Actual Size", #selector(resetZoom), "0")] {
            let item = view.submenu!.addItem(withTitle: title, action: action, keyEquivalent: key); item.target = self
        }
        let win = NSMenuItem(); menu.addItem(win); win.submenu = NSMenu(title: "Window")
        win.submenu!.addItem(withTitle: "Minimize", action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m")
        win.submenu!.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = win.submenu
        NSApp.mainMenu = menu
    }
    @objc func openSettings() {
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(web)
        web?.evaluateJavaScript("window.openIToolSettings?.()", completionHandler: nil)
    }
    @objc func findShow() { web.evaluateJavaScript("window.findCatalog?.()", completionHandler: nil) }
    @objc func zoomIn() { setCatalogZoom(min(2, web.pageZoom + 0.1)) }
    @objc func zoomOut() { setCatalogZoom(max(0.6, web.pageZoom - 0.1)) }
    @objc func resetZoom() { setCatalogZoom(1) }
    func alert(_ title: String, _ message: String) {
        let alert = NSAlert(); alert.messageText = title; alert.informativeText = message
        alert.beginSheetModal(for: window)
    }
    func catalogSource(showID requestedShowID: Int? = nil, sourceID: Int) -> CatalogSourceContext? {
        guard sourceID > 0, let shows = activeCatalog["shows"] as? [[String: Any]] else { return nil }
        for show in shows {
            guard let showID = integer(show["id"]), requestedShowID == nil || showID == requestedShowID,
                  let sources = show["sources"] as? [[String: Any]] else { continue }
            for source in sources where integer(source["id"]) == sourceID {
                let label = source["version"] as? String ?? ""
                guard label.range(of: "^V\\.[0-9]{1,3}$", options: .regularExpression) != nil,
                      let version = Int(label.dropFirst(2)) else { return nil }
                return CatalogSourceContext(
                    showID: showID, sourceID: sourceID,
                    date: show["date"] as? String ?? "",
                    venue: show["venue"] as? String ?? "",
                    city: [show["city"] as? String, show["state"] as? String, show["country"] as? String]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "),
                    versionLabel: label, taper: source["taper"] as? String ?? "", version: version,
                    isOnDrive: (source["status"] as? String)?.caseInsensitiveCompare("OTD") == .orderedSame
                )
            }
        }
        return nil
    }
    func integer(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? NSNumber { return value.intValue }
        if let value = value as? String { return Int(value) }
        return nil
    }
    func payload(_ value: String) -> [String: Any]? {
        guard let data = value.data(using: .utf8), data.count <= 128 * 1024 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
    func evaluateCallback(_ name: String, _ value: Any) {
        guard ["macLiveLinks", "macLiveAlbumState", "macPlayerState", "macLibraryState", "macDownloadState", "macPlexState",
               "macVisualizerLevels", "macVisualizerWindowState", "macEqualizerState", "macStudioState", "itoolStudioCoverState",
               "macPlexCoverageState", "itoolListeningHistoryState"].contains(name) else { return }
        web?.evaluateJavaScript("window.\(name)?.(\(javascriptJSON(value)))", completionHandler: nil)
    }
    func configurePlayerCallbacks() {
        playerController.onEqualizerAvailability = { [weak self] available in
            self?.evaluateCallback("macEqualizerState", ["available": available as Any? ?? NSNull()])
        }
        playerController.onVisualizerLevels = { [weak self] levels in
            self?.evaluateCallback("macVisualizerLevels", levels)
        }
        playerController.onTrackListChange = { [weak self] event in
            guard let self = self else { return }
            let rows = event["tracks"] as? [[String: Any]] ?? []
            self.playerTracks = rows.map { row in
                var item: [String: Any] = ["title": row["title"] as? String ?? "Track"]
                if let duration = row["duration"] { item["durationSeconds"] = duration }
                return item
            }
            self.publishPlayerState()
        }
        playerController.onArtworkChange = { [weak self] data in
            self?.evaluateCallback("macPlayerArtwork", ["image": data.map { "data:image/jpeg;base64," + $0.base64EncodedString() } ?? ""])
        }
        playerController.onStateChange = { [weak self] event in
            self?.lastPlayerState = event
            self?.publishPlayerState()
        }
    }
    func resetRecordingEQ() {
        playerController.setEqualizer(.flat)
        evaluateCallback("macEqualizerState", ["reset": true])
    }
    private func publishVisualizerWindowState() {
        let visible = window.occlusionState.contains(.visible)
        if !visible { playerController.setVisualizerActive(false) }
        evaluateCallback("macVisualizerWindowState", ["visible": visible, "fullScreen": window.styleMask.contains(.fullScreen)])
    }
    func windowDidChangeOcclusionState(_ notification: Notification) { publishVisualizerWindowState() }
    func windowDidEnterFullScreen(_ notification: Notification) { publishVisualizerWindowState() }
    func windowDidExitFullScreen(_ notification: Notification) { publishVisualizerWindowState() }
    func configurePlexCallbacks() {
        plexService.onStatusChange = { [weak self] _ in self?.publishPlexState() }
    }
    func publishPlexState(statusOverride: String? = nil,
                          messageOverride: String? = nil) {
        let status = plexService.status
        let uiStatus: String
        if let statusOverride = statusOverride { uiStatus = statusOverride }
        else if status.phase == "keychainLocked" { uiStatus = "locked" }
        else if status.phase == "authorizing" || status.phase == "loadingServers" { uiStatus = "connecting" }
        else if status.phase == "failed" { uiStatus = status.connected ? "connected" : "error" }
        else { uiStatus = status.connected ? "connected" : "disconnected" }
        let serverRows = plexServers.map { server in
            ["id": server.id, "name": server.name,
             "selected": server.id == status.selectedServerID] as [String: Any]
        }
        let matchRows = plexMatchOrder.compactMap { id -> [String: Any]? in
            guard let match = plexMatches[id] else { return nil }
            let duration = match.tracks.compactMap(\.duration).reduce(0, +)
            var row: [String: Any] = [
                "id": id, "title": match.collection,
                "subtitle": "\(match.tracks.count) tracks · archive v\(match.version)"
            ]
            if duration > 0 { row["durationSeconds"] = duration }
            return row
        }
        var value: [String: Any] = [
            "status": uiStatus, "message": messageOverride ?? status.message,
            "searching": plexSearching, "servers": serverRows, "matches": matchRows,
            "libraries": plexLibraries.map { ["id": $0.id, "name": $0.name, "selected": $0.id == status.selectedLibraryID] as [String: Any] },
            "loadingLibraries": plexLoadingLibraries, "libraryMessage": plexLibraryMessage
        ]
        if let selected = status.selectedLibraryID, plexLibraries.contains(where: { $0.id == selected }) {
            value["libraryId"] = selected
        }
        if let id = status.selectedServerID { value["serverId"] = id }
        if let name = status.selectedServerName { value["serverName"] = name }
        evaluateCallback("macPlexState", value)
    }
    func beginPlexConnection() {
        cancelPlexSearch()
        clearPlexLibraries()
        plexAuthorizationGeneration += 1
        let generation = plexAuthorizationGeneration
        plexAuthorizationDeadline = Date().addingTimeInterval(5 * 60)
        plexServers = []; plexMatches = [:]; plexMatchOrder = []; plexSearching = false
        publishPlexState(statusOverride: "connecting", messageOverride: "Opening Plex sign-in…")
        plexService.beginConnection { [weak self] result in
            guard let self = self, generation == self.plexAuthorizationGeneration else { return }
            switch result {
            case .failure(let error):
                guard (error as? PlexServiceError)?.isCancellation != true else { return }
                let state = self.plexService.status.connected ? "connected" : "error"
                self.publishPlexState(statusOverride: state, messageOverride: error.localizedDescription)
            case .success(let session):
                guard NSWorkspace.shared.open(session.authorizationURL) else {
                    let state = self.plexService.status.connected ? "connected" : "error"
                    self.publishPlexState(statusOverride: state, messageOverride: "The Plex sign-in page could not be opened.")
                    return
                }
                self.publishPlexState(statusOverride: "connecting", messageOverride: "Finish signing in with Plex in your browser…")
                self.pollPlexConnection(pinID: session.pinID, generation: generation)
            }
        }
    }
    func pollPlexConnection(pinID: Int, generation: Int) {
        guard generation == plexAuthorizationGeneration else { return }
        guard Date() < plexAuthorizationDeadline else {
            let state = plexService.status.connected ? "connected" : "error"
            publishPlexState(statusOverride: state, messageOverride: "Plex sign-in timed out. Choose Connect Plex to try again.")
            return
        }
        plexService.pollConnection(pinID: pinID) { [weak self] result in
            guard let self = self, generation == self.plexAuthorizationGeneration else { return }
            switch result {
            case .failure(let error):
                guard (error as? PlexServiceError)?.isCancellation != true else { return }
                let state = self.plexService.status.connected ? "connected" : "error"
                self.publishPlexState(statusOverride: state, messageOverride: error.localizedDescription)
            case .success(.pending):
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    self?.pollPlexConnection(pinID: pinID, generation: generation)
                }
            case .success(.connected):
                self.studioController.handle(["action": "studioReset"])
                self.refreshPlexServers()
            }
        }
    }
    func refreshPlexServers(allowingKeychainInteraction: Bool = false) {
        cancelPlexSearch()
        clearPlexLibraries()
        plexService.refreshServers(allowingKeychainInteraction: allowingKeychainInteraction) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let servers):
                self.plexServers = servers
                self.refreshPlexLibraries()
            case .failure(let error):
                if self.plexService.status.phase == "keychainLocked" { self.publishPlexState(); return }
                guard (error as? PlexServiceError)?.isCancellation != true else { return }
                let state = self.plexService.status.connected ? "connected" : "error"
                self.publishPlexState(statusOverride: state, messageOverride: error.localizedDescription)
            }
        }
    }
    func clearPlexLibraries() {
        if plexLiveAlbumWork != nil { cancelLiveAlbum() }
        cancelPlexRecordingCoverage()
        plexLibraryGeneration += 1
        plexLibraries = []
        plexLibraryMessage = ""
        plexLoadingLibraries = false
        plexMatches = [:]
        plexMatchOrder = []
    }
    func refreshPlexLibraries() {
        guard let server = plexService.status.selectedServerID else { return }
        cancelPlexSearch()
        clearPlexLibraries()
        let generation = plexLibraryGeneration
        plexLoadingLibraries = true
        publishPlexState()
        plexService.refreshLibraries { [weak self] result in
            guard let self = self, self.plexLibraryGeneration == generation,
                  self.plexService.status.selectedServerID == server else { return }
            self.plexLoadingLibraries = false
            switch result {
            case .success(let libraries):
                self.plexLibraries = libraries
                if libraries.isEmpty {
                    self.plexLibraryMessage = "No music libraries are available to this Plex account on this server."
                }
            case .failure(let error):
                self.plexLibraryMessage = error.localizedDescription
            }
            self.publishPlexState()
        }
    }
    func stopPlexPlayback() {
        guard playerUsesPlex else { return }
        playerUsesPlex = false
        playerClosed = true
        playerController.stop()
        publishPlayerState(overrideStatus: "closed")
    }
    func plexDateAndVersion(_ rawQuery: String) -> (date: String, version: Int?)? {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query.count <= 300 else { return nil }
        let range = NSRange(query.startIndex..., in: query)
        let dateExpression = try! NSRegularExpression(pattern: "[0-9]{4}-[0-9]{2}-[0-9]{2}")
        var date: String?
        if let match = dateExpression.firstMatch(in: query, range: range),
           let matchRange = Range(match.range, in: query) { date = String(query[matchRange]) }
        if date == nil, let shows = activeCatalog["shows"] as? [[String: Any]] {
            let needle = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            let dates = Set(shows.compactMap { show -> String? in
                let fields = [show["venue"], show["city"], show["state"], show["country"]]
                    .compactMap { $0 as? String }.joined(separator: " ")
                    .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                return fields.contains(needle) ? show["date"] as? String : nil
            })
            if dates.count == 1 { date = dates.first }
        }
        guard let date = date else { return nil }
        let versionExpression = try! NSRegularExpression(pattern: "(?i)(?:\\.v|\\bv\\.?|version\\s*)([0-9]{1,3})")
        var version: Int?
        if let match = versionExpression.firstMatch(in: query, range: range),
           let versionRange = Range(match.range(at: 1), in: query) { version = Int(query[versionRange]) }
        return (date, version)
    }
    func cancelPlexSearch(closePendingPlayer: Bool = true) {
        plexSearchGeneration += 1
        let pendingPlayer = plexAutoplaySearch
        plexService.cancelSearch()
        plexSearching = false
        plexAutoplaySearch = false
        if closePendingPlayer && pendingPlayer && !playerUsesPlex {
            playerClosed = true
            playerController.stop()
            publishPlayerState(overrideStatus: "closed")
        }
    }
    var supportedVisualizerIDs: Set<String> {
        guard let url = Bundle.main.url(forResource: "visualizers", withExtension: "json"), let data = try? Data(contentsOf: url),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: String]], rows.count <= 30 else { return ["ember", "tidal", "prism", "tunnel"] }
        return Set(rows.compactMap { $0["id"] })
    }
    func rememberPlexMatch(_ result: PlexSearchResult) -> String {
        let id = UUID().uuidString
        plexMatches[id] = result
        plexMatchOrder.removeAll { $0 == id }
        plexMatchOrder.insert(id, at: 0)
        if plexMatchOrder.count > 20 {
            for expired in plexMatchOrder.dropFirst(20) { plexMatches.removeValue(forKey: expired) }
            plexMatchOrder = Array(plexMatchOrder.prefix(20))
        }
        return id
    }
    func searchPlex(date: String, preferredVersion: Int?, autoplay: Bool, context: String? = nil) {
        guard plexService.status.connected else {
            publishPlexState(statusOverride: "disconnected", messageOverride: "Connect Plex before searching your archive.")
            return
        }
        guard !plexLoadingLibraries, let libraryID = plexService.status.selectedLibraryID,
              plexLibraries.contains(where: { $0.id == libraryID }) else {
            publishPlexState(messageOverride: "Choose a Plex music library before searching.")
            return
        }
        cancelPlexSearch()
        plexSearchGeneration += 1
        let searchGeneration = plexSearchGeneration
        if autoplay {
            cancelLiveAlbum()
            liveAlbumNotice = ""
            playerController.stop()
            playerClosed = false
            playerUsesPlex = false
            playerContextLabel = context ?? "TOOL \(date) · Plex"
            playerTracks = []
            lastPlayerState = ["status": "loading", "message": "Searching your Plex archive…"]
            publishPlayerState()
        }
        plexSearching = true
        plexAutoplaySearch = autoplay
        if !autoplay { plexMatches = [:]; plexMatchOrder = [] }
        let versionText = preferredVersion.map { ".v\($0)" } ?? ""
        publishPlexState(messageOverride: "Searching Plex for tool\(date)\(versionText)…")
        plexService.search(showDate: date, preferredVersion: preferredVersion) { [weak self] result in
            guard let self = self, searchGeneration == self.plexSearchGeneration else { return }
            self.plexSearching = false
            self.plexAutoplaySearch = false
            switch result {
            case .failure(let error):
                self.publishPlexState(messageOverride: error.localizedDescription)
                if autoplay {
                    self.lastPlayerState = ["status": "failed", "message": error.localizedDescription]
                    self.playerClosed = false
                    self.publishPlayerState()
                }
            case .success(let match):
                _ = self.rememberPlexMatch(match)
                self.publishPlexState(messageOverride: "Found the exact archive recording on Plex.")
                if autoplay { self.playPlexMatch(match, context: context) }
            }
        }
    }
    func playPlexMatch(_ match: PlexSearchResult, context: String? = nil, startTrack: Int = 0,
                       historyKind: PlayerController.HistoryKind = .live) {
        cancelLiveAlbum()
        liveAlbumNotice = ""
        resetRecordingEQ()
        playerClosed = false
        playerUsesPlex = true
        playerContextLabel = context ?? match.collection
        playerTracks = []
        lastPlayerState = ["status": "loading", "message": "Opening direct audio from Plex…"]
        publishPlayerState()
        match.withNativePlaybackTracks { tracks in
            playerController.loadRemoteTracks(tracks, collection: match.collection, startTrack: startTrack, autoplay: true,
                                              historyKind: historyKind)
        }
    }
    func cancelPlexRecordingCoverage(notify: Bool = true) {
        guard let request = plexCoverageRequest else { return }
        plexCoverageRequest = nil
        plexService.cancelRecordingCoverage()
        if notify {
            evaluateCallback("macPlexCoverageState", [
                "requestId": request.id, "serverId": request.server, "libraryId": request.library,
                "status": "idle", "matches": []
            ])
        }
    }
    func startPlexRecordingCoverage(_ request: [String: Any]) {
        guard let requestID = request["requestId"] as? Int, (1...9_007_199_254_740_991).contains(requestID),
              let serverID = request["serverId"] as? String, !serverID.isEmpty, serverID.count <= 200,
              let libraryID = request["libraryId"] as? String, !libraryID.isEmpty, libraryID.count <= 20 else { return }
        let publish: (PlexCoverageResult) -> Void = { [weak self] result in
            self?.evaluateCallback("macPlexCoverageState", [
                "requestId": requestID, "serverId": serverID, "libraryId": libraryID,
                "status": result.status.rawValue, "matches": result.matches.map(\.summary)
            ])
        }
        guard !testing else { publish(.unavailable); return }
        let status = plexService.status
        guard status.connected, !plexLoadingLibraries, status.selectedServerID == serverID,
              status.selectedLibraryID == libraryID, plexLibraries.contains(where: { $0.id == libraryID }) else {
            publish(.unavailable)
            return
        }
        plexCoverageRequest = (requestID, serverID, libraryID)
        plexService.scanRecordingCoverage(serverID: serverID, libraryID: libraryID) { [weak self] result in
            guard let self = self, self.plexCoverageRequest?.id == requestID else { return }
            self.plexCoverageRequest = nil
            publish(result)
        }
    }
    func handlePlex(_ request: [String: Any]) {
        guard let action = request["action"] as? String else { return }
        if action == "coverage" { startPlexRecordingCoverage(request); return }
        if action == "cancelCoverage" {
            if let requestID = request["requestId"] as? Int, plexCoverageRequest?.id == requestID {
                cancelPlexRecordingCoverage(notify: false)
            }
            return
        }
        // Appearance/catalog smoke tests must not access the user's Plex account.
        if testing {
            evaluateCallback("macPlexState", ["status": "disconnected", "message": "Isolated UI fixture", "servers": [], "libraries": [], "matches": []])
            return
        }
        if action.hasPrefix("studio") {
            if action == "studioPlay" || action == "studioPlayOffline" { cancelLiveAlbum() }
            if action == "studioPlay" { cancelPlexSearch() }
            if ["studioArtworkChoose", "studioArtworkRemove"].contains(action) { studioArtwork.handle(request); return }
            studioController.handle(request); return
        }
        switch action {
        case "status":
            let status = plexService.status
            if status.connected && !["keychainLocked", "loadingServers", "authorizing"].contains(status.phase) {
                if plexServers.isEmpty { refreshPlexServers(); return }
                if status.selectedServerID != nil && plexLibraries.isEmpty && !plexLoadingLibraries && plexLibraryMessage.isEmpty {
                    refreshPlexLibraries()
                    return
                }
            }
            publishPlexState()
        case "unlock":
            guard plexService.status.phase == "keychainLocked" else { return }
            refreshPlexServers(allowingKeychainInteraction: true)
        case "connect":
            studioController.handle(["action": "studioReset"])
            beginPlexConnection()
        case "disconnect":
            studioController.handle(["action": "studioCancel"])
            clearPlexLibraries()
            plexAuthorizationGeneration += 1
            plexSearchGeneration += 1
            let shouldClosePlexPlayer = playerUsesPlex || plexAutoplaySearch
            plexSearching = false; plexServers = []; plexMatches = [:]; plexMatchOrder = []
            plexAutoplaySearch = false
            plexService.cancelSearch()
            if shouldClosePlexPlayer {
                playerUsesPlex = false
                playerClosed = true
                playerController.stop()
                publishPlayerState(overrideStatus: "closed")
            }
            do { try plexService.disconnect(); studioController.handle(["action": "studioReset"]); publishPlexState() }
            catch { publishPlexState(statusOverride: "error", messageOverride: error.localizedDescription) }
        case "servers": refreshPlexServers()
        case "selectServer":
            guard let id = request["serverId"] as? String, id != plexService.status.selectedServerID,
                  plexServers.contains(where: { $0.id == id }) else { return }
            cancelPlexSearch()
            do {
                try plexService.selectServer(id: id)
                stopPlexPlayback()
                refreshPlexLibraries()
            } catch {
                publishPlexState(statusOverride: plexService.status.connected ? "connected" : "error",
                                 messageOverride: error.localizedDescription)
            }
        case "refreshLibraries":
            refreshPlexLibraries()
        case "selectLibrary":
            guard !plexLoadingLibraries, let id = request["libraryId"] as? String,
                  id != plexService.status.selectedLibraryID, plexLibraries.contains(where: { $0.id == id }) else { return }
            cancelPlexSearch()
            if plexLiveAlbumWork != nil { cancelLiveAlbum() }
            cancelPlexRecordingCoverage()
            do {
                try plexService.selectLibrary(id: id)
                plexMatches = [:]
                plexMatchOrder = []
                plexLibraryMessage = ""
                stopPlexPlayback()
            } catch {
                plexLibraryMessage = error.localizedDescription
            }
            publishPlexState()
        case "search":
            guard let query = request["query"] as? String, let parsed = plexDateAndVersion(query) else {
                plexSearching = false
                publishPlexState(messageOverride: "Enter a show date such as 1993-06-23. A venue works when it identifies one catalog show.")
                return
            }
            searchPlex(date: parsed.date, preferredVersion: parsed.version, autoplay: false)
        case "play":
            guard let showID = integer(request["showId"]), let sourceID = integer(request["sourceId"]),
                  let source = catalogSource(showID: showID, sourceID: sourceID) else { return }
            searchPlex(date: source.date, preferredVersion: source.version, autoplay: true,
                       context: source.displayContext + " · Plex")
        case "playMatch":
            guard let id = request["matchId"] as? String, let match = plexMatches[id] else { return }
            playPlexMatch(match)
        default: break
        }
    }
    func attachStudioCover(_ target: DesktopArtworkTarget) {
        let identity = playerController.artworkIdentity
        activeStudioCover = (StudioArtworkKey(server: target.server, library: target.library, title: target.title), identity)
        studioArtwork.playbackCover(target) { [weak self] data in self?.playerController.setArtwork(data, for: identity) }
    }
    func publishPlayerState(overrideStatus: String? = nil) {
        let nativeStatus = lastPlayerState["status"] as? String ?? "idle"
        let mappedStatus: String
        if let overrideStatus = overrideStatus { mappedStatus = overrideStatus }
        else if playerClosed || nativeStatus == "idle" { mappedStatus = "closed" }
        else if nativeStatus == "failed" { mappedStatus = "error" }
        else if nativeStatus == "buffering" && playerTracks.isEmpty { mappedStatus = "loading" }
        else { mappedStatus = nativeStatus }
        let playbackMessage = lastPlayerState["message"] as? String ?? ""
        var state: [String: Any] = [
            "visible": !playerClosed && mappedStatus != "closed",
            "status": mappedStatus,
            "title": lastPlayerState["title"] as? String ?? (mappedStatus == "loading" ? "Loading recording…" : "Nothing playing"),
            "context": playerContextLabel,
            "message": playbackMessage.isEmpty ? liveAlbumNotice : playbackMessage,
            "elapsed": lastPlayerState["elapsed"] ?? 0,
            "duration": lastPlayerState["duration"] ?? NSNull(),
            "trackIndex": lastPlayerState["trackIndex"] ?? -1,
            "canPrevious": lastPlayerState["canPrevious"] ?? false,
            "canNext": lastPlayerState["canNext"] ?? false,
            "tracks": playerTracks, "queueEditingSupported": true,
            "queueRevision": lastPlayerState["queueRevision"] ?? "",
            "canUndoQueueEdit": lastPlayerState["canUndoQueueEdit"] ?? false
        ]
        if mappedStatus == "error" { state["error"] = lastPlayerState["message"] as? String ?? "Playback unavailable" }
        if mappedStatus != "closed" {
            for key in ["historyTrackId", "historyKind", "historySeekId", "historySeeking"] { state[key] = lastPlayerState[key] }
        }
        evaluateCallback("macPlayerState", state)
    }
    func handleLive(_ request: [String: Any]) {
        guard let action = request["action"] as? String else { return }
        if action == "resolve" {
            guard let showID = integer(request["showId"]),
                  let requested = request["sources"] as? [[String: Any]], requested.count <= 100 else { return }
            let contexts = requested.compactMap { source -> CatalogSourceContext? in
                guard let sourceID = integer(source["id"]) else { return nil }
                return catalogSource(showID: showID, sourceID: sourceID)
            }
            if testing {
                let rows = contexts.map { ["sourceId": $0.sourceID, "downloadAvailable": false,
                                           "message": "Live links disabled during the offline self-test"] as [String: Any] }
                evaluateCallback("macLiveLinks", ["showId": showID, "sources": rows])
                return
            }
            liveLinkService.loadDownloadLinks { [weak self] result in
                guard let self = self else { return }
                var rows = [[String: Any]]()
                switch result {
                case .success(let links):
                    self.liveDownloadLinks = links
                    rows = contexts.map { context in
                        ["sourceId": context.sourceID,
                         "downloadAvailable": links[context.showID]?[context.sourceID] != nil,
                         "message": links[context.showID]?[context.sourceID] == nil ? "No original download link published" : ""]
                    }
                case .failure(let error):
                    rows = contexts.map { ["sourceId": $0.sourceID, "downloadAvailable": false,
                                           "message": "Live links unavailable: \(error.localizedDescription)"] }
                }
                self.evaluateCallback("macLiveLinks", ["showId": showID, "sources": rows])
            }
        } else if action == "openDownload", let sourceID = integer(request["sourceId"]),
                  let context = catalogSource(sourceID: sourceID) {
            openDownloadLink(context)
        }
    }
    func openDownloadLink(_ context: CatalogSourceContext) {
        let open: (LiveMediaService.DownloadLinks) -> Void = { [weak self] links in
            guard let url = links[context.showID]?[context.sourceID] else {
                self?.alert("Download unavailable", "The Tool Drive Project has not published an original download link for this source.")
                return
            }
            guard let self = self else { return }
            if #available(macOS 11.3, *), let library = self.libraryController {
                if let existing = self.downloadBrowsers[context.sourceID] as? DownloadBrowser {
                    existing.show()
                    return
                }
                do {
                    let browser = try DownloadBrowser(library: library, source: context.libraryDescriptor, folderURL: url)
                    browser.setExclusiveGlass(self.exclusiveGlassActive)
                    browser.onProgress = { [weak self] progress in
                        self?.publishDownload(sourceID: context.sourceID, status: "downloading",
                                              progress: progress.fraction, message: progress.message,
                                              title: context.displayContext)
                    }
                    browser.onCompletion = { [weak self] result in
                        switch result {
                        case .success:
                            self?.publishDownload(sourceID: context.sourceID, status: "complete", progress: 1,
                                                  message: "Saved original audio to Library", title: context.displayContext)
                            self?.publishLibrary()
                        case .failure(let error):
                            let status: String
                            if case LibraryError.canceled = error { status = "cancelled" } else { status = "failed" }
                            self?.publishDownload(sourceID: context.sourceID, status: status, progress: 0,
                                                  message: error.localizedDescription, title: context.displayContext)
                        }
                    }
                    browser.onClose = { [weak self, weak browser] in
                        guard let self = self, let browser = browser,
                              self.downloadBrowsers[context.sourceID] === browser else { return }
                        self.downloadBrowsers.removeValue(forKey: context.sourceID)
                    }
                    self.downloadBrowsers[context.sourceID] = browser
                    browser.show()
                } catch {
                    self.alert("Download unavailable", error.localizedDescription)
                }
            } else {
                NSWorkspace.shared.open(url)
            }
        }
        if !liveDownloadLinks.isEmpty { open(liveDownloadLinks); return }
        liveLinkService.loadDownloadLinks { [weak self] result in
            switch result {
            case .success(let links): self?.liveDownloadLinks = links; open(links)
            case .failure(let error): self?.alert("Download unavailable", error.localizedDescription)
            }
        }
    }
    func handlePlayer(_ request: [String: Any]) {
        guard let action = request["action"] as? String else { return }
        switch action {
        case "liveAlbum":
            startLiveAlbum(request)
        case "liveAlbumPlexInventory":
            startPlexLiveAlbumInventory(request)
        case "cancelLiveAlbum":
            guard let id = LiveAlbumRequest.requestID(request["requestId"]),
                  liveAlbumPreparation?.requestID == id || plexLiveAlbumWork?.requestID == id else { return }
            cancelLiveAlbum()
        case "load":
            cancelLiveAlbum()
            liveAlbumNotice = ""
            guard let showID = integer(request["showId"]), let sourceID = integer(request["sourceId"]),
                  let context = catalogSource(showID: showID, sourceID: sourceID), context.isOnDrive else {
                lastPlayerState = ["status": "failed", "message": "This recording is not currently streamable."]
                playerClosed = false; publishPlayerState(); return
            }
            if plexAutoplaySearch { cancelPlexSearch() }
            playerClosed = false
            playerUsesPlex = false
            playerContextLabel = context.displayContext
            playerTracks = []
            lastPlayerState = ["status": "loading", "message": "Loading tracks from the Tool Drive Project…"]
            publishPlayerState()
            resetRecordingEQ()
            playerController.loadLiveSource(showID: context.showID, sourceID: context.sourceID,
                                             date: context.date, version: context.version,
                                             venue: context.venue, versionLabel: context.versionLabel)
        case "toggle": playerController.toggle()
        case "previous": playerController.previous()
        case "next": playerController.next()
        case "seek":
            if let seconds = (request["seconds"] as? NSNumber)?.doubleValue, seconds.isFinite { playerController.seek(to: seconds) }
        case "moveUpcoming":
            if let index = integer(request["index"]), let destination = integer(request["destination"]), let raw = request["revision"] as? String, let revision = UUID(uuidString: raw) { playerController.moveUpcoming(index, to: destination, revision: revision) }
        case "undoQueueEdit":
            if let raw = request["revision"] as? String, let revision = UUID(uuidString: raw) { playerController.undoQueueEdit(revision: revision) }
        case "removeUpcoming":
            if let index = integer(request["index"]), let raw = request["revision"] as? String, let revision = UUID(uuidString: raw) { playerController.removeUpcoming(index, revision: revision) }
        case "clearUpcoming":
            if let raw = request["revision"] as? String, let revision = UUID(uuidString: raw) { playerController.clearUpcoming(revision: revision) }
        case "playTrack":
            if let index = integer(request["index"]) { playerController.selectTrack(index) }
        case "close":
            cancelLiveAlbum()
            liveAlbumNotice = ""
            if plexAutoplaySearch { cancelPlexSearch(closePendingPlayer: false) }
            playerClosed = true; playerUsesPlex = false
            playerController.stop(); publishPlayerState(overrideStatus: "closed")
        case "playLibrary":
            guard let sourceID = itemSourceID(request) else { return }
            playLibrary(sourceID: sourceID, startTrack: integer(request["trackIndex"]) ?? 0)
        default: break
        }
    }
    func cancelLiveAlbum(notify: Bool = true) {
        let plexWork = plexLiveAlbumWork
        plexLiveAlbumWork = nil
        plexWork?.operation.cancel()
        if let preparation = liveAlbumPreparation {
            preparation.cancel(notify: notify)
            liveAlbumPreparation = nil
        } else if notify, let plexWork = plexWork {
            publishLiveAlbumStatus(.cancelled, id: plexWork.requestID)
        }
    }

    private func publishLiveAlbumStatus(_ status: LiveAlbumUpdate.Status, id: Int, total: Int = 0) {
        evaluateCallback("macLiveAlbumState", LiveAlbumUpdate(requestID: id, status: status, completed: 0,
                         total: total, matches: []).summary)
    }

    private func isSelectedPlexLiveLibrary(serverID: String, libraryID: String) -> Bool {
        let status = plexService.status
        return status.connected && !plexLoadingLibraries && status.selectedServerID == serverID &&
            status.selectedLibraryID == libraryID && plexLibraries.contains(where: { $0.id == libraryID })
    }

    private func startPlexLiveAlbumInventory(_ request: [String: Any]) {
        guard let id = LiveAlbumRequest.requestID(request["requestId"]) else { return }
        cancelLiveAlbum()
        guard !testing, let serverID = request["serverId"] as? String, let libraryID = request["libraryId"] as? String,
              isSelectedPlexLiveLibrary(serverID: serverID, libraryID: libraryID) else {
            publishLiveAlbumStatus(.unavailable, id: id)
            return
        }
        if plexAutoplaySearch { cancelPlexSearch() }
        let work = PlexLiveAlbumWork(requestID: id, serverID: serverID, libraryID: libraryID)
        plexLiveAlbumWork = work
        plexService.scanLiveAlbumInventory(serverID: serverID, libraryID: libraryID, operation: work.operation) { [weak self, weak work] result in
            guard let self = self, let work = work, self.plexLiveAlbumWork === work else { return }
            guard self.isSelectedPlexLiveLibrary(serverID: serverID, libraryID: libraryID),
                  case .success(let inventory) = result else {
                self.plexLiveAlbumWork = nil
                self.publishLiveAlbumStatus(.unavailable, id: id)
                return
            }
            work.inventory = inventory
            self.evaluateCallback("macLiveAlbumState", [
                "requestId": id, "status": "inventory", "matches": inventory.matches.map(\.summary)
            ])
        }
    }

    func startLiveAlbum(_ request: [String: Any]) {
        guard let id = LiveAlbumRequest.requestID(request["requestId"]) else { return }
        let provider = request["provider"] ?? "tdp"
        let usePlex = (provider as? String) == "plex"
        guard usePlex || (provider as? String) == "tdp" else {
            publishLiveAlbumStatus(.unavailable, id: id)
            return
        }
        if !usePlex { cancelLiveAlbum() }
        let total = (request["tracks"] as? [[String: Any]])?.count ?? 0
        guard !testing, let album = LiveAlbumRequest.parse(request, catalog: activeCatalog, requireOnDrive: !usePlex) else {
            if plexLiveAlbumWork?.requestID == id { cancelLiveAlbum(notify: false) }
            publishLiveAlbumStatus(.unavailable, id: id, total: total)
            return
        }

        let resolve: LiveAlbumPreparation.Resolver
        let stopResolver: () -> Void
        if usePlex {
            guard liveAlbumPreparation == nil, let work = plexLiveAlbumWork, work.requestID == id,
                  work.serverID == request["serverId"] as? String, work.libraryID == request["libraryId"] as? String,
                  isSelectedPlexLiveLibrary(serverID: work.serverID, libraryID: work.libraryID),
                  let inventory = work.inventory else {
                if plexLiveAlbumWork?.requestID == id { cancelLiveAlbum(notify: false) }
                publishLiveAlbumStatus(.unavailable, id: id, total: total)
                return
            }
            resolve = { source, complete in
                let manifest = source.manifest
                complete(Result { try inventory.tracks(.init(date: manifest.date, version: manifest.version)) })
            }
            stopResolver = {}
        } else {
            let media = LiveMediaService()
            resolve = { source, complete in
                media.resolveTracks(showID: source.showID, sourceID: source.sourceID, date: source.manifest.date,
                                    version: source.manifest.version, completion: complete)
            }
            stopResolver = media.cancelTrackResolution
        }
        if plexAutoplaySearch { cancelPlexSearch() }
        let preparation = LiveAlbumPreparation(album, resolve: resolve, stopResolver: stopResolver) { [weak self] update in
            guard let self = self, self.liveAlbumPreparation?.requestID == update.requestID else { return }
            if update.status != .preparing {
                self.liveAlbumPreparation = nil
                self.plexLiveAlbumWork = nil
            }
            if update.status == .ready {
                let skipped = update.total - update.matches.count
                self.liveAlbumNotice = skipped == 0 ? "" : "Skipped \(skipped) unverified \(skipped == 1 ? "track" : "tracks")."
                self.playerClosed = false
                self.playerUsesPlex = usePlex
                self.playerContextLabel = usePlex ? album.title + " · Plex" : album.title
                self.playerTracks = []
                self.lastPlayerState = ["status": "loading"]
                self.resetRecordingEQ()
                let tracks = update.matches.map(\.track)
                if usePlex { self.playerController.loadRemoteTracks(tracks, collection: album.title) }
                else { self.playerController.loadResolvedArchiveAlbum(tracks, collection: album.title) }
            }
            self.evaluateCallback("macLiveAlbumState", update.summary)
        }
        liveAlbumPreparation = preparation
        preparation.start()
    }

    func playLibrary(sourceID: Int, startTrack: Int) {
        guard let library = libraryController, let entry = library.entry(sourceID: sourceID) else {
            alert("Recording unavailable", "This recording is no longer in the Library."); publishLibrary(); return
        }
        if plexAutoplaySearch { cancelPlexSearch() }
        let sorted = entry.tracks.sorted { ($0.trackNumber, $0.filename) < ($1.trackNumber, $1.filename) }
        let urls = sorted.compactMap { library.trackURL(sourceID: sourceID, trackNumber: $0.trackNumber) }
        guard urls.count == sorted.count, !urls.isEmpty else {
            alert("Recording unavailable", "One or more audio files are missing from this Library recording."); return
        }
        cancelLiveAlbum()
        liveAlbumNotice = ""
        playerClosed = false
        playerUsesPlex = false
        playerContextLabel = [entry.source.date, entry.source.venue, entry.source.version].filter { !$0.isEmpty }.joined(separator: " · ")
        playerTracks = []
        lastPlayerState = ["status": "loading", "message": "Opening lossless local audio…"]
        publishPlayerState()
        let tracks = zip(sorted, urls).map { track, url in
            LiveTrack(number: track.trackNumber, title: track.title,
                      duration: track.durationSeconds.map(TimeInterval.init), url: url)
        }
        resetRecordingEQ()
        playerController.loadTracks(tracks, collection: playerContextLabel,
                                    startTrack: max(0, min(startTrack, urls.count - 1)), autoplay: true)
    }
    func handleLibrary(_ request: [String: Any]) {
        guard let action = request["action"] as? String, let library = libraryController else {
            publishLibrary(error: "The Library could not be opened."); return
        }
        switch action {
        case "list": publishLibrary()
        case "refresh", "coverage":
            do { _ = try library.scanLibrary(readOnly: action == "coverage"); publishLibrary() }
            catch { publishLibrary(error: action == "coverage" ? "The Library could not be scanned." : error.localizedDescription) }
        case "openFolder":
            guard let sourceID = itemSourceID(request), let folder = library.sourceFolder(sourceID: sourceID) else { return }
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        case "remove":
            guard let sourceID = itemSourceID(request) else { return }
            do { try library.remove(sourceID: sourceID); publishLibrary() }
            catch { publishLibrary(error: "The recording could not be removed. \(error.localizedDescription)") }
        default: break
        }
    }
    func itemSourceID(_ request: [String: Any]) -> Int? {
        if let value = request["itemId"] as? String { return Int(value) }
        return integer(request["itemId"])
    }
    func publishLibrary(error: String = "") {
        guard let library = libraryController else {
            evaluateCallback("macLibraryState", ["loading": false, "error": "The Library could not be opened.",
                                                 "items": [], "coverage": LibraryCoverage.unavailable.summary]); return
        }
        let items = library.listEntries().reversed().map { entry -> [String: Any] in
            let folder = library.sourceFolder(sourceID: entry.source.sourceID)
            let size = entry.tracks.reduce(Int64(0)) { total, track in
                guard let url = library.trackURL(sourceID: entry.source.sourceID, trackNumber: track.trackNumber),
                      let values = try? url.resourceValues(forKeys: [.fileSizeKey]) else { return total }
                return total + Int64(values.fileSize ?? 0)
            }
            return [
                "id": String(entry.source.sourceID), "showId": entry.source.showID,
                "sourceId": entry.source.sourceID, "date": entry.source.date,
                "venue": entry.source.venue, "version": entry.source.version,
                "sizeBytes": size, "folderAvailable": folder != nil,
                "tracks": entry.tracks.sorted { $0.trackNumber < $1.trackNumber }.map { track in
                    var value: [String: Any] = ["title": track.title]
                    if let duration = track.durationSeconds { value["durationSeconds"] = duration }
                    return value
                }
            ]
        }
        evaluateCallback("macLibraryState", ["loading": false, "error": error, "items": Array(items), "coverage": library.coverage.summary])
    }
    func handleDownload(_ request: [String: Any]) {
        guard let action = request["action"] as? String, let sourceID = integer(request["sourceId"]) else { return }
        if action == "cancel" {
            downloadResolvers.removeValue(forKey: sourceID)?.cancelAll()
            libraryController?.cancel(sourceID: sourceID)
            publishDownload(sourceID: sourceID, status: "cancelled", progress: 0, message: "Download cancelled")
            return
        }
        guard action == "save", let showID = integer(request["showId"]),
              let context = catalogSource(showID: showID, sourceID: sourceID), context.isOnDrive,
              let library = libraryController else {
            publishDownload(sourceID: sourceID, status: "failed", progress: 0, message: "This recording cannot be saved."); return
        }
        if library.entry(sourceID: sourceID) != nil {
            publishDownload(sourceID: sourceID, status: "complete", progress: 1, message: "Already in Library"); publishLibrary(); return
        }
        guard downloadResolvers[sourceID] == nil else { return }
        let resolver = LiveMediaService()
        downloadResolvers[sourceID] = resolver
        publishDownload(sourceID: sourceID, status: "resolving", progress: 0,
                        message: "Finding tracks…", title: context.displayContext)
        resolver.resolveTracks(showID: showID, sourceID: sourceID, date: context.date, version: context.version) { [weak self, weak resolver] result in
            guard let self = self, let resolver = resolver,
                  self.downloadResolvers[sourceID] === resolver else { return }
            self.downloadResolvers.removeValue(forKey: sourceID)
            switch result {
            case .failure(let error):
                self.publishDownload(sourceID: sourceID, status: "failed", progress: 0,
                                     message: error.localizedDescription, title: context.displayContext)
            case .success(let tracks):
                let downloads = tracks.map {
                    LibraryTrackDownload(trackNumber: $0.number, title: $0.title,
                                         durationSeconds: $0.duration.map { Int($0.rounded()) }, url: $0.url)
                }
                library.saveResolvedSource(context.libraryDescriptor, tracks: downloads, progress: { [weak self] progress in
                    self?.publishDownload(sourceID: sourceID, status: "downloading", progress: progress.fraction,
                                          message: progress.message, title: context.displayContext)
                }, completion: { [weak self] result in
                    switch result {
                    case .success:
                        self?.publishDownload(sourceID: sourceID, status: "complete", progress: 1,
                                              message: "Saved to Library", title: context.displayContext)
                        self?.publishLibrary()
                    case .failure(let error):
                        let status: String
                        if case LibraryError.canceled = error { status = "cancelled" } else { status = "failed" }
                        self?.publishDownload(sourceID: sourceID, status: status, progress: 0,
                                              message: error.localizedDescription, title: context.displayContext)
                    }
                })
            }
        }
    }
    func publishDownload(sourceID: Int, status: String, progress: Double, message: String, title: String = "") {
        evaluateCallback("macDownloadState", ["sourceId": sourceID, "status": status,
                                               "progress": min(1, max(0, progress)),
                                               "message": message, "title": title])
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let value = message.body as? String else { return }
        if ["live", "player", "history", "download", "library", "plex", "toolDriveAccount"].contains(message.name) {
            guard let request = payload(value) else { return }
            if message.name == "live" { handleLive(request) }
            else if message.name == "player" { handlePlayer(request) }
            else if message.name == "history" { handleListeningHistory(request) }
            else if message.name == "toolDriveAccount" {
                switch request["action"] as? String {
                case "open": toolDriveAccountWindow.show(recording: nil)
                case "rate":
                    guard let showID = integer(request["showId"]), let sourceID = integer(request["sourceId"]),
                          let source = catalogSource(showID: showID, sourceID: sourceID), source.isOnDrive else {
                        alert("Recording unavailable", "Choose an on-drive recording from the current catalog."); return
                    }
                    toolDriveAccountWindow.show(recording: source)
                default: break
                }
            }
            else if message.name == "download" { handleDownload(request) }
            else if message.name == "library" { handleLibrary(request) }
            else { handlePlex(request) }
        } else if message.name == "theme" {
            if setCatalogTheme(value), exclusiveGlassActive { syncLiquidGlassPage() }
        } else if message.name == "wallpaper" {
            if setCatalogGlassWallpaper(value) { syncLiquidGlassPage() }
        } else if message.name == "picture" {
            guard ["blue-silhouette", "governors-ball"].contains(value) else { return }
            UserDefaults.standard.set(value, forKey: "frontRowPicture")
        } else if message.name == "showHero", ["on", "off"].contains(value) {
            UserDefaults.standard.set(value == "on", forKey: "iTool.catalog.showHero")
        } else if message.name == "appIcon" {
            let applied = AppIconController.select(value)
            web.evaluateJavaScript("window.syncIToolAppIcon?.(...\(javascriptJSON([AppIconController.selectedID])))", completionHandler: nil)
            if !applied { alert("App icon unavailable", "The selected icon could not be loaded.") }
        } else if message.name == "fieldAppearance", let data = payload(value) {
            handleFieldAppearance(data)
        } else if message.name == "logo", let data = payload(value) {
            guard let position = data["position"] as? String,
                  let logo = data["id"] as? String,
                  CatalogLogo.choices.contains(where: { $0.0 == logo }) else { return }
            let keys = ["header": "catalogHeaderLogo", "hero": "catalogHeroLogo"]
            guard let key = keys[position] else { return }
            UserDefaults.standard.set(logo, forKey: key)
        } else if message.name == "liquidGlass", ["on", "off"].contains(value) {
            setLiquidGlassEnabled(value == "on")
        } else if message.name == "glassChrome", let state = payload(value) {
            updateGlassChrome(state)
        } else if message.name == "tracklistPosition" {
            guard ["bottom", "left", "right"].contains(value) else { return }
            UserDefaults.standard.set(value, forKey: "tracklistPosition")
        } else if message.name == "equalizer", let request = payload(value) {
            guard let bass = request["bass"] as? Double, let mid = request["mid"] as? Double,
                  let treble = request["treble"] as? Double, let magik = request["magik"] as? Bool,
                  [bass, mid, treble].allSatisfy({ (-10.0...10.0).contains($0) }) else { return }
            playerController.setEqualizer(PlaybackEQSettings(bass: bass, mid: mid, treble: treble, magik: magik))
        } else if message.name == "visualizer", let request = payload(value) {
            switch request["action"] as? String {
            case "listen": playerController.setVisualizerActive(window.occlusionState.contains(.visible))
            case "idle": playerController.setVisualizerActive(false)
            case "window": publishVisualizerWindowState()
            case "fullscreen": window.toggleFullScreen(nil)
            case "lowPower":
                if let enabled = request["enabled"] as? Bool { UserDefaults.standard.set(enabled, forKey: "iTool.visualizerLowPower") }
            case "preset":
                if let id = request["id"] as? String, supportedVisualizerIDs.contains(id) {
                    UserDefaults.standard.set(id, forKey: "visualizerPreset")
                }
            default: break
            }
        } else if message.name == "updates" {
            if value == "catalog" {
                launchCatalogRefresh.cancel()
                if let operation = catalogOperation { operation.cancel() } else { startCatalogUpdate() }
            } else if value == "app" {
                launchAppCheck.cancel()
                appUpdater.performManualAction()
            }
        } else if message.name == "clipboard" {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
        } else if message.name == "savedShows" {
            do {
                guard let data = value.data(using: .utf8), let ids = try JSONSerialization.jsonObject(with: data) as? [String] else { throw CocoaError(.fileWriteUnknown) }
                try FileManager.default.createDirectory(at: dataURL, withIntermediateDirectories: true)
                try JSONSerialization.data(withJSONObject: ids, options: [.prettyPrinted, .sortedKeys]).write(to: savedURL, options: .atomic)
            } catch { alert("Could not save shows", "Your changes are available for this session, but could not be saved to disk. \(error.localizedDescription)") }
        }
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let bundled = Bundle.main.url(forResource: "index", withExtension: "html")?.standardizedFileURL
        decisionHandler(navigationAction.request.url?.standardizedFileURL == bundled ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        syncLiquidGlassPage()
        if let ack = updateAcknowledgment {
            webView.evaluateJavaScript("""
                typeof window.applyMacCatalog === 'function' && typeof window.macStudioState === 'function' &&
                Boolean(document.querySelector('#show-list .show-row, #show-list .empty'))
                """) { result, error in
                if error == nil, result as? Bool == true { try? Data("ready".utf8).write(to: ack, options: .atomic) }
            }
        }
        guard testing else {
            updateState("catalog", cacheNotice)
            launchCatalogRefresh.whenOnline { [weak self] in self?.startCatalogUpdate() }
            launchAppCheck.whenOnline { [weak self] in self?.appUpdater.checkForRelease() }
            return
        }
        var nativeFieldsOK = true
        var nativeThemeGlassOK = true
        let nativeSettingsOK = NSApp.mainMenu?.items.first?.submenu?.items.contains {
            $0.action == #selector(openSettings) && $0.keyEquivalent == "," && $0.keyEquivalentModifierMask.contains(.command)
        } == true
        if #available(macOS 26.0, *) {
            let toolbar = LiquidGlassToolbar { _ in }
            let controls = toolbar.subviews.compactMap { $0 as? NSGlassEffectView }.first?.contentView
            let buttons = controls?.subviews.compactMap { $0 as? NSButton } ?? []
            toolbar.update(theme: "liquid-glass", plexConnected: false, updatesReady: true)
            guard buttons.compactMap({ $0.identifier?.rawValue }).sorted() == ["library", "plex", "settings"],
                  let settingsButton = buttons.first(where: { $0.identifier?.rawValue == "settings" }),
                  settingsButton.toolTip == "Settings, update ready" else {
                finish(false, "Native toolbar should indicate a ready update on Settings")
                return
            }
            let backing = { controls?.layer?.backgroundColor?.alpha ?? -1 }
            toolbar.update(theme: "liquid-glass", plexConnected: false)
            guard settingsButton.toolTip == "Settings" else {
                finish(false, "Settings retained a stale update indicator")
                return
            }
            let defaultBacking = backing()
            toolbar.setThemeTransparency(0)
            let opaqueBacking = backing()
            toolbar.setThemeTransparency(100)
            let clearBacking = backing()
            let workspace = NSWorkspace.shared
            if workspace.accessibilityDisplayShouldReduceTransparency || workspace.accessibilityDisplayShouldIncreaseContrast {
                nativeThemeGlassOK = defaultBacking == 1 && opaqueBacking == 1 && clearBacking == 1
            } else {
                nativeThemeGlassOK = abs(defaultBacking - 0.4) < 0.01 && opaqueBacking == 1 && abs(clearBacking - 0.12) < 0.01
            }
            toolbar.update(theme: "front-row", plexConnected: false)
            toolbar.setThemeTransparency(0)
            nativeThemeGlassOK = nativeThemeGlassOK && abs(backing() - 0.28) < 0.01
            let sample = ClearGlassFields(frame: NSRect(x: 0, y: 0, width: 600, height: 160))
            var received = [String]()
            sample.change = { received.append($0 + ":" + $1) }
            let fields: [[String: Any]] = [
                ["id": "field-1", "kind": "search", "x": 0.0, "y": 0.0, "width": 250.0, "height": 44.0, "value": "", "label": "Search"],
                ["id": "field-2", "kind": "selection", "x": 0.0, "y": 60.0, "width": 250.0, "height": 44.0, "value": "b", "label": "Selection",
                 "options": [["value": "a", "title": "Same"], ["value": "b", "title": "Same"]]]
            ]
            sample.update(fields, scale: 1)
            sample.layoutSubtreeIfNeeded()
            let boxes = sample.subviews.compactMap { $0 as? NSGlassEffectView }
            nativeFieldsOK = boxes.count == 2 && boxes.allSatisfy { $0.style == .clear && $0.tintColor == nil }
            var adjustedFields = fields
            adjustedFields[0]["transparency"] = 0
            adjustedFields[1]["transparency"] = 75
            sample.update(adjustedFields, scale: 1)
            let searchTint = boxes.first { !($0.contentView is NSPopUpButton) }?.tintColor?.alphaComponent
            let selectTint = boxes.first { $0.contentView is NSPopUpButton }?.tintColor?.alphaComponent
            nativeFieldsOK = nativeFieldsOK && abs((searchTint ?? 0) - 0.82) < 0.01 && abs((selectTint ?? 0) - 0.205) < 0.01
            sample.update(fields, scale: 1)
            nativeFieldsOK = nativeFieldsOK && boxes.allSatisfy { $0.tintColor == nil }
            if let search = boxes.flatMap({ $0.contentView?.subviews ?? [] }).compactMap({ $0 as? NSSearchField }).first,
               let container = search.superview,
               let select = boxes.compactMap({ $0.contentView as? NSPopUpButton }).first {
                nativeFieldsOK = nativeFieldsOK && search.frame.height < container.bounds.height
                    && abs(search.frame.midY - container.bounds.midY) <= 0.5
                search.stringValue = "Lateralus"
                sample.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search))
                if let action = search.action {
                    NSApp.sendAction(action, to: search.target, from: search)
                    search.stringValue = ""
                    NSApp.sendAction(action, to: search.target, from: search)
                }
                if let item = select.item(at: 0), let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
                nativeFieldsOK = nativeFieldsOK && select.numberOfItems == 2 && received == ["field-1:Lateralus", "field-1:", "field-2:a"]
                let focusWindow = NSWindow(contentRect: sample.bounds, styleMask: [.titled], backing: .buffered, defer: true)
                focusWindow.contentView = sample
                for value in ["", "Lateralus"] {
                    search.stringValue = value
                    if focusWindow.makeFirstResponder(search), let editor = search.currentEditor() as? NSTextView,
                       let cell = search.cell as? NSSearchFieldCell {
                        let textStart = search.convert(editor.textContainerOrigin, from: editor).x
                        let glyphEnd = cell.searchButtonRect(forBounds: search.bounds).maxX
                        nativeFieldsOK = nativeFieldsOK && textStart >= glyphEnd + 7.5
                    } else { nativeFieldsOK = false }
                    focusWindow.makeFirstResponder(nil)
                }
            } else { nativeFieldsOK = false }
            sample.update([], scale: 1)
            nativeFieldsOK = nativeFieldsOK && sample.subviews.isEmpty

            var ratingRow: [String: Any] = ["id": "field-3", "kind": "rating", "x": 0.0, "y": 0.0,
                                            "width": 185.0, "height": 48.0, "value": "6.5", "transparency": 100,
                                            "label": "Minimum sound rating"]
            sample.update([ratingRow], scale: 1)
            sample.layoutSubtreeIfNeeded()
            if let box = sample.subviews.first as? NSGlassEffectView, let content = box.contentView,
               let field = content.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.identifier?.rawValue == "field-3" }),
               let stepper = content.subviews.compactMap({ $0 as? NSStepper }).first,
               let step = stepper.action {
                nativeFieldsOK = nativeFieldsOK && box.style == .clear && box.tintColor == nil &&
                    stepper.minValue == 0 && stepper.maxValue == 10 && stepper.increment == 0.5 && stepper.doubleValue == 6.5 &&
                    content.subviews.compactMap({ $0 as? NSTextField }).contains { $0.stringValue == "/ 10" }
                stepper.doubleValue = 7
                NSApp.sendAction(step, to: stepper.target, from: stepper)
                nativeFieldsOK = nativeFieldsOK && received.last == "field-3:7" && field.stringValue == "7"
                let focusWindow = NSWindow(contentRect: sample.bounds, styleMask: [.titled], backing: .buffered, defer: true)
                focusWindow.contentView = sample
                if focusWindow.makeFirstResponder(field), let editor = field.currentEditor() as? NSTextView {
                    let decimal = Locale.current.decimalSeparator ?? "."
                    let input = Notification(name: NSControl.textDidChangeNotification, object: field)
                    editor.string = "7" + decimal
                    sample.controlTextDidChange(input)
                    ratingRow["value"] = "7"
                    sample.update([ratingRow], scale: 1)
                    nativeFieldsOK = nativeFieldsOK && editor.string == "7" + decimal
                    editor.string += "5"
                    sample.controlTextDidChange(input)
                    nativeFieldsOK = nativeFieldsOK && received.last == "field-3:7.5"
                    let handled = sample.control(field, textView: editor, doCommandBy: #selector(NSResponder.moveUp(_:)))
                    nativeFieldsOK = nativeFieldsOK && handled && received.last == "field-3:8" && editor.string == "8"
                    editor.string = "12"
                    sample.controlTextDidChange(input)
                    nativeFieldsOK = nativeFieldsOK && received.last == "field-3:10"
                    var navigation = [Bool]()
                    sample.navigateFromRating = { id, backwards in if id == "field-3" { navigation.append(backwards) } }
                    _ = sample.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:)))
                    _ = sample.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertBacktab(_:)))
                    nativeFieldsOK = nativeFieldsOK && navigation == [false, true]
                    focusWindow.makeFirstResponder(nil)
                    nativeFieldsOK = nativeFieldsOK && field.stringValue == "10"
                } else { nativeFieldsOK = false }
                ratingRow["value"] = "0"
                ratingRow["disabled"] = true
                ratingRow["transparency"] = 75
                sample.update([ratingRow], scale: 1)
                nativeFieldsOK = nativeFieldsOK && field.stringValue == "0" && stepper.doubleValue == 0 &&
                    !field.isEnabled && !stepper.isEnabled && abs((box.tintColor?.alphaComponent ?? 0) - 0.205) < 0.01
            } else { nativeFieldsOK = false }
            sample.update([], scale: 1)
            nativeFieldsOK = nativeFieldsOK && sample.subviews.isEmpty
        }
        web.evaluateJavaScript("""
        (() => {
          const assert = (value, message) => { if (!value) throw Error(message); };
          const $ = id => document.getElementById(id);
          assert(window.CATALOG.shows.length === 1299, 'Catalog count');
          assert(document.querySelectorAll('.show-row').length === 40, 'Initial page');
          assert(!$('archive-panel').hidden && $('discover-panel').hidden, 'Live Archive opens by default');
          const historyBridge = window.toolMac.history;
          const historyActions = [];
          window.toolMac.history = request => historyActions.push(request.action);
          $('history-tab').click();
          window.itoolListeningHistoryState({enabled:false, epoch:'initial', entries:[]});
          assert(!$('history-panel').hidden && !$('history-enabled').checked && $('history-export').disabled, 'History is opt-in');
          assert(window.findCatalog() && document.activeElement === $('history-filter'), 'History Find focuses its filter');
          $('history-enabled').click();
          assert(historyActions.join(',') === 'status,setEnabled', 'History requests current consent and sends opt-in to the host');
          const historyEntries = [
            {id:'a', kind:'live', title:'Sober', context:'Shenandoah Downs', playedAt:1700000000000, seconds:40},
            {id:'b', kind:'studio', title:'The Grudge', context:'Lateralus', playedAt:1700000001000, seconds:90}
          ];
          window.itoolListeningHistoryState({enabled:true, epoch:'enabled', entries:historyEntries});
          assert($('history-live-count').textContent === '1' && $('history-studio-count').textContent === '1' &&
            $('history-time').textContent === '2m 10s' && $('history-list').firstElementChild.textContent.includes('The Grudge'), 'History totals and most recent track');
          $('history-filter').value = 'live'; $('history-filter').dispatchEvent(new Event('change'));
          assert($('history-list').children.length === 1 && $('history-list').textContent.includes('Sober'), 'History recording-type filter');
          $('history-export').click(); $('history-clear').click();
          assert(historyActions.join(',') === 'status,setEnabled,export' && $('history-clear-dialog').open, 'History export and clear confirmation');
          $('history-clear-dialog').close();
          window.itoolListeningHistoryState({enabled:false, epoch:'reset', entries:[]});
          window.toolMac.history = historyBridge;
          $('archive-tab').click();
          $('search').value = 'Paycom'; $('search').dispatchEvent(new Event('input'));
          const archiveCount = $('result-count').textContent;
          $('archive-tab').dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowRight',bubbles:true,cancelable:true}));
          assert(document.activeElement === $('discover-tab') && $('discover-tab').getAttribute('aria-selected') === 'true', 'Tab keyboard navigation');
          assert($('archive-panel').hidden && !$('discover-panel').hidden, 'Discover has its own view');
          const coverageScan = window.itoolScanLibraryCoverage;
          let coverageRequests = 0;
          window.itoolScanLibraryCoverage = () => { coverageRequests++; };
          $('recording-coverage').open = true;
          $('coverage-scan').click();
          assert(coverageRequests === 1, 'Coverage scan control');
          const coveredShow = window.CATALOG.shows.find(show => show.sources?.some(source => source.status === 'OTD'));
          const coveredSource = coveredShow.sources.find(source => source.status === 'OTD');
          const libraryItems = [{showId:coveredShow.id,sourceId:coveredSource.id,date:coveredShow.date,venue:coveredShow.venue}];
          window.macLibraryState({coverage:{status:'complete',issues:[]},items:libraryItems});
          $('coverage-filter').value = 'saved'; $('coverage-filter').dispatchEvent(new Event('change'));
          assert($('coverage-results').querySelector('[data-open="'+coveredShow.id+'"]'), 'Recording coverage reconciles a saved source');
          window.macLibraryState({coverage:{status:'unavailable',issues:[]},items:libraryItems});
          assert(!$('coverage-results').querySelector('[data-open]'), 'Inaccessible Library suppresses stale saved copies');
          window.macLibraryState({coverage:{status:'unavailable',issues:[]},items:[]});
          const plexBridge = window.toolMac.plex;
          const capturedPlex = [];
          window.toolMac.plex = request => capturedPlex.push(request.action);
          const lockedPlex = {status:'locked',message:'Unlock Plex to use your saved account.'};
          window.macPlexState(lockedPlex);
          $('show-plex').click();
          assert($('plex-dialog').open && capturedPlex.join(',') === 'status', 'Opening the Plex panel sends a status request only');
          assert($('plex-status-title').textContent === 'Plex is locked' &&
            $('connect-plex').textContent === 'Unlock Plex' && $('plex-browser').hidden && $('disconnect-plex').hidden,
            'Saved Plex account is shown as locked');
          $('connect-plex').click();
          assert(capturedPlex.join(',') === 'status,unlock' && $('connect-plex').disabled, 'Unlock Plex expressly requests Keychain access');
          window.macPlexState(lockedPlex);
          assert(!$('connect-plex').disabled && $('connect-plex').textContent === 'Unlock Plex', 'Plex unlock can be retried');
          $('close-plex').click();
          window.toolMac.plex = plexBridge;
          const originalPlexScan = window.itoolScanPlexCoverage;
          const originalPlexCancel = window.itoolCancelPlexCoverage;
          const plexFixture = {status:'connected',serverId:'coverage-server',serverName:'Fixture Plex',
            libraryId:'10',libraries:[{id:'10',name:'Live recordings'},{id:'11',name:'Other recordings'}]};
          let coverageRequest, canceledRequest;
          window.itoolScanPlexCoverage = request => { coverageRequest = request; return true; };
          window.itoolCancelPlexCoverage = requestId => { canceledRequest = requestId; return true; };
          window.macPlexState(plexFixture);
          $('coverage-filter').value = 'all'; $('coverage-filter').dispatchEvent(new Event('change'));
          $('coverage-plex-scan').click();
          assert(coverageRequest.libraryId === '10' && coverageRequest.serverId === 'coverage-server' &&
            $('coverage-plex-scan').textContent === 'Cancel Plex scan', 'Plex coverage requests the selected live scope');
          const plexEvidence = [{date:coveredShow.date,version:Number(coveredSource.version.slice(2))}];
          window.macPlexCoverageState({...coverageRequest,libraryId:'11',status:'complete',matches:plexEvidence});
          assert($('coverage-plex-field').hidden, 'Plex coverage ignores a different scope');
          window.macPlexCoverageState({...coverageRequest,status:'partial',matches:plexEvidence});
          $('coverage-plex-filter').value = 'matched'; $('coverage-plex-filter').dispatchEvent(new Event('change'));
          assert($('coverage-results').querySelector('[data-open="'+coveredShow.id+'"] [data-plex-coverage-status="matched"]'),
            'Plex coverage shows an exact version from a partial scan');
          $('coverage-plex-filter').value = 'notFound'; $('coverage-plex-filter').dispatchEvent(new Event('change'));
          assert(!$('coverage-results').querySelector('[data-open]'), 'Plex coverage withholds gaps during partial scans');
          $('coverage-plex-scan').click();
          const staleRequest = coverageRequest;
          window.macPlexState({...plexFixture,libraryId:'11'});
          assert(canceledRequest === staleRequest.requestId && $('coverage-plex-field').hidden, 'Plex scope changes clear and cancel coverage');
          $('coverage-plex-scan').click();
          window.macPlexCoverageState({...staleRequest,status:'complete',matches:plexEvidence});
          assert($('coverage-plex-field').hidden, 'Plex coverage ignores a stale scan');
          window.macPlexCoverageState({...coverageRequest,status:'complete',matches:[]});
          $('coverage-plex-filter').value = 'notFound'; $('coverage-plex-filter').dispatchEvent(new Event('change'));
          assert($('coverage-results').querySelector('[data-plex-coverage-status="notFound"]'),
            'A completed Plex scan reports gaps in the selected library');
          window.macPlexState({status:'disconnected'});
          window.itoolScanPlexCoverage = originalPlexScan;
          window.itoolCancelPlexCoverage = originalPlexCancel;
          window.itoolScanLibraryCoverage = coverageScan;
          $('recording-coverage').open = false;
          assert($('discovery-picks').querySelectorAll('[data-open]').length === 6, 'Discovery suggestions');
          $('discover-tab').dispatchEvent(new KeyboardEvent('keydown',{key:'f',metaKey:true,bubbles:true,cancelable:true}));
          assert($('song-explorer').open && document.activeElement === $('explorer-query'), 'Find opens Song Explorer on Discover');
          assert($('explorer-song').options.length > 0, 'Song explorer titles');
          $('explorer-query').value = 'Sober'; $('explorer-query').dispatchEvent(new Event('input'));
          $('explorer-song').value = 'Sober'; $('explorer-song').dispatchEvent(new Event('change'));
          assert($('explorer-results').querySelectorAll('[data-open]').length > 0, 'Song performances');
          $('explorer-results').querySelector('[data-open]').click();
          assert($('show-dialog').open && !$('discover-panel').hidden, 'Show details open from Discover');
          $('close-dialog').click();
          $('archive-tab').click();
          assert($('search').value === 'Paycom' && $('result-count').textContent === archiveCount, 'Archive filters survive tab switching');
          $('discover-tab').click();
          assert($('song-explorer').open && $('explorer-query').value === 'Sober' && $('explorer-song').value === 'Sober', 'Song search survives tab switching');
          $('archive-tab').click(); $('reset-filters').click();
          $('live-albums-tab').click();
          assert(!$('live-albums-panel').hidden && $('studio-panel').hidden, 'Live Albums has a separate tab');
          const liveAlbumMode = $('live-album-mode');
          const liveAlbumMinimum = $('live-album-min-rating');
          const liveAlbumMinimumField = $('live-album-min-rating-field');
          assert(liveAlbumMode.value === 'highest' && liveAlbumMinimumField.hidden && liveAlbumMinimum.disabled,
            'Live Albums defaults to highest rated with no minimum field');
          const savedLiveAlbumBridge = window.toolMac.player;
          const liveAlbumActions = [];
          window.toolMac.player = action => liveAlbumActions.push(action);
          const playTDP = $('live-album-play');
          const playPlex = $('live-album-play-plex');
          assert(playTDP.textContent.trim()==='Play from TDP' && playPlex.textContent.trim()==='Play from Plex',
            'Live Albums offers separate TDP and Plex playback');
          playTDP.click();
          const liveAlbumRequest = liveAlbumActions.at(-1);
          const liveAlbumIndex = liveAlbumRequest.tracks.findIndex(song=>song.sources.length);
          assert(liveAlbumRequest.action==='liveAlbum' && liveAlbumRequest.provider==='tdp' &&
            liveAlbumIndex>=0 && !$('live-album-cancel').hidden,
            'Live Albums requests ordered songs and rated archive candidates from TDP');
          const liveAlbumSource = liveAlbumRequest.tracks[liveAlbumIndex].sources[0];
          window.macLiveAlbumState({requestId:liveAlbumRequest.requestId-1,status:'ready',completed:1,
            entries:[{index:liveAlbumIndex,...liveAlbumSource}]});
          assert(!$('live-album-cancel').hidden, 'Live Albums ignores a stale queue result');
          window.macLiveAlbumState({requestId:liveAlbumRequest.requestId,status:'ready',completed:liveAlbumRequest.tracks.length,
            entries:[{index:liveAlbumIndex,...liveAlbumSource}]});
          assert($('live-album-status').textContent.includes('songs queued') &&
            $('live-album-tracks').textContent.includes('Queued'), 'Live Albums identifies actual queued sources');
          $('live-album-play').click();
          $('live-album-cancel').click();
          assert(liveAlbumActions.at(-1).action==='cancelLiveAlbum' && $('live-album-status').textContent.includes('Canceled'),
            'Live Albums supports canceling preparation');
          liveAlbumMode.value = 'random'; liveAlbumMode.dispatchEvent(new Event('change'));
          assert(!liveAlbumMinimumField.hidden && !liveAlbumMinimum.disabled && liveAlbumMinimum.value === '0',
            'Random Live Albums reveals the minimum rating and allows any rating by default');
          liveAlbumMinimum.value = '8'; liveAlbumMinimum.dispatchEvent(new Event('change'));
          $('archive-tab').click(); $('live-albums-tab').click();
          assert(liveAlbumMode.value === 'random' && liveAlbumMinimum.value === '8', 'Live Albums options survive tab switching');
          $('live-album-play').click();
          const randomAlbumRequest = liveAlbumActions.at(-1);
          const randomAlbumSources = randomAlbumRequest.tracks.flatMap(song => song.sources);
          assert(randomAlbumRequest.action === 'liveAlbum' && randomAlbumSources.length > 0 && randomAlbumSources.every(candidate =>
            window.CATALOG.shows.find(show => show.id === candidate.showId)?.sources.find(source => source.id === candidate.sourceId)?.rating >= 8),
            'Random Live Albums sends only archive candidates meeting the selected minimum rating');
          assert(JSON.stringify(randomAlbumRequest.tracks.map(song => song.title)) === JSON.stringify(liveAlbumRequest.tracks.map(song => song.title)),
            'Random Live Albums preserves album order');
          $('live-album-cancel').click();
          liveAlbumMinimum.value = '0'; liveAlbumMinimum.dispatchEvent(new Event('change'));
          liveAlbumMode.value = 'highest'; liveAlbumMode.dispatchEvent(new Event('change'));
          const savedAlbumContext = window.itoolPlexCoverageContext;
          window.itoolPlexCoverageContext = () => null;
          const beforePlex = liveAlbumActions.length;
          playPlex.click();
          assert(liveAlbumActions.length===beforePlex && !$('live-album-plex-setup').hidden &&
            $('live-album-status').textContent.includes('Choose a Live Plex server and music library'),
            'Live Albums offers Plex setup when its live library is missing');
          const livePlexContext = {serverId:'live-albums-server',libraryId:'17',serverName:'Fixture Plex',libraryName:'Live music'};
          window.itoolPlexCoverageContext = () => livePlexContext;
          playPlex.click();
          const albumInventory = liveAlbumActions.at(-1);
          assert(albumInventory.action==='liveAlbumPlexInventory' && albumInventory.serverId===livePlexContext.serverId &&
            albumInventory.libraryId===livePlexContext.libraryId, 'Plex Live Albums queries the selected live library');
          const inventoryMatch = {date:liveAlbumSource.date,version:liveAlbumSource.version};
          window.macLiveAlbumState({requestId:albumInventory.requestId-1,status:'inventory',matches:[inventoryMatch]});
          assert(liveAlbumActions.at(-1)===albumInventory, 'Plex Live Albums ignores an older inventory');
          window.macLiveAlbumState({requestId:albumInventory.requestId,status:'inventory',matches:[inventoryMatch]});
          const plexAlbum = liveAlbumActions.at(-1);
          const plexSources = plexAlbum.tracks?.flatMap(track=>track.sources) ?? [];
          assert(plexAlbum.action==='liveAlbum' && plexAlbum.provider==='plex' && plexAlbum.requestId===albumInventory.requestId &&
            plexAlbum.serverId===livePlexContext.serverId && plexAlbum.libraryId===livePlexContext.libraryId &&
            plexAlbum.tracks[liveAlbumIndex].sources.some(source=>source.sourceId===liveAlbumSource.sourceId) &&
            plexSources.every(source=>source.date===inventoryMatch.date && source.version===inventoryMatch.version),
            'Plex Live Albums queues only exact inventory recordings');
          window.macLiveAlbumState({requestId:plexAlbum.requestId,status:'ready',completed:plexAlbum.tracks.length,
            entries:[{index:liveAlbumIndex,...liveAlbumSource}]});
          assert($('live-album-status').textContent.includes('songs queued') &&
            $('live-album-tracks').textContent.includes('Queued'), 'Plex Live Albums shows the selected recording');
          window.itoolPlexCoverageContext = savedAlbumContext;
          window.toolMac.player = savedLiveAlbumBridge;
          $('archive-tab').click();
          assert($('studio-tab') && $('studio-panel').hidden, 'Desktop album tab is visible in navigation');
          $('studio-tab').click();
          assert(!$('studio-panel').hidden && $('archive-panel').hidden && $('discover-panel').hidden, 'Studio Albums opens in its own tab');
          $('studio-tab').dispatchEvent(new KeyboardEvent('keydown',{key:'f',metaKey:true,bubbles:true,cancelable:true}));
          assert(document.activeElement === $('studio-query'), 'Find targets Studio Albums search');
          $('archive-tab').click();
          window.openIToolSettings();
          assert(!$('settings-panel').hidden && $('archive-panel').hidden && $('discover-panel').hidden &&
            document.activeElement === $('settings-tab'), 'Settings opens in its own tab and receives focus');
          assert($('settings-panel').contains($('show-updates')) && $('show-updates').getClientRects().length,
            'Updates is visible inside Settings');
          $('show-updates').click();
          assert($('updates-dialog').open && $('updates-dialog').contains($('catalog-update')) &&
            $('updates-dialog').contains($('app-update')), 'Settings opens both update controls');
          $('close-updates').click();
          assert(!$('updates-dialog').open && !$('settings-panel').hidden, 'Closing Updates returns to Settings');
          (() => {
            const toggle = $('show-hero');
            const hero = document.querySelector('#archive-panel > .hero');
            const showedHero = window.toolMac.showHero;
            const theme = $('theme-choice').value;
            const logo = $('hero-logo-choice').value;
            const persistHero = window.toolMac.setShowHero;
            const writes = [];
            window.toolMac.setShowHero = visible => writes.push(visible);
            assert(toggle.getAttribute('role')==='switch' && toggle.checked===showedHero && hero.hidden===!showedHero,
              'Hero switch reflects the native startup preference');
            if (!showedHero) toggle.click();
            toggle.click();
            assert(hero.hidden && !toggle.checked && writes.at(-1)===false, 'Turning the hero off writes the hidden preference');
            $('archive-tab').click();
            for (const id of ['front-row','night-shift','laser-grid']) {
              window.macSyncCatalogTheme(id);
              assert(getComputedStyle(hero).display==='none' &&
                [...document.querySelectorAll('.catalog-stats .stat')].every(stat=>stat.getBoundingClientRect().height>1),
                'Hidden hero preserves every archive statistic in '+id);
            }
            window.macSyncCatalogTheme(theme);
            $('settings-tab').click();
            assert(!toggle.checked && $('hero-logo-choice').value===logo, 'Hero setting and logo survive theme and tab changes');
            toggle.click();
            assert(!hero.hidden && writes.at(-1)===true, 'Turning the hero on restores the banner');
            if (!showedHero) toggle.click();
            window.toolMac.setShowHero = persistHero;
          })();
          const selectedIcon=window.toolMac.appIcon;
          const iconTile=id=>document.querySelector('input[name="setting-app-icon-choice"][value="'+id+'"]');
          const previewSrc=id=>iconTile(id)?.closest('label')?.querySelector('img')?.getAttribute('src');
          const previews=window.toolMac.appIconPreviews;
          assert(Object.keys(previews).length===$('logo-choice').options.length && iconTile(selectedIcon)?.checked,
            'Settings offers a Dock icon for every logo and remembers the selected icon');
          for(const [id,src] of Object.entries(previews)){
            assert(previewSrc(id)===src && /^(data:image\\/png;base64,|AppIcons\\/)/.test(src), 'Dock icon preview '+id);
          }
          const iconBridge=window.toolMac.setAppIcon;
          let requestedIcon;
          window.toolMac.setAppIcon=id=>{requestedIcon=id;};
          const nextIcon=Object.keys(previews).find(id=>id!==selectedIcon);
          iconTile(nextIcon).click();
          assert(requestedIcon===nextIcon, 'Settings requests the selected Dock icon');
          window.syncIToolAppIcon(selectedIcon);
          assert(iconTile(selectedIcon).checked, 'Settings reconciles the Dock icon with native state');
          window.toolMac.setAppIcon=iconBridge;
          (() => {
            const root = document.documentElement;
            const startupTheme = root.dataset.theme;
            const startupEnabled = $('liquid-glass-choice').checked;
            const startupPanel = root.dataset.panelStyle;
            const startupLevel = window.fieldGlassTransparency('theme');
            const amount = $('theme-glass-transparency');
            const footer = document.querySelector('.footer');
            const chrome = window.toolMac.previewGlassThemeTransparency;
            const fields = window.toolMac.fieldAppearance;
            const preview = [], changes = [];
            window.toolMac.previewGlassThemeTransparency = level => preview.push(level);
            window.toolMac.fieldAppearance = event => changes.push(event);
            window.setFieldAppearance('panel','theme');
            const panelAmount = window.fieldGlassTransparency('panel');
            window.macLiquidGlassEnabled(true,'liquid-glass');
            assert(amount?.type==='range' && !amount.closest('[hidden]'), 'Liquid Glass theme shows a separate transparency slider');
            const move = value => {
              amount.value = String(value);
              amount.dispatchEvent(new Event('input',{bubbles:true}));
              return getComputedStyle(footer).backgroundColor;
            };
            const oldTransparency = root.dataset.glassReduceTransparency;
            const opaqueFill = move(0);
            const clearFill = move(100);
            assert(preview[preview.length-1]===100 && changes.every(event=>event.action!=='transparency') &&
              window.fieldGlassTransparency('panel')===panelAmount, 'Theme slider previews separately from the panel setting');
            const accessible = root.dataset.glassReduceTransparency==='true' || root.dataset.glassIncreaseContrast==='true' ||
              ['(prefers-reduced-transparency: reduce)','(prefers-contrast: more)','(forced-colors: active)'].some(query=>matchMedia(query).matches);
            assert(accessible ? opaqueFill===clearFill : opaqueFill!==clearFill, 'Theme surface fill follows transparency and accessibility');
            root.dataset.glassReduceTransparency = 'true';
            assert(move(0)===move(100), 'Reduce Transparency keeps theme surfaces solid');
            if(oldTransparency===undefined)delete root.dataset.glassReduceTransparency;
            else root.dataset.glassReduceTransparency=oldTransparency;
            amount.dispatchEvent(new Event('change',{bubbles:true}));
            assert(changes.some(event=>event.action==='transparency' && event.kind==='theme' && event.value===100), 'Theme slider saves its own preference');
            window.macLiquidGlassEnabled(true,'front-row');
            assert(amount.closest('[hidden]'), 'Standard themes hide the theme transparency slider');
            const standardFill = getComputedStyle(footer).backgroundColor;
            window.setFieldGlassTransparency('theme',0);
            assert(getComputedStyle(footer).backgroundColor===standardFill, 'Theme slider leaves standard themes alone');
            window.macLiquidGlassEnabled(false,'front-row');
            assert(amount.closest('[hidden]'), 'Disabling Liquid Glass hides its slider');
            window.setFieldGlassTransparency('theme',startupLevel);
            window.setFieldAppearance('panel',startupPanel);
            window.macLiquidGlassEnabled(startupEnabled,startupTheme);
            window.toolMac.previewGlassThemeTransparency=chrome;
            window.toolMac.fieldAppearance=fields;
          })();
          $('archive-tab').click();
          const fieldBridge=window.toolMac.fieldAppearance;
          const glassWrites=[];
          window.toolMac.fieldAppearance=payload=>{if(payload.action==='transparency')glassWrites.push(payload);};
          const appearance = document.documentElement.dataset;
          const {searchStyle:oldSearch,selectionStyle:oldSelection,tableStyle:oldTable,panelStyle:oldPanel,borderStyle:oldBorder,
            optionStyle:oldOption,ratingStyle:oldRating,glassReduceTransparency:oldTransparency,glassIncreaseContrast:oldContrast}=appearance;
          const checkSearchSpacing = () => {
            const search = $('search');
            const bounds = search.getBoundingClientRect();
            const glyph = search.parentElement.querySelector('svg').getBoundingClientRect();
            const inset = parseFloat(getComputedStyle(search).paddingInlineStart);
            assert(glyph.width > 0 && bounds.left + inset >= glyph.right + 8, 'Catalog search text starts after its magnifying glass');
          };
          window.setFieldAppearance('search','ocean'); window.setFieldAppearance('selection','rose');
          checkSearchSpacing();
          window.setFieldAppearance('search','clear-glass');
          appearance.glassReduceTransparency = 'true';
          window.refreshFieldAppearance(true);
          assert(!$('search').classList.contains('native-clear-field'), 'Reduced transparency uses the web search field');
          checkSearchSpacing();
          if (oldTransparency===undefined) delete appearance.glassReduceTransparency;
          else appearance.glassReduceTransparency=oldTransparency;
          window.setFieldAppearance('search','ocean');
          assert(document.documentElement.dataset.searchStyle==='ocean' && document.documentElement.dataset.selectionStyle==='rose', 'Independent field colors');
          assert([...$('selection-appearance').options].some(o=>o.value==='clear-glass'), 'Apple clear field choice');
          window.setFieldAppearance('table','clear-glass');
          assert(document.documentElement.dataset.tableStyle==='clear-glass' && [...$('table-appearance').options].some(o=>o.value==='clear-glass'), 'Apple clear table choice');
          assert(document.documentElement.dataset.searchStyle==='ocean' && document.documentElement.dataset.selectionStyle==='rose', 'Table style is independent of field styles');
          const tabBackground = getComputedStyle($('archive-tab').parentElement).backgroundColor;
          window.setFieldAppearance('panel','violet');
          assert(document.documentElement.dataset.panelStyle==='violet' &&
            getComputedStyle($('archive-tab').parentElement).backgroundColor!==tabBackground &&
            document.documentElement.dataset.tableStyle==='clear-glass' &&
            document.documentElement.dataset.searchStyle==='ocean', 'Panel color changes tabs independently of table and search colors');
          $('settings-tab').click();
          const colorTile = (kind,value) => $('settings-panel').querySelector('input[name="setting-'+kind+'-appearance"][value="'+value+'"]');
          const panelClear = colorTile('panel','clear-glass');
          const borderClear = colorTile('border','clear-glass');
          const optionClear = colorTile('option','clear-glass');
          const ratingClear = colorTile('rating','clear-glass');
          assert(panelClear && borderClear && optionClear && ratingClear, 'Mac offers clear panels, borders, option backgrounds, and minimum rating');
          const glassKinds=['search','selection','table','panel','border','option','rating'];
          const oldGlass=Object.fromEntries(glassKinds.map(kind=>[kind,window.fieldGlassTransparency(kind)]));
          window.setFieldGlassTransparency('border',57);
          window.setFieldGlassTransparency('option',76);
          assert($('search-glass-transparency').closest('[hidden]'), 'Transparency is shown only for clear glass');
          panelClear.click();
          assert(panelClear.checked && appearance.panelStyle==='clear-glass' && appearance.tableStyle==='clear-glass' &&
            appearance.searchStyle==='ocean' && appearance.selectionStyle==='rose', 'Clear panels are independent of fields and table');
          const rating = $('minimum-rating');
          colorTile('rating','forest').click();
          $('archive-tab').click();
          assert(appearance.ratingStyle==='forest' && appearance.panelStyle==='clear-glass' &&
            getComputedStyle(rating).backgroundColor==='rgb(24, 67, 51)' && rating.type==='number' &&
            rating.min==='0' && rating.max==='10' && rating.step==='0.5', 'The minimum rating box has its own color and remains numeric');
          $('settings-tab').click();
          assert($('rating-glass-transparency').closest('[hidden]'), 'The rating slider is shown only with Clear Liquid Glass');
          const optionCard = $('settings-panel').querySelector('.settings-choices--photo input:not(:checked)').nextElementSibling;
          window.setFieldAppearance('border','violet');
          assert(getComputedStyle(optionCard).borderTopColor==='rgb(210, 182, 255)', 'Option border color reaches artwork tiles');
          colorTile('option','forest').click();
          assert(appearance.optionStyle==='forest' && getComputedStyle(optionCard).backgroundColor==='rgb(24, 67, 51)' &&
            getComputedStyle(optionCard).borderTopColor==='rgb(210, 182, 255)', 'Option background changes the tile fill independently');
          borderClear.click();
          assert(borderClear.checked && appearance.borderStyle==='clear-glass' && appearance.panelStyle==='clear-glass' &&
            appearance.optionStyle==='forest',
            'Clear option borders are independently selected');
          optionClear.click();
          assert(optionClear.checked && appearance.optionStyle==='clear-glass' && appearance.borderStyle==='clear-glass' &&
            appearance.panelStyle==='clear-glass', 'Clear option backgrounds are independently selected');
          const tabs = $('archive-tab').parentElement;
          appearance.glassReduceTransparency = 'false';
          appearance.glassIncreaseContrast = 'false';
          const accessibilityMedia = ['(prefers-reduced-transparency: reduce)','(prefers-contrast: more)','(forced-colors: active)'];
          if (!accessibilityMedia.some(query => matchMedia(query).matches)) {
            assert(getComputedStyle(tabs).backdropFilter.includes('blur(') &&
              getComputedStyle(optionCard).borderLeftColor.startsWith('rgba(255, 255, 255,'), 'Clear panels blur and option borders have a neutral edge');
            assert(getComputedStyle(optionCard).backgroundColor.startsWith('rgba(0, 0, 0,'), 'Clear options have a neutral translucent fill');
          }
          for(const kind of glassKinds) colorTile(kind,'clear-glass').click();
          const variedLevels=[0,25,35,45,55,65,75];
          for(const [index,kind] of glassKinds.entries()){
            const slider=$(kind+'-glass-transparency');
            assert(slider && slider.type==='range' && !slider.closest('[hidden]'), 'Visible transparency slider for '+kind);
            slider.value=String(variedLevels[index]);
            slider.dispatchEvent(new Event('input',{bubbles:true}));
          }
          assert(glassWrites.length===0 && glassKinds.every((kind,index)=>window.fieldGlassTransparency(kind)===variedLevels[index]),
            'Each transparency slider previews independently');
          $('rating-glass-transparency').dispatchEvent(new Event('change',{bubbles:true}));
          assert(glassWrites.length===1 && glassWrites[0].kind==='rating' && glassWrites[0].value===75,
            'Released transparency slider saves its own value');
          $('archive-tab').click();
          if (!accessibilityMedia.some(query => matchMedia(query).matches)) {
            const nativeClearFields = window.toolMac.nativeClearFields;
            window.toolMac.nativeClearFields = false;
            window.refreshFieldAppearance(true);
            window.setFieldGlassTransparency('search',75);
            const ratingStyle = getComputedStyle(rating);
            const searchStyle = getComputedStyle($('search'));
            const clearRating = ratingStyle.backgroundColor;
            assert(clearRating===searchStyle.backgroundColor && ratingStyle.backdropFilter===searchStyle.backdropFilter && ratingStyle.backdropFilter.includes('blur('),
              'The rating field and search use the same web glass material: '+clearRating+' / '+ratingStyle.backdropFilter);
            window.setFieldGlassTransparency('rating',0);
            assert(getComputedStyle(rating).backgroundColor!==clearRating && getComputedStyle($('search')).backgroundColor===clearRating,
              'The rating slider changes its fill independently');
            window.toolMac.nativeClearFields = nativeClearFields;
          }
          appearance.glassReduceTransparency = 'true';
          assert(getComputedStyle(tabs).backdropFilter==='none' && getComputedStyle(tabs).backgroundColor==='rgb(26, 26, 26)' &&
            getComputedStyle(optionCard).borderLeftColor==='rgb(165, 165, 165)', 'Clear panels and borders use accessible solid colors');
          assert(getComputedStyle(optionCard).backgroundColor.startsWith('rgb('), 'Clear options use a solid fill when reducing transparency');
          assert(getComputedStyle(rating).backgroundColor==='rgb(37, 49, 61)' && getComputedStyle(rating).backdropFilter==='none',
            'The rating box uses an accessible solid fill when reducing transparency');
          if (oldTransparency===undefined) delete appearance.glassReduceTransparency;
          else appearance.glassReduceTransparency=oldTransparency;
          if (oldContrast===undefined) delete appearance.glassIncreaseContrast;
          else appearance.glassIncreaseContrast=oldContrast;
          for(const kind of glassKinds)window.setFieldGlassTransparency(kind,oldGlass[kind]);
          window.setFieldAppearance('option',oldOption);
          window.setFieldAppearance('rating',oldRating);
          window.setFieldAppearance('border',oldBorder);
          window.setFieldAppearance('panel',oldPanel);
          window.setFieldAppearance('search',oldSearch);window.setFieldAppearance('selection',oldSelection);window.setFieldAppearance('table',oldTable);
          $('settings-tab').click();
          const {selectedTabTextStyle:oldSelectedTabText,unselectedTabTextStyle:oldUnselectedTabText}=appearance;
          const selectedTabFill=getComputedStyle($('settings-tab')).backgroundColor;
          const selectedText=colorTile('selectedTabText','violet');
          const unselectedText=colorTile('unselectedTabText','white');
          selectedText.click(); unselectedText.click();
          assert(selectedText.checked && unselectedText.checked &&
            getComputedStyle($('settings-tab')).color==='rgb(210, 182, 255)' && getComputedStyle($('archive-tab')).color==='rgb(255, 255, 255)' &&
            getComputedStyle($('settings-tab')).backgroundColor===selectedTabFill &&
            getComputedStyle(selectedText.nextElementSibling.querySelector('.settings-preview')).color==='rgb(210, 182, 255)', 'Independent tab text colors preview without changing tab fill');
          $('archive-tab').click();
          assert(getComputedStyle($('archive-tab')).color==='rgb(210, 182, 255)' &&
            getComputedStyle($('settings-tab')).color==='rgb(255, 255, 255)', 'Tab text color follows selection');
          $('settings-tab').click();
          colorTile('unselectedTabText','oled-black').click();
          assert(getComputedStyle($('archive-tab')).color==='rgb(0, 0, 0)' &&
            getComputedStyle($('archive-tab')).textShadow!=='none', 'Black tab text has a legible edge');
          window.setFieldAppearance('selectedTabText',oldSelectedTabText);
          window.setFieldAppearance('unselectedTabText',oldUnselectedTabText);
          window.toolMac.fieldAppearance=fieldBridge;
          $('archive-tab').click();
          const logoBridge=window.toolMac.setLogo; const logoChanges=[];
          window.toolMac.setLogo=(position,id)=>logoChanges.push({position,id});
          const originalTheme=$('theme-choice').value;
          window.macSyncCatalogTheme('front-row');
          const subtitle=document.querySelector('.hero-copy > p:last-child');
          assert(subtitle.textContent.trim()==='' && getComputedStyle(subtitle).display==='none', 'Hero subtitle removed');
          const headerPicker=$('logo-choice'), heroPicker=$('hero-logo-choice');
          const firstHeader=headerPicker.value, firstHero=heroPicker.value;
          document.querySelector('.wordmark').click();
          assert(headerPicker.value!==firstHeader && heroPicker.value===firstHero && logoChanges.at(-1).position==='header','Header logo cycles independently');
          const heroLogo=document.querySelector('.hero-copy h1 .tool-logo');
          const secondHeader=headerPicker.value;
          heroLogo.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}));
          assert(heroPicker.value!==firstHero && headerPicker.value===secondHeader && logoChanges.at(-1).position==='hero','Hero logo cycles independently');
          for(let i=1;i<headerPicker.options.length;i++)document.querySelector('.wordmark').click();
          for(let i=1;i<heroPicker.options.length;i++)heroLogo.dispatchEvent(new MouseEvent('click',{bubbles:true}));
          assert(headerPicker.value===firstHeader && heroPicker.value===firstHero,'Both logos cycle through every option and wrap');
          window.macSyncCatalogTheme(originalTheme);window.toolMac.setLogo=logoBridge;
          $('studio-tab').click();
          window.macStudioState({connected:true,scanComplete:true,artworkSupported:true,offlineSupported:true,offlineEntries:[{id:'a'.repeat(64),title:'Ænima',originalTitle:'Ænima (pbthal)',tracks:2,bytes:2048,available:true}],servers:[{id:'s',name:'Fixture server'}],libraries:[{id:'7',name:'Music'}],serverId:'s',libraryId:'7',busy:false,
            detail:{editionId:'2',title:'Ænima <edition>',tracks:[{index:0,id:'90',disc:1,number:1,title:'Stinkfist <live>',durationSeconds:300,format:'flac',bitDepth:24,sampleRate:96000}]},
            editions:[{id:'1',originalTitle:'Salival [HDCD]',canonical:'Salival',preferred:true},{id:'2',originalTitle:'Ænima <edition>',canonical:'Ænima',preferred:true},
              {id:'3',originalTitle:'Ænima (alternate)',canonical:'Ænima',preferred:false}]});
          const coverCanvas=document.createElement('canvas');coverCanvas.width=16;coverCanvas.height=16;coverCanvas.getContext('2d').fillRect(0,0,16,16);
          window.macStudioArtworkState({references:{'online:s:7:Ænima':'b'.repeat(64),['offline:'+'a'.repeat(64)]:'b'.repeat(64)},covers:{['b'.repeat(64)]:{image:coverCanvas.toDataURL('image/jpeg'),sourceName:'Cover <fixture>.jpg'}}});
          assert($('studio-albums').querySelector('[data-studio-action="ArtworkChoose"]'), 'Native cover picker action');
          assert($('studio-offline-list').querySelector('img')?.src.startsWith('data:image/jpeg;base64,'), 'Saved album uses local cover bytes');
          assert(!$('studio-albums').querySelector('fixture'), 'Cover provenance escaped');
          assert($('studio-albums').textContent.includes('Salival · Special release'), 'Salival included');
          assert(!$('studio-offline').hidden && $('studio-offline-list').textContent.includes('Play offline') &&
            $('studio-offline').closest('dialog')===$('library-dialog'), 'Library includes saved albums without Plex');
          assert($('studio-albums').querySelector('[data-studio-action="Download"]'), 'Download edition action');
          assert($('studio-remove-dialog') && $('studio-cancel-download'), 'Download cancellation and removal controls');
          const albumCards=[...$('studio-albums').querySelectorAll('[data-studio-album]:not([data-studio-absent])')];
          const salival=albumCards.find(card=>card.querySelector('h3').textContent.includes('Salival'));
          const aenima=albumCards.find(card=>card.querySelector('h3').textContent==='Ænima');
          assert(salival.querySelector('[data-studio-action="Play"]').textContent.trim()==='Play' &&
            !salival.querySelector('[data-group]') && aenima.querySelector('[data-group] summary').textContent.trim()==='2 editions' &&
            aenima.querySelector('[data-studio-action="Play"]').dataset.id==='2', 'Album playback respects preference and only counts multiple editions');
          assert(!$('studio-albums').querySelector('edition'), 'Original metadata escaped');
          assert($('studio-server').value==='s' && $('studio-library').value==='7' &&
            $('studio-server').closest('dialog')===$('plex-dialog') && $('studio-matching').closest('dialog')===$('plex-dialog'), 'Plex holds studio setup and manual matching');
          assert(!$('studio-detail').hidden && $('studio-tracks').textContent.includes('96 kHz'), 'Track details and quality');
          assert($('studio-tracks').querySelector('button').dataset.trackId==='90', 'Original track identity');
          assert(!$('studio-tracks').querySelector('live'), 'Track metadata escaped');
          const unscanned=$('studio-albums').querySelector('[data-studio-absent]');
          assert(unscanned?.hidden && !$('studio-absent-control').hidden, 'Absent releases are opt-in after a completed scan');
          $('studio-show-absent').click();
          assert(!unscanned.hidden, 'Absent release displayed on request');
          $('studio-query').value='aenima edition'; $('studio-query').dispatchEvent(new Event('input'));
          const matched=[...$('studio-albums').querySelectorAll('[data-studio-album]:not([hidden])')];
          assert(matched.length===1 && matched[0].querySelector('h3').textContent==='Ænima', 'Album query matches canonical and original title');
          $('archive-tab').click(); $('studio-tab').click();
          assert($('studio-query').value==='aenima edition' && !matched[0].hidden, 'Studio search survives tab changes');
          $('archive-tab').click();
          $('search').value = 'THIS_SHOW_DOES_NOT_EXIST'; $('search').dispatchEvent(new Event('input'));
          assert(document.querySelectorAll('.show-row').length === 0, 'Search filter');
          $('reset-filters').click();
          const save = document.querySelector('[data-save]'); const id = save.dataset.save;
          save.click();
          assert(JSON.parse(window.toolMac.load()).includes(id), 'Save bridge');
          $('show-list').querySelector('[data-open]').click();
          assert($('show-dialog').open && document.querySelector('.source-card'), 'Details');
          assert(document.querySelector('.mac-source-actions button'), 'Live source actions');
          assert($('mac-player') && $('library-dialog') && $('plex-dialog'), 'Player, Library and Plex surfaces');
          window.macPlayerState({visible:true,status:'paused',title:'Fixture track',context:'Fixture show',
            elapsed:12,duration:120,trackIndex:0,canPrevious:false,canNext:false,tracks:[{title:'Fixture track',durationSeconds:120}]});
          assert(!$('mac-player').hidden && $('mac-player-title').textContent === 'Fixture track', 'Native player state');
          window.macPlayerState({visible:false,status:'closed',tracks:[]});
          $('close-dialog').click();
          $('year-from').value = $('year-from').options[$('year-from').options.length - 1].value; $('year-to').value = $('year-to').options[1].value; $('year-to').dispatchEvent(new Event('change'));
          assert(document.querySelectorAll('.show-row').length === 0, 'Invalid year range');
          $('reset-filters').click(); $('random-show').click(); assert($('show-dialog').open, 'Random show');
          return 'Catalog tabs, Discovery, search, table appearance, save, details, year filters and random show passed';
        })()
        """) { result, error in
            if let error {
                self.finish(false, String(describing: (error as NSError).userInfo))
                return
            }
            self.web.evaluateJavaScript("""
              (() => {
                const {searchStyle,ratingStyle}=document.documentElement.dataset;
                window.__fieldTestRestore={searchStyle,ratingStyle,bridge:window.toolMac.fieldAppearance};
                window.toolMac.fieldAppearance=value=>{if(value.action!=='style')window.__fieldTestRestore.bridge(value);};
                document.querySelectorAll('dialog[open]').forEach(dialog=>dialog.close());
                const search=document.getElementById('search');
                const rating=document.getElementById('minimum-rating');
                const filters=document.getElementById('filters');
                filters.scrollTop=0;
                search.scrollIntoView({block:'center'});
                window.setFieldAppearance('search','clear-glass');
                window.setFieldAppearance('rating','clear-glass');
                window.refreshFieldAppearance(true);
                const nativeId=element=>element.classList.contains('native-clear-field')?element.dataset.nativeField:'';
                const ratingId=nativeId(rating);
                if(ratingId){
                  const count=document.getElementById('result-count');
                  const original=count.textContent;
                  window.applyNativeFieldValue(ratingId,'8.5');
                  if(rating.value!=='8.5'||count.textContent===original)throw Error('Native rating changes the catalog results');
                  document.getElementById('reset-filters').click();
                  if(rating.value!=='0'||count.textContent!==original)throw Error('Reset clears the native rating filter');
                  window.refreshFieldAppearance(true);
                }
                return {search:nativeId(search),rating:ratingId};
              })()
            """) { fieldID, fieldError in
                if let fieldError {
                    self.finish(false, String(describing: (fieldError as NSError).userInfo))
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    var overlayOK = true
                    if #available(macOS 26.0, *), !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
                       !NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
                        let fields = fieldID as? [String: String] ?? [:]
                        let boxes = self.clearFieldView?.subviews.compactMap { $0 as? NSGlassEffectView } ?? []
                        overlayOK = ["search", "rating"].allSatisfy { kind in
                            guard let id = fields[kind], !id.isEmpty else { return false }
                            return boxes.contains { box in
                                box.style == .clear && box.contentView?.subviews.contains { view in
                                    (view as? NSTextField)?.identifier?.rawValue == id
                                } == true
                            }
                        }
                    }
                    self.web.evaluateJavaScript("window.setFieldAppearance('search',window.__fieldTestRestore.searchStyle); window.setFieldAppearance('rating',window.__fieldTestRestore.ratingStyle); window.toolMac.fieldAppearance=window.__fieldTestRestore.bridge;", completionHandler: nil)
                    let persisted = (try? Data(contentsOf: self.savedURL)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String] }
                    let success = nativeSettingsOK && nativeThemeGlassOK && nativeFieldsOK && overlayOK && persisted?.isEmpty == false
                    self.finish(success, !nativeSettingsOK ? "Native Settings menu shortcut missing" : !nativeThemeGlassOK ? "Native theme transparency fixture failed" : !nativeFieldsOK ? "Native clear control fixture failed" : !overlayOK ? "Native clear search or rating overlay missing" : persisted?.isEmpty != false ? "Saved show fixture was not persisted" : String(describing: result))
                }
            }
        }
    }
    func finish(_ success: Bool, _ message: String) {
        print("\(success ? "PASS" : "FAIL") macOS: \(message)"); fflush(stdout)
        guard success, testing, let path = ProcessInfo.processInfo.environment["ITOOL_REVIEW_SNAPSHOT"] else { exit(success ? 0 : 1) }
        window.setContentSize(NSSize(width: 1280, height: 1050))
        web.evaluateJavaScript("""
          window.toolMac.setLogo=()=>{};
          window.toolMac.nativeClearFields=false;window.dispatchEvent(new Event('resize'));
          document.getElementById('toast')?.setAttribute('hidden','');
          document.getElementById('logo-choice').value='fear-inoculum';document.getElementById('logo-choice').dispatchEvent(new Event('change'));
          document.getElementById('hero-logo-choice').value='2006';document.getElementById('hero-logo-choice').dispatchEvent(new Event('change'));
          document.getElementById('discover-tab').click();
          document.getElementById('song-explorer').open=true;
          document.getElementById('explorer-query').value='Forty';document.getElementById('explorer-query').dispatchEvent(new Event('input'));
          document.getElementById('explorer-order').value='newest';document.getElementById('explorer-order').dispatchEvent(new Event('change'));
          window.scrollTo(0,0);
        """) { _, error in
            guard error == nil else { exit(1) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                self.web.takeSnapshot(with: nil) { image, error in
                    guard let image = image, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                          let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { exit(1) }
                    do { try data.write(to: URL(fileURLWithPath: path), options: .atomic); exit(0) } catch { exit(1) }
                }
            }
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        launchCatalogRefresh.cancel()
        launchAppCheck.cancel()
        appUpdater.cancel()
        plexAuthorizationGeneration += 1
        cancelPlexRecordingCoverage(notify: false)
        cancelLiveAlbum(notify: false)
        liveLinkService.cancelAll()
        playerMediaService.cancelAll()
        downloadResolvers.values.forEach { $0.cancelAll() }
        libraryController?.cancelAll()
        if #available(macOS 11.3, *) {
            downloadBrowsers.values.compactMap { $0 as? DownloadBrowser }.forEach { $0.close() }
        }
        playerController.stop()
        plexService.cancelSearch()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
