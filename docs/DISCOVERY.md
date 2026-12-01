# Discover and song explorer

On iPhone/iPad, choose **Discover** (sparkles) in the catalog toolbar. On Apple TV,
choose **Discover** beside the other catalog controls. Use the normal Back/remote
navigation or Done to return. Recording links open the existing detail view, so
bookmarks, streaming, source selection, downloads and playback use their normal paths.

## Suggested recordings

Discover offers up to six unsaved shows that have an on-drive source in the catalog.
Each pick explains its ranking:

- Best sound rating among on-drive sources.
- Songs shared with saved shows, when there are any.
- A year represented in saved shows, when applicable.

With no saved shows, suggestions start with sound ratings. An unrated on-drive show
is still eligible. Saved shows are excluded; saving a pick updates the suggestions
when returning to Discover. This avoids removing the navigation link while its
recording detail is being viewed. Catalog refreshes rebuild the index in memory.

Recommendations use the existing offline catalog and bookmarks. They do not collect
listening history, contact a recommendation service, or require Plex. Catalog
availability is not proof that audio is downloaded or that a server is reachable.
Sound ratings describe recording quality, not performance quality.

## Song explorer

Search the known song titles, then open a title to see its documented show count,
first/last catalog dates and chronological show list. Repeated entries or multiple
recording sources do not count a show more than once. Case, accents and Æ/Ae are
normalized; the performance lookup requires an exact normalized title. Different
versions/titles are not automatically combined.

The current catalog has 77 indexed song titles. Missing setlists and omitted metadata
mean this is not a complete history of every performance. The song explorer includes
all documented shows independently of the main catalog's filters; opening it does
not change those filters. Song titles load in batches of 50 and performances in
batches of 40, with Show more controls. New search terms reset the song batch.

Native views retain the chosen theme, wallpaper, search-field style and accessibility
behavior. They do not change the app icon, selected logo, credentials or stored audio.

## Implementation and QA

The native Apple screens use `Shared/Discovery.swift`. Portable fixtures and
real-catalog comparisons check agreement with the existing desktop JavaScript engine.
Shared sources use the existing local Shared/ symlink convention for standalone
source exports. The iOS/tvOS project changes add source files only; app identities and icon settings
are preserved. Simulator Debug builds accept `--preview-discovery` for isolated visual
QA; the flag is absent from Release builds and does not save navigation preferences.

Phone and TV simulator builds and the Mac regression suite pass. The iPhone Discover
layout was launched and visually inspected in a temporary simulator. Physical-device,
VoiceOver, Apple TV remote, and real network/audio testing remain separate QA work.
Studio/live title associations and listening-history recommendations are future work.


## Song spelling aliases

Song Explorer recognizes eight explicit spelling groups. Desktop includes a
**Find a song or spelling alias** field; iPhone/iPad/Apple TV search recognizes the
same variants. Counts and recommendations deduplicate equivalent spellings per show.
The performance view lists the original catalog spellings used for that result.

| Catalog display title | Additional accepted spellings |
| --- | --- |
| Forty Six & 2 | Forty Six and 2; Forty-Six & 2; 46 & 2; 46 and 2 |
| Ticks & Leeches | Ticks and Leeches |
| Jerk-Off | Jerk Off |
| H. | H |
| 4° | 4 Degrees; Four Degrees |
| Wings for Marie (Pt 1) | Wings for Marie (Pt. 1); Wings for Marie (Part 1) |
| 10,000 Days (Wings, Pt 2) | 10,000 Days (Wings, Pt. 2); 10,000 Days (Wings, Part 2) |
| Maynard's Dick | Maynard’s Dick (curly apostrophe) |

Case and accents remain normalized. Only these explicit full-title aliases are
joined; search can find partial text, while performance matching uses the whole song
identity. Parabol and Parabola remain distinct, as do Ænema and Ænima, Opiate and
Opiate², and titles with live/edition suffixes. There is no fuzzy matching or automatic
studio/live recording association. Original catalog, setlists and Plex metadata are
unchanged. These spelling rules do not establish that a recording is available or
complete. User-managed aliases and reviewed studio/live links remain roadmap work.


## Explorer layout in 3.0.2

Search, song selection and date order now have separate aligned fields. The selected
song and count/date range sit above a responsive grid of performance cards with date,
venue and location. Results load twelve at a time and can be sorted oldest/newest.
Matching details are in a disclosure rather than a long summary line. Empty searches
disable the song selector and show a clear message. Every result opens the same
original show details; matching/count/ranking logic and catalog data are unchanged.
Discovery picks use single clickable cards instead of nested bordered buttons.
