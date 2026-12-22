# iTool 3.0.27

On Windows and Mac, open **Settings → Updates** to check for catalog and app updates. Settings and popups hide their scrollbars while you scroll. [Release notes](docs/releases/3.0.27.md).

The catalog now hides its scrollbar while you browse shows. [Release notes](docs/releases/3.0.26.md).

Open a recording and choose **Rate & review** to publish a 1–10 sound rating and a written review from iTool. You can reopen your review to edit it. [Release notes](docs/releases/3.0.24.md).

On Mac and Windows, open **History** to opt in to on-device listening history.
View recent live and studio tracks, see listening totals, export a JSON copy,
or clear the history. Turning off recording keeps anything already saved.

**OLED Black** is available as a theme and in the color pickers. Turn off
**Show hero** in Appearance for a compact archive with the counts and filters
still visible.

On Mac and Windows, use **Settings → Colors → Minimum rating box** to choose
the Live Archive rating field color. On Mac, **Clear Liquid Glass** has its
own transparency slider. The archive search leaves room for the magnifier
beside the placeholder and typed text.

On Mac and Windows, **Live Albums** queues live recordings in album order.
Choose **Play from TDP** or **Play from Plex** for your preferred source.
**Highest rated** and **Random** select the recording for each song. Random
lets you set a minimum sound rating.
[Live Albums guide](docs/LIVE_ALBUMS.md).

On Mac and Windows, select **Liquid Glass** in **Settings → Appearance** to find
the **Theme transparency** slider. It remembers its own value separately from
the color settings. The default 50% preserves the existing theme appearance.

**Settings → Colors → Option background color** changes the fill inside
desktop Settings tiles. On Mac, **Clear Liquid Glass** color choices
have independent transparency sliders.
[Appearance guide](docs/APPEARANCE.md).

On Mac and Windows, **Discover → Recording coverage** now compares archive shows
with your selected live Plex library as well as downloads on this device. The
Plex panel now houses Studio Albums setup and manual matching. Saved albums
appear in Library on platforms that support studio downloads.
[Recording coverage guide](docs/RECORDING_COVERAGE.md).

New here: desktop/offline and native iPhone/iPad/Apple TV discovery with explained
suggestions and a song explorer;
Mac, Windows and iPhone/iPad album browsers with separate Plex server/library choices,
canonical TOOL releases including Salival, preferred editions and manual matching.
Desktop editions now include track lists, available audio quality and Play from here.
Mac and iPhone/iPad can save studio editions for offline playback; see the
[offline album guide](docs/OFFLINE_ALBUMS.md). Windows native builds/media fixtures pass CI;
real Plex-server and populated-device upgrade validation remain pending. See the [desktop album guide](docs/DESKTOP_ALBUMS.md).

New field colors and clickable logo cycling are described in the
[appearance guide](docs/APPEARANCE.md).

Mac and iPhone/iPad now support [local canonical album covers](docs/ARTWORK.md), including
offline saved albums; original images and Plex metadata stay intact.

The [Discover guide](docs/DISCOVERY.md) covers recommendations, song browsing and
eight explicit spelling-alias groups, with original catalog spellings shown in results.

Mac/iPhone/iPad also support [editing upcoming queue entries](docs/PLAYBACK_QUEUE.md)
without changing saved audio or album metadata.

Desktop and iPhone/iPad have ten visualizer presets. Apple TV has seven. See the
[visualizer guide](docs/VISUALIZERS.md).

See [ROADMAP.md](ROADMAP.md), [architecture/migration notes](docs/ARCHITECTURE.md) and
[validation results](docs/VALIDATION.md). The platform guide below describes the shared app and its supported capabilities.

A Windows, macOS, iPhone, iPad and Apple TV show browser for finding a Tool recording. The included catalog contains **1,299 documented shows**, captured on **November 21, 2026**.

Windows/Mac builds and Apple source projects use version **3.0.27**. Unsigned iOS/tvOS device packages are supplied separately and require signing before installation. Simulator builds are for validation. Each opens in Liquid Glass on first launch and remembers the theme you choose. All five themes, concert photography, the catalog, search, and bookmarks work offline. All five devices can stream archive recordings or save them for offline listening. Windows, Mac, iPhone, and iPad also support a personal Plex library. The separate single-file HTML edition is an offline metadata browser.

## Features

