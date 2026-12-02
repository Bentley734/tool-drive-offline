'use strict';
(() => {
  const byID = id => document.getElementById(id);
  const drawer = byID('recording-coverage');
  const query = byID('coverage-query');
  const filter = byID('coverage-filter');
  const pageSize = 12;
  const labels = {
    saved: 'Saved here', notSaved: 'Not saved here', incomplete: 'Incomplete saved copy',
    inaccessible: 'Saved copy inaccessible', unchecked: 'Library unverified',
    unavailable: 'Archive copy unavailable', unconfirmed: 'No confirmed recording'
  };
  const escape = value => String(value ?? '').replace(/[&<>"']/g, char => ({'&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'}[char]));
  const normalize = value => String(value ?? '').toLowerCase().replace(/æ/g,'ae').normalize('NFD').replace(/[\u0300-\u036f]/g,'');
  const count = value => value.toLocaleString('en-US');
  const showCount = value => `${count(value)} ${value === 1 ? 'show' : 'shows'}`;
  let inventory = null;
  let report = null;
  let limit = pageSize;
  let requested = false;

  function render() {
    if (!report) return;
    const {inventoryStatus, rows, unmatched} = report;
    const loading = inventoryStatus === 'loading';
    byID('coverage-scan').disabled = loading;
    byID('coverage-report').hidden = loading;

    if (loading) {
      byID('coverage-status').textContent = 'Checking the Library on this device…';
      return;
    }

    const saved = rows.filter(row => row.status === 'saved').length;
    const notSaved = rows.filter(row => row.status === 'notSaved').length;
    const status = inventoryStatus === 'complete'
      ? `${showCount(saved)} saved here · ${count(notSaved)} on-drive ${notSaved === 1 ? 'show' : 'shows'} not saved here`
      : inventoryStatus === 'partial'
        ? `Some Library entries could not be checked. ${showCount(saved)} ${saved === 1 ? 'has' : 'have'} a verified saved copy.`
        : 'The Library could not be checked. Archive availability is still shown.';
    byID('coverage-status').textContent = status;

    const terms = normalize(query.value).trim().split(/\s+/).filter(Boolean);
    const selected = filter.value;
    const matches = rows.filter(({show,status}) => {
      if (selected !== 'all' && selected !== status) return false;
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
      return `<li><button type="button" class="coverage-row" data-open="${escape(show.id)}">
        <span><span class="mono">${escape(show.date)}</span><strong>${escape(venue)}</strong><small>${escape(location)}</small></span>
        <span class="coverage-row-status" data-coverage-status="${row.status}"><b>${labels[row.status]}</b><small>${escape(copies)}</small></span>
      </button></li>`;
    }).join('');
    byID('coverage-more').hidden = visible >= matches.length;

    byID('coverage-unmatched').hidden = unmatched.length === 0;
    byID('coverage-unmatched-title').textContent = `${count(unmatched.length)} saved ${unmatched.length === 1 ? 'copy' : 'copies'} without an archive match`;
    byID('coverage-unmatched-items').innerHTML = unmatched.slice(0, pageSize).map(item => {
      const label = [item.date, item.venue, item.version].filter(Boolean).join(' · ') || 'Saved recording';
      return `<li>${escape(label)}</li>`;
    }).join('') + (unmatched.length > pageSize ? '<li>Open Library to see all saved recordings.</li>' : '');
  }

  function reconcile() {
    if (!inventory) return;
    report = window.IToolRecordingCoverage.reconcile(window.CATALOG?.shows || [], inventory);
    render();
  }

  function scan() {
    requested = true;
    window.itoolScanLibraryCoverage();
  }

  window.itoolRecordingCoverageState = state => { inventory = state; reconcile(); };
  window.itoolCoverageCatalogChanged = reconcile;
  drawer.addEventListener('toggle', () => { if (drawer.open && !requested) scan(); });
  byID('coverage-scan').addEventListener('click', scan);
  byID('coverage-open-library').addEventListener('click', () => byID('show-library').click());
  byID('coverage-more').addEventListener('click', () => { limit += pageSize; render(); });
  query.addEventListener('input', () => { limit = pageSize; render(); });
  filter.addEventListener('change', () => { limit = pageSize; render(); });
})();
