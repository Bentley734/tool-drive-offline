# Validation of the first iTool 3.0 increment

Validated locally on November 30, 2026 with Xcode 27.2. Changes remain uncommitted;
no push, GitHub release, deployment or signing identity change was performed.

## Passing checks

| Check | Actual result |
| --- | --- |
| `bash "macOS App/build-app.sh"` | Exit 0; universal arm64/x86_64 app and legacy-named ZIP built; plist lint and ad-hoc signing passed |
| `TOOL_DRIVE_GUI_TEST=1 bash "macOS App/test-app.sh"` | Exit 0; complete existing suite plus 31 studio/parser checks, 18 controller checks and shared desktop UI checks passed |
| Mac UI self-test with isolated data directory | Exit 0; catalog, search, bookmark bridge, recording details, native player, year filters and random show passed; new discovery and song-explorer assertions passed |
| iOS simulator Debug build, code signing disabled | BUILD SUCCEEDED, including modified SwiftUI studio view and shared Plex service |
| tvOS simulator Debug build, code signing disabled | BUILD SUCCEEDED |
| `node tests/discovery.test.cjs` | 8 checks passed: exact normalized song matches, ranking and reasons, cold start, saved exclusions, availability, unrated and empty catalog |
| `python3 tests/compatibility.py` | Passed: 36 tracked icon/catalog files unchanged, Apple identities and icon plist entries preserved, bookmark keys and existing credential/download/update implementations preserved against audited HEAD |
| `python3 verify_catalog.py` | Passed: 1,299 shows, standalone offline distribution has no external assets/audio/network links |
| Windows resource generation | Exit 0 using `prepare-resources.py --windows`; native resources generated successfully |
| JavaScript syntax parsing | Standalone 3, Mac 10 and Windows 15 embedded scripts parsed successfully |
| `git diff --check` | Passed |

The Mac suite includes catalog validation, incomplete snapshot rejection, inert data
parsing, cancellation, release/digest identity, signed bundle staging, wrong-version
rejection, replacement/rollback helpers, live media, real AIFF/FLAC fixtures, EQ and
frequency analysis, library fixtures, live Plex fixtures, themes, wallpaper selection
and persistence, visualizer lifecycle, and the native WebKit UI test.

New studio fixtures cover canonical aliases and ambiguous names, Opiate² separation,
exact artist/album artist matching, section isolation, original metadata/IDs, scoped
preference keys, multi-disc order, safe queue positions, token-free summaries, wrong
album tracks, unsafe part paths and duplicate track positions.

The existing UI test selected 1990, which is absent from the catalog year options.
It now selects actual oldest/newest options to verify reversed year ranges. A
packaging assertion expecting the old toolbar wordmark was also updated. The native
resource generator now keeps discovery declarations outside catalog reinitialization.
Both issues were corrected and the complete Mac suite rerun successfully.

## Reproduce native builds

```sh
xcodebuild -project "iOS App/Tool Drive Offline.xcodeproj" \
  -scheme "Tool Drive Offline" -sdk iphonesimulator -configuration Debug \
  -derivedDataPath /tmp/itool-ios-build CODE_SIGNING_ALLOWED=NO build
xcodebuild -project "tvOS App/Tool Drive Offline TV.xcodeproj" \
  -scheme "Tool Drive Offline TV" -sdk appletvsimulator -configuration Debug \
  -derivedDataPath /tmp/itool-tvos-build CODE_SIGNING_ALLOWED=NO build
```

## Limits and blockers

- No Plex account/server fixture was supplied. Authenticated real-server studio
  browsing, pagination variations, track formats and playback remain integration QA.
- No Windows runtime here. Windows executable build/tests must run on Windows; the
  existing CI workflow now also runs portable discovery checks. CI was not triggered.
- No populated 2.x device profiles were supplied. Icon-selection persistence, actual
  downloads/bookmarks/credentials, signed-device upgrades and rollback need physical
  upgrade tests. Source compatibility checks do not replace those tests.
- Intel output compiled, but this Mac did not perform Intel hardware playback tests.
- Existing AVFoundation APIs emit deprecation warnings; they remain for supported
  older OS versions. These builds have no new compile errors.
- Studio browser UI is now available on Mac, Windows and iPhone/iPad. Desktop discovery/explorer uses
  the shared HTML; native mobile/tvOS discovery is still pending. Studio downloads,
  gapless, expanded visualizers/themes and other platform ports are roadmap work.

## Changed files

- `.github/workflows/windows-build.yml`
- `README.md`
- `ROADMAP.md`
- `Windows App/ArchiveWindow.cs`
- `Windows App/AssemblyInfo.cs`
- `Windows App/ToolDriveOffline.cs`
- `Windows App/prepare_windows.py`
- `app.template.html`
- `docs/ARCHITECTURE.md`
- `docs/VALIDATION.md`
- `iOS App/App/CatalogView.swift`
- `iOS App/App/PlexView.swift`
- `iOS App/Info.plist`
- `iOS App/README.md`
- `iOS App/Tool Drive Offline.xcodeproj/project.pbxproj`
- `index.html`
- `macOS App/PlexService.swift`
- `macOS App/VERSION`
- `macOS App/build-app.sh`
- `macOS App/main.swift`
- `macOS App/prepare-resources.py`
- `macOS App/test-app.sh`
- `macOS App/tests/test-studio.swift`
- `tests/compatibility.py`
- `tests/discovery.test.cjs`
- `tvOS App/Info.plist`
- `tvOS App/README.md`
- `tvOS App/Tool Drive Offline TV.xcodeproj/project.pbxproj`

