"""Assemble the bundled desktop catalog without changing the standalone browser edition."""
import argparse
from pathlib import Path
from xml.etree import ElementTree
import base64
from html import escape
import json
import shutil
import sys
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('root', type=Path)
parser.add_argument('output', type=Path)
parser.add_argument('--windows', action='store_true')
args = parser.parse_args()
root, output = args.root.resolve(), args.output.resolve()
output.mkdir(parents=True, exist_ok=True)
html = (root / 'index.html').read_text(encoding='utf-8')
visualizers = json.loads((root / 'macOS App/visualizers.json').read_text())
assert 4 <= len(visualizers) <= 30 and len({p['id'] for p in visualizers}) == len(visualizers)
assert [p['id'] for p in visualizers[:4]] == ['ember','tidal','prism','tunnel']
assert all(p['renderer'] in ['flame','tunnel','geometry'] and p['id'].isascii() and p['id'].isalnum() for p in visualizers)
shutil.copyfile(root / 'macOS App/visualizers.json', output / 'visualizers.json')
replacements = {
    "img-src data:;": "img-src file: data:;",
    "localStorage.getItem('tool-offline-saved-v1')": "window.toolMac.load()",
    "localStorage.setItem('tool-offline-saved-v1',JSON.stringify([...saved]))": "window.toolMac.save(JSON.stringify([...saved]))",
    "async function copyText(text){": "async function copyText(text){if(window.toolMac){window.toolMac.copy(text);toast('Copied. Paste into Plexamp search.');return;}",
    'Your saved shows stay in this browser.': 'Your saved shows stay on this Mac.',
    'Metadata only. No audio, playback, or download links.': 'Catalog works offline. Streaming, downloads, and Plex are optional.',
    'This catalog contains metadata only. Your saved shows stay on this Mac.': 'Catalog metadata is bundled offline. Your saved shows stay on this Mac.',
    'Segoe UI,Arial,sans-serif': '-apple-system,BlinkMacSystemFont,Arial,sans-serif',
}
for before, after in replacements.items():
    assert before in html, f'Missing integration point: {before}'
    html = html.replace(before, after)
find_shortcut = """window.findCatalog = () => {
  if(document.querySelector('dialog[open]') || !$('settings-panel').hidden)return false;
  if(!$('posters-panel').hidden){
    const input = !$('poster-review-body').hidden ? $('poster-show-search') : $('poster-filter');
    (input.offsetWidth ? input : $('poster-pick-folder')).focus();
  }else if(!$('live-albums-panel').hidden){
    $('live-albums-choices').querySelector('[aria-pressed="true"]')?.focus();
  }else if(!$('studio-panel').hidden){
    $('studio-query').focus();
  }else if(!$('history-panel').hidden){
    $('history-filter').focus();
  }else if($('discover-panel').hidden){
    $('search').focus();
  }else{
    $('song-explorer').open=true;
    $('explorer-query').focus();
  }
  return true;
};
document.addEventListener('keydown',e=>{
  if(e.metaKey&&e.key.toLowerCase()==='f'&&window.findCatalog())e.preventDefault();
});
"""
html = html.replace("render();\n})();", find_shortcut + "render();\n})();")
html = html.replace('Offline catalog', 'Available offline')
html = html.replace('Find your next<br>live listen.', 'Find your next live listen.')
html = html.replace('window.CATALOG = ', 'window.CATALOG = window.toolMac.catalog || ', 1)
html = html.replace('const catalog = window.CATALOG', 'let catalog = window.CATALOG').replace('const shows = catalog.shows;', 'let shows = catalog.shows;')
start = html.index('for(const show of shows)')
end = html.index('let explorerLimit = ', start)
initialization = html[start:end]
html = html[:start] + 'function initializeCatalog(){' + initialization + '}\ninitializeCatalog();\n' + html[end:]
apply = """
window.itoolOpenPosterShow = id => openShow(id, document.activeElement);
window.applyMacCatalog = candidate => {
  const ids=['search','minimum-rating','rating-mode','year-from','year-to','source-status','recording-type','sort'];
  const values=Object.fromEntries(ids.map(id=>[id,$(id).value]));
  catalog=candidate; shows=candidate.shows; window.CATALOG=candidate;
  initializeCatalog();
  for(const id of ids){$(id).value=values[id]; if($(id).selectedIndex===-1)$(id).selectedIndex=0;}
  render(false); if(currentShowId!==null)renderDetail(currentShowId);
  window.itoolCoverageCatalogChanged?.();
  window.itoolLiveAlbumsCatalogChanged?.();
  document.dispatchEvent(new Event('itool-posters-catalog'));
};
"""
html = html.replace('function readFilters()', apply + 'function readFilters()', 1)
updates = '<section class="updates" aria-label="Updates">' + ''.join(
    f'<div class="update-card" id="{kind}-card"><span class="update-icon" aria-hidden="true">{icon}</span><div class="update-info"><span class="update-label">{label}</span><span class="update-status" id="{kind}-status" role="status">Ready to check</span></div><button id="{kind}-update">Check now</button></div>'
    for kind, icon, label in [('catalog','↻','Catalog updates'),('app','↓','App updates')]) + '</section>'
