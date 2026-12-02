# Mac and Windows album libraries

Open **Studio Albums** in the desktop tab bar. The browser includes TOOL studio
albums, the Opiate EP, **Salival** as a special release, and Opiate² separately.

1. Open **Plex** and sign in. In **Studio album library**, choose **Refresh album servers**.
2. Choose an **Album server** and **Album music library**. Live recordings have their
   own server and library controls in the same dialog.
3. Choose **Refresh albums** in Plex or on the Studio Albums tab. Only exact TOOL artist
   or album artist matches appear.
4. Search Studio Albums by release or original edition title. **Play** starts the preferred
   edition. When there are multiple editions, expand the list to play a specific copy.
   **Use this edition** remembers the choice for that release.
5. Choose **View tracks** to inspect the edition without starting playback. The list
   shows original disc/track numbers, names, durations and available format/bit-depth/
   sample-rate details. **Play from here** starts at that track while retaining the
   complete album queue. Track IDs are checked again after fetching playback data;
   a changed list asks you to refresh rather than starting the wrong song.
6. Open **Plex → Studio album library → Manual album matching** to assign unfamiliar
   titles to releases. This changes iTool's display grouping. Use **View tracks**
   inside the matching panel to inspect an edition before assigning it.

Original edition titles remain visible. Unknown titles stay in manual matching until
assigned. Canonical titles include Ænima, 10,000 Days and Salival; edition labels such
as `(pbthal)` and `[HDCD]` are display-only metadata. Opiate² never groups with Opiate.

After a successful scan, **Show releases absent from this scan** lists canonical
releases with no assigned edition in the selected Plex library. Unmatched editions
can still be assigned manually. An absent entry reflects library coverage only.

The account is shared with Live Plex; independent Plex accounts are not implemented.
Refresh servers after changing accounts. Credentials and authenticated media URLs
stay native. Windows sends opaque media handles to its player, as Live playback does.
Direct-play formats depend on the existing platform player. Mac and iPhone/iPad
support [offline album saves](OFFLINE_ALBUMS.md); Windows downloads, artwork
management and guaranteed gapless playback remain pending.

## Storage and failure behavior

- Mac uses `iTool.studio.preferredServer`, `iTool.studio.library.<server>` and scoped
  edition/matching keys. These are compatible with the new mobile namespace.
- Windows adds `studio.*` entries to the existing Plex preferences dictionary and
  retains all existing keys. Studio preferences survive account disconnect; the
  existing encrypted account credential is still removed when explicitly disconnected.
- Preferences include server/library scope so equal album IDs cannot cross libraries.
- Failed album refreshes keep the previous list for the same selection. Changing the
  selection clears the old list. Missing preferred editions fall back without erasing
  the remembered ID, allowing it to be restored if the server makes it available again.
- Scans use bounded pagination. Repeated pages, mismatched offsets and incomplete
  lists fail. Playback validates album/library membership, duplicate track positions,
  media paths, supported formats and complete tracklists. Disc order is preserved.
- Leaving Studio Albums cancels metadata requests and pending playback verification. An
  active offline download continues while the app stays open. Live and Albums have separate request jobs.
  Explicitly playing an album replaces the player queue through the normal native path.

No icon, alternate icon choice, app ID, profile path, old bookmark/download schema,
executable name, update asset identity or release endpoint changes in this increment.

## Validation status

The Mac universal build, native WebKit UI assertions, parser fixtures and existing
regression suite ran locally. Shared browser tests also exercise Windows playback
request/revision handling. Windows service fixtures were added to the existing test
runner for pagination, TOOL filtering, Salival, preferred editions/manual matching,
relaunch, Live independence, invalid tracks and disconnect preservation.

Windows application source and media fixture source now cross-compile on this Mac
using a temporary .NET SDK with .NET Framework 4.8 and WebView2 reference assemblies.
**Windows runtime/service tests have not run**, and the cross-compiled output is not
a packaged Windows distribution. The normal Windows build/test scripts remain the
runtime authority. Real Plex accounts and populated upgrade profiles
are still needed for end-to-end validation. See [VALIDATION.md](VALIDATION.md).


## Shuffle an edition

Expand a canonical release and choose **Shuffle tracks** on an edition. This starts
a new queue containing every track in that edition once, in random order. Disc and
track metadata in the browser, Plex originals and preferred-edition choices stay intact.
**Play** returns to the original album sequence; **Play from here** uses original
track order. Shuffle and a selected starting track cannot be combined. A random
shuffle can occasionally produce the original order, especially for short releases.
Mac also offers **Shuffle offline tracks** on verified saved albums. Windows saved
studio downloads remain pending. Neither action changes files or enables a persistent
shuffle setting, and shuffle does not imply gapless playback.


On Mac, **Library → Saved albums on this device** shows studio-file usage, saved copies,
download progress and a **Studio storage budget** for new saves.
It defaults to No limit and never deletes copies automatically. See
[budget behavior](OFFLINE_ALBUMS.md#studio-storage-budget). Windows studio downloads
and their storage controls remain pending.


## Local covers on Mac

Canonical releases and saved studio albums offer **Choose local cover**. A native
image picker imports a bounded display copy without changing the original image,
Plex metadata or audio. Connected/offline views share the choice within the original
server/library. Replacement preserves the prior choice if it fails; removing a cover
requires native confirmation. See the [artwork guide](ARTWORK.md). Windows artwork
and Plex cover fetching remain pending.


Mac studio covers also appear in the playback transport and native Now Playing
metadata. Cover edits update the active matching queue; changing recordings or
stopping clears the cover. See [Now Playing behavior](ARTWORK.md#now-playing-covers).


Mac and iPhone/iPad tracklists include **Edit upcoming queue** for session-only
removal/clearing. Current tracks, audio files and saved album metadata are preserved.
See the [queue guide](PLAYBACK_QUEUE.md).
