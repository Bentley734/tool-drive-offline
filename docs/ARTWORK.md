# Studio album artwork

The **Studio Albums** cards on Mac and Windows show covers from the selected Plex
music library. The preferred edition supplies the cover when it has one. Another
edition in the same release can supply it when the preferred edition has no cover.
The app fetches thumbnails through the selected Plex server and displays a preview.
An unavailable cover leaves the album playable. These previews last for the current
album scan and can refresh with the library.

## Local covers

On Mac, open **Studio Albums** and choose **Choose local cover** on a canonical release or
saved album. On iPhone/iPad, expand a release and choose **Choose local cover**.
Select a still image with the native file picker. The chosen cover appears across editions of that canonical release in the
same studio server and music library. Salival is included; Opiate² stays separate.

Saved studio albums show the same choice while offline, without Plex sign-in. Use
**Replace local cover** to select another image. **Remove local cover** asks for
confirmation. On connected Mac cards, the Plex cover can then appear again.
The image's filename is shown as provenance. Unmatched albums need a canonical
manual match before they can have a canonical cover; rematching does not delete
previous cover choices. A saved album retains its canonical title from when saved.

The app makes a JPEG copy up to 512 pixels on its longest side, preserving aspect
ratio and applying orientation. Original metadata, GPS/EXIF and full file paths are
not copied. Inputs must be still images up to 20 MiB and 100 megapixels. Multi-frame
images are refused; unsupported or failed imports keep the previous cover. Display
copies are at most 256 KiB, stored in bounded versioned records. Total local artwork
is capped at 64 MiB, counting unknown files without deleting them automatically.

Artwork lives separately in the app's new StudioArtwork folder. It does not count
against the studio-audio budget, which covers StudioAlbums only. No existing profile
or audio format is migrated. Unknown versions, damaged records and links are
preserved instead of being overwritten or removed. Imported originals are untouched.
Local covers take priority over Plex previews and are included in normal app-data backup.

Local canonical overrides are supported on Mac and iPhone/iPad. Windows local
imports and edition-specific overrides remain on the roadmap.


Mac uses its native image picker and a native confirmation sheet before removal.
Canceling either keeps the current cover. The same canonical key is used by connected
and saved albums. Switching server/library cannot display another selection's cover,
and a picker opened for one scope always saves to that original scope. The browser
receives validated inline JPEGs and basename provenance, never filesystem paths or
remote image URLs. Windows displays Plex previews and uses the desktop player as before.


## Now Playing covers

On Mac and iPhone/iPad, playing a matched studio edition or a saved canonical album
loads its local cover into the player and native Now Playing metadata. Shuffle and
Play from here use the same scoped cover. Playback starts without waiting for artwork;
a missing, unreadable or future-version cover does not prevent audio from playing.

Changing tracks within that queue retains the cover. Starting another recording,
imported audio or live stream clears it, and stopping prevents a late image load from
restoring it. Replacing/removing the active canonical cover updates that queue's player
and system metadata. Images loaded for an older queue cannot apply to the current one.
The iPhone/iPad player keeps your selected theme/background and displays a thumbnail
beside the album label. The Mac transport shows a bounded thumbnail alongside its text.

Operating-system presentation of media artwork depends on the system/player state.
Mac metadata is covered by native fixtures; physical iPhone/iPad lock-screen, Control
Center, external controls and accessibility behavior still need device QA.