html = html.replace('<div class="workspace">', updates + '<div class="workspace">', 1)

mac = root / 'macOS App'
logo_root = root / 'iOS App/Resources/ThemeArt'
logo_choices = json.loads((logo_root / 'catalog-logos.json').read_text(encoding='utf-8'))
assert [p['id'] for p in logo_choices[:2]] == ['classic', '2006']
assert len({p['id'] for p in logo_choices}) == len(logo_choices)
shutil.copyfile(logo_root / 'catalog-logos.json', output / 'catalog-logos.json')
# Build the two reusable marks once. Both use the ink color of their surface.
logo = ElementTree.parse(mac / 'Themes/tool-logo.svg').getroot()
view_box = logo.attrib['viewBox']
width, height = view_box.split()[2:]
path = logo.find('{*}path').attrib['d']
logo_2006 = base64.b64encode((mac / 'Themes/tool-logo-2006.png').read_bytes()).decode('ascii')
# The 2006 mark is the supplied raster alpha, trimmed to its 930 x 216 ink box.
sprite = ('<svg class="brand-symbols" aria-hidden="true" focusable="false" width="0" height="0">'
          f'<symbol id="tool-logo" viewBox="{view_box}"><path fill="currentColor" fill-rule="evenodd" '
          f'clip-rule="evenodd" d="{path}"/></symbol>'
          '<mask id="tool-2006-alpha" maskUnits="userSpaceOnUse" maskContentUnits="userSpaceOnUse" '
          'x="0" y="0" width="930" height="216" style="mask-type:alpha">'
          f'<image href="data:image/png;base64,{logo_2006}" width="930" height="216"/></mask>'
          '<symbol id="tool-logo-2006" viewBox="0 0 930 216">'
          '<rect width="930" height="216" fill="currentColor" mask="url(#tool-2006-alpha)"/></symbol></svg>')
# Restore recovered artwork byte-for-byte, keeping the two legacy symbols intact.
import struct
extra_symbols = ''
for choice in logo_choices[2:]:
    image = (logo_root / 'Logos' / ('logo-' + choice['id'] + '.png')).read_bytes()
    assert image[:8] == b'\x89PNG\r\n\x1a\n'
    w, h = struct.unpack('>II', image[16:24])
    encoded = base64.b64encode(image).decode('ascii')
    extra_symbols += f'<symbol id="tool-logo-{escape(choice["id"])}" viewBox="0 0 {w} {h}"><image href="data:image/png;base64,{encoded}" width="{w}" height="{h}" preserveAspectRatio="xMidYMid meet"/></symbol>'
