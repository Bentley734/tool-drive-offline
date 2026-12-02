# Architecture, audit and migration notes

## Baseline audit

Started from public repository main at `cd9a0409f00925f555e6dfc5cb6d659451582dd9` in an empty local workspace; no pre-existing
local modifications. There is no AGENTS.md in the checkout. The app is several native
implementations, not a single cross-platform framework:

- `app.template.html` and `catalog.json` produce standalone `index.html`.
  `build_catalog.py` also rebuilds the public metadata snapshot when explicitly asked.
- Mac: AppKit/WebKit, `main.swift` bridge, AVFoundation player, Swift Plex service,
  library/download controllers and shell build/test scripts. Resource preparation
  transforms the single-file catalog and adds native controls/themes.
- Windows: .NET Framework/WinForms/WebView2, native media/Plex/update services,
  PowerShell builds/checks. CI currently runs Windows build/test/catalog verification.
- iPhone/iPad: SwiftUI, AVFoundation, native catalog models and Plex UI. `Shared/`
  symlinks reuse Swift Mac files. tvOS reuses selected mobile/shared source files.
- Existing tests cover catalog protection, update verification/rollback, media,
  Plex parsing, library, themes, equalizer and audio analysis. Mac tests require a
  built ZIP. No Windows runtime is present on this Mac; CI must run those tests.

## Rebrand without data migration

Visible titles/display names change to iTool and version strings to 3.0.0. Keep these
legacy technical identities deliberately:

- All bundle identifiers, signing configuration, executable/target/project names,
  Mac `.app` folder and Windows assembly title/product.
- GitHub repository/release endpoints and existing update asset names/digest checks.
- Application Support/LocalAppData paths, keychain service/accounts, browser bookmark
  key `tool-offline-saved-v1`, user defaults and local download manifests.
- Every icon asset, icon key/identifier, selection controller and alternate choice.

There is no rename/copy/delete migration of existing files or preferences. Mac display
name is iTool while the built folder remains `Tool Drive Offline.app`; this avoids
breaking installer/updater assumptions. Windows assembly title stays legacy because
update identity verification depends on it. A future release must test 2.x → 3.x
upgrade/rollback on actual populated profiles and signed devices.

## Studio boundary

PlexService gets an optional library-preference namespace. Existing callers keep
`PlexMusicLibrary.<server>` unchanged. Mobile Studio uses its own service instance,
`iTool.studio.library.<server>` and `iTool.studio.preferredServer`. Both use the current
account credential store; separate Plex accounts are not implemented. Studio omits
account disconnect to avoid silently invalidating the live service's credentials.
Sign-in/refresh remain explicit and authenticated URLs stay inside native playback.

Album metadata is an overlay: `StudioEdition` retains the ratingKey, original title,
artist/album artist and complete original album metadata. TOOL matching is exact and
case-insensitive, not substring matching. Canonical titles use a finite discography
and aliases with delimited edition suffixes. Unknown/ambiguous titles need manual
matching. Opiate², Opiate2 and Opiate^2 map separately from Opiate.

Preferred edition and manual-match keys encode server, library and item identities,
so equal Plex ratingKeys from different libraries/servers cannot collide. Missing
preferred editions fall back deterministically without deleting the preference.
Manual matching never edits Plex. Studio queue order follows disc/track metadata;
queue positions are sequential for compatibility with the existing player validator.
Original Plex track metadata remains authoritative on the server. Multi-part,
unsupported, malformed or duplicate track rows fail rather than silently skip songs.

Album enumeration uses 200-row pages, 8 MiB per-response bounds and a 20,000-album
scan bound. A failed refresh does not replace the last successful album list. Playback
revalidates album membership, section and authenticated media paths. No real Plex
credentials/server were available for integration testing. Native Apple parser tests
are fixtures, not proof of real-server playback or gapless output.

Studio offline downloads now use a separate versioned store described below. Legacy
live show/source manifests and their readers remain unchanged.

## Discovery and song exploration