## Desktop album increment — November 30, 2026

Added the Mac controller, Windows service and shared desktop Albums browser. Salival
is included as a special release. Existing uncommitted changes from the first
increment were retained; no push, commit or release was performed.

Executed locally:

- Universal Mac build: exit 0, including the new `DesktopStudio.swift` controller.
- Complete Mac suite with GUI self-test: exit 0. Studio/parser fixtures now pass
  24 checks, including Salival and rejection of partial cross-library tracklists.
- Native WebKit assertions: album entry point, Salival, preferred/explicit edition
  playback controls, original-title escaping and independent server/library selectors.
- `node tests/studio-ui.test.cjs`: passed for shared album rendering, Salival,
  edition grouping/preferences, escaping, busy controls, Mac/Windows bridge messages,
  cancellation, and Windows playback request/revision handling. Added to Windows CI
  and the Mac test script.
- `node tests/discovery.test.cjs`: 8 checks still pass.
- Mac and Windows resource generation and embedded JavaScript parsing passed.
- Compatibility audit still passes for all 36 protected icon/catalog files, bundle
  identifiers, bookmark keys and credential/download/update identities. Windows Live
  Plex now has narrowly checked additions for studio dispatch and session resets;
  account disconnect retains new nonsecret studio preferences.
- Offline catalog validation and `git diff --check` pass.

Added Windows native service fixtures for paginated scans, other-artist exclusion,
Salival/Opiate² matching, independent Live selection, manual matching, preferred
editions, repeated-page failure, disc ordering, wrong-album track rejection,
relaunch persistence and preserving album choices on disconnect. **These native
Windows fixtures have not run:** this Mac has neither Windows/.NET Framework nor a
C# compiler. The existing Windows test runner includes the new source automatically.
No CI run was triggered because work remains local.

Real Plex authentication, browsing and playback still need end-to-end testing with
an account/server. Existing installed-profile upgrade checks remain pending. Album
downloads and artwork are not implemented. The controls are documented in
[DESKTOP_ALBUMS.md](DESKTOP_ALBUMS.md).

Files added/extended specifically in this increment:

- `macOS App/DesktopStudio.swift`
- `macOS App/studio.html`
- `macOS App/studio.js`
- `macOS App/main.swift`
- `macOS App/PlexService.swift`
- `macOS App/build-app.sh`
- `macOS App/prepare-resources.py`
- `macOS App/test-app.sh`
- `macOS App/tests/test-studio.swift`
- `Windows App/WindowsMediaStudio.cs`
- `Windows App/WindowsMediaPlex.cs`
- `Windows App/windows-services.js`
- `Windows App/tests/MediaChecks.cs`
- `tests/studio-ui.test.cjs`
- `tests/compatibility.py`
- `.github/workflows/windows-build.yml`
- `README.md`, `ROADMAP.md`, `docs/ARCHITECTURE.md`, `docs/DESKTOP_ALBUMS.md`, this report


## Track browser and Windows compilation — third increment

Implemented original edition track lists on Mac/Windows, including disc/track positions,
durations, available codec/format/bit-depth/sample-rate data and **Play from here**.
Unmatched editions can be inspected before manual matching. Browsing does not start
playback. Native hosts refetch metadata and validate both queue position and original
track ID before starting, so changed Plex track ordering cannot select a different song.
Raw metadata remains native; summaries omit tokens, server URLs and part/file paths.

Executed locally after these changes:

- Universal Mac app/ZIP build: exit 0.
- Complete Mac suite with native WebKit self-test: exit 0. **31** studio/parser checks,
  **18** new controller checks and shared browser/Windows bridge checks pass.
- Native UI assertions include quality display, original track IDs and escaped titles.
- iOS simulator Debug build: **BUILD SUCCEEDED**, confirming compatibility of the
  shared service's existing mobile playback entry points.
- Complete Windows application C# source and media fixture source: **compile passed**
  targeting C# 5 / .NET Framework 4.8 with the existing WebView2 SDK version.
  Used a temporary .NET 8.0.428 SDK and downloaded reference assemblies under `/tmp`;
  no system-wide installation, app profile write or shipped dependency change.
- Windows compile output has an assembly-reference version warning for existing
  compression references and informational compiler messages in existing themed
  controls. No C# errors. **Windows runtime tests were not executed.**
- Mac/Windows generated resources, embedded JavaScript parsing, 8 discovery checks,
  protected icon/catalog/identity audit and whitespace checks pass.

The optional compile-only command is reproducible while these temporary tools exist:

```sh
python3 "Windows App/tests/compile-check.py" \
  --dotnet /tmp/itool-dotnet/dotnet \
  --compiler /tmp/itool-dotnet/sdk/8.0.428/Roslyn/bincore/csc.dll \
  --framework-refs /tmp/itool-net48/build/.NETFramework/v4.8 \
  --webview-refs /tmp/itool-webview2/lib/net462 \
  --output /tmp/itool-windows-compile-check
```

This produces compile-check executables only, without embedded app resources. It does
not replace Windows `build-app.ps1` / `test-app.ps1` or establish runtime behavior.
Added native Windows fixture assertions for browsing without playback, original IDs/
disc order, selected-track queue start and stale ID rejection; those compiled but
have not executed. Real Plex and populated-device upgrade tests remain pending.

Additional files in this increment: `Windows App/tests/compile-check.py` and
`macOS App/tests/test-desktop-studio.swift`. Extended the shared Plex parser, Mac album
controller/player routing, Windows album service/media fixtures, shared album HTML/JS,
UI/parser tests, Mac test runner and guide/roadmap/architecture notes. All earlier
uncommitted work remains in place. No commit, push or release was performed.