- Search dates, venues, locations, tapers, gear, and songs.
- Filter by minimum sound rating, year range, recording type, status, and rating availability.
- Sort by sound rating, date, or venue; pick a random show from the current results.
- Inspect every recording source, including taper, gear, lineage, length, and individual sound rating.
- Read documented setlists and save a personal listening shortlist.
- Copy a date or `Tool YYYY-MM-DD` to paste into Plexamp search.
- Check for new catalog entries and sound ratings at startup, then keep the refreshed catalog available offline.
- Keep resized column widths between launches, including when moving to another display scale.
- Choose the Windows column view or themed show cards.
- Choose **Update and restart** in the desktop launch prompt to download, verify, install and reopen the app.
- Choose Liquid Glass, Front Row, Night Shift, Graphite, or Laser Grid. Pick a concert wallpaper or shuffle it on launch.
- Stream available recordings with seeking, a track queue, a tone equalizer, and an audio-reactive visualizer.
- Save a stream to the offline Library or import original audio from the in-app download browser; keep the original audio files. Codec support depends on the platform.
- Optionally connect a Plex account, select a personal server, and play an exact show/source match from that server without exposing the Plex token to the page.

Sound ratings describe **recording quality out of 10**, rather than performance quality. A show qualifies only when one source meets all active source filters; its displayed rating is the highest rating among those matching sources. Unrated recordings are distinct from a zero score. Ratings reflect the bundled snapshot or your latest successful catalog update. Vote counts are unavailable.

The default status, **On the drive**, limits results to recordings marked available in the source archive. Other statuses include confirmed, unconfirmed, and shows without a known recording. The header reports on-drive recordings separately from all documented shows; the bundled snapshot contains **1,342 on-drive recordings**, and this count refreshes with catalog updates. This status does not scan or describe your Plex library.

## Run the iPhone and iPad app

Open the project in **iOS App** with Xcode 26 or later. The native app supports iOS and iPadOS 17 and later. It includes the offline catalog, bookmarks, archive streams, local audio imports, Plex, equalizer, visualizers, all five Mac themes and nine concert wallpapers. On a wide iPad, the catalog and the selected recording appear side by side. The standalone project download includes its resources and shared source files. [iPhone and iPad setup and controls](iOS%20App/README.md)

## Run the Apple TV app

Open the project in **tvOS App** with Xcode 26 or later. Use the Siri Remote to explore the catalog, play or save a recording, and change themes in Appearance. The app supports tvOS 17 and later. [Apple TV setup and controls](tvOS%20App/README.md)

## Run the macOS app