The inline `IToolDiscovery` engine is shared by standalone and generated desktop
pages. Recommendations use only local catalog metadata and existing saved show IDs:
best on-drive sound rating + two points per shared song (up to five) + one for a
saved year. They exclude saved shows and shows without an on-drive source. Ties use
date then ID; each result exposes its contributing reasons. Sound quality is never
called performance quality. “On the drive” does not imply a local download.

Song matching folds case, accents and Æ, then requires exact titles. Setlist and
known-song rows are deduplicated per show. Counts/date ranges describe the bundled
or updated catalog, not complete historical performance data. The explorer lists
20 performances initially with an explicit Show more control. It opens existing
recording details and preserves filters/bookmarks. No remote recommender or telemetry.

Native resource generation must keep discovery functions outside initializeCatalog;
that function is rerun on catalog updates. Discovery output is cached by catalog
array reference and saved-ID signature to avoid rebuilding during each search keypress.
Untrusted metadata is escaped before insertion into markup.

## Validation and remaining work

See `VALIDATION.md` for actual results and commands. Portable discovery checks are added to Windows CI; Swift studio fixtures run in
the Mac test script. An Apple CI runner is still needed for automated native checks.
Device upgrade tests need populated 2.x profiles, alternate icon selections, real Plex
accounts, real downloads and both Intel/Apple silicon hardware. Platform ports,
30 visualizers, 20 themes, gapless, artwork, statistics and smart playlists are roadmap
work, not implemented features in this increment.

## Desktop album implementation (second increment)

`DesktopStudio.swift` owns a separate Mac PlexService instance, request generation,
server/library choices and edition preferences. `main.swift` routes `studio*` Plex
messages to it and uses the existing native player for returned tracks. Account
sign-in remains in Live Plex; server refresh creates a fresh native session to read
current credentials. Disconnect cancels/clears the album session without deleting
album preferences.

`WindowsMediaStudio.cs` extends the existing partial media service with an independent
server map, library selection, cancellation job and album metadata cache. Its new
`studio.*` preferences preserve existing keys; Live dispatch/credential protection
remain unchanged. Studio requests use existing secure server validation, bounded HTTP
reads and native media handles. Playback joins the existing queue/revision contract;
no Plex token or authenticated media URL is serialized into the page.

`studio.html` and `studio.js` are bundled into both generated desktop pages. They
provide the same grouped album browser, Salival inclusion, edition selection and
manual matching. Neither standalone HTML nor native mobile views are replaced.
The Windows build already includes `WindowsMedia*.cs` fixtures and all app source
files, so the new service joins the existing build/test workflow automatically.
See [desktop album guide](DESKTOP_ALBUMS.md) for controls and limitations.

## Edition track details and selected-track playback

`StudioAlbumDetails` wraps the existing `PlexSearchResult` rather than changing the
Live playback model. `StudioTrackMetadata` retains original Plex track dictionaries,
IDs, disc/track positions and available quality fields. Its explicit summary contains
only safe display fields. The older `studioTracks`/`studioPlayback` entry points still
return the existing playback result, preserving native mobile callers.

Desktop `studioTracks` requests inspect metadata without preparing audio or replacing
a queue. `studioPlay` may carry an original `trackId` and zero-based queue index. Both
native hosts refetch/validate the edition and confirm that identity at the requested
position before starting the full queue there. This prevents a library rescan from
playing an unintended track. Unknown durations stay unknown; all detail rows are
cleared on library/server/account identity changes. Failed scans keep the previous
successful album catalog. Expanded edition groups stay open during state updates.

The Mac controller now depends on the narrow `DesktopStudioService` protocol. Isolated
fixtures test preference persistence, scoping across equal IDs in different servers/
libraries, stale completions, errors, browsing without playback, selection identity
and native-only credentials. Production still uses the original PlexService.

The Windows service retains the equivalent track records natively and uses existing
opaque playback handles. `Windows App/tests/compile-check.py` provides optional
compile-only checks on non-Windows hosts using caller-supplied SDK/reference paths.
It does not download packages, execute Windows code, embed app resources, install an
app or read user profiles. Windows CI continues to use the normal native scripts.

