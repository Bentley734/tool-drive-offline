#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp}/tool-drive-tests.XXXXXX")"
trap 'rm -rf "$SCRATCH"' EXIT
xcrun swiftc "$ROOT/Shared/LaunchUpdates.swift" "$ROOT/macOS App/Updates.swift" "$ROOT/macOS App/tests/main.swift" -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -o "$SCRATCH/checks"
"$SCRATCH/checks" "$ROOT" "$SCRATCH" "$@"
xcrun swiftc "$ROOT/macOS App/Updates.swift" "$ROOT/macOS App/LiveMedia.swift" \
  "$ROOT/macOS App/PlexService.swift" "$ROOT/Shared/StudioOffline.swift" "$ROOT/macOS App/StudioOfflineLibrary.swift" "$ROOT/macOS App/PlayerController.swift" \
  "$ROOT/macOS App/AudioAnalysis.swift" "$ROOT/macOS App/PlaybackEqualizer.swift" \
  "$ROOT/macOS App/tests/test-live-media.swift" \
  -parse-as-library -module-cache-path "$ROOT/macOS App/dist/compiler-cache" \
  -framework AppKit -framework AVFoundation -framework MediaPlayer -framework Security \
  -o "$SCRATCH/live-media-checks"
"$SCRATCH/live-media-checks"
xcrun swiftc "$ROOT/macOS App/Updates.swift" "$ROOT/macOS App/LiveMedia.swift" \
  "$ROOT/macOS App/LiveAlbumPlayback.swift" "$ROOT/macOS App/tests/test-live-albums.swift" \
  -parse-as-library -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -o "$SCRATCH/live-album-checks"
"$SCRATCH/live-album-checks"
xcrun swiftc "$ROOT/macOS App/ListeningHistory.swift" "$ROOT/macOS App/tests/test-listening-history.swift" \
  -parse-as-library -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -o "$SCRATCH/listening-history-checks"
"$SCRATCH/listening-history-checks"
xcrun swiftc "$ROOT/macOS App/AudioAnalysis.swift" "$ROOT/macOS App/PlaybackEqualizer.swift" \
  "$ROOT/macOS App/tests/test-audio-analysis.swift" \
  -parse-as-library -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -o "$SCRATCH/audio-analysis-checks"
"$SCRATCH/audio-analysis-checks" "$SCRATCH"
xcrun swiftc -O -parse-as-library "$ROOT/macOS App/PlaybackEqualizer.swift" "$ROOT/macOS App/tests/test-equalizer.swift" \
  -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -o "$SCRATCH/equalizer-checks"
"$SCRATCH/equalizer-checks"
if [[ -f "$ROOT/macOS App/tests/test-library.swift" ]]; then
  xcrun swiftc "$ROOT/macOS App/Updates.swift" "$ROOT/macOS App/LiveMedia.swift" \
    "$ROOT/macOS App/LibraryController.swift" \
    "$ROOT/macOS App/tests/test-library.swift" -parse-as-library \
    -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -framework AppKit -framework AudioToolbox \
    -o "$SCRATCH/library-checks"
  "$SCRATCH/library-checks"
fi
if [[ -f "$ROOT/macOS App/tests/test-plex.swift" ]]; then
  xcrun swiftc "$ROOT/macOS App/Updates.swift" "$ROOT/macOS App/LiveMedia.swift" \
    "$ROOT/macOS App/PlexService.swift" "$ROOT/Shared/StudioOffline.swift" "$ROOT/macOS App/StudioOfflineLibrary.swift" "$ROOT/macOS App/tests/test-plex.swift" -parse-as-library \
    -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -framework AppKit -framework Security \
    -o "$SCRATCH/plex-checks"
  "$SCRATCH/plex-checks"
fi
python3 "$ROOT/macOS App/tests/test-helper.py" "$ROOT" "$SCRATCH"
xcrun swiftc -parse-as-library "$ROOT/macOS App/CatalogThemePreferences.swift" \
  "$ROOT/macOS App/tests/test-theme-defaults.swift" -module-cache-path "$ROOT/macOS App/dist/compiler-cache" \
  -o "$SCRATCH/theme-defaults-checks"
"$SCRATCH/theme-defaults-checks"
xcrun swiftc -parse-as-library "$ROOT/macOS App/GlassWallpaperPreferences.swift" \
  "$ROOT/macOS App/tests/test-wallpaper-shuffle.swift" -module-cache-path "$ROOT/macOS App/dist/compiler-cache" \
  -o "$SCRATCH/wallpaper-shuffle-checks"
"$SCRATCH/wallpaper-shuffle-checks" "$ROOT/macOS App/Themes/glass-wallpapers.json"
python3 "$ROOT/macOS App/tests/test-themes.py"
python3 "$ROOT/verify_catalog.py"
node "$ROOT/tests/recording-coverage.test.cjs"
node "$ROOT/tests/live-albums.test.cjs"
if [[ "${TOOL_DRIVE_GUI_TEST:-0}" == "1" && -x "$ROOT/macOS App/dist/Tool Drive Offline.app/Contents/MacOS/ToolDriveOffline" ]]; then
  mkdir -p "$SCRATCH/gui-data"
  TOOL_DRIVE_DATA_DIR="$SCRATCH/gui-data" \
    "$ROOT/macOS App/dist/Tool Drive Offline.app/Contents/MacOS/ToolDriveOffline" --self-test
fi

