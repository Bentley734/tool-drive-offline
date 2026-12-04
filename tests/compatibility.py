"""Check upgrade-sensitive identities/assets against the audited git baseline."""
from pathlib import Path
import json
import plistlib
import re
import os
import subprocess
import hashlib

root = Path(__file__).resolve().parents[1]
# Fixed pre-upgrade baseline: checks must remain valid after the development commit.
BASELINE = 'cd9a0409f00925f555e6dfc5cb6d659451582dd9'
def baseline(path):
    return subprocess.check_output(['git', 'show', BASELINE + ':' + path], cwd=root)
files = subprocess.check_output(['git', 'ls-tree', '-r', '--name-only', '-z', BASELINE], cwd=root).decode().split('\0')
protected = [p for p in files if p and ('icon' in p.lower() or p.endswith('catalog.json'))]
icon_controller = 'macOS App/AppIconController.swift'
protected.remove(icon_controller)
for path in protected:
    # Preserve tracked icon definitions, artwork, and catalog IDs.
    current = os.readlink(root / path).encode() if (root / path).is_symlink() else (root / path).read_bytes()
    assert current == baseline(path), path
old_icons = baseline(icon_controller)
new_icons = (root / icon_controller).read_bytes()
assert old_icons.split(b'    static var selectedID:')[0] == new_icons.split(b'    static var selectedID:')[0]
assert old_icons.split(b'    static func restore()')[1] == new_icons.split(b'    static func restore()')[1]
for platform in ['iOS App', 'tvOS App']:
    path = platform + '/Info.plist'
    old, new = map(plistlib.loads, [baseline(path), (root / path).read_bytes()])
    old.pop('CFBundleDisplayName'); new.pop('CFBundleDisplayName')
    assert old == new, path
    project = next((root / platform).glob('*.xcodeproj/project.pbxproj'))
    scrub = lambda s: re.sub(r'(MARKETING_VERSION|CURRENT_PROJECT_VERSION) = "[^"]+"', r'\1 = "VERSION"', s)
    current_project = project.read_text()
    # tvOS copies these shared resources from their real files so the app is
    # installable outside the source tree. Require the same resource and file ID.
    if platform == 'tvOS App':
        tv_resources = {
            'DDC8C1E4344A54CAB15B6C7B': '../iOS App/Resources/ThemeArt',
            '904B9D266A6A400494BC2E98': '../macOS App/Themes/Wallpapers',
            '45315392E2648C58D500CF8C': '../macOS App/Themes/glass-wallpapers.json',
            '9DCEE3BE1071FC197DFFDC15': '../catalog.json',
            '67A2821470D64CF75C7D788D': '../NOTICE.md',
        }
        for resource_id, direct_path in tv_resources.items():
            name = Path(direct_path).name
            assert (root / platform / 'Resources' / name).resolve(strict=True) == (root / platform / direct_path).resolve(strict=True), name
            line = next(line for line in current_project.splitlines() if line.startswith(resource_id + ' = {isa = PBXFileReference;'))
            direct_reference = f'path = "{direct_path}"; sourceTree = SOURCE_ROOT;'
            assert direct_reference in line, name
            original_reference = f'path = "{name}"; sourceTree = "<group>";'
            current_project = current_project.replace(line, line.replace(direct_reference, original_reference), 1)
    # Allow only the listed source and build entries for added features.
    discovery_paths = ['Shared/LaunchUpdates.swift', 'Shared/Discovery.swift', 'App/DiscoveryView.swift' if platform == 'iOS App' else 'Shared/DiscoveryView.swift']
    if platform == 'iOS App':
        discovery_paths += ['Shared/StudioOffline.swift', 'Shared/StudioOfflineLibrary.swift', 'Shared/StudioArtwork.swift', 'App/StudioArtworkView.swift',
                            'Shared/ToolDriveReviewSession.swift', 'Shared/ToolDriveReviewEditor.swift',
                            'App/RecordingReviewView.swift', '../Shared/tool-drive-review.js']
    else:
        discovery_paths += ['App/TVReviewService.swift', 'App/TVRecordingReviewView.swift']
    for source_path in discovery_paths:
        file_id = hashlib.sha1((platform + source_path + 'file').encode()).hexdigest()[:24].upper()
        build_id = hashlib.sha1((platform + source_path + 'build').encode()).hexdigest()[:24].upper()
        file_type = 'sourcecode.javascript' if source_path.endswith('.js') else 'sourcecode.swift'
        expected_file = f'{file_id} = {{isa = PBXFileReference; lastKnownFileType = {file_type}; path = "{source_path}"; sourceTree = SOURCE_ROOT; }};\n'
        expected_build = f'{build_id} = {{isa = PBXBuildFile; fileRef = {file_id}; }};\n'
        assert current_project.count(expected_file) == 1 and current_project.count(expected_build) == 1, project
        current_project = current_project.replace(expected_file, '').replace(expected_build, '')
        current_project = current_project.replace(file_id + ', ', '').replace(build_id + ', ', '')
    current_project = re.sub(r'objects = \{\n+', 'objects = {\n', current_project, count=1)
    assert scrub(current_project) == scrub(baseline(str(project.relative_to(root))).decode()), project
