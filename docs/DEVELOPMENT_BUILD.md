# iTool 3.0 development upload

This development snapshot combines the local roadmap increments in this repository.
It preserves the legacy app IDs, updater identity, profile paths and all existing
icons/alternate choices. See ROADMAP and VALIDATION for feature scope and checks.

The GitHub upload uses a development branch and draft pull request. Build assets are
attached to a draft prerelease, not a published stable upgrade. The Windows workflow
builds/tests on Windows and retains its executable as a CI artifact for that commit.
The Mac ZIP is a universal Apple silicon/Intel development build, ad-hoc signed and
not notarized. iOS/tvOS validation uses simulator builds, not device-installable IPAs.

Implemented areas include the iTool rebrand, separate studio/Salival library, edition
matching/preferences and track browsing, discovery/song aliases, search/drop-down
colors and Apple clear glass, logo cycling, Mac/iPhone offline studio audio/budgets,
local canonical covers/Now Playing, upcoming queue edits/undo and seven desktop
visualizers with low-power mode. Platform capabilities differ; refer to their guides.

Real Plex-server transfers/playback, populated-device upgrades, physical mobile UI,
gapless measurements and broader hardware/accessibility QA remain pending. Windows
runtime CI results are recorded separately from cross-compilation. Do not treat an
unfinished CI run as validation. Draft builds do not change the public stable release.


## Public 3.0.1 release

On December 1, 2026 the user authorized publishing updated builds. The tested source
is merged for a 3.0.1 release; Mac/Windows assets retain their legacy filenames for
updater compatibility. The earlier 3.0.0 development prerelease remains separate.
The Mac build is still ad-hoc signed/not notarized. Apple simulator builds validate source and resources. Separate unsigned arm64 iOS/tvOS
IPAs are built for device platforms and require signing before installation. The remaining QA limits
above remain applicable; the release does not claim gapless playback or completed
roadmap items.