## Field colors and logo cycling — fourth increment

Added separate saved palettes for search fields and drop-down boxes: Follow theme,
Slate, Ocean blue, Forest green, Violet, Amber and Rose. Apple platforms additionally
have Clear Liquid Glass, implemented with native clear materials on OS 26+, earlier
material fallbacks and accessibility solid surfaces. Added click/keyboard cycling for
both displayed desktop logos and native Apple logo buttons, reusing existing logo
choices/persistence and leaving app icons intact. See [APPEARANCE.md](APPEARANCE.md).

Validation executed locally:

- Universal Mac app/ZIP build and complete Mac regression suite.
- Mac native UI checks for independent field colors, the clear option, both-logo
  cycling/wraparound, native `.clear` control construction, duplicate-label selection
  identities, typing/search-clear action deduplication, and a real clear search overlay
  attached to the running web catalog.
- iOS and tvOS simulator Debug builds with code signing disabled.
- New portable `tests/field-appearance.test.cjs`: saved/invalid preference handling,
  independent choices, Apple-only material availability, Windows preference writes,
  native layout/value synchronization, Reduce Transparency restoration, and white-text
  palette contrast of at least 7:1. Added to Windows CI and the Mac test runner.
- Existing theme, studio UI, parser/controller, media/library/update, wallpaper and
  catalog checks; protected icons/catalog/identities and whitespace audit.
- Windows shared page generation and embedded JavaScript parsing. Windows runtime
  and physical-device accessibility/manual QA remain pending, as do real Plex tests.

The first Mac UI attempt encountered the existing startup Plex status request reading
the saved account, which can block an ad-hoc test binary on Keychain authorization.
Test mode now bypasses account requests; appearance tests exercise native fixtures
without requesting that credential. Production sign-in/storage behavior is unchanged.

Main files for this increment: `macOS App/ClearGlassFields.swift`,
`macOS App/field-appearance.js`, `macOS App/field-appearance.css`, native Mac bridge/
toolbar/build/resource files, `macOS App/mac.js`, native Apple MobileTheme/Appearance/
catalog/filter/Plex views, Apple TV appearance/catalog views, Mac UI/theme test fixtures,
`tests/field-appearance.test.cjs`, the test runners/CI workflow and appearance guide.
All earlier local work was retained. No commit, push or release was performed.


## Native Discover and song explorer — fifth increment

Added a Foundation-only native discovery index and shared iPhone/iPad/Apple TV views
for explained recommendations, searchable song titles, documented date ranges and
paginated performances. Recording links use normal detail/player paths. Existing
bookmarks are recommendation inputs; no new listening history or network service.

Actual local checks:

- iOS simulator Debug build: BUILD SUCCEEDED.
- tvOS simulator Debug build: BUILD SUCCEEDED.
- Native discovery engine: **19 checks passed**, indexing **77** titles in the real
  1,299-show catalog. Cases cover exact normalized matching, duplicate counting,
  scored/explained picks, unavailable sources, unknown ratings, limits and empty data.
- Shared fixtures pass in both Swift and JavaScript. Native/desktop real-catalog
  recommendation IDs/scores match for three saved-show scenarios; song performance
  IDs/order match for five title/normalization queries.
- Complete Mac regression suite: exit 0, including the new native/parity checks and
  the existing media, library, Plex, updater, themes, field appearance and UI tests.
- Icon/catalog/storage/identity audit and whitespace checks pass. The compatibility
  audit allows only the two explicit new source references/build entries in each
  Apple project, retaining exact checks on existing project settings.
- Launched the Debug app with `--preview-discovery` in a newly created iPhone 16 Pro /
  iOS 18.5 simulator and visually inspected the real Discover layout. Other booted
  simulators and their profiles were not used. The temporary QA device was shut down
  and removed after inspection; no user profile was involved.

Main files: `Shared/Discovery.swift`, `iOS App/App/DiscoveryView.swift`, catalog entry
points and source references in both Apple projects, the shared discovery fixtures,
Swift/parity tests, Mac test runner, compatibility audit, CI fixture step and guide.
The preview launch flag is Debug-only and does not write navigation preferences.

No changes to app icons, bundle IDs, credentials, stored audio or bookmark formats.
No push, commit, release or CI run. Physical devices, Apple TV remote interaction,
VoiceOver and real Plex/audio playback remain validation gaps. Studio downloads,
artwork and wider platform work remain on the roadmap.


## Studio offline albums — sixth increment

Implemented Mac and iPhone/iPad edition saves, a separate version-1 studio store,
progress/cancel, disconnected saved-album lists, verified local playback and confirmed
removal. Windows/tvOS save controls remain hidden. Earlier local work is retained.

Actual local validation:

- Universal Mac app/ZIP build: exit 0; complete Mac suite including native GUI: exit 0.
- **47 offline checks passed**: atomic publication, cancellation/cleanup, concurrent
  saves, identity scoping, original metadata/bytes, token-free manifests, size/hash/audio
  validation, missing/tampered/symlinked files, future-version preservation, isolated
  URLSession transfer/header/redirect behavior, and adapter save/play/remove/cancellation.
- **25 desktop controller checks passed**, including download, disconnect, local play
  and removal. Existing **31 studio** and **19 native discovery** checks also passed.
- Shared browser tests passed for offline capability gating, escaped saved titles,
  progress/cancel, explicit removal confirmation and stable edition controls.
- iOS and tvOS simulator Debug builds: BUILD SUCCEEDED. Existing AVFoundation
  deprecation warnings remain for older supported OS compatibility.