## Field appearance and logo interactions

New field style IDs are `theme`, `slate`, `ocean`, `forest`, `violet`, `amber`, `rose`
and Apple-only `clear-glass`. Missing/unrecognized choices fall back to `theme`.
Mac and native Apple views use `iTool.fields.search` / `iTool.fields.selection`;
Windows adds `searchStyle` / `selectionStyle` to its existing appearance dictionary,
preserving other entries. Neither changes `catalogTheme`, `catalogLogo`, icon IDs,
wallpaper preferences, profile locations or update identities.

`field-appearance.js/css` supplies validated styles for fields and the desktop archive
table. The Settings tab displays preview tiles that use the existing preference
handlers. The table saves its own `iTool.fields.table` value on Mac and `tableStyle`
in the Windows appearance dictionary. Explicit palette surfaces use a white foreground
with measured contrast of at least 7:1. Newly added fields inherit these styles.

On macOS 26+, `ClearGlassFields.swift` overlays real clear NSGlassEffectView-backed
NSSearchField/NSPopUpButton controls at visible web field rectangles. It preserves
option value identities (including duplicate labels), native accessibility labels,
search/change events and the original DOM selection handlers. Reused fields preserve
editing state. Typing and search actions are deduplicated; clearing sends an empty
query. Hidden DOM counterparts are removed from accessibility/tab order and restored
when native presentation ends. Bounded UTF-8 layout messages, clipped/modal control
filtering and transparent hit testing keep overlays confined to active field regions.
Fields that scroll behind fixed controls fall back to their web rendering until
their entire rectangle is available again.
Fields beyond layout/option bounds keep their web presentation and choices. Native
controls are disabled under Reduce Transparency/increased contrast; older systems
use web material rather than misrepresenting a CSS effect as Apple's native glass.

Native iOS/tvOS field modifiers use SwiftUI clear interactive glass on OS 26+, a
material fallback earlier, and solid color when required by accessibility. AppStorage
updates the two field settings independently. Native field choices do not require the
old theme-level glass toggle to be enabled.

Desktop logo cycling delegates to the existing logo picker/change persistence path;
it reads the current option order and wraps around. Event delegation covers rebuilt
hero artwork and keyboard interaction. Native Apple logo buttons use MobileLogo's
case order and ArchiveStore.selectLogo. Existing art and app-icon code remain unchanged.

Mac self-test now bypasses Plex account requests so catalog/appearance checks do not
read a user's saved token. It restores temporary UI choices, and account/media fixture
tests remain separate. Native clear controls, real overlay creation, typing/clearing,
selection identity, color independence and logo cycling are checked by the UI test.

## Native discovery and song exploration

`Shared/Discovery.swift` is a Foundation-only in-memory index used by iOS/iPadOS and
tvOS. It deduplicates songs per show and indexes exact normalized titles, sorted
chronological performance lists and deterministic recommendation reasons/scores.
Its inputs contain only catalog identities, dates, titles, venues and source ratings.
There are no account, playback, storage or network dependencies.

`iOS App/App/DiscoveryView.swift` is shared with the TV target. A view model converts
existing Concert/setlist metadata to the index and retains the original Concerts for
normal recording navigation. Published catalog updates rebuild the index; saved-show
changes refresh recommendations when the home list is visible or upon return. This
keeps a saved pick's active navigation destination from disappearing mid-detail.
Song/performance rows are batched and inherit the existing field/theme choices.

Discover is pushed within the existing catalog navigation stacks, not presented as
a competing playback modal. Existing player presentations remain owned by their
original catalog root. Detail destinations are injected, using ShowDetailView on iOS
and TVShowView on tvOS. No saved-show storage, download manifests or identity paths
are changed. New Xcode entries reference the same core and view sources in both targets through
local Shared/ symlinks, following the existing standalone-project export convention
(dereference shared symlinks when assembling those source bundles).