sprite = sprite.replace('</svg>', extra_symbols + '</svg>')
mark = (f'<svg class="tool-logo" role="img" aria-label="TOOL" focusable="false" viewBox="0 0 {width} {height}">'
        '<use href="#tool-logo" width="100%" height="100%"></use></svg>')
wordmark = '<span class="wordmark">iTool</span>'
assert html.count(wordmark) == 1, 'Expected the toolbar brand'
html = html.replace('<body>', '<body>' + sprite, 1)
html = html.replace(wordmark, '<span class="wordmark">' + mark + '</span>')

themes = ['front-row', 'night-shift', 'graphite', 'laser-grid', 'oled-black']
pictures = ['blue-silhouette', 'governors-ball']
manifest = mac / 'Themes/glass-wallpapers.json'
wallpapers = json.loads(manifest.read_text(encoding='utf-8'))
wallpaper_options = ''.join(
    f'<option value="{item["id"]}">{escape(item["title"])}</option>' for item in wallpapers
)
artwork = {
    'blue-silhouette': 'blue-silhouette.jpg',
    'governors-ball': 'governors-ball.jpg',
    'laser-grid': 'laser-grid.jpg',
}


def options(choices):
    return ''.join('<option value="{}">{}</option>'.format(value, "OLED Black" if value == "oled-black" else value.replace('-', ' ').title())
                   for value in choices)


logo_options = ''.join(f'<option value="{escape(choice["id"])}">{escape(choice["title"])}</option>'
                       for choice in logo_choices)
legacy_icons = ['multicolor', 'classic', '2006']
icon_choices = sorted(logo_choices, key=lambda choice: legacy_icons.index(choice['id']) if choice['id'] in legacy_icons else len(legacy_icons))
app_icon_options = ''.join(f'<option value="{escape(choice["id"])}">{escape(choice["title"])}</option>'
                           for choice in icon_choices)
app_icons = output / 'AppIcons'
app_icons.mkdir(exist_ok=True)
for choice in icon_choices:
    if choice['id'] not in legacy_icons:
        filename = choice['id'] + '.png'
        shutil.copyfile(root / 'Shared/AppIcons' / filename, app_icons / filename)
picker = (
    '<div class="topbar-tools"><button id="show-library" aria-haspopup="dialog">Library</button>'
    '<button id="show-plex" aria-haspopup="dialog">Plex</button>'
    '<button id="show-updates" aria-haspopup="dialog" hidden>Updates</button>'
    '<button id="show-appearance" type="button">Settings</button>'
    '<span class="offline">Available offline</span></div>'
)
settings = (
    '<div id="settings-panel" class="settings-page" role="tabpanel" aria-labelledby="settings-tab" hidden>'
    '<header class="settings-heading"><h1>Settings</h1></header><div class="settings-content"></div>'
    '<div id="settings-source-controls" hidden>'
    '<div class="theme-picker">'
    '<label for="theme-choice">Theme</label>'
    f'<select id="theme-choice">{options(themes)}</select></div>'
    '<template id="glass-theme-option"><option value="liquid-glass">Liquid Glass</option></template>'
    '<div class="theme-picker"><label for="logo-choice">Header logo</label>'
    f'<select id="logo-choice">{logo_options}</select></div>'
    '<div class="theme-picker"><label for="hero-logo-choice">Hero logo</label>'
    f'<select id="hero-logo-choice">{logo_options}</select></div>'
    '<div class="theme-picker" id="picture-picker" hidden>'
    '<label for="picture-choice">Picture</label>'
    f'<select id="picture-choice">{options(pictures)}</select></div>'
    '<div class="theme-picker" id="glass-wallpaper-control" hidden><label for="glass-wallpaper-picker">Wallpaper</label>'
    f'<select id="glass-wallpaper-picker" aria-label="Liquid Glass wallpaper">{wallpaper_options}'
    '<option value="shuffle">Shuffle</option></select></div>'
    '<label class="glass-choice" id="liquid-glass-control" hidden>'
    '<input id="liquid-glass-choice" type="checkbox" switch role="switch">Liquid Glass</label>'
    f'<select id="app-icon-choice">{app_icon_options}</select>'
    '<!--platform-settings-controls--></div></div>'
)
badge = '<span class="offline">Available offline</span>'
assert html.count(badge) == 1, 'Expected the Mac toolbar'
html = html.replace(badge, picker)
desktop_tabs = (
    '<button id="live-albums-tab" type="button" role="tab" aria-controls="live-albums-panel" aria-selected="false" tabindex="-1">Live Albums</button>'
    '<button id="studio-tab" type="button" role="tab" aria-controls="studio-panel" aria-selected="false" tabindex="-1">Studio Albums</button>'
    '<button id="posters-tab" type="button" role="tab" aria-controls="posters-panel" aria-selected="false" tabindex="-1">Poster Wall</button>'
    '<button id="history-tab" type="button" role="tab" aria-controls="history-panel" aria-selected="false" tabindex="-1">History</button>'
    '<button id="settings-tab" type="button" role="tab" aria-controls="settings-panel" aria-selected="false" tabindex="-1">Settings</button>'
)
html = html.replace('<!--desktop-settings-tab-->', desktop_tabs, 1)
desktop_panels = ''.join((mac / name).read_text(encoding='utf-8') for name in ('live-albums.html', 'studio.html', 'poster-wall.html', 'listening-history.html'))
html = html.replace('<!--desktop-settings-panel-->', desktop_panels + settings, 1)
explorer = '<details id="song-explorer">'
assert html.count(explorer) == 1, 'Expected the Discover song explorer'
html = html.replace(explorer, (mac / 'recording-coverage.html').read_text(encoding='utf-8') + explorer, 1)