- A newly created isolated iPhone simulator rendered a seeded saved Ænima edition
  with Play offline available while signed out. The temporary simulator was removed.
- Compatibility audit, offline catalog validation and whitespace checks passed.

Real authenticated Plex transfers, physical-device storage/upgrade behavior and
Windows runtime testing remain pending. Saving requires the app to stay open;
background/resumable transfers and Windows/tvOS downloads are roadmap work. Fixture
checks do not establish real-server reliability or gapless playback. No push or release.

Main files changed: `Shared/StudioOffline.swift`, `macOS App/StudioOfflineLibrary.swift`,
Mac `DesktopStudio.swift`, `PlexService.swift`, `main.swift`, `PlayerController.swift`,
`studio.html`, `studio.js`, build/test scripts and controller fixtures; iOS `PlexView.swift`,
`ToolDriveApp.swift`, `LibraryView.swift`, `AudioPlayer.swift`, DEBUG catalog preview,
shared-source links/project references; `tests/test-studio-offline.swift`, studio UI
and compatibility tests; roadmap, architecture, platform guides and offline guide.


## Mobile edition tracks — seventh increment

Added iPhone/iPad edition track inspection, supplied duration/audio-quality labels and
Play from here with freshly verified original track IDs. Unmatched editions can be
inspected before manual matching. Added an opt-in, remembered list of canonical
releases absent from the last completed scan. It does not infer deletion from errors.
Studio detail/scan state clears when changing selections or disconnecting.

Actual local checks:

- iOS simulator Debug build, both simulator architectures: BUILD SUCCEEDED.
- Studio parser/selection fixtures: **35 checks passed**, including valid original-ID
  selection, reordered/wrong IDs and negative/out-of-range queue indices.
- Complete Mac regression suite with native GUI: exit 0; **25 controller**, **19 native
  discovery** and **47 offline** checks continue to pass alongside existing checks.
- Compatibility audit: all **36 protected icon/catalog files**, existing Apple IDs,
  bookmark keys and credential/download/update implementations preserved.
- `git diff --check`: passed.

Changed files in this increment: `iOS App/App/PlexView.swift`,
`macOS App/PlexService.swift`, `macOS App/tests/test-studio.swift`, `iOS App/README.md`,
`ROADMAP.md`, `docs/ARCHITECTURE.md` and this report. The shared service gained only a
selection-validation helper; desktop behavior and existing data formats remain intact.
No real Plex server was available: authenticated mobile inspection/playback and
physical-device UI/accessibility checks remain pending. Artwork and album shuffle
remain on the roadmap. All prior uncommitted changes retained; no push or release.


## Studio shuffle — eighth increment

Added explicit per-edition Shuffle tracks on Mac, Windows and iPhone/iPad and
Shuffle offline tracks on Mac/iPhone/iPad. The native host validates/fetches or verifies
the complete edition first. Only the playback queue is shuffled; original metadata,
disc order in the browser, preferred editions and saved manifests remain untouched.
Normal Play and Play from here retain their existing order.

Final local validation passed:

- Universal Mac app/ZIP build and complete Mac regression suite with native GUI: exit 0.
- **43 studio checks**, including seeded shuffle membership, queue numbering,
  title/duration/audio pairing, source immutability and empty/single-track inputs.
- **27 desktop controller checks**, including shuffle queue dispatch and conflict rejection.
- **47 offline** and **19 native discovery** checks remain passing.
- Native WebKit checks verify separate ordinary Play and shuffle controls. The old
  Play-button count assertion was updated to distinguish the new shuffle buttons.
- Compatibility audit, 1,299-show offline catalog validation and whitespace checks pass.

Real Plex-server integration, Windows native execution and physical-device UI checks remain pending.
Windows source and native fixtures cross-compiled successfully against .NET Framework
4.8; those fixtures were not executed on this Mac. The iOS simulator Debug build
succeeded. Shared browser tests passed shuffle request routing and offline actions.

Changed files for this increment: `macOS App/PlexService.swift`, `DesktopStudio.swift`,
`studio.js`, `main.swift` (native UI assertions), studio/parser/controller fixtures;
`iOS App/App/PlexView.swift`; `Windows App/WindowsMediaStudio.cs` and native media
fixtures; `tests/studio-ui.test.cjs`; roadmap, desktop/mobile/offline guides,
architecture notes and this report. All prior local work retained. No push or release.


## Explicit song aliases — ninth increment

Added eight bounded spelling-alias groups to native and desktop discovery, desktop
song/alias search, native alias search and original-spelling disclosure. The alias
identity is used to deduplicate per-show counts and recommendation overlap. Source
catalog/setlist/Plex metadata is untouched; no saved user schema or credentials change.

Initial checks: **55 native discovery checks passed**, retaining **77** song identities
in the real 1,299-show catalog. Native/desktop parity checks compare every alias group,
all canonical/alias performance queries, raw spellings and recommendation scores.
Portable discovery tests cover case/accents, partial search versus exact performance
identity, distinct songs/edition suffixes, raw input preservation and score deduplication.
The iOS and tvOS simulator Debug builds succeeded. Windows resources generated and all
17 embedded scripts parsed; the standalone HTML's 3 scripts parsed. Compatibility,
offline catalog and whitespace checks passed. A new portable song-explorer UI test passes alias filtering, original-spelling
disclosure, selection retention, empty results and reset behavior; it is included in
the Mac runner and Windows CI definition (CI was not triggered). Final Mac results
are recorded below.