`tests/discovery-fixtures.json` is used by both native Swift and desktop JavaScript
checks. The Mac test runner compiles the pure core, verifies ranking/counting fixtures,
and compares recommendation IDs/scores plus chronological song results across the
real 1,299-show catalog. Windows CI also checks the portable fixtures. Platform-specific
UI source compiles in the iOS/tvOS targets; Debug-only preview navigation supports
isolated simulator rendering without an account or changes to release launch behavior.


## Studio offline store — Mac and iPhone/iPad

`Shared/StudioOffline.swift` owns version-1 studio manifests and native transfers;
`macOS App/StudioOfflineLibrary.swift` supplies the shared observable adapter. iOS
includes both through source symlinks. Windows and tvOS do not expose save controls.

Mac adds `StudioAlbums` inside its existing application-support directory; iOS adds
`StudioAlbums` inside its application-support container. No existing profile or live
library is moved. Each album directory is SHA-256 of the JSON-encoded original
server/library/album identity tuple. `album.json` stores that identity, original titles,
artist metadata, original track IDs/disc positions, canonical display-title snapshot,
ISO-8601 save date, generated relative filenames, sizes and SHA-256 digests. Tokens,
server URLs and remote part paths are never serialized. Local numbered files retain
the downloaded bytes; audio is not transcoded.

A new save stages in a unique sibling directory and publishes atomically after all
tracks pass size, digest and native playable-audio checks. Existing copies are never
overwritten. Cancellation/failure removes only its own staging folder. A save is
limited to 250 tracks, 2 GiB per track and 20 GiB per album. No stale-stage cleanup,
resume or background-transfer guarantee is implemented. Cache directories are excluded
from backup. Unknown manifest versions and unsafe folders are preserved and reported.

Transfers use ephemeral native URLSession downloads, authenticated HTTPS Plex-direct
part endpoints, a token header and no persistent cookies/cache/credentials. Redirects
are refused. Playback checks the complete album again off the UI thread, including
regular-file/path restrictions, sizes, hashes and supported audio. Missing copies
remain listed as unavailable. Removal needs a matching safe version-1 manifest and
explicit UI confirmation; it stops playback only when the queue uses that directory.
Closing the album browser cancels pending playback verification, while saves continue
until completion, cancellation or app exit. Nothing deletes Plex media or live downloads.


## Mobile studio track browser

MobilePlex holds per-edition details in memory for the active studio selection; no
media URLs or tokens are persisted by the browser. Details use the same bounded
studio service/parser as desktop. Read-only inspection never calls playback. Selected
track playback refetches metadata, uses `StudioAlbumDetails.validatedStartIndex` to
check both the queue position and original track ID, then delegates to the existing
native queue. Cancellation and selection changes reject pending asynchronous results.
Details/scan state reset on server/library changes and disconnect.

The optional absent-release view uses canonical matches from the last successful
complete album scan only. Failed scans retain that snapshot; no failed request is
interpreted as absence. This is a discography aid, not archive missing-recording
reconciliation. Its only new persisted value is the independent boolean preference
`iTool.studio.showMissingReleases`. Original metadata, edition choices and live storage
remain untouched. Artwork and album shuffle remain separate roadmap items.


## Legacy Studio shuffle requests

Studio Albums and saved album controls play in album order. The desktop hosts
still accept legacy per-play studio requests with `shuffle: true`. They validate the complete
edition or verify the complete saved album first. Apple creates a shuffled copy of
native LiveTrack values and renumbers queue positions while keeping each URL/title/
duration together. Plex result summaries follow that queue; original StudioTrackMetadata
and manifest track order are unchanged. Windows copies track records with Fisher–Yates
before handing opaque handles to the existing queue. Track inspection remains in
original disc order. A shuffle request combined with trackIndex is rejected.

Randomness uses the system generator on Apple and per-request Random on Windows;
this is playback ordering, not a security primitive. A valid shuffle may equal the
original ordering. No persistent library/preferences schema or credentials change.


## Explicit song spelling aliases

DiscoveryIndex (Swift) and IToolDiscovery (inline JavaScript) now use the same eight
explicit alias groups above their existing case/accent normalization. Only canonical
identity keys change; incoming show/song metadata remains read-only. The native index
keeps all observed raw spellings by key, deduplicates each song per show and exposes
spellings for provenance. Desktop derives equivalent spellings from raw songs/setlists.
Recommendation overlap uses these identities and cannot count two aliases as two songs.