# Front Row and Laser Grid retain their embedded photo templates.
gallery = []
image_types = {'.jpg': 'image/jpeg', '.svg': 'image/svg+xml'}
for name, filename in artwork.items():
    mime = image_types[Path(filename).suffix]
    encoded_art = base64.b64encode((mac / 'Themes' / filename).read_bytes()).decode('ascii')
    gallery.append(
        f'<template id="art-{name}"><img class="theme-art" alt="" '
        f'src="data:{mime};base64,{encoded_art}"></template>'
    )
html = html.replace('</header>', '</header>' + ''.join(gallery), 1)
stylesheets = ['mac.css', 'Themes/themes.css', 'Themes/front-row.css',
               'Themes/night-shift.css', 'Themes/laser-grid.css', 'Themes/liquid-glass.css',
               'Themes/glass-theme.css']
styles = '\n'.join((mac / filename).read_text(encoding='utf-8') for filename in stylesheets)
# Each wallpaper loads from the app bundle only when its selector matches.
wallpaper_dir = output / 'Wallpapers'
wallpaper_dir.mkdir(exist_ok=True)
shutil.copyfile(manifest, output / manifest.name)
glass_selector = ':root[data-theme="liquid-glass"][data-liquid-glass="true"]'
for item in wallpapers:
    filename = item['file']
    shutil.copyfile(mac / 'Themes/Wallpapers' / filename, wallpaper_dir / filename)
    styles += (f'\n{glass_selector}[data-glass-wallpaper="{item["id"]}"] {{'
               f'--glass-wallpaper-image: url("Wallpapers/{filename}"); }}')
html = html.replace('</style>', '</style><style>' + styles + '</style>', 1)
html = html.replace('<h1>Find your next live listen.</h1>',
                    '<h1>Find your next live listen.</h1><div class="theme-meta">'
                    '<span class="theme-total"></span><span class="theme-years"></span></div>', 1)