The desktop resource generator relies on the existing explorer-initialization marker;
that marker was retained after an initial generation check caught the changed line.
Catalog metadata was not refreshed. The standalone page reuses its existing embedded
catalog statement. No real Plex or account access is required by this increment.

Files changed: `Shared/Discovery.swift`, `iOS App/App/DiscoveryView.swift` (also shared
with tvOS), `app.template.html`, `index.html`, `tests/test-discovery.swift`,
`tests/discovery.test.cjs`, `tests/discovery-parity.test.cjs`, `tests/song-explorer-ui.test.cjs`, Mac test runner,
Windows CI definition, `README.md`, `ROADMAP.md`,
Discover/architecture guides and this report. User-managed aliases and manually
reviewed studio/live associations remain pending. No commit, push or release.


Final ninth-increment Mac run: universal app/ZIP build and complete regression suite
with native GUI both exited 0. **43 studio**, **27 controller**, **55 discovery** and
**47 offline** checks passed, along with real-catalog native/desktop alias parity,
song explorer UI, existing appearance, media, library and updater checks. The final
compatibility audit, offline catalog validation and `git diff --check` also pass.


## Studio storage budgets — tenth increment

Added Mac/iPhone/iPad studio-file usage and a remembered, optional budget for new
saves. No limit is the default. Lowering the limit preserves every existing copy and
playback; saves cannot trigger eviction. Unknown/staged data contributes to measured
logical bytes. Accounting failure blocks a budget-limited save while preserving the
readable album list. Per-root locks serialize saves across store instances in the
same process. This is not a filesystem quota against external/multi-process writes.

Initial local checks:

- **69 offline checks passed**: original save/play/remove/integrity cases plus
  known-size preflight, unknown-size post-checks, manifest allowance, staging cleanup,
  usage accounting, symlink refusal, preserving unknown data and over-budget playback,
  concurrent budgets, adapter persistence/validation/frozen settings and usage refresh.
- iOS simulator Debug build: BUILD SUCCEEDED.
- Shared studio UI tests pass budget presentation, numeric native requests, busy
  disabling and existing album controls. Windows keeps offline controls hidden.
- Windows resources generated; all **17** embedded scripts parsed successfully.
- Compatibility audit, 1,299-show offline catalog validation and whitespace checks pass.
- Universal Mac app/ZIP build and complete Mac suite with native GUI: exit 0.
  **43 studio**, **55 native discovery**, **69 offline** and existing media/library/
  update/appearance checks passed. The initial complete run had 27 controller checks;
  the expanded controller fixture then passed **30** checks in a targeted run,
  including native budget dispatch, invalid-choice rejection and measured-byte output.
- Final compatibility, catalog and whitespace checks passed again.

Main files: `Shared/StudioOffline.swift`, `macOS App/StudioOfflineLibrary.swift`,
`DesktopStudio.swift`, `studio.html`, `studio.js`, native controller fixtures;
`iOS App/App/PlexView.swift`, offline/UI tests, roadmap and architecture/platform guides.
No existing manifest version, credential store, icon, profile or update identity changed.
Windows/tvOS downloads, background/resume, real Plex-server and physical-device checks
remain pending. No commit, push or release.


## Local canonical artwork — eleventh increment

Implemented iPhone/iPad local canonical covers, Files import, bounded metadata-free
JPEG copies, source-basename provenance and confirmed removal. The root library keeps
connected and saved-album displays synchronized. Choices are scoped to original
server/library IDs and canonical release title; Plex metadata and originals are untouched.

Actual validation:

- **27 new artwork checks passed**: scoped identities, Salival/Opiate², normalized
  dimensions/format, original-file preservation, metadata stripping, relaunch, failed
  replacement, oversize input, future-version preservation, digest rejection, regular/
  dangling symlink refusal, explicit removal and global storage-cap accounting.
- iOS simulator Debug build, including new shared-source references: BUILD SUCCEEDED.
- A freshly created isolated iPhone simulator displayed the seeded cover, original
  filename, Replace/Remove actions and saved-album playback while signed out of Plex.
  The screenshot was visually inspected; only that temporary simulator was removed.
- Complete Mac regression suite with native WebKit GUI: exit 0, including the new
  artwork fixture. **43 studio**, **30 controller**, **55 discovery** and **69 offline**
  checks remain passing, along with existing media/library/appearance/update checks.
- Compatibility audit: 36 protected icon/catalog files, app/bundle identities,
  bookmark keys and credential/download/update implementations preserved.
- Offline catalog validation and `git diff --check`: pass.

Files added: `Shared/StudioArtwork.swift`, `iOS App/Shared/StudioArtwork.swift` (source
symlink), `iOS App/App/StudioArtworkView.swift`, `tests/test-studio-artwork.swift`,
`docs/ARTWORK.md`. Extended iOS Plex/root views and project, Mac test runner, narrow
source-reference compatibility allowance, README/roadmap/platform/architecture notes.

Mac/Windows artwork UI, Plex image fetching, per-edition covers and Now Playing
artwork remain pending. No real Plex server is needed for local cover storage, but
physical-device Files providers, interactive import/removal, accessibility and populated
upgrade profiles still need device QA. No original image, app icon, credential or
existing media file was changed. Work remains uncommitted; no push or release.


## Mac canonical artwork — twelfth increment

Added Mac local cover import/replacement and native-confirmed removal for connected
canonical groups and saved studio albums. Both use the same version-1 canonical
artwork store and validation as iPhone/iPad. The host authorizes only current native
scope IDs, captures picker scope and rejects stale load results. Browser slots are
also bound to the selected server/library; image callbacks contain no filesystem paths.

