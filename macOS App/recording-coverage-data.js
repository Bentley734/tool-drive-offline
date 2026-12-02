'use strict';
(() => {
  const list = value => Array.isArray(value) ? value : [];
  const validId = id => Number.isSafeInteger(id) && id > 0;
  const recordingKey = (showId, sourceId) =>
    validId(showId) && validId(sourceId) ? `${showId}:${sourceId}` : null;

  function readInventoryStatus(inventory) {
    if (inventory?.loading === true) return 'loading';
    const status = inventory?.coverage?.status;
    if (!Array.isArray(inventory?.items) || !Array.isArray(inventory?.coverage?.issues)) return 'unavailable';
    return status === 'complete' || status === 'partial' ? status : 'unavailable';
  }

  function indexCatalog(shows, status) {
    const rows = [];
    const byPair = new Map();
    const bySource = new Map();
    for (const show of list(shows)) {
      if (!show || typeof show !== 'object' || Array.isArray(show)) continue;
      const row = {show, archiveCopies: 0, savedCopies: 0, incompleteCopies: 0, inaccessibleCopies: 0};
      const sources = new Map();
      for (const source of list(show.sources)) {
        const id = source?.id;
        if (!validId(show.id) || !validId(id)) continue;
        const previous = sources.get(id);
        if (previous === 'OTD' || (previous === 'Confirmed' && source.status !== 'OTD')) continue;
        sources.set(id, source.status);
      }

      let confirmed = false;
      for (const [sourceId, sourceStatus] of sources) {
        if (sourceStatus === 'OTD') row.archiveCopies++;
        if (sourceStatus === 'Confirmed') confirmed = true;
        const key = recordingKey(show.id, sourceId);
        // A repeated source ID can still match an exact show and source pair.
        // A scan issue supplies just the source ID, so ambiguous IDs are skipped.
        byPair.set(key, byPair.has(key) ? null : row);
        bySource.set(sourceId, bySource.has(sourceId) ? null : {row, key});
      }

      if (row.archiveCopies) row.status = status === 'complete' ? 'notSaved' : 'unchecked';
      else row.status = confirmed ? 'unavailable' : 'unconfirmed';
      rows.push(row);
    }
    return {rows, byPair, bySource};
  }

  function reconcile(shows, inventory) {
    const inventoryStatus = readInventoryStatus(inventory);
    const {rows, byPair, bySource} = indexCatalog(shows, inventoryStatus);
    const unmatched = [];
    if (inventoryStatus === 'loading' || inventoryStatus === 'unavailable') {
      return {inventoryStatus, rows, unmatched};
    }

    const seen = new Set();
    const saved = new Set();
    for (const item of list(inventory?.items)) {
      if (!item || typeof item !== 'object' || Array.isArray(item)) continue;
      const key = recordingKey(item.showId, item.sourceId);
      if (key && seen.has(key)) continue;
      if (key) seen.add(key);
      const row = byPair.get(key);
      if (row) {
        row.savedCopies++;
        saved.add(key);
      } else {
        unmatched.push(item);
      }
    }

    const issues = new Map();
    for (const issue of list(inventory?.coverage?.issues)) {
      const match = bySource.get(issue?.sourceId);
      if (!match || saved.has(match.key)) continue;
      if (issue.kind === 'inaccessible' || (issue.kind === 'incomplete' && !issues.has(match))) {
        issues.set(match, issue.kind);
      }
    }
    for (const [{row}, kind] of issues) {
      if (kind === 'inaccessible') row.inaccessibleCopies++;
      else row.incompleteCopies++;
    }
    for (const row of rows) {
      if (row.savedCopies) row.status = 'saved';
      else if (row.inaccessibleCopies) row.status = 'inaccessible';
      else if (row.incompleteCopies) row.status = 'incomplete';
    }

    return {inventoryStatus, rows, unmatched};
  }

  window.IToolRecordingCoverage = {reconcile};
})();
