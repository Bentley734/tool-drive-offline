# Live Albums

On Mac and Windows, select **Live Albums** and choose a release. iTool builds
a live recording queue in release order. The
available groups include Opiate, Undertow, Ænima, Salival, Lateralus, 10,000
Days, Fear Inoculum, and Covers.

Choose a playback source.

- **Play from TDP** checks on-drive recordings at the Tool Drive Project.
- **Play from Plex** checks the Live music library configured in Plex settings.
  iTool scans that library for recognizable Tool Drive filenames and reconciles
  exact recording dates, versions, and track titles. The selected recording must
  have that song under its title or a known spelling in Plex. The studio Plex
  music library is configured separately. Audio plays directly from the chosen
  source.

Each song starts with candidates from shows whose catalog records that song.

- **Highest rated** tries the highest sound ratings first, with unrated
  sources last. Ties use show date and source identity. The initial candidate
  shown in the list is a preview.
- **Random** draws a fresh set of candidates for each song when you select
  a playback source. Choose **Any rating** to include unrated sources or set a
  **Minimum sound rating** in half-point steps. Every candidate, including
  fallback recordings, must meet the selected minimum. Songs without an
  eligible verified recording are skipped.

Playback verifies the actual title from the archive track manifest before
queuing it. iTool tries the next candidate if the current source is
unavailable, missing the song, or has duplicate matches. Exact spelling
aliases handle known variations. The setlist position is never treated as an
audio track number. During a request, the app checks at most six
candidates per song and reuses track lists across songs.

Once the queue is ready, each matched song displays the date, version, and
rating of its selected source. Skipped songs stay visible in their album
positions. The existing player advances through the verified tracks. You can
cancel preparation or open the show details for a candidate.

The release sequences use official digital release track lists or Salival's
audio-disc order. The Covers group comes from the Tool Drive Project song
catalog. [TOOL releases](https://music.apple.com/us/artist/tool/140870416), [Tool Drive Project song data](https://tooldriveproject.net/data/03-songs.js).