Actual local results:

- Universal arm64/x86_64 Mac app/ZIP build: exit 0, preserving the macOS 11 target.
- Complete Mac suite with native WebKit GUI: exit 0. Existing **43 studio**, **30
  controller**, **55 discovery**, **69 offline** and **27 shared artwork** checks pass.
- **18 new Mac artwork host checks passed**: shared online/offline identity, unknown
  and stale scope rejection, picker cancellation, normalized image/provenance output,
  path-free state, failed replacement preservation, declined/confirmed removal,
  changing selection during a picker operation and original-image preservation.
- Native WebKit checks cover picker actions, saved-album inline JPEGs and escaped
  provenance. Shared browser fixtures cover capability gating, bounded local-image
  acceptance, external URL refusal, scope dispatch, busy controls and stale-map cleanup.
- Windows page generation: exit 0; all **17** embedded scripts parse. Windows artwork
  controls remain hidden; no Windows native source changes were needed.
- Protected data/icon/identity audit, 1,299-show offline catalog and whitespace checks pass.

Files added: `macOS App/MacStudioArtwork.swift`, `macOS App/tests/test-mac-artwork.swift`.
Extended `DesktopStudio.swift`, `main.swift`, `studio.html`, `studio.js`, build/test scripts,
shared UI fixtures and roadmap/artwork/desktop/architecture/validation documentation.
No existing data was migrated or deleted. Native picker/sheet behavior with real user
files, accessibility and populated-profile/device upgrades still need manual QA.
Windows artwork, Plex cover retrieval, edition-specific overrides and Now Playing
artwork remain pending. All changes remain local and uncommitted; no push or release.


## Queue-scoped Now Playing covers — thirteenth increment

Connected local canonical covers to Mac/iPhone/iPad playback, including shuffle,
selected-track starts and saved albums. Players publish bounded thumbnails in their
UI and MPMediaItemArtwork in native system metadata. A queue identity guards every
asynchronous cover read. Track changes retain the image; new queues, archive/imported
playback and stop clear it. Successful cover replacement/removal updates only the
active matching queue. Missing/invalid artwork does not block audio.

Actual local validation:

- Universal Mac app/ZIP build: exit 0; macOS 11 target retained.
- Complete Mac regression suite with native GUI: exit 0. **43 studio**, **30 controller**,
  **55 discovery**, **69 offline** and **27 shared artwork** checks remain passing.
- **11 new player-artwork checks passed**: queue identity changes, late-result rejection,
  UI data dispatch, native MPMediaItemArtwork presence, track-selection retention,
  invalid/oversize refusal, removing native metadata, unrelated local-file playback,
  stop and late post-stop callbacks.
- Expanded Mac artwork host fixture: **22 checks passed**, including verified playback
  reads and successful mutation/removal notifications for an active player.
- New portable player-artwork UI test passed bounded JPEG acceptance, reset and
  external/local URL, unsupported type and oversize refusal; added to the Mac runner.
- iOS simulator Debug build: BUILD SUCCEEDED. An initial build identified actor
  isolation at the new image attach boundary; the method is now explicitly MainActor.
- tvOS simulator Debug build: BUILD SUCCEEDED, checking its shared AudioPlayer.
  tvOS studio artwork is not exposed by this increment.
- Windows page generated with all **17** scripts parsing. Native Windows artwork
  remains unsupported; the new transport thumbnail stays hidden there.
- Compatibility audit, 1,299-show offline catalog validation and whitespace checks pass.

Main files: Mac `PlayerController.swift`, `DesktopStudio.swift`, `MacStudioArtwork.swift`,
`main.swift`, `prepare-resources.py`, `mac.js`, `mac.css`, player/artwork host fixtures and
test runner; iOS `AudioPlayer.swift`, `PlexView.swift`, `StudioArtworkView.swift`,
`PlayerView.swift`; `tests/player-artwork.test.cjs`; roadmap/platform/artwork/architecture
notes. No new persistent data, schema migration, playback URL, icon, credential or
update identity changes. Physical iPhone/iPad lock-screen/Control Center/external-control
and accessibility checks remain pending. Windows covers, Plex artwork retrieval and
other Now Playing improvements remain roadmap work. No commit, push or release.


## Upcoming queue controls — fourteenth increment

Added session-only Remove upcoming and Clear upcoming controls to Mac/iPhone/iPad
tracklists. Native guards protect the current item and entries before its position.
Each edit/new queue/stop changes a command revision; stale revision requests are
ignored. The current AVPlayerItem is not replaced by these edits, and the queue's
artwork identity stays intact. Original audio, manifests and source arrays are unchanged.

Actual local checks:

- Universal arm64/x86_64 Mac build: exit 0. Complete Mac regression suite with native
  WebKit GUI: exit 0.
- Expanded player artwork/queue fixture: **23 checks passed**. New cases cover current/
  invalid indices, removal order, retaining current selection/artwork, edit revision,
  delayed request rejection, protecting entries before current, clearing only upcoming,
  Next/system queue-count updates, no-op clears, replay restoration and original bytes.
- Portable queue-editor UI test passes upcoming-only controls, escaped labels, captured
  revision, empty state and capability gating; included in the Mac runner.
- Existing **43 studio**, **30 controller**, **55 discovery**, **69 offline**, **27 shared
  artwork** and **22 Mac artwork** checks remain passing, plus media/library/update/
  appearance regression checks.
- iOS and tvOS simulator Debug builds: BUILD SUCCEEDED. tvOS shares the model but
  does not expose queue-edit controls. Windows editor remains hidden by capability.