# Keep download manifests and release verification compatible with existing installs.
for path in ['macOS App/Updates.swift', 'iOS App/App/MobileLibrary.swift']:
    assert (root / path).read_bytes() == baseline(path), path

def remove_span(source, start_marker, end_marker):
    start = source.index(start_marker)
    end = source.index(end_marker, start)
    return source[:start] + source[end:]

# Only the desktop inventory and its read-side error classification change.
mac_library = 'macOS App/LibraryController.swift'
def without_mac_inventory(source):
    if b'struct LibraryCoverage {' in source:
        source = remove_span(source, b'struct LibraryCoverage {', b'enum LibraryError:')
        source = source.replace(b'    private(set) var coverage = LibraryCoverage.unavailable\n', b'')
    source = remove_span(source, b'    func scanLibrary(', b'    func listEntries(')
    return remove_span(source, b'    private func readEntry(', b'    private static func isValidDate(')
assert without_mac_inventory((root / mac_library).read_bytes()) == without_mac_inventory(baseline(mac_library)), mac_library
win_library = 'Windows App/WindowsMediaLibrary.cs'
def without_win_inventory(source):
    source = remove_span(source, b'        static Recording ReadRecording(', b'        void PlayLibrary(')
    return source.replace(b'            if (action == "coverage") { PublishLibrary(readOnly: true); return; }\n', b'')
assert without_win_inventory((root / win_library).read_bytes()) == without_win_inventory(baseline(win_library)), win_library
mac_update = 'macOS App/UpdateController.swift'
old_mac_update = baseline(mac_update)
new_mac_update = (root / mac_update).read_bytes()

# Catalog scheduling and consent are separate from parsing, archive verification and installation.
catalog_check = old_mac_update.split(b'    func startAppUpdate()')[0]
catalog_check = catalog_check.replace(b'if let operation = catalogOperation { operation.cancel(); return }',
                                      b'guard catalogOperation == nil else { return }')
assert new_mac_update.split(b'    func makeAppUpdater()')[0].replace(b'                        self.cancelLiveAlbum()\n', b'') == catalog_check
for prefix in [b'let data = try operation.fetch(', b'let archive = try operation.fetch(',
               b'let candidate = try AppUpdate.stage(', b'let installedTeam = ', b'if let installedTeam = ']:
    def matching_line(source):
        return next(line.strip() for line in source.splitlines() if line.strip().startswith(prefix))
    assert matching_line(new_mac_update) == matching_line(old_mac_update), prefix
assert b'try AppUpdate.parse(data, current: version)' in new_mac_update

def mac_install_body(source):
    start = source.index(b'let installed = Bundle.main.bundleURL')
    end = source.index(b'try process.run(); NSApp.terminate(nil)', start)
    body = [line.strip() for line in source[start:end].splitlines()]
    # The installation lock and helper arguments postdate the baseline.
    helper = next(i for i, line in enumerate(body) if line.startswith(b'let process = Process()'))
    io = next(i for i, line in enumerate(body) if line.startswith(b'process.standardInput'))
    return body[:helper] + body[io:]
assert mac_install_body(new_mac_update) == mac_install_body(old_mac_update), mac_update
assert new_mac_update.split(b'    func javascriptJSON')[1] == old_mac_update.split(b'    func javascriptJSON')[1]
win_update = 'Windows App/AppUpdates.cs'
old_update, new_update = baseline(win_update), (root / win_update).read_bytes()
def update_checks(source):
    start = source.index(b'        private static async Task<string> FetchMetadataAsync(')
    end = source.index(b'        private static void StartUpdatedApp(', start)
    return source[start:end]
