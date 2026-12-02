# Recording coverage

On Mac and Windows, open **Discover → Recording coverage**. The first scan checks
this device’s saved live recordings. Select **Scan Library** to check again after
adding, moving, or restoring files. Search by date, venue, or city and filter by
status. Select a show to open its recording sources.

| Status | Evidence |
| --- | --- |
| Saved here | At least one verified local recording matches the archive’s show and source IDs. |
| Not saved here | A completed scan matched no saved copy. The archive lists an on-drive source for the show. |
| Incomplete saved copy | A managed recording has missing or invalid files. |
| Saved copy inaccessible | The scan could identify the recording but could not verify its files. |
| Library unverified | The available evidence is too limited to determine whether a copy is saved here. |
| Archive copy unavailable | The archive documents a confirmed recording and lists no on-drive source. |
| No confirmed recording | The catalog lists no confirmed recording. |

Saved copies without an exact catalog match appear below the show results. This
includes unlinked imports. A show with a verified saved copy can also show an issue
count for another source.

The local scan reads the desktop Library inventory. Archive availability comes
from the current catalog snapshot. A partial or unavailable scan withholds
unsaved conclusions. The report is recalculated when the catalog or Library changes.

## Plex

In the Plex panel, choose the server and music library that contain your live
recordings. Open **Discover → Recording coverage → Scan Plex**. Results appear
beside the Library status and have their own filter. Each Plex scan checks
metadata in the selected live library. The Studio Albums library is configured
independently.

- **Matched in Plex** identifies a unique archive source by show date and
  positive version number from an archive-style filename such as
  `tool2002-10-19.v01.t01.flac`.
- **Possible Plex match** identifies filename evidence for a show date where the
  version cannot be assigned to a unique catalog source. Review unmatched dates
  and versions below the results.
- **No exact Plex match** applies only after a complete scan when a show has a
  unique catalog version and the scan found no matching or possible copy.
- **Plex unverified** means the scan could not establish coverage for that show.
  A limited or interrupted scan can still show matches it verified.
- **No unique archive version** means the catalog lacks an unambiguous version
  for comparison.

A match verifies source identity as represented in Plex metadata. Lossless audio
validation and playback remain separate. You can cancel a scan. Changing the
live server or library clears the previous results. Scans are read-only and
their results are kept in memory for the current app session.