- Windows resources generated and all **17** scripts parsed.
- Compatibility audit, 1,299-show offline catalog validation and whitespace checks pass.

Changed files: Mac `PlayerController.swift`, `main.swift`, `mac.js`, `mac.css`,
`prepare-resources.py`, player fixture and test runner; iOS `AudioPlayer.swift` and
`PlayerView.swift`; new `tests/queue-editor.test.cjs`, `docs/PLAYBACK_QUEUE.md`; roadmap,
README/platform and architecture notes. Reordering, undo, Windows UI and physical-
device accessibility/remote-control behavior remain pending. No gapless claim is made.
All existing data/icons and unrelated local work retained. No commit, push or release.


## Upcoming reorder and undo — fifteenth increment

Added Earlier/Later controls and single-level Undo last queue edit on Mac/iPhone/iPad.
Both reorder positions must remain after current. Valid edits snapshot the previous
in-memory queue; undo consumes the snapshot and changes the command revision. Invalid
and no-op commands preserve it. Track changes, stop and new queues invalidate undo.
Current playback/position/artwork and source files remain untouched.

Actual local validation:

- Universal Mac app/ZIP build and complete Mac suite with native GUI: exit 0.
- Expanded player artwork/queue fixtures: **35 checks passed**. New cases cover moving
  earlier/later to final positions, current-item/artwork retention, invalid bounds,
  stale undo, exact order restoration, consumed undo/no redo, last-edit-only snapshots,
  undoing removal and clear, invalidation on track change/stop/new queue.
- Portable editor/routing tests pass move/undo controls, numeric positions, captured
  revision, disabled actions, empty/boundary states, escaping and capability gating.
- Existing **43 studio**, **30 controller**, **55 discovery**, **69 offline**, **27 shared
  artwork** and **22 Mac artwork** checks remain passing with existing regression checks.
- iOS and tvOS simulator Debug builds: BUILD SUCCEEDED. tvOS's shared model remains
  compatible, but exposes no editor UI.
- Windows resources generated and all **17** scripts parsed. Its native editor remains
  unsupported and hidden.
- Compatibility audit, 1,299-show offline catalog and whitespace checks pass.

Changed files: Mac `PlayerController.swift`, `main.swift`, `mac.js`, `mac.css`; iOS
`AudioPlayer.swift`, `PlayerView.swift`; player/queue fixtures and queue editor test;
roadmap, queue guide and architecture notes. No persisted schema or icon changes.
Queue insertion/redo, Windows controls and physical-device/accessibility/remote-control
QA remain pending. No commit, push or release; all previous local work retained.


## Desktop visualizer registry and three presets — sixteenth increment

Inventoried the existing four IDs and added a local shared registry supplying desktop
picker metadata, renderer selection and Mac/Windows preference validation. Added Golden
Orbits, Neon Lattice and Verdant Rosette; desktop now has **seven** presets. Native
Apple visualizers retain their original four. No old IDs or saved preference keys change.

Actual local validation:

- Complete Mac regression suite with native WebKit GUI: exit 0, including existing
  **43 studio**, **30 controller**, **55 discovery**, **69 offline**, **27 shared artwork**,
  **22 Mac artwork** and **35 player/queue** checks.
- Registry/geometry fixture passes preserved IDs, seven registered presets, distinct
  bounded paths, time/audio response, finite output for bad inputs and disposal.
- Expanded shipped host fixture passes geometry rendering while paused, Reduce Motion,
  animation resumption and all prior tunnel/context/visibility lifecycle checks.
- A real WebKit Canvas rendered all three new modes to PNGs. These were visually
  inspected and line contrast increased; no generated artwork assets are shipped.
- Windows appearance fixture passes new-preset persistence and unknown-ID refusal;
  original saved appearance/media tests remain passing. Native Windows playback not run.
- Windows resources generate and all **19** embedded scripts parse.
- Compatibility audit, 1,299-show offline catalog and whitespace checks pass.

Final package checks are recorded below after the contrast-adjusted resource build.
No physical GPU/battery/frame-time claims are made. Explicit low-power controls,
23 more desktop presets, native Apple expansion and Windows/hardware QA remain pending.

Files: new `macOS App/visualizers.json`, `visualizer-geometry.js`,
`tests/visualizer-geometry.test.cjs`, `docs/VISUALIZERS.md`; resource generator,
visualizer host, native preset validation, Mac host/package/test fixtures and runner;
Windows bridge/appearance fixtures; roadmap, README and architecture notes. Existing
data, icons, alternate choices, audio, EQ, wallpapers and update identity preserved.
No commit, push or release.


Final sixteenth-increment package: universal app/ZIP rebuilt successfully with the
contrast-adjusted geometry. Packaged registry equals the source manifest; its seven
IDs match the picker. Final theme/visualizer package checks and isolated native GUI
self-test both exited 0. The package test parser was extended to record the visualizer
select before checking that equality. Compatibility and whitespace checks passed again.
The temporary GUI profile was created and cleaned automatically; user profiles were
not used. Mobile builds were not repeated because no native mobile source changed.


## Low-power option and authorized development upload — seventeenth increment

Added remembered desktop visualizer low-power controls (30 fps tunnel, 15 fps other
presets, 800-pixel canvas bound). Existing preset IDs, accessibility and pause/hidden
behavior remain intact. Added Windows CI build-artifact retention and fixed the
compatibility fixture to the original audited baseline so it remains valid after commit.

