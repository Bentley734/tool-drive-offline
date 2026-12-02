"""Add the Windows host interface to the shared desktop catalog at build time."""
import json
from pathlib import Path
import re
import shutil
import struct


def replace_once(page, original, replacement):
    if page.count(original) != 1:
        raise ValueError(f'Desktop catalog integration point changed: {original[:90]}')
    return page.replace(original, replacement, 1)


def package_icons(source: Path, output: Path):
    icons = output / 'icons'
    shutil.copytree(source / 'Icons', icons, dirs_exist_ok=True)
    for choice in json.loads((output / 'catalog-logos.json').read_text(encoding='utf-8')):
        icon_id = choice['id']
        if not re.fullmatch(r'[a-z0-9-]{1,40}', icon_id):
            raise ValueError(f'Invalid app icon ID: {icon_id}')
        icon = icons / (icon_id + '.ico')
        if icon.exists():
            continue
        png = (output / 'AppIcons' / (icon_id + '.png')).read_bytes()
        if png[:8] != b'\x89PNG\r\n\x1a\n' or struct.unpack_from('>II', png, 16) != (256, 256):
            raise ValueError(f'Expected 256 × 256 PNG for app icon {icon_id}')
        # An ICO directory uses zero to represent a 256-pixel dimension.
        directory = struct.pack('<HHHBBBBHHII', 0, 1, 1, 0, 0, 0, 0, 1, 32, len(png), 22)
        icon.write_bytes(directory + png)


def render_windows(page, source: Path, output: Path):
    text = lambda name: (source / name).read_text(encoding='utf-8')
    script = lambda name: '<script>' + text(name) + '</script>'
    # The renderer may contact only its two WebView2 virtual hosts. Audio URLs
    # are opaque tickets; archive URLs and Plex credentials live outside the page.
    for original, replacement in [
        ("img-src file: data:", "img-src 'self' data:"),
        ("connect-src 'none'", "connect-src 'self' https://media.tooldrive.invalid"),
        ("media-src 'none'", "media-src 'self' https://media.tooldrive.invalid"),
        ("e.metaKey&&e.key.toLowerCase()==='f'", "e.ctrlKey&&e.key.toLowerCase()==='f'"),
        ('window.webkit.messageHandlers.updates.postMessage(action)', "window.toolWindows.send('updates', action)"),
        ('<meta name="description" content="An offline, metadata-only Tool show catalog. Filter recording sound ratings and find your next listen in Plexamp.">',
         '<meta name="description" content="Browse the TOOL concert archive, stream recordings and play your library.">'),
        ('<title>iTool · Offline listening index</title>', '<title>iTool</title><link rel="icon" href="icons/multicolor.ico">'),
        ('<button id="refresh-library">', '<button id="import-audio">Import audio…</button><button id="refresh-library">'),
        ("      if (savedSourceIDs.has(sourceID)) {",
         """      addSourceButton(row, 'Import original…', () => {
        bridge('library', {action: 'import', ...payload});
      }, {title: 'Import the original audio files or ZIP for this recording'});
      if (savedSourceIDs.has(sourceID)) {"""),
        ('return `<article class="show-row"><div class="date-cell mono">',
         '''if (window.windowsColumns.active) return window.windowsColumns.row(s, b, row.rating, total, location(s), saveButton(s));
return `<article class="show-row"><div class="date-cell mono">'''),
        ('<div id="list-head" class="list-head"', '<div id="windows-columns-scroll"><div id="windows-column-headers" hidden></div><div id="list-head" class="list-head"'),
        ('<div id="show-list"></div><div id="pagination"', '<div id="show-list"></div></div><div id="pagination"'),
        ("function readFilters(){", "window.renderWindowsRows = () => render(false);\nfunction readFilters(){"),
        ('</head>', '<style>' + text('windows.css') + '</style><!--windows-initial--></head>'),
    ]:
        page = replace_once(page, original, replacement)
    page = replace_once(page, '<!--platform-settings-controls-->', text('windows-appearance.html'))
    page = page.replace('on this Mac', 'on this PC').replace('from this Mac', 'from this PC')
    page = page.replace('-apple-system,BlinkMacSystemFont', '"Segoe UI",system-ui').replace('-apple-system, BlinkMacSystemFont', '"Segoe UI", system-ui')
    first_script = page.index('<script>')
    page = page[:first_script] + script('windows-bridge.js') + script('windows-columns.js') + page[first_script:]
    page = replace_once(page, '<script>(() => {\n  const themePicker =', script('windows-player.js') + script('windows-services.js') +
                        '<script>(() => {\n  const themePicker =')
    page = replace_once(page, '<!--platform-settings-init-->', script('windows-appearance.js'))
    package_icons(source, output)
    return page