html = html.replace('<div class="search-wrap">', '<h2 class="theme-catalog-heading">Catalog</h2><div class="search-wrap">', 1)
source_card = '<article class="source-card${matches?\'\':\' unmatched\'}">'
source_card_with_identity = (
    '<article class="source-card${matches?\'\':\' unmatched\'}" '
    'data-source-id="${escapeHtml(src.id)}" data-show-id="${escapeHtml(show.id)}" '
    'data-show-date="${escapeHtml(show.date)}" data-show-venue="${escapeHtml(show.venue||\'\')}" '
    'data-source-version="${escapeHtml(src.version||\'\')}" data-source-status="${escapeHtml(src.status||\'\')}">'
)
assert html.count(source_card) == 1, 'Expected the recording source card renderer'
html = html.replace(source_card, source_card_with_identity, 1)
player = (
    '<section class="mac-player" id="mac-player" aria-label="Audio player" hidden>'
    '<div class="mac-player-main">'
    '<div class="mac-player-identity"><img id="mac-player-artwork" alt="Local album cover" width="64" height="64" style="object-fit:contain;flex-shrink:0" hidden>'
    '<div class="mac-player-copy"><strong id="mac-player-title">Nothing playing</strong>'
    '<span id="mac-player-context">Choose Stream from a recording source.</span>'
    '<span class="mac-player-status" id="mac-player-status" role="status" hidden></span></div></div>'
    '<div class="mac-player-controls" aria-label="Playback controls">'
    '<button id="mac-player-previous" aria-label="Previous track">‹</button>'
    '<button class="mac-player-toggle" id="mac-player-toggle" aria-label="Play">▶</button>'
    '<button id="mac-player-next" aria-label="Next track">›</button></div>'
    '<div class="mac-player-timeline"><span class="mono" id="mac-player-elapsed">0:00</span>'
    '<input id="mac-player-seek" type="range" min="0" max="0" step="1" value="0" aria-label="Playback position">'
    '<span class="mono" id="mac-player-duration">0:00</span></div>'
    '<div class="mac-player-tools"><button id="mac-player-eq" aria-label="Equalizer" '
    'aria-controls="mac-eq-panel" aria-expanded="false">EQ</button>'
    '<button id="mac-player-visualizer" aria-expanded="false" '
    'aria-controls="mac-visualizer">Visualizer</button><button id="mac-player-tracklist" aria-expanded="false" '
    'aria-controls="mac-tracklist-panel">Tracklist</button>'
    '<button id="mac-player-close" aria-label="Close player">×</button></div></div>'
    '<section class="mac-tracklist-panel" id="mac-tracklist-panel" aria-labelledby="mac-tracklist-title" hidden>'
    '<div class="mac-tracklist-heading"><h2 id="mac-tracklist-title">Tracklist</h2>'
    '<label for="mac-tracklist-position">Position</label>'
    '<select id="mac-tracklist-position" aria-label="Tracklist position">'
    '<option value="left">Left</option><option value="bottom" selected>Bottom</option>'
    '<option value="right">Right</option></select></div>'
    '<div class="mac-player-tracks" id="mac-player-tracks"></div><details id="mac-queue-editor" hidden><summary>Edit upcoming queue</summary><div id="mac-queue-editor-content"></div></details></section></section>'
)
eq_bands = ''.join(
    f'<div class="mac-eq-band"><label for="mac-eq-{key}">{name}</label>'
    f'<input id="mac-eq-{key}" type="range" min="-10" max="10" step="1" value="0">'
    f'<output for="mac-eq-{key}">0 dB</output></div>'
    for key, name in [('bass', 'Bass'), ('mid', 'Mid'), ('treble', 'Treble')]
)
equalizer = (
    '<section id="mac-eq-panel" aria-labelledby="mac-eq-title" hidden>'
    '<header><h2 id="mac-eq-title">Equalizer</h2><button id="mac-eq-close" aria-label="Close equalizer">×</button></header>'
    '<div class="mac-eq-presets" role="group" aria-label="Tone preset">'
    '<button data-eq-preset="flat">Flat</button><button data-eq-preset="bassBoost">Bass Boost</button>'
    '<button data-eq-preset="vocal">Vocal</button><button data-eq-preset="bright">Bright</button></div>'
    + eq_bands +
    '<div class="mac-eq-layer"><button id="mac-eq-magik" aria-pressed="false">Magik</button>'
    '<span>Layer with any preset</span></div><p id="mac-eq-status" role="status" hidden></p></section>'
)
visualizer = (
    '<section id="mac-visualizer" aria-label="Music visualizer" hidden>'
    '<canvas id="mac-visualizer-canvas" role="img" aria-label="Ember Bloom fractal"></canvas>'
    '<canvas id="mac-visualizer-gl-canvas" role="img" aria-label="Infinite Filigree tunnel" hidden></canvas>'
    '<div class="visualizer-toolbar">'
    '<label for="mac-visualizer-preset">Visualizer</label>'
    '<select id="mac-visualizer-preset" aria-label="Visualizer preset">'
    + ''.join('<option value="'+escape(p['id'])+'">'+escape(p['title'])+'</option>' for p in visualizers) + '</select>'
    '<label><input type="checkbox" id="mac-visualizer-low-power">Low power</label>'
    '<button id="mac-visualizer-fullscreen" aria-pressed="false">Full Screen</button>'
    '<button id="mac-visualizer-close" aria-label="Close visualizer" title="Close visualizer">×</button>'
    '</div></section>'
)
library = (
    '<dialog id="library-dialog" aria-labelledby="library-title">'
    '<div class="dialog-top"><div><span class="eyebrow">Offline listening</span>'
    '<h2 id="library-title">Library</h2></div><div class="library-top-actions">'
    '<button id="studio-offline-jump" type="button" aria-controls="studio-offline" hidden>Saved albums</button>'
    '<button id="refresh-library">Refresh</button>'
    '<button class="dialog-close" id="close-library" aria-label="Close library">×</button></div></div>'
    '<div class="dialog-content library-content">'
    '<section aria-labelledby="library-live-title"><h3 id="library-live-title">Saved live recordings</h3>'
    '<p class="library-status" id="library-status" role="status">Loading your library…</p>'
    '<div class="library-downloads" id="library-downloads" aria-live="polite"></div>'
    '<div class="library-list" id="library-list"></div></section>'
    + (mac / 'studio-library.html').read_text(encoding='utf-8')
    + '</div></dialog>'
)
plex = (
    '<dialog id="plex-dialog" aria-labelledby="plex-title">'
    '<div class="dialog-top"><div><span class="eyebrow">Your music library</span>'
    '<h2 id="plex-title">Plex</h2></div><button class="dialog-close" id="close-plex" aria-label="Close Plex">×</button></div>'
    '<div class="dialog-content plex-content">'
    '<p class="plex-privacy">Plex is optional. Connect it to play recordings already in your own library. '
    'Your sign-in and server details stay private on this Mac.</p>'
    '<div class="plex-connection"><div><span class="plex-state-dot" aria-hidden="true"></span>'
    '<strong id="plex-status-title">Not connected</strong><span id="plex-status-message" role="status">Connect when you are ready.</span></div>'
    '<div class="plex-connection-actions"><button class="primary" id="connect-plex">Connect Plex</button>'
    '<button id="disconnect-plex" hidden>Disconnect</button></div></div>'
    '<div id="plex-browser" hidden><section aria-labelledby="plex-live-title"><h3 id="plex-live-title">Live recordings</h3>'
    '<div class="plex-sources"><label for="plex-server">Server</label>'
    '<select id="plex-server" aria-label="Plex server"></select><button id="refresh-plex-servers">Refresh servers</button>'
    '<label for="plex-library">Music library</label><select id="plex-library" aria-describedby="plex-library-status" disabled></select>'
    '<button id="refresh-plex-libraries" disabled>Refresh libraries</button></div>'
    '<p id="plex-library-status" role="status"></p>'
    '<form class="plex-search" id="plex-search-form"><label for="plex-search">Search your library</label>'
    '<div><input id="plex-search" type="search" placeholder="Show date or venue" autocomplete="off" disabled>'
    '<button class="primary" type="submit" id="plex-search-submit" disabled>Search</button></div></form>'
    '<div class="plex-matches" id="plex-matches" aria-live="polite"></div></section>'
    + (mac / 'studio-plex.html').read_text(encoding='utf-8')
    + '</div></div></dialog>'
)
dialog = ('<dialog id="updates-dialog" aria-labelledby="updates-title">'
          '<div class="dialog-top"><h2 id="updates-title">Updates</h2>'
          '<button class="dialog-close" id="close-updates" aria-label="Close updates">×</button>'
          '</div></dialog>')