Actual local checks: universal Mac app/ZIP build and complete native GUI/regression
suite exited 0, including low-power canvas/frame scheduling assertions; Windows
appearance persistence/type validation passed. Existing 43 studio, 30 controller,
55 discovery, 69 offline, 27 artwork, 22 Mac artwork and 35 player/queue checks passed.
iOS/tvOS simulator builds succeeded. Compatibility audit and whitespace/catalog checks
passed. Windows CI/native execution is checked through the development draft PR;
its result must not be inferred from these local tests.

The user explicitly authorized GitHub upload on November 30, 2026, superseding the
earlier local-only restriction. Source is uploaded to a development branch/draft PR;
assets belong to a draft prerelease, with no stable publication or main merge.
See DEVELOPMENT_BUILD.md for installation scope and remaining platform QA.


## iPhone visualizers and 3.0.1 release validation — December 1, 2026

Added the three geometry presets to iPhone/iPad using the same renderer/catalog as
desktop, preserving the original four IDs. Mobile tests pass source/catalog/picker
parity, paused stills, visibility suspension/resumption, malformed-band handling,
renderer disposal, original presets and tunnel context fallback. iOS band input is
now normalized to three finite values. Apple TV retains its separate native renderer.

All version metadata advances to 3.0.1 (Apple build 5), preserving original identifiers,
icons, profile paths and update asset names. Universal Mac build and full native GUI
suite pass, including 43 studio, 30 controller, 55 discovery, 69 offline, 27 shared
artwork, 22 Mac artwork and 35 player/queue checks plus all desktop/mobile visualizer
and existing regression fixtures. iOS/tvOS Release simulator and unsigned arm64 device
builds succeeded. IPA packaging checks device platform/version/original bundle ID,
ZIP integrity and byte equality of the packaged executable. No signing credentials
were used; device installation requires signing and physical-device QA remains pending.

The user explicitly authorized publishing the release. Windows native CI, final
asset digests and source identity are checked before public publication. Remaining
real Plex-server, populated-profile upgrades, physical controls/accessibility and
hardware/gapless measurements are documented in the guides and release notes.


## Restore missing logo catalog and polish explorer — 3.0.2 patch

The 3.0.1 checkout only included Classic/2006 catalog logos. Investigation found an
older local iPlex app copy containing the 22-entry catalog and 20 additional original
PNG files absent from that checkout. All catalog IDs/titles and those exact bytes
were recovered; Classic/2006, OS app icons and all saved keys remain unchanged.
Desktop/header/hero cycling and native Mac/iPhone/iPad/TV menus now include all 22.
The prior claim of preserving the checked-in icons did not cover this missing external
catalog; a frozen hash inventory and cross-platform picker parity tests now guard it.

Explorer polish adds aligned fields, oldest/newest ordering, twelve-result pages,
date/venue/location cards, a concise summary, collapsible matching notes, empty-state
feedback and whole-card discovery picks. Matching/ranking/counts/source IDs are intact.

Actual checks: universal Mac 3.0.2 build and complete GUI/regression suite pass; packaged
theme tests exercise every logo across all themes, menu persistence and 22-step cycling.
Windows adapter fixtures persist every recovered ID. New logo tests validate 22 IDs,
20 exact PNG hashes/dimensions and native picker parity. Explorer fixtures pass sort,
pagination, location/escaping, selection retention and empty states. An isolated native
WebKit snapshot was visually inspected; its nonpersistent test hook does not modify
user appearance settings. iOS/tvOS unsigned device Release builds succeeded; bundle
checks confirm 3.0.2 and all 22 choices with original PNG bytes in both apps.
Compatibility audit still passes all 36 original protected files/identities; catalog
and whitespace checks pass. CI and release asset hashes are verified before publication.


## Apple visualizer and logo controls in 3.0.3

Apple TV adds native Canvas versions of Golden Orbits, Neon Lattice and Verdant
Rosette. Ripple Rings is the original visualizer and the default preset. App storage
remembers the selection. The appearance screen presents all 22 logos in a scrollable
grid. On iPhone and iPad, Low power limits the longest canvas edge to 800 pixels,
targets 30 fps for the GPU tunnel and 15 fps for Canvas, and reduces the rate of audio
level updates from every 80 ms to every 160 ms. Pause and Reduce Motion still apply.

The universal Mac build and the full macOS regression suite passed, including the
native WebKit smoke test. The new mobile visualizer fixture covers frame rates, canvas
size, GPU fallback and changes while paused. iOS and tvOS simulator builds and arm64
Release device builds passed. Package checks verify app IDs, build versions, executable
integrity and the logo catalog. The compatibility and catalog audits passed. The device
packages require signing before installation. Battery use and performance on physical
hardware remain unmeasured.

The Apple TV simulator initially rejected a build containing relative resource links.
The tvOS project now references the shared artwork, wallpapers, catalog, wallpaper
index and credits directly. The compatibility audit checks that these references still
resolve to the original assets. Release package validation checks that the Apple app
bundles and IPA entries contain regular resource files rather than symbolic links.

## Visualizer expansion in 3.0.4

Phase Pendulums, Signal Wavefront and Eclipse Array take the preset count to ten
on desktop and iPhone/iPad and seven on Apple TV. The tvOS picker uses two rows.
The existing preset IDs and preference keys still apply across upgrades.

The geometry fixture checks distinct paths, bounded drawing work, separate audio
and time response, and invalid input handling. The mobile fixture checks picker
and renderer parity, animation lifecycle and Low power behavior. The Windows
appearance fixture checks that each added preset is restored on relaunch. WebKit
rendered all three modes in landscape and portrait. The compatibility audit
and the 22-choice catalog logo check passed. Physical Apple TV remote and hardware
performance testing remain open.
