function(phase) {
  // CoreWebView2 encodes the return value as JSON; this reports assertion details
  // rather than its generic "null" result for an unhandled JavaScript exception.
  try {
    const id = name => document.getElementById(name);
    const root = document.documentElement;
    function expect(value, text) { if (!value) throw Error(text); }
    function tile(name, value) {
      return id('settings-panel').querySelector(`input[name="setting-${name}"][value="${value}"]`);
    }
    function select(name, value) {
      const radio = tile(name, value);
      expect(radio, 'Settings preview for ' + name + ' ' + value);
      radio.click();
      expect(radio.checked && id(name).value === value, 'Selected preview for ' + name + ' ' + value);
    }
    function checkSearchSpacing() {
      const search = id('search');
      const bounds = search.getBoundingClientRect();
      const glyph = search.parentElement.querySelector('svg').getBoundingClientRect();
      const zoom = bounds.width / search.offsetWidth;
      const inset = parseFloat(getComputedStyle(search).paddingInlineStart) * zoom;
      expect(glyph.width > 0 && bounds.left + inset >= glyph.right + 8 * zoom,
        'Catalog search text starts after its magnifying glass');
    }
    expect(location.href === 'https://archive.tooldrive.invalid/index.html', 'Production application origin');
    expect(typeof chrome.webview.postMessage === 'function' && Array.isArray(window.toolWindowsInitial.saved), 'Native host startup bridge');
    expect(window.CATALOG.shows.length > 1000, 'Bundled catalog');
    expect(root.dataset.theme === (phase === 'first' ? 'liquid-glass' : 'laser-grid'), 'Launch theme');
    expect(id('saved-count').textContent === (phase === 'first' ? '0' : '1'), 'Native saved show migration');
    expect(!id('archive-panel').hidden && id('discover-panel').hidden, 'Initial archive tab');
    expect(!id('show-updates').getClientRects().length && !document.querySelector('.topbar #show-updates, #archive-panel .updates'),
      'Updates stays off the main screen');
    expect(getComputedStyle(root).scrollbarWidth === 'none' && getComputedStyle(id('filters')).scrollbarWidth === 'none',
      'Archive and filter scrollbars are hidden');
    const initialScroll = window.scrollY;
    window.scrollBy(0, 100);
    expect(window.scrollY > initialScroll && !['hidden', 'clip'].includes(getComputedStyle(root).overflowY),
      'Archive still scrolls with its scrollbar hidden');
    window.scrollTo(0, initialScroll);
    checkSearchSpacing();
    const historyBridge = window.toolMac.history;
    const historyActions = [];
    window.toolMac.history = request => historyActions.push(request.action);
    id('history-tab').click();
    window.itoolListeningHistoryState({enabled:false, epoch:'initial', entries:[]});
    expect(!id('history-panel').hidden && !id('history-enabled').checked && id('history-export').disabled, 'History is opt-in');
    id('history-enabled').click();
    expect(historyActions.join(',') === 'status,setEnabled', 'History requests current consent and sends opt-in to the host');
    window.itoolListeningHistoryState({enabled:true, epoch:'enabled', entries:[
      {id:'a', kind:'live', title:'Sober', context:'Shenandoah Downs', playedAt:1700000000000, seconds:40},
      {id:'b', kind:'studio', title:'The Grudge', context:'Lateralus', playedAt:1700000001000, seconds:90}
    ]});
    expect(id('history-live-count').textContent === '1' && id('history-studio-count').textContent === '1' &&
      id('history-time').textContent === '2m 10s' && id('history-list').firstElementChild.textContent.includes('The Grudge'), 'History totals and most recent track');
    id('history-filter').value = 'studio'; id('history-filter').dispatchEvent(new Event('change'));
    expect(id('history-list').children.length === 1 && id('history-list').textContent.includes('The Grudge'), 'History recording-type filter');
    id('history-export').click(); id('history-clear').click();
    expect(historyActions.join(',') === 'status,setEnabled,export' && id('history-clear-dialog').open, 'History export and clear confirmation');
    id('history-clear-dialog').close();
    window.itoolListeningHistoryState({enabled:false, epoch:'reset', entries:[]});
    window.toolMac.history = historyBridge;
    id('archive-tab').click();
    id('search').value = 'Paycom'; id('search').dispatchEvent(new Event('input'));
    id('discover-tab').click();
    expect(id('archive-panel').hidden && !id('discover-panel').hidden && id('discovery-picks').querySelector('[data-open]'), 'Discover tab');
    const scanCoverage = window.itoolScanLibraryCoverage;
    let coverageScans = 0;
    window.itoolScanLibraryCoverage = () => { coverageScans++; };
    id('recording-coverage').open = true;
    id('coverage-scan').click();
    expect(coverageScans === 1, 'Recording coverage scan control');
    const coveredShow = window.CATALOG.shows.find(show => show.sources?.some(source => source.status === 'OTD'));
    const coveredSource = coveredShow.sources.find(source => source.status === 'OTD');
    window.macLibraryState({coverage:{status:'complete',issues:[]},items:[{showId:coveredShow.id,sourceId:coveredSource.id,date:coveredShow.date,venue:coveredShow.venue}]});
    id('coverage-filter').value = 'saved'; id('coverage-filter').dispatchEvent(new Event('change'));
    expect(id('coverage-results').querySelector('[data-open="'+coveredShow.id+'"]'), 'Recording coverage links the exact saved source to its show');
    window.macLibraryState({coverage:{status:'partial',issues:[{sourceId:coveredSource.id,kind:'inaccessible'}]},items:[]});
    id('coverage-filter').value = 'inaccessible'; id('coverage-filter').dispatchEvent(new Event('change'));
    expect(id('coverage-results').querySelector('[data-coverage-status="inaccessible"]'), 'Coverage reports an inaccessible source');
    id('coverage-filter').value = 'notSaved'; id('coverage-filter').dispatchEvent(new Event('change'));
    expect(!id('coverage-results').querySelector('[data-open]'), 'Partial scan withholds unsaved conclusions');
    const originalPlexScan = window.itoolScanPlexCoverage;
    const originalPlexCancel = window.itoolCancelPlexCoverage;
    const plexFixture = {status:'connected',serverId:'coverage-server',serverName:'Fixture Plex',
      libraryId:'10',libraries:[{id:'10',name:'Live recordings'},{id:'11',name:'Other recordings'}]};
    let coverageRequest, canceledRequest;
    window.itoolScanPlexCoverage = request => { coverageRequest = request; return true; };
    window.itoolCancelPlexCoverage = requestId => { canceledRequest = requestId; return true; };
    window.macPlexState(plexFixture);
    id('coverage-filter').value = 'all'; id('coverage-filter').dispatchEvent(new Event('change'));
    id('coverage-plex-scan').click();
    expect(coverageRequest.libraryId === '10' && coverageRequest.serverId === 'coverage-server' &&
      id('coverage-plex-scan').textContent === 'Cancel Plex scan', 'Plex coverage requests the selected live scope');
    const plexEvidence = [{date:coveredShow.date,version:Number(coveredSource.version.slice(2))}];
    window.macPlexCoverageState({...coverageRequest,libraryId:'11',status:'complete',matches:plexEvidence});
    expect(id('coverage-plex-field').hidden, 'Plex coverage ignores a different scope');
    window.macPlexCoverageState({...coverageRequest,status:'partial',matches:plexEvidence});
    id('coverage-plex-filter').value = 'matched'; id('coverage-plex-filter').dispatchEvent(new Event('change'));
    expect(id('coverage-results').querySelector('[data-open="'+coveredShow.id+'"] [data-plex-coverage-status="matched"]'),
      'Plex coverage shows an exact version from a partial scan');
    id('coverage-plex-filter').value = 'notFound'; id('coverage-plex-filter').dispatchEvent(new Event('change'));
    expect(!id('coverage-results').querySelector('[data-open]'), 'Plex coverage withholds gaps during partial scans');
    id('coverage-plex-scan').click();
    const staleRequest = coverageRequest;
    window.macPlexState({...plexFixture,libraryId:'11'});
    expect(canceledRequest === staleRequest.requestId && id('coverage-plex-field').hidden, 'Plex scope changes clear and cancel coverage');
    id('coverage-plex-scan').click();
    window.macPlexCoverageState({...staleRequest,status:'complete',matches:plexEvidence});
    expect(id('coverage-plex-field').hidden, 'Plex coverage ignores a stale scan');
    window.macPlexCoverageState({...coverageRequest,status:'complete',matches:[]});
    id('coverage-plex-filter').value = 'notFound'; id('coverage-plex-filter').dispatchEvent(new Event('change'));
    expect(id('coverage-results').querySelector('[data-plex-coverage-status="notFound"]'),
      'A completed Plex scan reports gaps in the selected library');
    window.macPlexState({status:'disconnected'});
    window.itoolScanPlexCoverage = originalPlexScan;
    window.itoolCancelPlexCoverage = originalPlexCancel;
    window.itoolScanLibraryCoverage = scanCoverage;
    id('recording-coverage').open = false;
    id('discover-tab').dispatchEvent(new KeyboardEvent('keydown',{key:'f',ctrlKey:true,bubbles:true,cancelable:true}));
    expect(id('song-explorer').open && document.activeElement === id('explorer-query'), 'Discover search shortcut');
    id('explorer-query').value = 'Sober'; id('explorer-query').dispatchEvent(new Event('input'));
    expect(id('explorer-results').querySelector('[data-open]'), 'Song Explorer results');
    id('archive-tab').click();
    expect(id('search').value === 'Paycom' && id('explorer-query').value === 'Sober', 'Filters survive tab changes');
    id('reset-filters').click();
    id('live-albums-tab').click();
    expect(!id('live-albums-panel').hidden && id('studio-panel').hidden, 'Live Albums has a separate page');
    const albumMode = id('live-album-mode');
    const albumMinimum = id('live-album-min-rating');
    const albumMinimumField = id('live-album-min-rating-field');
    expect(albumMode.value === 'highest' && albumMinimumField.hidden && albumMinimum.disabled,
      'Live Albums defaults to highest rated with no minimum field');
    const savedAlbumBridge = window.toolMac.player;
    const albumActions = [];
    window.toolMac.player = action => albumActions.push(action);
    const playTDP = id('live-album-play');
    const playPlex = id('live-album-play-plex');
    expect(playTDP.textContent.trim() === 'Play from TDP' && playPlex.textContent.trim() === 'Play from Plex',
      'Live Albums offers separate TDP and Plex playback');
    playTDP.click();
    const albumRequest = albumActions.at(-1);
    const albumIndex = albumRequest.tracks.findIndex(song=>song.sources.length);
    expect(albumRequest.action === 'liveAlbum' && albumRequest.provider === 'tdp' && albumIndex >= 0 &&
      !id('live-album-cancel').hidden, 'Live Albums requests TDP ranked candidates');
    const albumSource = albumRequest.tracks[albumIndex].sources[0];
    window.macLiveAlbumState({requestId:albumRequest.requestId,status:'ready',completed:albumRequest.tracks.length,
      entries:[{index:albumIndex,...albumSource}]});
    expect(id('live-album-tracks').textContent.includes('Queued') && id('live-album-cancel').hidden, 'Live Albums identifies actual queued sources');
    id('live-album-play').click();
    id('live-album-cancel').click();
    expect(albumActions.at(-1).action === 'cancelLiveAlbum' && id('live-album-status').textContent.includes('Canceled'), 'Live Albums supports cancellation');
    albumMode.value = 'random'; albumMode.dispatchEvent(new Event('change'));
    expect(!albumMinimumField.hidden && !albumMinimum.disabled && albumMinimum.value === '0',
      'Random Live Albums reveals the minimum rating and allows any rating by default');
    albumMinimum.value = '8'; albumMinimum.dispatchEvent(new Event('change'));
    id('archive-tab').click(); id('live-albums-tab').click();
    expect(albumMode.value === 'random' && albumMinimum.value === '8', 'Live Albums options survive tab switching');
    id('live-album-play').click();
    const randomAlbumRequest = albumActions.at(-1);
    const randomAlbumSources = randomAlbumRequest.tracks.flatMap(song => song.sources);
    expect(randomAlbumRequest.action === 'liveAlbum' && randomAlbumSources.length > 0 && randomAlbumSources.every(candidate =>
      window.CATALOG.shows.find(show => show.id === candidate.showId)?.sources.find(source => source.id === candidate.sourceId)?.rating >= 8),
      'Random Live Albums sends only archive candidates meeting the selected minimum rating');
    expect(JSON.stringify(randomAlbumRequest.tracks.map(song => song.title)) === JSON.stringify(albumRequest.tracks.map(song => song.title)),
      'Random Live Albums preserves album order');
    id('live-album-cancel').click();
    albumMinimum.value = '0'; albumMinimum.dispatchEvent(new Event('change'));
    albumMode.value = 'highest'; albumMode.dispatchEvent(new Event('change'));
    const savedAlbumContext = window.itoolPlexCoverageContext;
    window.itoolPlexCoverageContext = () => null;
    const beforePlex = albumActions.length;
    playPlex.click();
    expect(albumActions.length === beforePlex && !id('live-album-plex-setup').hidden &&
      id('live-album-status').textContent.includes('Choose a Live Plex server and music library'),
      'Live Albums offers Plex setup when its live library is missing');
    const livePlexContext = {serverId:'live-albums-server',libraryId:'17',serverName:'Fixture Plex',libraryName:'Live music'};
    window.itoolPlexCoverageContext = () => livePlexContext;
    playPlex.click();
    const albumInventory = albumActions.at(-1);
    expect(albumInventory.action === 'liveAlbumPlexInventory' && albumInventory.serverId === livePlexContext.serverId &&
      albumInventory.libraryId === livePlexContext.libraryId, 'Plex Live Albums queries the selected live library');
    const inventoryMatch = {date:albumSource.date,version:albumSource.version};
    window.macLiveAlbumState({requestId:albumInventory.requestId-1,status:'inventory',matches:[inventoryMatch]});
    expect(albumActions.at(-1) === albumInventory, 'Plex Live Albums ignores an older inventory');
    window.macLiveAlbumState({requestId:albumInventory.requestId,status:'inventory',matches:[inventoryMatch]});
    const plexAlbum = albumActions.at(-1);
    const plexSources = plexAlbum.tracks?.flatMap(track=>track.sources) ?? [];
    expect(plexAlbum.action === 'liveAlbum' && plexAlbum.provider === 'plex' && plexAlbum.requestId === albumInventory.requestId &&
      plexAlbum.serverId === livePlexContext.serverId && plexAlbum.libraryId === livePlexContext.libraryId &&
      plexAlbum.tracks[albumIndex].sources.some(source=>source.sourceId===albumSource.sourceId) &&
      plexSources.every(source=>source.date===inventoryMatch.date && source.version===inventoryMatch.version),
      'Plex Live Albums queues only exact inventory recordings');
    window.macLiveAlbumState({requestId:plexAlbum.requestId,status:'ready',completed:plexAlbum.tracks.length,
      entries:[{index:albumIndex,...albumSource}]});
    expect(id('live-album-status').textContent.includes('songs queued') && id('live-album-tracks').textContent.includes('Queued'),
      'Plex Live Albums shows the selected recording');
    window.itoolPlexCoverageContext = savedAlbumContext;
    window.toolMac.player = savedAlbumBridge;
    id('archive-tab').click();
    expect(id('studio-tab').getBoundingClientRect().width > 0, 'Studio Albums tab is visible');
    id('studio-tab').click();
    expect(!id('studio-panel').hidden && id('archive-panel').hidden && id('discover-panel').hidden, 'Studio Albums page');
    id('studio-tab').dispatchEvent(new KeyboardEvent('keydown',{key:'f',ctrlKey:true,bubbles:true,cancelable:true}));
    expect(document.activeElement === id('studio-query'), 'Studio Albums search shortcut');
    id('studio-query').value = 'Salival'; id('studio-query').dispatchEvent(new Event('input'));
    const mediaSend = window.windowsMedia.send;
    const coverRequests = [];
    window.windowsMedia.send = (channel, body) => {
      if (channel === 'plex' && body.action === 'studioCover') coverRequests.push(body);
      else mediaSend(channel, body);
    };
    window.macStudioState({connected:true,scanComplete:true,serverId:'fixture',libraryId:'7',coverRevision:1,
      editions:[{id:'1',originalTitle:'Salival (HDCD)',canonical:'Salival',preferred:true,hasCover:true},
        {id:'2',originalTitle:'Ænima (pbthal)',canonical:'Ænima',preferred:true,hasCover:true}]});
    const albums = [...id('studio-albums').querySelectorAll('[data-studio-album]:not([hidden])')];
    expect(albums.length === 1 && albums[0].textContent.includes('Salival'), 'Studio Albums title filtering');
    expect(albums[0].querySelector('[data-studio-action="Play"]').textContent.trim() === 'Play' &&
      !albums[0].querySelector('[data-group]'), 'Single-edition cards say Play and omit the count');
    expect(id('studio-server').closest('dialog') === id('plex-dialog') &&
      id('studio-matching').closest('dialog') === id('plex-dialog') &&
      id('studio-offline').closest('dialog') === id('library-dialog') && id('studio-offline').hidden, 'Studio management uses the Plex and Library dialogs');
    expect(coverRequests.length === 1 && coverRequests[0].editionId === '1', 'Cover request respects the visible release');
    const picture = document.createElement('canvas'); picture.width = picture.height = 16;
    picture.getContext('2d').fillRect(0,0,16,16);
    window.itoolStudioCoverState({...coverRequests[0],image:picture.toDataURL('image/jpeg')});
    expect(albums[0].querySelector('.studio-cover-preview img')?.src.startsWith('data:image/jpeg;base64,'), 'Plex cover displayed in the album card');
    window.windowsMedia.send = mediaSend;
    expect(!id('studio-absent-control').hidden, 'Completed studio scan offers absence report');
    id('show-appearance').click();
    expect(!id('settings-panel').hidden && id('archive-panel').hidden && id('settings-tab').getAttribute('aria-selected') === 'true', 'Settings page');
    expect(id('settings-panel').contains(id('show-updates')) && id('show-updates').getClientRects().length,
      'Updates is available in Settings');
    expect(getComputedStyle(id('settings-panel')).scrollbarWidth === 'none', 'Settings hides its scrollbar');
    id('show-updates').click();
    const updates = id('updates-dialog');
    expect(updates.open && updates.contains(id('catalog-update')) && updates.contains(id('app-update')),
      'Settings opens both update actions');
    expect([...document.querySelectorAll('dialog, .library-content, .plex-content, .mac-player-tracks, #mac-eq-panel')]
      .every(el => getComputedStyle(el).scrollbarWidth === 'none'), 'Dialogs and scrolling panels hide their scrollbars');
    id('close-updates').click();
    expect(!updates.open && !id('settings-panel').hidden, 'Closing Updates returns to Settings');
    expect(id('settings-panel').querySelectorAll('input[name="setting-glass-wallpaper-picker"]').length === 10, 'Ten wallpaper tiles');
    expect(id('settings-panel').querySelectorAll('input[name="setting-theme-choice"]').length === 6, 'Six desktop themes');
    expect(!tile('table-appearance','clear-glass'), 'Table colors on Windows');
    expect(!tile('panel-appearance','clear-glass') && !tile('border-appearance','clear-glass') &&
      !tile('option-appearance','clear-glass') && !tile('rating-appearance','clear-glass'),
      'Desktop clear glass colors remain Mac-only');
    const heroToggle = id('show-hero');
    const hero = document.querySelector('#archive-panel > .hero');
    expect(heroToggle.getAttribute('role') === 'switch' &&
      heroToggle.checked === (phase === 'first') && hero.hidden === (phase !== 'first'),
      'Hero is visible by default and restores the hidden choice after relaunch');
    if (phase === 'first') heroToggle.click();
    expect(hero.hidden && !heroToggle.checked && window.toolWindows.preferences.showHero === false,
      'Turning off the hero saves the independent preference');
    const themeAmount = id('theme-glass-transparency');
    const transparencySliders = id('settings-panel').querySelectorAll('.settings-glass-transparency input');
    expect(themeAmount?.type === 'range' && transparencySliders.length === 1 && transparencySliders[0] === themeAmount,
      'Windows offers theme transparency separately from Clear Liquid Glass colors');
    expect(tile('app-icon-choice','2006')?.labels[0]?.querySelector('img')?.getAttribute('src') === 'icons/2006.ico', 'App icon artwork preview');
    const appIcons = id('settings-panel').querySelectorAll('input[name="setting-app-icon-choice"]');
    expect(appIcons.length === window.IToolLogoChoices.length && [...appIcons].every(radio => radio.labels[0]?.querySelector('img')), 'App icon artwork for every logo');
    if (phase === 'first') {
      expect(!themeAmount.closest('[hidden]') && themeAmount.value === '50', 'Theme transparency defaults to 50 percent');
      const footer = document.querySelector('.footer');
      const defaultThemeFill = getComputedStyle(footer).backgroundColor;
      themeAmount.value = '80';
      themeAmount.dispatchEvent(new Event('input',{bubbles:true}));
      expect(window.fieldGlassTransparency('theme') === 80 && root.style.getPropertyValue('--theme-glass-transparency') === '0.8',
        'Theme transparency previews live on Windows');
      const accessible = root.dataset.glassReduceTransparency === 'true' || root.dataset.glassIncreaseContrast === 'true' ||
        ['(prefers-reduced-transparency: reduce)','(prefers-contrast: more)','(forced-colors: active)'].some(query=>matchMedia(query).matches);
      expect(accessible ? getComputedStyle(footer).backgroundColor === defaultThemeFill :
        getComputedStyle(footer).backgroundColor !== defaultThemeFill, 'Theme preview respects accessibility');
      themeAmount.dispatchEvent(new Event('change',{bubbles:true}));
      expect(root.dataset.tableStyle === 'theme', 'Default table background');
      const colorGroups=['search','selection','rating','table','panel','border','option'];
      for(const group of colorGroups) select(group+'-appearance','oled-black');
      const oledCard=tile('theme-choice','front-row').nextElementSibling;
      expect(getComputedStyle(oledCard).backgroundColor==='rgb(0, 0, 0)' &&
        getComputedStyle(oledCard).borderTopColor==='rgb(0, 0, 0)', 'OLED option background and border are black');
      select('theme-choice','oled-black');
      id('archive-tab').click();
      expect(getComputedStyle(document.body).backgroundColor==='rgb(0, 0, 0)' &&
        ['search','rating-mode','minimum-rating','show-list'].every(field=>getComputedStyle(id(field)).backgroundColor==='rgb(0, 0, 0)') &&
        getComputedStyle(id('filters')).backgroundColor==='rgb(0, 0, 0)', 'OLED theme and field, table, and panel colors use pure black');
      id('settings-tab').click();
      for(const group of colorGroups) select(group+'-appearance','theme');
      select('theme-choice','liquid-glass');
      select('table-appearance','ocean');
      expect(root.dataset.tableStyle === 'ocean', 'Custom table background');
      const tabBackground = getComputedStyle(id('archive-tab').parentElement).backgroundColor;
      select('panel-appearance','violet');
      expect(root.dataset.panelStyle === 'violet' && root.dataset.tableStyle === 'ocean' &&
        getComputedStyle(id('archive-tab').parentElement).backgroundColor !== tabBackground, 'Panel color recolors tabs independently');
      const selectedTabFill = getComputedStyle(id('settings-tab')).backgroundColor;
      select('selectedTabText-appearance','violet');
      select('unselectedTabText-appearance','white');
      expect(getComputedStyle(id('settings-tab')).color==='rgb(210, 182, 255)' &&
        getComputedStyle(id('archive-tab')).color==='rgb(255, 255, 255)' &&
        getComputedStyle(id('settings-tab')).backgroundColor===selectedTabFill &&
        getComputedStyle(tile('selectedTabText-appearance','violet').nextElementSibling.querySelector('.settings-preview')).color==='rgb(210, 182, 255)',
        'Tab text colors and swatches are independent of tab fill');
      id('archive-tab').click();
      expect(getComputedStyle(id('archive-tab')).color==='rgb(210, 182, 255)' &&
        getComputedStyle(id('settings-tab')).color==='rgb(255, 255, 255)', 'Tab text color follows selection');
      id('settings-tab').click();
      expect(root.dataset.ratingStyle === 'theme', 'Default minimum rating box color');
      select('rating-appearance','forest');
      expect(root.dataset.ratingStyle === 'forest' && root.dataset.panelStyle === 'violet', 'Minimum rating color is independent of the panel');
      const optionCard=tile('theme-choice','front-row').nextElementSibling;
      const defaultBorder=getComputedStyle(optionCard).borderTopColor;
      select('border-appearance','violet');
      expect(root.dataset.borderStyle === 'violet' && root.dataset.panelStyle === 'violet' &&
        getComputedStyle(optionCard).borderTopColor !== defaultBorder, 'Option border color applies independently');
      const violetBorder = getComputedStyle(optionCard).borderTopColor;
      select('option-appearance','forest');
      expect(root.dataset.optionStyle === 'forest' && root.dataset.panelStyle === 'violet' &&
        getComputedStyle(optionCard).backgroundColor === 'rgb(24, 67, 51)' &&
        getComputedStyle(optionCard).borderTopColor === violetBorder, 'Option background preserves the chosen border and panel');
      select('theme-choice','front-row');
      expect(themeAmount.closest('[hidden]'), 'Theme transparency hides on a standard theme');
      select('glass-wallpaper-picker','emerald-lasers');
      expect(root.dataset.theme === 'front-row' && !root.dataset.glassWallpaper, 'Wallpaper can be saved from another theme');
      select('theme-choice','liquid-glass');
      expect(!themeAmount.closest('[hidden]') && themeAmount.value === '80', 'Liquid Glass remembers its transparency after switching themes');
      expect(root.dataset.glassWallpaper === 'emerald-lasers', 'Use the preselected wallpaper in Liquid Glass');
      select('glass-wallpaper-picker','shuffle');
      expect(root.dataset.glassWallpaper !== 'emerald-lasers' && window.toolMac.wallpaperChoice === 'shuffle', 'Shuffle chooses a different photo');
      for (const theme of ['front-row','night-shift','graphite','liquid-glass','oled-black','laser-grid']) {
        select('theme-choice',theme);
        expect(root.dataset.theme === theme,'Render theme '+theme);
      }
      select('logo-choice','2006');
      select('hero-logo-choice','fear-inoculum');
      expect(root.dataset.headerLogo === '2006' && root.dataset.heroLogo === 'fear-inoculum', 'Independent header and hero logos');
      select('windows-layout','columns');
      select('app-icon-choice','fear-inoculum');
      expect(window.toolMac.appIcon === 'fear-inoculum' && document.querySelector('link[rel="icon"]').getAttribute('href') === 'icons/fear-inoculum.ico', 'App icon applies');
      select('windows-zoom','115%');
      expect(root.style.zoom === '1.15', 'Zoom applies');
      id('settings-tab').dispatchEvent(new KeyboardEvent('keydown',{key:'0',ctrlKey:true,bubbles:true,cancelable:true}));
      expect(tile('windows-zoom','100%').checked, 'Zoom shortcut refreshes tile');
      select('windows-zoom','115%');
    } else {
      expect(themeAmount.closest('[hidden]') && themeAmount.value === '80' && window.fieldGlassTransparency('theme') === 80,
        'Theme transparency is restored on relaunch and hidden on the standard theme');
      expect(tile('table-appearance','ocean').checked && root.dataset.tableStyle === 'ocean', 'Restored table background');
      expect(tile('panel-appearance','violet').checked && root.dataset.panelStyle === 'violet', 'Restored panel color');
      expect(tile('selectedTabText-appearance','violet').checked && tile('unselectedTabText-appearance','white').checked &&
        getComputedStyle(id('settings-tab')).color==='rgb(210, 182, 255)' && getComputedStyle(id('archive-tab')).color==='rgb(255, 255, 255)',
        'Restored both tab text colors after relaunch and theme change');
      expect(tile('border-appearance','violet').checked && root.dataset.borderStyle === 'violet', 'Restored option border color');
      expect(tile('option-appearance','forest').checked && root.dataset.optionStyle === 'forest', 'Restored option background color');
      expect(tile('rating-appearance','forest').checked && root.dataset.ratingStyle === 'forest', 'Restored minimum rating box color');
      expect(tile('logo-choice','2006').checked && tile('hero-logo-choice','fear-inoculum').checked &&
             tile('app-icon-choice','fear-inoculum').checked, 'Restored logos and app icon');
      expect(tile('windows-layout','columns').checked && window.toolMac.wallpaperChoice === 'shuffle','Restored layout and wallpaper mode');
      expect(tile('windows-zoom','115%').checked && root.style.zoom === '1.15', 'Restored zoom');
    }
    id('archive-tab').click();
    const rating = id('minimum-rating');
    expect(getComputedStyle(rating).backgroundColor === 'rgb(24, 67, 51)' && rating.type === 'number' &&
      rating.min === '0' && rating.max === '10' && rating.step === '0.5', 'Selected color reaches the numeric minimum rating control');
    checkSearchSpacing();
    expect(getComputedStyle(hero).display === 'none' &&
      [...document.querySelectorAll('.catalog-stats .stat')].every(stat => stat.getBoundingClientRect().height > 1),
      'Hidden hero survives theme changes and preserves every archive statistic');
    if (phase !== 'first') {
      id('settings-tab').click();
      expect(!heroToggle.checked && tile('hero-logo-choice','fear-inoculum').checked, 'Hero visibility preserves logo selection');
      heroToggle.click();
      id('archive-tab').click();
      expect(getComputedStyle(hero).display !== 'none' && window.toolWindows.preferences.showHero === true,
        'Turning the hero back on restores the banner');
    }
    expect(document.querySelector('.windows-data-row button[data-open]'), 'Catalog rows');
    if (phase === 'first') {
      document.querySelector('.windows-data-row [data-save]').click();
      document.querySelector('[aria-label="Resize Venue"]').dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowRight',bubbles:true}));
    } else {
      expect(window.toolWindowsInitial.columnWidths.Venue === 250, 'Restored native column widths');
      id('saved-only').click();
      expect(document.querySelectorAll('.windows-data-row').length === 1, 'Saved filter');
    }
    document.querySelector('.windows-data-row button[data-open]').click();
    expect(id('show-dialog').open && document.querySelector('.mac-source-actions'), 'Recording detail with playback actions');
    const detail = id('show-dialog');
    detail.style.maxHeight = '160px';
    detail.scrollTop = 80;
    expect(detail.scrollTop > 0 && getComputedStyle(detail).overflowY === 'auto', 'Recording details still scroll');
    detail.style.removeProperty('max-height');
    id('close-dialog').click();
    return 'passed';
  } catch (error) { return error.message; }
}
