#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 || -z "$1" ]]; then
  echo "Usage: $0 OUTPUT_DIR" >&2
  exit 2
fi

mkdir -p -- "$1"
output_dir="$(cd -- "$1" && pwd -P)"
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$repo"

version="$(cat 'macOS App/VERSION')"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/itool-apple.XXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT

build_package() {
  local platform="$1" sdk="$2" project="$3" scheme="$4"
  local work="$scratch/$sdk"
  local stage="$work/stage"
  local app="$scheme.app"
  mkdir -p "$stage/Payload"
  xcodebuild -quiet -project "$project" -scheme "$scheme" -sdk "$sdk" \
    -destination "generic/platform=$platform" -configuration Release -jobs 2 \
    -derivedDataPath "$work/build" ARCHS=arm64 CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
  ditto --norsrc --noextattr --noqtn "$work/build/Build/Products/Release-$sdk/$app" "$stage/Payload/$app"
  (
    cd "$stage"
    zip -q -X -r -y "$scratch/Tool.Drive.Offline.$platform.Unsigned.ipa" Payload
  )
}

build_package iOS iphoneos 'iOS App/Tool Drive Offline.xcodeproj' 'Tool Drive Offline' >"$scratch/ios.log" 2>&1 &
ios_pid=$!
build_package tvOS appletvos 'tvOS App/Tool Drive Offline TV.xcodeproj' 'Tool Drive Offline TV' >"$scratch/tvos.log" 2>&1 &
tvos_pid=$!

status=0
wait "$ios_pid" || status=1
wait "$tvos_pid" || status=1
cat "$scratch/ios.log" "$scratch/tvos.log"
if [[ "$status" -ne 0 ]]; then
  exit "$status"
fi

python3 "$repo/scripts/verify-apple-device-packages.py" "$version" "$scratch"
mv -f -- "$scratch/Tool.Drive.Offline.iOS.Unsigned.ipa" "$scratch/Tool.Drive.Offline.tvOS.Unsigned.ipa" "$output_dir/"
