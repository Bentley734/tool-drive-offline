#!/usr/bin/env python3
"""Verify the device IPAs before making them available for a release."""

import argparse
import plistlib
import re
import stat
import subprocess
import tempfile
from pathlib import Path, PurePosixPath
from zipfile import BadZipFile, ZipFile

ROOT = Path(__file__).resolve().parents[1]
MOBILE_RESOURCES = ROOT / "iOS App" / "Resources"
THEMES = ROOT / "macOS App" / "Themes"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def source_resources(mobile):
    resources = {
        "catalog.json": ROOT / "catalog.json",
        "NOTICE.md": ROOT / "NOTICE.md",
        "glass-wallpapers.json": THEMES / "glass-wallpapers.json",
    }
    folders = {"ThemeArt": MOBILE_RESOURCES / "ThemeArt", "Wallpapers": THEMES / "Wallpapers"}
    if mobile:
        resources["tool-drive-review.js"] = ROOT / "Shared" / "tool-drive-review.js"
        folders["Visualizer"] = MOBILE_RESOURCES / "Visualizer"
    for name, directory in folders.items():
        require(directory.is_dir(), f"Missing resource directory {directory}")
        resources.update({
            f"{name}/{asset.relative_to(directory).as_posix()}": asset
            for asset in directory.rglob("*")
            if asset.is_file()
        })
    return resources


def verify_package(directory, version, platform, executable, supported_platform, binary_platform, families):
    filename = f"Tool.Drive.Offline.{platform}.Unsigned.ipa"
    prefix = f"Payload/{executable}.app/"
    mobile = platform == "iOS"
    resources = source_resources(mobile)
    generated = {executable, "Assets.car", "Info.plist", "PkgInfo"}
    if mobile:
        generated.update({"ToolWordmark.png", "ToolDriveIcon60x60@2x.png", "ToolDriveIcon76x76@2x~ipad.png"})
    expected_files = generated | resources.keys()
    expected_directories = {
        f"{parent.as_posix()}/"
        for name in expected_files
        for parent in PurePosixPath(prefix + name).parents
        if parent != PurePosixPath(".")
    }

    with ZipFile(directory / filename) as ipa:
        require(ipa.testzip() is None, f"{filename} failed ZIP integrity verification")
        require(len(ipa.namelist()) == len(set(ipa.namelist())), f"{filename} has duplicate entries")
        files = set()
        for entry in ipa.infolist():
            require(not stat.S_ISLNK(entry.external_attr >> 16), f"{filename} contains symlink {entry.filename}")
            signed = entry.filename.endswith((".mobileprovision", ".provisionprofile")) or "_CodeSignature" in PurePosixPath(entry.filename).parts
            require(not signed, f"{filename} contains signing metadata {entry.filename}")
            if entry.is_dir():
                require(entry.filename in expected_directories, f"{filename} has unexpected directory {entry.filename}")
            else:
                require(entry.filename.startswith(prefix), f"{filename} has unexpected path {entry.filename}")
                files.add(entry.filename[len(prefix):])
        require(files == expected_files, f"{filename} missing {sorted(expected_files - files)}, extra {sorted(files - expected_files)}")
        for name, original in resources.items():
            require(ipa.read(prefix + name) == original.read_bytes(), f"{filename} does not match source resource {name}")
        require(all(ipa.getinfo(prefix + name).file_size > 0 for name in generated), f"{filename} contains an empty built file")

        info = plistlib.loads(ipa.read(prefix + "Info.plist"))
        for key, expected in {
            "CFBundleIdentifier": f"net.bentley734.tooldriveoffline.{platform.lower()}",
            "CFBundleDisplayName": "iTool",
            "CFBundleShortVersionString": version,
            "CFBundleExecutable": executable,
            "CFBundleSupportedPlatforms": [supported_platform],
            "UIDeviceFamily": families,
        }.items():
            require(info.get(key) == expected, f"{filename} has unexpected {key}: {info.get(key)!r}")
        build = info.get("CFBundleVersion", "")
        require(isinstance(build, str) and re.fullmatch(r"[0-9]+", build), f"{filename} has invalid build {build!r}")
        icon = info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon")
        expected_icon = "ToolDriveIcon" if mobile else "AppIconSmall"
        icon_name = icon.get("CFBundleIconName") if isinstance(icon, dict) else icon
        require(icon_name == expected_icon, f"{filename} has unexpected app icon {icon_name!r}")
        binary = ipa.getinfo(prefix + executable)
        require(binary.external_attr >> 16 & stat.S_IXUSR, f"{filename} executable is missing execute permission")
        with tempfile.TemporaryDirectory() as temporary:
            binary_path = Path(temporary) / executable
            binary_path.write_bytes(ipa.read(binary))
            architectures = subprocess.check_output(["xcrun", "lipo", "-archs", str(binary_path)], text=True).split()
            require(architectures == ["arm64"], f"{filename} has unexpected architectures {architectures}")
            build_info = subprocess.check_output(["xcrun", "vtool", "-show-build", str(binary_path)], text=True)
            require(re.search(rf"^\s*platform\s+{binary_platform}\s*$", build_info, re.MULTILINE), f"{filename} has the wrong Mach-O platform")
    print(f"Verified {filename} ({version}, build {build}, arm64, {len(files)} files)")
    return build


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("ipa_directory", type=Path)
    args = parser.parse_args()
    try:
        require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.version), f"Invalid release version {args.version!r}")
        ios = verify_package(args.ipa_directory, args.version, "iOS", "Tool Drive Offline", "iPhoneOS", "IOS", [1, 2])
        tvos = verify_package(args.ipa_directory, args.version, "tvOS", "Tool Drive Offline TV", "AppleTVOS", "TVOS", [3])
        require(ios == tvos, f"iOS build {ios} and tvOS build {tvos} disagree")
    except (OSError, ValueError, BadZipFile, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