html = html.replace('<dialog id="show-dialog"', player + visualizer + equalizer + library + plex + dialog + '<dialog id="show-dialog"', 1)
# Supply the same filtered rows and freshly imported totals to the active skin.
for name, original, arguments, hook in [
    ('render', 'renderRows', 'resetPage', 'window.refreshMacTheme?.()'),
    ('renderDetail', 'renderDetailContents', 'id', 'window.refreshNightShift?.(); window.refreshMacLiveActions?.()'),
]:
    anchor = 'function ' + name + '('
    assert html.count(anchor) == 1, 'Expected catalog renderer: ' + name
    wrapper = f'function {name}({arguments}){{{original}({arguments}); {hook};}}\n'
    html = html.replace(anchor, wrapper + f'function {original}(', 1)
html = html.replace('</body>', '<script>window.IToolLogoChoices='+json.dumps(logo_choices)+';window.IToolVisualizerPresets='+json.dumps(visualizers)+';window.IToolWallpapers='+json.dumps(wallpapers)+';</script></body>', 1)
scripts = [mac / 'visualizer-geometry.js', mac / 'Themes/night-shift.js', mac / 'visualizer-art.js', mac / 'visualizer-tunnel.js',
           mac / 'visualizer-tunnel-fallback.js', mac / 'visualizer.js', mac / 'equalizer.js', mac / 'mac.js', mac / 'studio.js', mac / 'field-appearance.js',
           mac / 'recording-coverage-data.js', mac / 'recording-coverage.js', mac / 'live-albums-data.js', mac / 'live-albums.js',
           mac / 'poster-match.js', mac / 'poster-wall.js', mac / 'listening-history-recorder.js', mac / 'listening-history.js']
