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

  function validPlexDate(date) {
    if (typeof date !== 'string' || !/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(date) || date.startsWith('0000')) return false;
    const day = new Date(date + 'T00:00:00Z');
    return Number.isFinite(day.getTime()) && day.toISOString().slice(0, 10) === date;
  }

  function plexVersions(show) {
    const versions = new Map();
    if (!validId(show.id)) return versions;
    for (const source of list(show.sources)) {
      const label = source?.version;
      if (!validId(source?.id) || typeof label !== 'string') continue;
      const match = /^V\.([0-9]{1,3})$/.exec(label);
      const version = match?.[0] === label ? Number(match[1]) : 0;
      // V.00 is a catalog placeholder. A repeated version cannot identify a specific source.
      if (version > 0) versions.set(version, versions.has(version) && versions.get(version) !== source.id ? null : source.id);
    }
    return versions;
  }

  function plexEvidence(inventory) {
    const status = inventory?.status ?? 'idle';
    if (status === 'idle' || status === 'loading') return {status, matches: []};
    if ((status !== 'complete' && status !== 'partial') || !Array.isArray(inventory.matches)) {
      return {status: 'unavailable', matches: []};
    }
    const matches = [];
    const seen = new Set();
    let partial = status === 'partial';
    for (const match of inventory.matches) {
      const date = match?.date;
      const version = match?.version;
      if (!validPlexDate(date) || !Number.isInteger(version) || version < 0 || version > 999) {
        partial = true;
        continue;
      }
      const key = `${date}:${version}`;
      if (seen.has(key)) continue;
      seen.add(key);
      matches.push({date, version});
    }
    return {status: partial ? 'partial' : 'complete', matches};
  }

  function reconcilePlex(shows, inventory) {
    const {status: inventoryStatus, matches} = plexEvidence(inventory);
    const unmatched = [];
    const byDate = new Map();
    const rows = [];
    for (const show of list(shows)) {
      if (!show || typeof show !== 'object' || Array.isArray(show)) continue;
      const row = {show, status: 'unversioned', matchedSources: [], candidateCount: 0};
      rows.push(row);
      if (!validPlexDate(show.date)) continue;
      if (!byDate.has(show.date)) byDate.set(show.date, []);
      byDate.get(show.date).push({row, versions: plexVersions(show)});
    }

    for (const match of matches) {
      const entries = byDate.get(match.date) || [];
      // The filename identifies a date and a version, with no venue or show ID.
      const sourceId = entries.length === 1 ? entries[0].versions.get(match.version) : null;
      if (sourceId) {
        entries[0].row.matchedSources.push({sourceId, version: match.version});
      } else {
        unmatched.push(match);
        for (const entry of entries) entry.row.candidateCount++;
      }
    }

    for (const entries of byDate.values()) {
      for (const {row, versions} of entries) {
        if (row.matchedSources.length) {
          row.status = 'matched';
          row.matchedSources.sort((left, right) => left.version - right.version);
        } else if (row.candidateCount) {
          row.status = 'possible';
        } else if (entries.length === 1 && Array.from(versions.values()).some(Boolean)) {
          row.status = inventoryStatus === 'complete' ? 'notFound' : 'unchecked';
        }
      }
    }
    return {inventoryStatus, rows, unmatched};
  }

  window.IToolRecordingCoverage = {reconcile, reconcilePlex};
})();
