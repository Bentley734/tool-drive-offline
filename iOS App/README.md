# iTool for iPhone and iPad

Version 3.0.24.

Open **Tool Drive Offline.xcodeproj** in Xcode 26 or later on a Mac. Choose the **Tool Drive Offline** scheme, select an iPhone or iPad simulator running iOS 17 or later, and press **Run**. All sources, concert photography, icon layers, visualizers and the offline catalog are included in the standalone project download.

To try the prebuilt app in Simulator, unzip **Tool.Drive.Offline.iOS.Simulator.zip** and drag **Tool Drive Offline.app** onto an open iPhone or iPad simulator running iOS 17 or later.

To run on your own iPhone or iPad, connect the device to your Mac and select it in Xcode. In the app target’s **Signing & Capabilities** settings, choose your development team. Use a unique bundle identifier if your team needs one. Press **Run** and follow any pairing or Developer Mode prompts on the device. The separate **Unsigned.ipa** download requires signing before installation.

## Browse the archive

Search 1,299 documented shows by venue, city, date, song or recording details. The initial **On the drive** filter includes 759 shows with 1,342 available recording sources in the bundled November 21, 2026 catalog. Open **Filters** to include the full archive. A rating measures the sound quality of a recording on a ten-point scale.

Open an on-drive recording’s **Source → Rate & review** to choose a score from 1 to 10 and write a review. **Publish** saves it under your Tool Drive account. Reopen the same recording to edit your review. The first time you use the editor, sign in inside iTool.

On iPhone, tap a result to open its recordings and setlist. On iPad, the catalog and selected show share the screen when space permits. Tap the bookmark to keep a show in **Saved**. Open the palette in the catalog toolbar for **Appearance**.

## Appearance

Liquid Glass is the default on first launch. An existing theme choice takes precedence. Choose **Front Row**, **Night Shift**, **Graphite**, **Laser Grid**, **Liquid Glass**, or **OLED Black**. The selection carries through the catalog, recording details, Library and player. **Logo** switches between the Classic and 2006 wordmarks. Front Row offers **Blue Silhouette** and **Governors Ball**. Liquid Glass offers nine concert wallpapers and **Shuffle**, which picks a different photo the next time you launch into that theme.

Choose **OLED Black** for search fields or drop-down boxes independently of your theme. Turn off **Show hero** for a compact catalog that keeps the show count and **Pick a show**. iTool remembers your choices.

**Liquid Glass controls** adds glass to controls in the four standard themes. Choosing the Liquid Glass theme enables the controls. Turning them off from that theme returns to your last standard theme. The app uses system glass on iOS and iPadOS 26 or later and translucent materials on earlier versions. Reduce Transparency gives the controls solid backgrounds.

## Listen on the go

- Open an available recording and tap **Stream**. Open the player for the track queue, playback position, EQ and visualizer.
- Choose **Source → Save stream offline** to keep a recording on the device. **Library** shows transfer progress and completed recordings.
- Choose **Library → Import audio from Files** to copy playable audio from your device or iCloud Drive. Select several tracks to keep them together. The app keeps each completed recording until you remove it from Library.
- Choose **Library → Plex music library** to connect your own account and choose a server and music library. From a recording, **Source → Find on Plex** searches for its date and source version.
- iTool refreshes the catalog automatically when connected after launch. **Library → Refresh catalog** also checks the Tool Drive Project for updated metadata. Browsing, bookmarks, wallpapers, imported audio and completed downloads work offline. Archive streams, fresh metadata, original-file links and Plex connections need an accessible server.

The app includes concert metadata and photos. Recording audio comes from your library or the archive when you choose to listen or save. See **Resources/NOTICE.md** for catalog credits.

## Studio Albums (development)

Open the disc icon in the catalog toolbar. Sign in to the existing Plex account,
choose a studio server and music library, then tap **Refresh studio albums**.
These choices are independent of the Live Plex configuration. Only albums tagged
with TOOL as artist or album artist appear. Expand a canonical release to choose
and play an edition; **Use this edition** remembers your preference. Original
Plex titles remain visible. **Manual album matching** assigns unfamiliar titles to
a canonical release without editing Plex. Opiate² is separate from Opiate.

Streaming needs a reachable Plex server and a supported direct-play format.
Use **Save offline** on an edition to keep a verified local copy. Saved albums remain
available without signing in, including from Library → Saved studio albums. Keep
the app open during saving; background/resumable downloads are not implemented.
See [offline albums](../docs/OFFLINE_ALBUMS.md). Real-server testing remains pending.


### Studio edition tracks

Expand a release, then **Tracks and audio quality → Load tracks** on an edition.
Unmatched editions offer the same browser under Manual album matching. Loading does
not play audio. Original disc/track numbers and titles appear with duration, codec,
bit depth and sample rate when supplied by Plex. Unknown quality is labeled explicitly.
**Play from here** refetches the edition and checks the original track ID before
replacing the queue. Refresh tracks if Plex has reordered them.

**Show releases absent from scan** remembers your choice on this device. It lists
canonical releases without a matched edition only after a successful complete scan of
the selected studio library. These labels describe that scan, not deleted files or
missing recordings across other libraries. Check Manual album matching for unfamiliar
edition names. A failed refresh retains the previous completed scan; changing the
server/library or disconnecting clears the scan and in-memory details.


Saved studio albums also show local storage usage and a remembered **Studio storage
budget**. Choose No limit or a size from 1–100 GiB for future saves. Reducing it keeps
existing albums and playback intact; copies are removed only when you explicitly
confirm removal. See the [storage details](../docs/OFFLINE_ALBUMS.md#studio-storage-budget).


### Local album covers

Expand a studio release and choose **Choose local cover** to import a still image
from Files. The copy is shared by that canonical release's editions within the same
studio server/library and appears on saved albums offline. Replace it or explicitly
confirm **Remove local cover** without changing originals, Plex metadata or audio.
See the [artwork guide](../docs/ARTWORK.md) for limits and provenance.


Local studio covers now appear in the expanded player and native Now Playing metadata.
Queue changes clear older artwork; cover replacement/removal updates the active album.
Your theme and wallpaper remain selected. Physical-device lock-screen and external
control presentation still need QA.


Mac and iPhone/iPad tracklists include **Edit upcoming queue** for session-only
removal/clearing. Current tracks, audio files and saved album metadata are preserved.
See the [queue guide](../docs/PLAYBACK_QUEUE.md).


### Ten visualizer presets

The visualizer includes Phase Pendulums, Signal Wavefront and Eclipse Array alongside
the seven earlier presets. The six geometric presets use the same Canvas renderer as
desktop and honor pause,
Reduce Motion and scene/background suspension. Use **Low power** in the Visualizer
menu to reduce canvas size, animation frequency and audio-level polling. The app
remembers this setting. Unsigned device builds require signing before installation.
