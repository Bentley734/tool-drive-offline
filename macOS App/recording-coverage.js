'use strict';
(() => {
  const byID = id => document.getElementById(id);
  const drawer = byID('recording-coverage');
  const query = byID('coverage-query');
  const filter = byID('coverage-filter');
  const plexFilter = byID('coverage-plex-filter');
  const plexButton = byID('coverage-plex-scan');
  const pageSize = 12;
  const labels = {
    saved: 'Saved here', notSaved: 'Not saved here', incomplete: 'Incomplete saved copy',
    inaccessible: 'Saved copy inaccessible', unchecked: 'Library unverified',
    unavailable: 'Archive copy unavailable', unconfirmed: 'No confirmed recording'
  };
  const plexLabels = {
    matched: 'Matched in Plex', possible: 'Possible Plex match', notFound: 'No exact Plex match',
    unchecked: 'Plex unverified', unversioned: 'No unique archive version'
  };
  const escape = value => String(value ?? '').replace(/[&<>"']/g, char => ({'&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'}[char]));
  const normalize = value => String(value ?? '').toLowerCase().replace(/æ/g,'ae').normalize('NFD').replace(/[\u0300-\u036f]/g,'');
  const count = value => value.toLocaleString('en-US');
  const showCount = value => `${count(value)} ${value === 1 ? 'show' : 'shows'}`;
  const versionLabel = version => `V.${String(version).padStart(2, '0')}`;
  let inventory = null;
  let report = null;
  let plexContext = null;
  let plexInventory = null;
  let plexReport = null;
  let nextRequest = Date.now();
  let requestId = null;
  let limit = pageSize;
  let unmatchedLimit = pageSize;
  let requested = false;

  function renderPlexControls() {
    const scope = byID('coverage-plex-scope');
    scope.hidden = !plexContext;
    scope.textContent = plexContext ? [plexContext.libraryName, plexContext.serverName].filter(Boolean).join(' · ') : '';
    const {inventoryStatus: status, rows = []} = plexReport || {};
    const working = status === 'loading';
    const matched = rows.filter(row => row.status === 'matched').length;
    const summary = `${showCount(matched)} with an exact Plex match`;
    byID('coverage-plex-status').textContent = !plexContext ? 'Choose your live music library in Plex.'
      : working ? 'Checking Plex recording metadata…'
      : status === 'complete' ? summary
      : status === 'partial' ? `Scan incomplete · ${summary}`
      : status === 'unavailable' ? 'Plex could not be scanned. Try again when the server is available.'
      : 'Scan this library for archive recordings.';
    plexButton.textContent = !plexContext ? 'Open Plex' : working ? 'Cancel Plex scan' : 'Scan Plex';
  }

  function render() {
    if (!report || !plexReport) return;
    const {inventoryStatus, rows, unmatched} = report;
    const loading = inventoryStatus === 'loading';
    const showPlexResults = !!plexContext && ['complete', 'partial'].includes(plexReport.inventoryStatus);
    const plexRows = new Map(showPlexResults ? plexReport.rows.map(row => [row.show, row]) : []);
    renderPlexControls();
    byID('coverage-scan').disabled = loading;
    byID('coverage-report').hidden = loading && !showPlexResults;
    byID('coverage-plex-field').hidden = !showPlexResults;

    const saved = rows.filter(row => row.status === 'saved').length;
    const notSaved = rows.filter(row => row.status === 'notSaved').length;
    const status = loading ? 'Checking the Library on this device…' : !requested && !inventory
      ? 'Scan this device’s Library to check for saved copies.' : inventoryStatus === 'complete'
      ? `${showCount(saved)} saved here · ${count(notSaved)} on-drive ${notSaved === 1 ? 'show' : 'shows'} not saved here`
      : inventoryStatus === 'partial'
        ? `Some Library entries could not be checked. ${showCount(saved)} ${saved === 1 ? 'has' : 'have'} a verified saved copy.`
        : 'The Library could not be checked. Archive availability is still shown.';
    byID('coverage-status').textContent = status;

    const terms = normalize(query.value).trim().split(/\s+/).filter(Boolean);
    const selected = filter.value;
    const selectedPlex = showPlexResults ? plexFilter.value : 'all';
    const matches = rows.filter(({show,status}) => {
      if (selected !== 'all' && selected !== status) return false;
      if (selectedPlex !== 'all' && selectedPlex !== plexRows.get(show)?.status) return false;
      const search = normalize([show.date, show.venue, show.city, show.state, show.country].join(' '));
      return terms.every(term => search.includes(term));
    });
    const visible = Math.min(limit, matches.length);
    byID('coverage-count').textContent = matches.length
      ? `Showing ${count(visible)} of ${count(matches.length)} ${matches.length === 1 ? 'show' : 'shows'}`
      : 'No shows match these filters.';
    byID('coverage-results').innerHTML = matches.slice(0, visible).map(row => {
      const show = row.show;
      const location = [show.city, show.state, show.country].filter(Boolean).join(', ');
      const venue = show.venue || 'Venue not documented';
      const copies = [row.archiveCopies ? `${row.archiveCopies} on-drive ${row.archiveCopies === 1 ? 'source' : 'sources'}` : '',
        row.savedCopies ? `${row.savedCopies} saved` : '',
        row.incompleteCopies ? `${row.incompleteCopies} incomplete` : '',
        row.inaccessibleCopies ? `${row.inaccessibleCopies} inaccessible` : ''].filter(Boolean).join(' · ');
      const plexRow = plexRows.get(show);
      const plexVersions = plexRow?.matchedSources.map(source => versionLabel(source.version)).join(', ');
      const plexStatus = plexRow && plexLabels[plexRow.status]
        ? `<span class="coverage-row-plex" data-plex-coverage-status="${plexRow.status}">${plexLabels[plexRow.status]}${plexVersions ? ` · ${plexVersions}` : ''}</span>`
        : '';
      return `<li><button type="button" class="coverage-row" data-open="${escape(show.id)}">
        <span><span class="mono">${escape(show.date)}</span><strong>${escape(venue)}</strong><small>${escape(location)}</small></span>
        <span class="coverage-row-status" data-coverage-status="${row.status}"><b>${labels[row.status]}</b><small>${escape(copies)}</small>${plexStatus}</span>
      </button></li>`;
    }).join('');
    byID('coverage-more').hidden = visible >= matches.length;

    byID('coverage-unmatched').hidden = unmatched.length === 0;
    byID('coverage-unmatched-title').textContent = `${count(unmatched.length)} saved ${unmatched.length === 1 ? 'copy' : 'copies'} without an archive match`;
    byID('coverage-unmatched-items').innerHTML = unmatched.slice(0, pageSize).map(item => {
      const label = [item.date, item.venue, item.version].filter(Boolean).join(' · ') || 'Saved recording';
      return `<li>${escape(label)}</li>`;
    }).join('') + (unmatched.length > pageSize ? '<li>Open Library to see all saved recordings.</li>' : '');

    const plexUnmatched = showPlexResults ? plexReport.unmatched : [];
    byID('coverage-plex-unmatched').hidden = plexUnmatched.length === 0;
    byID('coverage-plex-unmatched-title').textContent = `${count(plexUnmatched.length)} Plex ${plexUnmatched.length === 1 ? 'version' : 'versions'} without an exact archive match`;
    byID('coverage-plex-unmatched-items').innerHTML = plexUnmatched.slice(0, unmatchedLimit)
      .map(item => `<li><span class="mono">${escape(item.date)}</span> · ${item.version == null ? 'Version unknown' : versionLabel(item.version)}</li>`).join('');
    byID('coverage-plex-unmatched-more').hidden = unmatchedLimit >= plexUnmatched.length;
  }

  function reconcile() {
    const shows = window.CATALOG?.shows || [];
    report = window.IToolRecordingCoverage.reconcile(shows, inventory);
    plexReport = window.IToolRecordingCoverage.reconcilePlex(shows, plexInventory);
    render();
  }

  function scan() {
    requested = true;
    window.itoolScanLibraryCoverage();
  }

  function resetPlex() {
    const pendingRequest = requestId;
    requestId = null;
    plexInventory = null;
    plexFilter.value = 'all';
    unmatchedLimit = pageSize;
    byID('coverage-plex-unmatched').open = false;
    if (pendingRequest !== null) window.itoolCancelPlexCoverage(pendingRequest);
  }

  function updatePlexContext() {
    const context = window.itoolPlexCoverageContext();
    const changed = context?.serverId !== plexContext?.serverId || context?.libraryId !== plexContext?.libraryId;
    plexContext = context;
    if (changed) {
      resetPlex();
      limit = pageSize;
      reconcile();
    } else {
      renderPlexControls();
    }
  }

  function scanPlex() {
    if (!plexContext) {
      byID('show-plex').click();
      return;
    }
    if (requestId !== null) {
      resetPlex();
      reconcile();
      return;
    }
    const {serverId, libraryId} = plexContext;
    requestId = ++nextRequest;
    plexInventory = {status: 'loading'};
    unmatchedLimit = pageSize;
    reconcile();
    if (!window.itoolScanPlexCoverage({requestId, serverId, libraryId})) {
      requestId = null;
      plexInventory = {status: 'unavailable'};
      reconcile();
    }
  }

  window.macPlexCoverageState = state => {
    if (!state || requestId === null || state.requestId !== requestId ||
        state.serverId !== plexContext?.serverId || state.libraryId !== plexContext?.libraryId) return;
    const {status, matches} = state;
    if (!['loading', 'complete', 'partial', 'unavailable', 'idle'].includes(status)) return;
    if (status !== 'loading') requestId = null;
    plexInventory = {status, matches};
    reconcile();
  };

  window.itoolRecordingCoverageState = state => { inventory = state; reconcile(); };
  window.itoolCoverageCatalogChanged = reconcile;
  window.itoolRecordingCoveragePlexContextChanged = updatePlexContext;
  drawer.addEventListener('toggle', () => { if (drawer.open && !requested) scan(); });
  byID('coverage-scan').addEventListener('click', scan);
  plexButton.addEventListener('click', scanPlex);
  byID('coverage-open-library').addEventListener('click', () => byID('show-library').click());
  byID('coverage-more').addEventListener('click', () => { limit += pageSize; render(); });
  byID('coverage-plex-unmatched-more').addEventListener('click', () => { unmatchedLimit += pageSize; render(); });
  query.addEventListener('input', () => { limit = pageSize; render(); });
  filter.addEventListener('change', () => { limit = pageSize; render(); });
  plexFilter.addEventListener('change', () => { limit = pageSize; render(); });
  reconcile();
  updatePlexContext();
})();
