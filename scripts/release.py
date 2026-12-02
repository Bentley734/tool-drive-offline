"""Stage, verify, and publish a stable iTool release from the current checkout."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import time
import zipfile


ROOT = Path(__file__).resolve().parents[1]
REPO = 'Bentley734/tool-drive-offline'
MAC = 'Tool.Drive.Offline.macOS.zip'
WINDOWS = 'Tool.Drive.Offline.exe'
WINDOWS_ZIP = 'Tool.Drive.Offline.Windows.zip'
APPLE = ['Tool.Drive.Offline.iOS.Unsigned.ipa', 'Tool.Drive.Offline.tvOS.Unsigned.ipa']
SUMS = 'SHA256SUMS'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def run(*args):
    subprocess.run(args, cwd=ROOT, check=True)


def api(resource):
    return json.loads(output('gh', 'api', f'repos/{REPO}/{resource}'))


def stable_version(value):
    require(re.fullmatch(r'(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)', value), f'Expected a stable version, got {value!r}.')
    return tuple(map(int, value.split('.')))


def latest_version():
    return stable_version(api('releases/latest')['tag_name'].removeprefix('v'))


def read_version():
    version = (ROOT / 'macOS App/VERSION').read_text().strip()
    stable_version(version)
    assembly = (ROOT / 'Windows App/AssemblyInfo.cs').read_text()
    require(re.findall(r'Assembly(?:File)?Version\("([^"]+)"\)', assembly) == [version + '.0'] * 2,
            'Windows assembly and file versions must match macOS App/VERSION.')
    for platform in ('iOS', 'tvOS'):
        project, = (ROOT / f'{platform} App').glob('*.xcodeproj/project.pbxproj')
        require(re.findall(r'MARKETING_VERSION = "([^"]+)"', project.read_text()) == [version] * 2,
                f'{platform} marketing version must match macOS App/VERSION.')
    return version


def signatures(directory, names):
    return {name: hashlib.sha256((directory / name).read_bytes()).hexdigest() for name in names}


def checksum_text(hashes):
    return ''.join(f'{digest}  {name}\n' for name, digest in hashes.items())


def stage(directory, mac_zip, apple_dir, windows_exe, version, source, names):
    directory.mkdir(parents=True, exist_ok=True)
    require(mac_zip.stat().st_size <= 128 * 1024 * 1024, 'Mac ZIP is too large for the updater.')
    with zipfile.ZipFile(mac_zip) as archive:
        require(sum(item.file_size for item in archive.infolist()) <= 512 * 1024 * 1024, 'Expanded Mac ZIP is too large.')
        require(archive.testzip() is None, 'Mac ZIP failed its integrity check.')
        app = 'Tool Drive Offline.app/Contents/'
        info = plistlib.loads(archive.read(app + 'Info.plist'))
        require(info['CFBundleIdentifier'] == 'net.bentley734.tooldriveoffline' and
                info['CFBundleShortVersionString'] == info['CFBundleVersion'] == version,
                'Unexpected Mac bundle identity or version.')
        require(archive.read(app + 'Resources/catalog.json') == (ROOT / 'catalog.json').read_bytes(), 'Mac catalog differs from source.')
    raw = windows_exe.read_bytes()
    require(raw.startswith(b'MZ') and (version + '.0').encode('utf-16-le') in raw and
            len(raw) <= 64 * 1024 * 1024, 'Unexpected Windows executable version, format or size.')
    shutil.copyfile(mac_zip, directory / MAC)
    shutil.copyfile(windows_exe, directory / WINDOWS)
    for name, app, platform in zip(APPLE, ['Tool Drive Offline.app', 'Tool Drive Offline TV.app'], ['ios', 'tvos']):
        with zipfile.ZipFile(apple_dir / name) as archive:
            require(archive.testzip() is None, f'{name} failed its integrity check.')
            info = plistlib.loads(archive.read(f'Payload/{app}/Info.plist'))
            require(info['CFBundleIdentifier'] == f'net.bentley734.tooldriveoffline.{platform}' and
                    info['CFBundleShortVersionString'] == version, f'Unexpected bundle identity or version in {name}.')
        shutil.copyfile(apple_dir / name, directory / name)
    with zipfile.ZipFile(directory / WINDOWS_ZIP, 'w', zipfile.ZIP_DEFLATED) as archive:
        archive.writestr('Tool Drive Offline.exe', raw)
        archive.write(ROOT / 'Windows App/READ ME.txt', 'READ ME.txt')
    run('git', 'archive', '--format=zip', '-o', str(directory / source), 'HEAD')
    (directory / SUMS).write_text(checksum_text(signatures(directory, names)), encoding='ascii')
    print(f'Staged iTool {version} and verified its desktop version and package limits.')


def check_assets(release, directory, hashes):
    assets = {item['name']: item for item in release['assets']}
    require(assets.keys() <= hashes.keys(), 'Existing release contains an unexpected asset.')
    for name, asset in assets.items():
        require(asset['state'] == 'uploaded' and asset['size'] == (directory / name).stat().st_size and
                asset['digest'] == 'sha256:' + hashes[name], f'GitHub asset verification failed for {name}.')
    return set(hashes) - set(assets)


def publish(directory, version, source, names):
    if stable_version(version) <= latest_version():
        print(f'iTool {version} is already published or superseded.')
        return
    sha = output('git', 'rev-parse', 'HEAD')
    tag = 'v' + version
    require(api('commits/main')['sha'] == sha, 'Release must match the current main branch.')
    hashes = signatures(directory, names)
    require((directory / SUMS).read_text(encoding='ascii') == checksum_text(hashes), 'Staged checksums do not match.')
    hashes.update(signatures(directory, [SUMS]))
    with zipfile.ZipFile(directory / source) as archive:
        require(archive.comment.decode('ascii') == sha, 'Source archive is from another commit.')
    remote = f'https://github.com/{REPO}.git'
    tag_ref = 'refs/tags/' + tag
    refs = dict((ref, commit) for commit, ref in (line.split() for line in
        output('git', 'ls-remote', remote, tag_ref, tag_ref + '^{}').splitlines()))
    require(not refs or refs.get(tag_ref + '^{}', refs.get(tag_ref)) == sha, f'{tag} already points to another commit.')
    notes = ROOT / 'docs/releases' / (version + '.md')
    pages = json.loads(output('gh', 'api', '--paginate', '--slurp', f'repos/{REPO}/releases?per_page=100'))
    drafts = [release for page in pages for release in page if release['tag_name'] == tag]
    require(len(drafts) <= 1, f'Multiple releases exist for {tag}.')
    if not drafts:
        # Let gh attach assets directly to the new draft. The releases list can lag creation.
        run('gh', 'release', 'create', tag, '--repo', REPO, '--draft', '--target', sha,
            '--title', 'iTool ' + version, '--notes-file', str(notes),
            *[str(directory / name) for name in sorted(hashes)])
        for attempt in range(8):
            drafts = [release for release in api('releases?per_page=100') if release['tag_name'] == tag]
            if drafts or attempt == 7:
                break
            time.sleep(2)
    require(len(drafts) == 1, f'Could not find the draft for {tag}.')
    release, = drafts
    require(release['draft'] and not release['prerelease'] and release['target_commitish'] == sha,
            f'Existing release for {tag} is not a draft for this commit.')
    missing = check_assets(release, directory, hashes)
    if missing:
        run('gh', 'release', 'upload', tag, '--repo', REPO, *[str(directory / name) for name in sorted(missing)])
    draft = api('releases/' + str(release['id']))
    require(not check_assets(draft, directory, hashes), 'The draft is missing release assets.')
    require(api('commits/main')['sha'] == sha, 'Main advanced while the draft was being uploaded.')
    require(stable_version(version) > latest_version(), 'A newer stable release is already published.')
    run('gh', 'release', 'edit', tag, '--repo', REPO, '--draft=false', '--latest')
    latest = api('releases/latest')
    require(latest['tag_name'] == tag and not latest['draft'] and not latest['prerelease'] and
            not check_assets(latest, directory, hashes), 'Latest release verification failed.')
    require(output('git', 'ls-remote', remote, tag_ref, tag_ref + '^{}').splitlines()[-1].split()[0] == sha,
            'The published tag did not match the build commit.')
    print(latest['html_url'])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    commands.add_parser('plan')
    stage_parser = commands.add_parser('stage')
    for path in ('directory', 'mac_zip', 'apple_dir', 'windows_exe'):
        stage_parser.add_argument(path, type=Path)
    commands.add_parser('publish').add_argument('directory', type=Path)
    args = parser.parse_args()
    version = read_version()
    notes = ROOT / 'docs/releases' / (version + '.md')
    require(notes.is_file(), f'Missing release notes: {notes.relative_to(ROOT)}')
    if args.command == 'plan':
        if stable_version(version) > latest_version():
            print(version)
        return
    source = f'iTool.Source.{version}.zip'
    names = [MAC, WINDOWS, WINDOWS_ZIP, *APPLE, source]
    if args.command == 'stage':
        stage(args.directory.resolve(), args.mac_zip, args.apple_dir, args.windows_exe, version, source, names)
    else:
        publish(args.directory.resolve(), version, source, names)


if __name__ == '__main__':
    main()