xcrun swiftc "$ROOT/macOS App/Updates.swift" "$ROOT/macOS App/LiveMedia.swift" \
  "$ROOT/macOS App/PlexService.swift" "$ROOT/Shared/StudioOffline.swift" "$ROOT/macOS App/StudioOfflineLibrary.swift" "$ROOT/macOS App/tests/test-studio.swift" -parse-as-library \
  -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -framework Security -o "$SCRATCH/studio-checks"
"$SCRATCH/studio-checks"

node "$ROOT/tests/studio-ui.test.cjs"
node "$ROOT/tests/listening-history.test.cjs"
node "$ROOT/tests/song-explorer-ui.test.cjs"

xcrun swiftc "$ROOT/macOS App/Updates.swift" "$ROOT/macOS App/LiveMedia.swift" \
  "$ROOT/macOS App/PlexService.swift" "$ROOT/Shared/StudioOffline.swift" "$ROOT/macOS App/StudioOfflineLibrary.swift" "$ROOT/macOS App/DesktopStudio.swift" \
  "$ROOT/Shared/StudioArtwork.swift" "$ROOT/macOS App/tests/test-desktop-studio.swift" -parse-as-library \
  -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -framework Security -o "$SCRATCH/desktop-studio-checks"
"$SCRATCH/desktop-studio-checks"

node "$ROOT/tests/field-appearance.test.cjs"

xcrun swiftc "$ROOT/Shared/Discovery.swift" "$ROOT/tests/test-discovery.swift" -parse-as-library -O \
  -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -o "$SCRATCH/discovery-checks"
"$SCRATCH/discovery-checks" "$ROOT" "$SCRATCH/discovery-parity.json"
node "$ROOT/tests/discovery-parity.test.cjs" "$SCRATCH/discovery-parity.json"

xcrun swiftc "$ROOT/Shared/StudioOffline.swift" "$ROOT/macOS App/StudioOfflineLibrary.swift" \
  "$ROOT/macOS App/LiveMedia.swift" "$ROOT/macOS App/Updates.swift" "$ROOT/tests/test-studio-offline.swift" \
  -parse-as-library -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -framework AVFoundation -o "$SCRATCH/studio-offline-checks"
"$SCRATCH/studio-offline-checks"

xcrun swiftc "$ROOT/Shared/StudioArtwork.swift" "$ROOT/tests/test-studio-artwork.swift" \
  -parse-as-library -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -o "$SCRATCH/artwork-checks"
"$SCRATCH/artwork-checks"

xcrun swiftc "$ROOT/macOS App/Updates.swift" "$ROOT/macOS App/LiveMedia.swift" \
  "$ROOT/macOS App/PlexService.swift" "$ROOT/Shared/StudioOffline.swift" "$ROOT/macOS App/StudioOfflineLibrary.swift" \
  "$ROOT/macOS App/DesktopStudio.swift" "$ROOT/Shared/StudioArtwork.swift" "$ROOT/macOS App/MacStudioArtwork.swift" \
  "$ROOT/macOS App/tests/test-mac-artwork.swift" -parse-as-library \
  -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -framework AppKit -framework Security -o "$SCRATCH/mac-artwork-checks"
"$SCRATCH/mac-artwork-checks"

node "$ROOT/tests/player-artwork.test.cjs"
xcrun swiftc "$ROOT/macOS App/Updates.swift" "$ROOT/macOS App/LiveMedia.swift" \
  "$ROOT/macOS App/PlexService.swift" "$ROOT/Shared/StudioOffline.swift" "$ROOT/macOS App/StudioOfflineLibrary.swift" \
  "$ROOT/macOS App/PlayerController.swift" "$ROOT/macOS App/AudioAnalysis.swift" "$ROOT/macOS App/PlaybackEqualizer.swift" \
  "$ROOT/macOS App/tests/test-player-artwork.swift" -parse-as-library \
  -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -framework AppKit -framework AVFoundation -framework MediaPlayer -framework Security -o "$SCRATCH/player-artwork-checks"
"$SCRATCH/player-artwork-checks"
node "$ROOT/tests/queue-editor.test.cjs"

node "$ROOT/tests/visualizer-geometry.test.cjs"
node "$ROOT/tests/mobile-visualizers.test.cjs"
node "$ROOT/tests/logo-catalog.test.cjs"

xcrun swiftc -parse-as-library "$ROOT/macOS App/Updates.swift" "$ROOT/macOS App/MacAppUpdater.swift" \
  "$ROOT/macOS App/tests/test-app-updater.swift" -module-cache-path "$ROOT/macOS App/dist/compiler-cache" \
  -o "$SCRATCH/app-updater-checks"
"$SCRATCH/app-updater-checks"

xcrun swiftc -parse-as-library "$ROOT/macOS App/Updates.swift" "$ROOT/macOS App/LiveMedia.swift" \
  "$ROOT/Shared/ToolDriveReviewSession.swift" "$ROOT/Shared/ToolDriveReviewEditor.swift" \
  "$ROOT/macOS App/tests/test-tool-drive-review-editor.swift" -module-cache-path "$ROOT/macOS App/dist/compiler-cache" \
  -framework WebKit -o "$SCRATCH/tool-drive-review-checks"
"$SCRATCH/tool-drive-review-checks"

xcrun swiftc -parse-as-library "$ROOT/tvOS App/App/TVReviewService.swift" "$ROOT/tvOS App/tests/ReviewServiceChecks.swift" \
  -module-cache-path "$ROOT/macOS App/dist/compiler-cache" -o "$SCRATCH/tv-review-checks"
"$SCRATCH/tv-review-checks"
