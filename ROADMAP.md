# iTool 3.0.22 roadmap

The checklist includes released and in-development work. Preserve existing
icons, alternate icon choices, selected icon, identities, credentials and user files.
See [architecture and migration notes](docs/ARCHITECTURE.md) for compatibility rules.

## Implemented in this checkout

- [x] Visible iTool branding and 3.0.0 development version; legacy executable,
  package, assembly and update identities remain intact.
- [x] Desktop/offline discovery homepage: deterministic offline suggestions with
  reasons based on saved shows, shared songs, years and on-drive sound ratings.
- [x] Desktop/offline song explorer: exact normalized song matching, documented
  performance counts/date range and paginated links to recording details.
- [x] Desktop Live Albums from TDP or the configured Live Plex library, in
  release order, with highest-rated or randomized recordings, a rating floor,
  and exact track verification before playback.
- [x] Shared Apple studio metadata/service foundation with bounded Plex pagination,
  exact TOOL artist/album artist filtering and canonical album display titles.
- [x] iPhone/iPad Studio Albums browser with independently selected server/library,
  grouped editions, remembered preferred editions, manual matching and native playback.
- [x] Keep original Plex album IDs, titles and metadata; keep Opiate² separate.

- [x] Independent saved search/drop-down color choices, with native clear Liquid
  Glass on supported Apple systems, accessibility fallbacks and clickable logo cycling.
- [x] Dedicated desktop Discover and Settings tabs, with previews for 22 app icons,
  independent header and hero logo choices, wallpapers, and archive table colors.
- [x] Vertically centered native Mac search text and correct field layering while
  scrolling behind Now Playing, the tracklist, and sticky headers.
- [x] Independent minimum rating box color on desktop and space beside the
  search icon for the placeholder and typed text.
- [x] OLED Black theme and field colors, plus a saved Show hero preference.
- [x] Dedicated Studio Albums tab for Mac and Windows with edition search, separate
  Plex library choices, and optional reporting of releases absent from a completed scan.

## Next validated increments

- [ ] Verify studio browsing/playback against real Plex servers and upgrade profiles.
- [x] Expose album library UI on Mac and implement corresponding Windows service/UI,
  including Salival. Windows native execution remains unverified on this Mac.
- [x] Native iPhone/iPad and tvOS Discover screens with explainable offline picks,
  searchable song titles and paginated documented performances; physical-device QA remains.
- [x] Mac and iPhone/iPad studio offline downloads with separate server/library/album
  identities, atomic saves, integrity checks, cancellation and local playback/removal.
- [ ] Extend studio downloads to Windows/tvOS; validate real Plex transfers and device
  upgrades. Background transfers and resume remain pending.
- [x] Mac/iPhone/iPad studio storage usage and a remembered budget for new saves,
  with quota checks, concurrent-save protection and no automatic deletion.
- [x] Desktop track browser with original track IDs/names, disc numbers, durations,
  available audio quality, and Play from here with stale-selection checks.
- [x] Cross-compile Windows application and media fixtures locally against .NET
  Framework 4.8 reference assemblies; native runtime checks remain pending.
- [x] Mobile edition track lists with original disc/track positions, available audio
  quality, verified Play from here and optional releases absent from a completed scan.
- [x] Original-order studio playback on Mac, Windows and iPhone/iPad, plus
  playback of saved studio albums on Mac and iPhone/iPad.
- [x] Mac and iPhone/iPad local canonical cover choices, shared across editions and saved
  albums within the same studio server/library, with provenance and explicit removal.
- [x] Display bounded Plex album artwork on Studio Albums cards on Mac and Windows.
- [ ] Add local cover imports on Windows, edition-specific choices, and broader artwork management.
- [x] Explicit song spelling aliases shared by desktop/native discovery, alias search,
  original-spelling disclosure and per-show count/recommendation deduplication.
- [ ] Manually reviewed studio/live associations and user-managed song aliases.
- [x] Opt-in local listening history with recent tracks and clear controls on Mac and Windows.
- [ ] Use listening history in explainable recommendations and extend history to iPhone, iPad and Apple TV.

## Playback and presentation

- [ ] Gapless playback: measure native engine transitions using continuous waveform
  fixtures; handle decoder priming, sample-rate changes, EQ, seeking and offline files.
  Do not advertise gapless until transition measurements pass on each platform.
- [x] Local studio covers in Mac/iPhone/iPad players and native Now Playing metadata,
  with queue-scoped updates, live replacement/removal and stale-image rejection.
- [x] Mac/iPhone/iPad session-only removal, clearing and reordering of upcoming
  tracks, with single-level undo, current-track protection and stale-command rejection.
- [ ] Improved Now Playing: queue additions, source/edition details, chapter/track
  navigation, lyrics provenance, accessibility, keyboard/remote controls and artwork.
- [x] Inventory existing four visualizer IDs and add a shared desktop registry;
  Golden Orbits, Neon Lattice and Verdant Rosette bring desktop to seven presets.
- [x] Remembered desktop low-power mode: reduced frame rate and 800-pixel canvas
  bound, preserving preset and accessibility choices.
- [x] Extend the seven-preset catalog and shared geometry renderer to iPhone/iPad,
  preserving all original choices and mobile lifecycle/accessibility behavior.
- [x] Extend Apple TV to four presets with a remembered selection and native
  geometry rendering. Arrange all 22 catalog logos in a scrollable Apple TV grid.
- [x] Remember an optional iPhone/iPad Low power setting with smaller canvases,
  lower frame rates, and fewer audio-level updates.
- [x] Add Phase Pendulums, Signal Wavefront and Eclipse Array. Desktop and iPhone/iPad
  offer ten presets and Apple TV offers seven.
- [ ] Grow to 30 presets and complete GPU, frame-time and memory tests on hardware.
  Preserve reduced-motion behavior.
- [ ] Grow to 20 themes and more customization using stable theme IDs; preserve all
  existing themes, wallpapers, icons and selections. Test contrast and every layout.

## Archive and personal library

- [x] Desktop concert poster wall with folder import, date matching, manual review and per-show playback preferences.

- [x] Desktop recording coverage reconciles the local Library against catalog show
  and source IDs and reports incomplete, inaccessible, and unmatched copies.
- [x] Desktop Plex recording coverage checks the selected live music library
  by archive date and version. Partial scans preserve matches and withhold gaps.
- [ ] Extend recording coverage to the native Apple clients.
- [ ] Artwork manager: provenance, per-item overrides, bounded cache, original-file
  preservation, missing-art review and explicit reset controls.
- [x] Desktop listening statistics: local events, deduplication, partial-play thresholds,
  separate studio/live totals, export and deletion; no automatic telemetry.
- [ ] Smart playlists: versioned declarative rules over songs, dates, source ratings,
  studio/live, downloaded state and listening history; explain every included item.

## Platform expansion

- [ ] Android: shared catalog/domain fixtures, secure account storage, background
  playback/downloads, media session controls, codec and upgrade tests; reuse icons.
- [ ] Linux/Steam Deck: controller/keyboard layouts, portable storage migration,
  audio backend/codec tests, suspend/resume and verified update packaging.
- [ ] Apple Watch companion: phone queue controls, Now Playing, sync and explicit
  offline storage budget; validate independent playback before promising it.
- [ ] Immersive visionOS: native spatial Now Playing, comfort/reduced-motion modes,
  bounded GPU visualizers, spatial input and shared playback state.

Physical devices still need installation and accessibility QA. GitHub releases
include Mac and Windows builds and unsigned iOS and tvOS packages. The Apple mobile
packages require signing before installation.