The tables intentionally avoid punctuation stripping, fuzzy distances, substring
performance matching and edition/live suffix removal. Cross-runtime tests compare the
entire alias table, real-catalog performance identities/order, original spellings and
recommendation scores. New aliases need fixture review in both runtimes. No persisted
user files, saved keys, credentials or download manifests change. The standalone HTML
was regenerated with its existing catalog statement, without metadata refresh/network.


## Studio storage accounting and budgets

`StudioOfflineStore.storedBytes()` measures logical regular-file sizes recursively,
including manifests, hidden staging and unknown data in the studio root. It never
follows symlinks, limits traversal to 100,000 entries, checks overflow and fails on
unreadable/unsupported content. Scan carries optional measured bytes while retaining
readable album entries if accounting fails. Existing version-1 manifests are unchanged.

The store shares a recursive lock per resolved root across instances in the process.
A limited save snapshots usage before staging, checks known sizes, bounds each native
transfer to remaining allowance, checks actual sizes and requires the manifest to fit
before atomic publication. Failure removes only that operation's staging folder.
There is no eviction, auto-cleanup or modification of existing data. This is a logical
application budget, not a cross-process/filesystem quota; external concurrent writes
and physical free-space limits remain outside that guarantee.

The adapter stores one new independent UserDefaults value,
`iTool.studio.storageBudgetGiB`, validates it against fixed choices (0 means no limit),
and freezes it during an operation. Invalid saved values fall back to no limit.
Desktop uses `studioBudget` with `budgetGiB`, publishes only usage/budget numbers and
hides these controls when the native offline capability is unavailable. SwiftUI uses
the same adapter on iPhone/iPad. No credential, live library or update schema changes.


## Local canonical artwork (iPhone/iPad)

`Shared/StudioArtwork.swift` supplies a Foundation/ImageIO store. iOS references it
through a shared-source symlink; `StudioArtworkView.swift` supplies the serial worker,
observable cache, Files importer and confirmation UI. ArchiveRoot injects one library
so connected and offline views see the same mutations. Image work runs off the UI
thread. Import captures the server/library/title key when presenting the picker, so
selection changes cannot apply an image to a different library. Security-scoped file
access lasts only for the read. Canceling the picker does not change the cover.

The new application-support `StudioArtwork/<sha256(JSON tuple)>.json` namespace uses
the original Plex server/library IDs and canonical release title, never live show IDs
or renamed album IDs. A version-1 record contains the key, normalized JPEG bytes,
SHA-256, sanitized basename and ISO-8601 import date. Reads validate identity, version,
digest, image format/dimensions and regular-file bounds. Unknown records and links,
including dangling links, cannot authorize overwrite or removal. Writes replace one
validated record atomically, with no directory migration or eviction.

ImageIO accepts a single still frame, bounds compressed input/dimensions, applies
orientation and emits metadata-free pixels as a bounded 512-pixel JPEG. Limits:
20 MiB input, 100 MP, 256 KiB image, 512 KiB record, 64 MiB store and 1,024 entries.
Unknown files count toward storage and stay intact. This independent user-choice store
is outside the audio cache/budget and remains eligible for normal app-data backup.
No network fetch, credentials, icons, legacy schema or update identity is changed.
Plex cover retrieval, desktop UI, per-edition overrides and Now Playing are deferred.


## Mac local canonical artwork host

`MacStudioArtwork.swift` hosts the existing shared version-1 artwork store under the
Mac's unchanged profile plus `StudioArtwork`. DesktopStudio derives authorized targets
from the current canonical edition groups and saved-album manifest identities; no
page-supplied path/server/library is accepted for a write. Bridge actions use opaque
SHA-256 scope IDs that must belong to the current native target set.