assert update_checks(new_update) == update_checks(old_update), win_update
update_identity = rb'private const string (?:ApiUrl|ProjectUrl|AssetName) = "[^"]+";'
assert re.findall(update_identity, new_update) == re.findall(update_identity, old_update), win_update
# Plex additions share live file recognition and add separate studio/coverage
# routing. Continue comparing the rest, including credential and playback code.
win_plex = 'Windows App/WindowsMediaPlex.cs'
current = (root / win_plex).read_text()
old_plex = baseline(win_plex).decode()
current = current.replace('            public string date, album, identity;\n', '            public string album, identity;\n')
match_end = '        static PlexMatch Best('
old_match = old_plex.index('        static List<Candidate> Candidates(')
new_match = current.index('        static readonly Regex ArchiveTrackName')
current = current[:new_match] + old_plex[old_match:old_plex.index(match_end, old_match)] + current[current.index(match_end, new_match):]
current = current.replace('                             .Where(PlayablePlexGroup)\n',
                          '                             .Where(g => g.Count > 0 && g.Count <= 250 &&\n'
                          '                                         g.Select(x => x.track.number).Distinct().Count() == g.Count)\n')
current = current.replace(
    '            string action = Str(p, "action");\n'
    '            if (action == "coverage") { await ScanPlexCoverage(p); return; }\n'
    '            if (action == "cancelCoverage") { CancelPlexCoverage(Num(p, "requestId")); return; }\n'
    '            bool first = !initialized;\n'
    '            InitPlex();\n',
    '            bool first = !initialized;\n'
    '            InitPlex();\n'
    '            string action = Str(p, "action");\n')
for indent in (12, 20):
    current = current.replace('\n' + ' ' * indent + 'InvalidatePlexCoverage();\n', '\n')
current = current.replace('                    if (selectedSection != id) InvalidatePlexCoverage();\n', '')
current = current.replace('            if (action.StartsWith("studio", StringComparison.Ordinal)) { await StudioAction(p, request); return; }\n', '')
current = current.replace('                else if (action == "connect")\n                {\n                    ResetStudio();\n                    await Authorize(token);\n                }', '                else if (action == "connect")\n                    await Authorize(token);')
current = current.replace('                    ResetStudio();\n', '')
current = current.replace('                    var studioPreferences = plexPrefs.Where(kv => kv.Key.StartsWith("studio.", StringComparison.Ordinal)).ToArray();\n', '')
current = current.replace('                    foreach (var kv in studioPreferences) plexPrefs[kv.Key] = kv.Value;\n', '')
current = current.replace('                StudioState();\n', '')
assert current == old_plex, 'Live Windows Plex and credential implementation'
plex_path = 'macOS App/PlexService.swift'
old_plex = baseline(plex_path).decode()
new_plex = (root / plex_path).read_text()
# The Keychain access policy can change while preserving the existing items and parser.
assert old_plex.split('protocol PlexCredentialStore', 1)[0] == new_plex.split('enum PlexCredentialAccessError', 1)[0]
assert old_plex.split('private func baseQuery', 1)[1].split('final class PlexService', 1)[0] == (
    new_plex.split('private func baseQuery', 1)[1].split('final class PlexService', 1)[0]
), 'Apple Keychain query and live parser'
for key in ('service', 'accountKey', 'serverKeyPrefix'):
    pattern = rf'let {key} = "([^"]+)"'
    old_key = re.findall(pattern, old_plex)
    assert len(old_key) == 1 and re.findall(pattern, new_plex) == old_key, f'Apple Keychain {key}'
assembly = (root / 'Windows App/AssemblyInfo.cs').read_text()
assert 'AssemblyTitle("Tool Drive Offline")' in assembly
assert 'AssemblyProduct("Tool Drive Offline")' in assembly
old_index = baseline('index.html').decode()
new_index = (root / 'index.html').read_text()
assert set(re.findall(r"localStorage\.(?:getItem|setItem)\('([^']+)'",old_index)) == set(re.findall(r"localStorage\.(?:getItem|setItem)\('([^']+)'",new_index))
print(f'PASS compatibility: {len(protected)} icon/catalog files, Apple identities, bookmark keys, credential/download/update implementations')
