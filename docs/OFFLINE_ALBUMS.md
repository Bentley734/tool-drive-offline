# Saved studio albums (development)

Mac and iPhone/iPad can save TOOL studio editions, including Salival, for playback
without Plex or an internet connection. Windows and Apple TV support are still pending.

1. On Mac, open **Plex → Studio album library** to select the server and music library.
   On iPhone/iPad, choose these in **Albums**.
2. Refresh studio albums, expand a release and choose **Save offline** on an edition.
3. Keep the app open until saving finishes. On Mac, check progress or cancel the save
   under **Library → Saved albums on this device**.
4. Use **Play offline** in the saved albums list. On iPhone/iPad, open
   **Library → Saved studio albums** to reach the list without signing in.

Studio and Live library choices remain independent. Every saved edition keeps its
original server/library/album and track identities, metadata and exact audio bytes.
The canonical label does not alter Plex. Opiate² stays separate from Opiate. Edition
preferences and manual matching remain available independently of saved copies.

Downloads continue when closing Albums while the app remains open. Background saving,
resume after app exit are not implemented. Each save is
limited to 250 tracks, 2 GiB per track and 20 GiB total. Unsupported or incomplete audio
fails the whole save; no partial album becomes playable. Saving an existing copy does
not overwrite it. Redownloadable copies are excluded from device backup.

Playback verifies every saved file before starting. Missing or changed files show as
unavailable. **Remove saved copy** asks for confirmation and removes only that local
album; playback stops if it uses those files. Plex originals, live recordings,
bookmarks, credentials, icons and other user data remain intact. Unknown future store
versions are preserved. Tokens and remote audio URLs are never stored in manifests.

Native fixture transfers, local playback and removal are tested. Authenticated transfers
against a real Plex server and physical-device upgrades still need integration testing.


**Shuffle offline tracks** starts the saved edition in random track order after the
same whole-album verification as Play offline. Each track appears once; saved files,
manifest track order and original metadata remain unchanged. Use Play offline to
start again in the original album sequence.


## Studio storage budget

Saved albums now show local studio-file usage and a **Studio storage budget** picker
on Mac/iPhone/iPad: No limit (default), 1, 2, 5, 10, 20, 50 or 100 GiB. The choice is
remembered on that device. It applies only to new studio saves, with the existing
per-track/per-album safety limits still in effect. It does not limit live recordings.

Lowering the limit never deletes anything or prevents existing copies from playing.
Remove selected saved copies yourself or raise the budget before another save. The
picker is disabled during an operation; each save uses the budget selected at its start.
Usage includes logical file sizes for audio, manifests, unknown files and abandoned
staging folders inside StudioAlbums. It excludes filesystem overhead and other app
storage, so it is not a report of total disk usage or a guarantee of available space.

Known media sizes are checked before transferring. Unknown sizes are bounded during
transfer and verified afterward; the final manifest must fit too. Failure removes only
the current save's own staging directory. Unknown files and stale staging are counted
but never automatically removed. If usage cannot be measured safely, for example
because a link or unreadable file is present, the UI says usage is unavailable and a
budget-limited save is refused. Existing readable albums stay listed and playable.

The budget serializes saves within one app process. It is an application-level limit,
not an operating-system quota against simultaneous external file writes or multiple
independent app processes. Device free-space exhaustion can still interrupt a save
without publishing a partial album. Background transfers and resume remain pending.