Main.swift owns NSOpenPanel and NSAlert sheets. File reads/normalization/store changes
run on a serial worker. Picker context captures its original scope even if a subsequent
refresh changes the selection. Generation checks discard stale load results; rendered
online reference slots also include server/library so a previous selection's state
cannot populate a new library's album. Connected/offline references share the same
canonical store key. Every native removal revalidates the record after confirmation.

The separate `macStudioArtworkState` callback carries reference mappings, validated
JPEG data URLs, sanitized filename provenance and busy/status state. Existing album
state has an artwork capability flag; Windows does not expose the controls. No local
paths or remote image URLs are sent. Rendering restricts image data URLs and escapes
provenance. Artwork callbacks avoid retransmitting image data on each download-progress
update; existing cached state repopulates changed DOM slots. This adds no legacy schema,
icon, credential, live-library or update changes. Plex covers and Windows remain pending.


## Queue-scoped Now Playing artwork

Mac PlayerController resets an artwork UUID on every new queue path (archive,
prepared Plex/local tracks and imported files) and stop. iOS AudioPlayer uses its
existing request UUID across the same lifecycle. Asynchronous store reads apply data
only if their captured queue identity is current. Track changes keep the identity.
Both players create MPMediaItemArtwork from bounded validated local image bytes,
include it in system metadata and clear it when the queue changes. No remote image
requests, source metadata changes or new persistent fields are introduced.

DesktopStudio records the canonical scope alongside a successful studio playback
request. Main attaches a verified cover after installing the queue; saved playback
uses the manifest's original identity/canonical snapshot. Mac cover mutation callbacks
update the active scope with the captured queue UUID. A separate macPlayerArtwork
callback sends image bytes only on changes rather than every elapsed-time update.
The transport preserves its grid by placing the thumbnail inside the existing identity
column; browser rendering accepts bounded JPEG data URLs only.

On iPhone/iPad the artwork library attaches asynchronously after native queue creation
and weakly tracks the active player/key/UUID for successful replacement/removal updates.
The player model publishes optional artworkData for its theme-preserving thumbnail.
System metadata and UI caches change together. Foundation/ImageIO validation remains
in the existing store; a failed or absent cover does not block audio. tvOS still has
no studio cover UI, but its shared AudioPlayer retains compatibility with nil artwork.


## Session-only upcoming queue edits

Mac PlayerController and iOS AudioPlayer expose removeUpcoming and clearUpcoming
with an explicit queue revision UUID. A new queue/stop changes the revision; each
successful edit changes it again. Commands must match the current revision and target
an index strictly after the current item. Clear retains history plus current. There
is no persistence, audio-file operation or AVPlayerItem replacement in these edits.
Native state/remote commands and system queue counts update immediately.

The queue edit revision is distinct from artwork's queue identity: editing upcoming
entries retains the active cover and accepts that queue's pending image load. Mobile
keeps audio and displayed track arrays aligned and reindexes presentation IDs after
removal, preserving original LiveTrack values. Desktop track events retain original
metadata while UI positions reflect the in-memory queue. Replay resolves/loads the
original source again and cannot be affected by an old revision.

Mac publishes queueEditingSupported and queueRevision; rendered edit buttons capture
that revision. Native bridge handlers parse the UUID and index before calling the
player. Windows hides the editor because its host does not publish that capability.
SwiftUI closures capture the displayed revision rather than reading a later revision
at tap time. tvOS's shared player compiles the methods but exposes no editing UI.
Reordering and undo are described below.


## Upcoming reorder and single-level undo

Both players now support moveUpcoming(source,to:destination,revision:) with a final
in-array destination index. Both positions must exist strictly after current. A valid
remove/clear/move snapshots the previous in-memory queue and current index, then
changes the command revision. Undo requires the displayed current revision and the
same current index, restores that snapshot and consumes it. No-op or rejected commands
do not destroy an earlier snapshot. Only one snapshot is retained (at most 500 track
records on Mac); no audio bytes are duplicated or persisted.

Mac invalidates undo when loadCurrentTrack observes a changed current index, and on
new queues/stop through the existing presentation reset. iOS invalidates on selecting
a different current index and on queue reset. Retrying the same current item retains
undo. The snapshots contain native track values only and never leave native code.
Mobile snapshots also preserve/reconstruct display rows so queue IDs stay aligned.