html = html.replace('</head>', '<style>' + (mac / 'field-appearance.css').read_text(encoding='utf-8') + '\n' +
                    (mac / 'Themes/oled-black.css').read_text(encoding='utf-8') + '</style></head>')
html = html.replace('</body>', ''.join('<script>' + path.read_text(encoding='utf-8') + '</script>' for path in scripts) + '</body>', 1)
desktop_styles = '\n'.join((mac / path).read_text(encoding='utf-8') for path in [
    'settings.css', 'studio.css', 'recording-coverage.css', 'live-albums.css', 'poster-wall.css', 'listening-history.css',
])
html = html.replace('</head>', '<style>' + desktop_styles + '</style></head>', 1)
html = html.replace('</body>', '<!--platform-settings-init--><script>' + (mac / 'settings.js').read_text(encoding='utf-8') + '</script></body>', 1)
html = html.replace('Ratings and catalog details are frozen at this snapshot.', 'Updates refresh this offline snapshot. Your library stays private.')
if args.windows:
    sys.path.insert(0, str(root / 'Windows App'))
    from prepare_windows import render_windows
    html = render_windows(html, root / 'Windows App', output)
(output / 'index.html').write_text(html, encoding='utf-8')
(output / 'catalog.json').write_bytes((root / 'catalog.json').read_bytes())
if not args.windows:
    (output / 'install-update.sh').write_bytes((root / 'macOS App/install-update.sh').read_bytes())
for name in (['NOTICE.md'] if args.windows else ['NOTICE.md', 'README.md']):
    (output / name).write_bytes((root / name).read_bytes())