The Mac app supports **macOS 11 or later on Apple silicon and Intel**. Download the Mac ZIP from [GitHub Releases](https://github.com/Bentley734/tool-drive-offline/releases/latest), extract it, and move `Tool Drive Offline.app` to Applications or another writable folder. The local development build is ad-hoc signed and is not notarized by Apple. macOS may ask for approval on first launch.

The Mac version uses AppKit, the system WebKit engine, and AVFoundation. In addition to the offline catalog, it resolves current download availability when a show is opened and offers **Stream**, **Open download**, **Save to Library**, and optional **Play from Plex** actions. The native player supports queues, seeking, track selection, automatic track advance, retry handling, and macOS media keys. Local playback accepts FLAC, Apple Lossless, WAV, AIFF, MP3, AAC, M4A/MP4, and CAF audio.

Finder and the Dock use the multicolor TOOL icon by default. On macOS 26 and later its layered artwork follows the system’s Dark, Clear, and Tinted appearances. Open **Settings** from the tab bar, the toolbar gear, or Command–Comma to preview and select from 22 app icons and change the header and hero logos independently. During playback, open **Tracklist** and use **Position** to place it at the bottom, left, or right.

**Settings** also includes themes, nine Liquid Glass wallpapers, Front Row photos, and separate colors for search fields, drop-down boxes, and the archive table. On macOS 26 and later, enabling Liquid Glass adds the native toolbar for Library, Plex, and Settings in the Liquid Glass theme. Choose **Shuffle** for a different wallpaper on each launch in that theme. The Mac remembers your selections and honors Reduce Transparency.

**Live Archive** opens to the catalog and its filters. **Discover** contains recommendations and Song Explorer.

On the Mac, **Visualizer** offers ten locally rendered presets. **Infinite Filigree** takes a 48-second looping flight through a toroidal tunnel of ultraviolet crystal, emerald veins, and gold geometric tracery. The tunnel targets 60 frames per second and adjusts its rendering resolution during playback. A Canvas version is available on Macs without WebGL. **Ember Bloom**, **Tidal Glass**, and **Prism Veil** explore flowing fractal forms inspired by Electric Sheep. Each preset responds to bass, midrange, and treble when audio analysis is available. Pause holds the current frame. Reduce Motion uses a still image. The tracklist and transport are available in full screen.

**EQ** provides the Tool Drive Project’s Bass Boost, Vocal, and Bright settings, three manual bands, and an independent eight-filter Magik effect. Magik layers with any tone preset, or it can run on its own. Flat resets all filters. Settings follow the current recording across tracks. The player starts the next recording flat and indicates when a track cannot use EQ.

**Save to Library** downloads the site's stream tracks into a hidden staging area and publishes the recording only after every track and its manifest are complete. **Open download** uses an isolated in-app Google Drive browser on macOS 11.3 or later; a downloaded audio file or ZIP is validated before its supported audio files are imported. Removing a Library recording moves it to the Trash. The original files are preserved and are not transcoded.

Plex is optional. Connecting opens Plex's own sign-in page, discovers the user's accessible servers, and stores credentials in the macOS Keychain. Choose the music library containing the archive in the Plex panel. The app remembers the library for each server and uses it for search and **Play from Plex**. Show matching uses the exact `toolYYYY-MM-DD.vN` archive convention, embedded album/date metadata, and media-part folder paths so multiple source versions remain distinct. The token and playable URLs stay in native code and are never sent to the catalog page. Direct playback accepts only Plex's authenticated HTTPS connections; it never sends the server token or audio over plaintext HTTP. Playback depends on the selected Plex server being reachable and permitting access to the media.

The app also checks catalog metadata and GitHub releases at startup, supports cancellation, caches validated metadata, and asks whether to download, verify and install a newer Mac package. Choosing **Update and restart** relaunches the app after installation. Saved shows, downloaded audio, and filters survive catalog refreshes. Failed updates keep the current catalog; the restart helper restores the previous app if the new app cannot finish loading.

Mac data lives in `~/Library/Application Support/Tool Drive Offline/`, with downloaded recordings under `Library/Sources/`; Plex credentials live separately in the macOS Keychain. The app needs no Python or separate web server at runtime.

Build and check on a Mac with Xcode 26 or later and Python 3. The build uses the Xcode asset catalog compiler for the layered app icon.

```sh
bash "macOS App/build-app.sh"
bash "macOS App/test-app.sh"
# Optional integration checks against the public metadata and GitHub:
bash "macOS App/test-app.sh" --live
```

Builds appear in `macOS App/dist/`. For a notarized build, set `MAC_SIGN_IDENTITY` to a Developer ID Application identity, notarize the app, staple the ticket, and recreate the ZIP. Use the same version in `macOS App/VERSION` and the stable GitHub tag. Publish **Tool.Drive.Offline.macOS.zip** alongside the Windows assets. The Mac updater verifies GitHub’s SHA-256 asset digest. See `macOS App/READ ME.txt` for storage, build, update, and distribution details.

## Run the Windows app

Open **Tool.Drive.Offline.exe** on Windows 10 or 11 with .NET Framework 4.8 and the Microsoft Edge WebView2 Runtime. The single executable includes the catalog, concert photos, themes and visualizer artwork. It also accepts the verified Windows executable updates offered by earlier versions.

Open **Settings** to preview themes, wallpapers, colors, header and hero logos, and all 22 app icons. **Shuffle** changes the Liquid Glass wallpaper at launch. Use **Ctrl+F** to search Live Archive or Song Explorer. In the player, choose a tracklist position, EQ preset, or visualizer. Use **Plex** to link your account in your browser and select a server and music library. The app stores Plex credentials under your Windows account using Windows data protection.

Windows keeps bookmarks, cached catalog data, and saved column widths in their original files under `%LOCALAPPDATA%\Tool Drive Offline`. The player and Library also use that profile for new recordings and preferences. The standalone HTML page stores its own bookmarks in the browser.

## Catalog updates in Windows

The saved catalog is displayed immediately, then a background update check starts once per launch. Open **Settings → Updates** and choose **Check now** under **Catalog updates** to check again later while connected to the internet. The app downloads the Tool Drive Project's four public metadata files and reports new shows, newly available recordings, rating changes, and other changed show details. You can cancel a check while it runs.

The automatic check does not block browsing. You can cancel it; if there is no connection, the saved catalog remains usable. Additional checks happen only when requested. The updater reads the site's **published metadata snapshot**; a recent rating or recording may not appear until the site refreshes those files. **Last checked** records when your request succeeded, rather than promising that every entry was edited at that time.

A complete update is validated and saved before it replaces the active catalog. Failed, canceled, malformed, or suspiciously incomplete updates leave the working catalog unchanged. Your current filters, search, and saved show IDs are preserved.

The local catalog cache is separate from the executable and saved shows:

```text
%LOCALAPPDATA%\Tool Drive Offline\catalog-update.json
```

Later launches first load this cache, then check the site in the background. If it cannot be read, the app falls back to its embedded catalog and displays a notice. The catalog updater fetches metadata only: no audio, media links, account credentials, or Plex library data. App executable updates are handled separately below.

## App updates from GitHub

iTool checks for a newer stable release from GitHub on launch when a connection is available. Choose **Update and restart** to download the release. The app verifies the SHA-256 digest, size, executable identity and version, then installs it and reopens automatically. **Later** continues the current session. You can check again or cancel an active request in **Settings → Updates**.

A copied helper waits for the running app to close, replaces its EXE atomically, and starts the new version. Saved shows, downloaded catalog metadata, and column widths stay in their separate Windows profile files. If replacement or launch fails, the helper keeps or restores the previous executable. Updating needs write access to the EXE's folder and no other instance using that same EXE.

Staged app updates and helper files live under `%LOCALAPPDATA%\Tool Drive Offline\AppUpdates`. Only this repository's stable Windows EXE release asset is accepted; ZIP files, prereleases, and older versions are not installed. No account login is needed.

**One-time upgrade:** versions before 1.3.0 do not contain the self-updater. Replace their EXE with the latest release once; later versions can update from inside the app.

## Optional HTML version

Open `index.html` directly in a modern browser. Everything it needs is included in that file; no web server or internet connection is required.

The HTML version remains a static snapshot and does not include the Windows catalog-update control. It stores its shortlist in browser storage. That list is separate from the Windows app's saved shows and depends on the browser allowing local storage.

## Build and test

Run these commands in PowerShell from the repository root. The Windows build uses Python 3.9 or newer, the .NET Framework C# compiler, and a pinned Microsoft WebView2 SDK. The first build downloads the SDK if it is not already cached. Use `-WebView2Package` to supply the pinned NuGet package for an offline build.

```powershell
& ".\Windows App\build-app.ps1"
```

The executable is written to `Windows App\dist\Tool Drive Offline.exe`.

Run the catalog/filter, updater, column-layout, hidden-grid, and custom-control checks with:

```powershell
& ".\Windows App\test-app.ps1"
```

Validate that the HTML and native catalogs agree and contain no network or audio links with `python verify_catalog.py`. The Windows build and these checks also run in GitHub Actions.

The local hidden-control benchmark also checks all 1,299 results, virtual cell values, selected-row actions, and width conversions at different display scales. It does not open a window or perform startup update requests.

The Windows entry point is in `Windows App/ToolDriveOffline.cs`. `ArchiveWindow.cs` hosts the embedded catalog and connects it to the Windows media, library, Plex, and update services. The Windows page shares the Mac theme and visualizer resources. `CatalogUpdates.cs` handles metadata, and `AppUpdates.cs` verifies and installs executable updates.

App-update checks also reject invalid digests, wrong repositories, old releases, and invalid executable versions. File-replacement fixtures verify that a failed restart restores the previous EXE without touching installed app data.

## Publishing a self-update-compatible release

Bump both version attributes in `Windows App/AssemblyInfo.cs`, build and test, and tag a stable `vMAJOR.MINOR.PATCH` release. Upload the standalone Windows executable as `Tool.Drive.Offline.exe` (GitHub also normalizes the build's spaced filename to this name). Publish it as the latest non-prerelease after all assets have uploaded and GitHub has generated the EXE's SHA-256 digest. The updater needs that executable asset; a ZIP alone is not sufficient.

## Rebuild the bundled metadata

To change the snapshot bundled with the source and HTML version, refreshing is an explicit maintenance step that **requires internet access** and Python 3.9 or newer. The builder requests four public metadata files; it does not request audio. It removes URLs from exported metadata and rejects network or media references in the generated HTML.

```powershell
python build_catalog.py --refresh
& ".\Windows App\build-app.ps1"
```

The filter checks contain expected counts for the bundled snapshot; review those expectations when intentionally updating the catalog.

This replaces `catalog.json` and `index.html` with a new snapshot, then embeds that snapshot in the Windows executable. To rebuild from previously saved public metadata instead, use `python build_catalog.py --cache PATH`.

## Attribution

Show and recording metadata comes from the [Tool Drive Project](https://tooldriveproject.net/). Setlist information originates from [setlist.fm](https://www.setlist.fm/) through the project's public catalog.

This is an independent offline companion and is not affiliated with Tool, the Tool Drive Project, Plex, or setlist.fm. Third-party catalog data remains subject to its providers' rights and terms; inclusion here does not grant a blanket license to that data.