The editor captures command revisions for move and undo just as for removal. Mac
publishes canUndoQueueEdit and includes it in the DOM-render signature; SwiftUI uses
a published flag. Boundary buttons are disabled; native validation remains authoritative.
System queue metadata and availability update without replacing the current AVPlayerItem,
changing artwork identity, seeking or restarting audio. Redo and queue insertion are
still pending. Windows/tvOS expose no queue-edit UI.


## Desktop visualizer registry and geometry

`macOS App/visualizers.json` inventories the original four stable IDs and adds three
Canvas geometry IDs. Resource preparation validates unique IDs, the preserved first
four and supported renderer kinds, generates picker options/embedded registry and
copies the JSON into the Mac bundle. Native allowed-ID checks read that bundled file,
falling back to the original four if unavailable. Windows preference validation uses
the embedded registry with the same legacy fallback. No old choice or key is renamed.

The host selects geometry/flame/tunnel renderers from metadata, disposing the old
renderer when the kind changes. `visualizer-geometry.js` draws bounded, distinct
orbits/lattice/rosette paths with finite input clamping and no allocations of pixel
fields or downloaded assets. It uses the existing host's pause, Reduce Motion,
visibility/analysis, frame scheduling and canvas sizing. Geometry is capped at 24
paths of 129 points per draw. Tests check finite coordinates, distinct modes, time/
audio response, disposal and host lifecycle. Hardware power/frame-time validation
and growth to 30 presets remain separate work.


## Visualizer power option and upload baseline

The desktop host reads a boolean visualizerLowPower, stores it independently through
the native bridge and caps frame scheduling/canvas allocation while leaving preset
IDs unchanged. Mac uses iTool.visualizerLowPower; Windows adds visualizerLowPower to
its existing appearance preferences. Invalid Windows values cannot overwrite the
boolean. Accessibility/visibility lifecycle paths remain shared with normal mode.

Compatibility fixtures now pin the original audited cd9a0409f00925f555e6dfc5cb6d659451582dd9
commit instead of moving HEAD, so committing the upgrade cannot silently redefine
or break its baseline. The protected inventory also comes from that baseline.


## iPhone visualizer catalog in 3.0.1

The iPhone/iPad Visualizer resource folder includes the exact desktop geometry source
and a local JS catalog generated from the desktop manifest. Mobile host dispatch now
selects geometry versus flame/tunnel renderers and disposes prior kinds normally.
The Swift picker retains its original four IDs/order and appends the three geometry
IDs. Tests compare picker/catalog IDs and source-byte equality to prevent drift.
The bridge stays Objective-C/WebKit without new framework or deployment requirements.
Band payloads are normalized to exactly three finite values. Mobile canvas/fps limits,
scene/Reduce Motion handling and tunnel fallback remain in the existing lifecycle.
Version 3.0.1 advances all marketing/file versions without altering identities or paths.


## Restored 22-choice catalog and explorer polish

The authoritative recovered catalog is `iOS App/Resources/ThemeArt/catalog-logos.json`,
with the original extra PNGs in ThemeArt/Logos (also used by tvOS's existing shared
resource folder). Desktop preparation embeds the exact images as SVG image symbols,
generates every picker option and bundles the catalog for native Mac menu/validation.
Legacy Classic/2006 symbols remain unchanged. Windows validates against the embedded
catalog; native MobileLogo cases and labels are tested against it. Original new-art
hashes are frozen in tests/logo-artwork-sha256.json. No raster image was regenerated,
no old asset/ID was removed, and no app-icon preference or library data is touched.

Explorer changes are presentation-only: bounded twelve-result pages, optional reversed
view order over copied results, semantic card markup, scoped responsive CSS and separate
matching provenance. Counts/IDs and engine ranking stay unchanged. Tests cover ordering,
paging, escaping, empty state and raw metadata preservation. A self-test-only snapshot
hook uses an isolated profile and a disabled logo persistence bridge for visual review.
