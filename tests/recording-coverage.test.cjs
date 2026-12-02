'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const root = path.resolve(__dirname, '..');
const window = {};
vm.runInNewContext(fs.readFileSync(path.join(root, 'macOS App/recording-coverage-data.js'), 'utf8'), {window});
const {reconcile, reconcilePlex} = window.IToolRecordingCoverage;

const source = (id, status = 'OTD') => Object.freeze({id, status});
const show = (id, ...sources) => Object.freeze({
  id, date: '2001-05-18', venue: 'Same night and venue', sources: Object.freeze(sources)
});
const local = (showId, sourceId, id = String(sourceId)) => Object.freeze({
  id, showId, sourceId, date: '2001-05-18', venue: 'Same night and venue', version: 'V.01'
});
const issue = (sourceId, kind) => Object.freeze({sourceId, kind});
function scan(status, items = [], issues = [], loading = false) {
  return Object.freeze({
    loading,
    items: Object.freeze(items),
    coverage: Object.freeze({status, issues: Object.freeze(issues)})
  });
}
const summarize = result => Array.from(result.rows, row =>
  [row.show.id, row.status, row.archiveCopies, row.savedCopies, row.incompleteCopies, row.inaccessibleCopies]);

const coveredShow = show(1, source(11), source(12), source(13), source(11, 'Confirmed'), source(14, 'Confirmed'));
const otherShow = show(2, source(21));
const confirmedOnly = show(3, source(31, 'Confirmed'), source(32, 'Unconfirmed'));
const unconfirmed = show(4, source(41, 'Unconfirmed'));
const unknown = show(5, source(51, 'Unknown'));
const noSources = show(6);
const shows = Object.freeze([coveredShow, otherShow, confirmedOnly, unconfirmed, unknown, noSources]);
const saved = local(1, 11);
const repaired = local(1, 11, 'duplicate saved row');
const wrongShow = local(2, 12);
const wrongSource = local(1, 21);
const detached = local(0, -1, 'local import');
const secondDetached = local(0, -2, 'another local import');
const archivedElsewhere = local(40, 401);

const complete = reconcile(shows, scan('complete', [
  saved, repaired, wrongShow, wrongSource, detached, secondDetached, archivedElsewhere, local(40, 401, 'duplicate detached')
], [
  issue(11, 'inaccessible'), issue(12, 'incomplete'), issue(12, 'incomplete'),
  issue(13, 'incomplete'), issue(13, 'inaccessible'), issue(13, 'incomplete'), issue(99, 'incomplete')
]));
assert.equal(complete.inventoryStatus, 'complete');
assert.equal(complete.rows[0].show, coveredShow, 'Keep the original show for details navigation');
assert.deepEqual(summarize(complete), [
  [1, 'saved', 3, 1, 1, 1],
  [2, 'notSaved', 1, 0, 0, 0],
  [3, 'unavailable', 0, 0, 0, 0],
  [4, 'unconfirmed', 0, 0, 0, 0],
  [5, 'unconfirmed', 0, 0, 0, 0],
  [6, 'unconfirmed', 0, 0, 0, 0]
]);
assert.deepEqual(Array.from(complete.unmatched), [wrongShow, wrongSource, detached, secondDetached, archivedElsewhere]);

const partial = reconcile(shows, scan('partial', [saved, detached], [issue(21, 'incomplete')]));
assert.equal(partial.inventoryStatus, 'partial');
assert.deepEqual(summarize(partial).slice(0, 3), [
  [1, 'saved', 3, 1, 0, 0], [2, 'incomplete', 1, 0, 1, 0], [3, 'unavailable', 0, 0, 0, 0]
]);
assert.deepEqual(Array.from(partial.unmatched), [detached]);
assert.equal(reconcile(shows, scan('partial')).rows[0].status, 'unchecked');
const inaccessible = reconcile([coveredShow], scan('complete', [], [issue(11, 'inaccessible'), issue(12, 'incomplete')]));
assert.deepEqual(summarize(inaccessible), [[1, 'inaccessible', 3, 0, 1, 1]]);
assert.equal(reconcile([confirmedOnly], scan('complete', [local(3, 31)])).rows[0].status, 'saved');

for (const [inventory, status] of [
  [scan('complete', [saved, detached], [issue(21, 'inaccessible')], true), 'loading'],
  [scan('unavailable', [saved, detached], [issue(21, 'inaccessible')]), 'unavailable'],
  [scan('unexpected', [saved]), 'unavailable'],
  [{items: [saved]}, 'unavailable'],
  [{coverage: {status: 'complete', issues: []}}, 'unavailable'],
  [{items: [saved], coverage: {status: 'complete'}}, 'unavailable'],
  [null, 'unavailable']
]) {
  const result = reconcile(shows, inventory);
  assert.equal(result.inventoryStatus, status);
  assert.deepEqual(summarize(result).slice(0, 3), [
    [1, 'unchecked', 3, 0, 0, 0], [2, 'unchecked', 1, 0, 0, 0], [3, 'unavailable', 0, 0, 0, 0]
  ]);
  assert.equal(result.unmatched.length, 0, 'Do not report retained data as verified during a scan or after failure');
}

const sharedSource = [show(7, source(71)), show(8, source(71))];
assert.deepEqual(summarize(reconcile(sharedSource, scan('complete', [local(8, 71)], [issue(71, 'inaccessible')]))), [
  [7, 'notSaved', 1, 0, 0, 0], [8, 'saved', 1, 1, 0, 0]
]);
const duplicatedPair = local(7, 71);
const tied = reconcile([sharedSource[0], sharedSource[0]], scan('complete', [duplicatedPair], [issue(71, 'incomplete')]));
assert.equal(tied.rows.every(row => row.savedCopies === 0 && row.incompleteCopies === 0), true);
assert.deepEqual(Array.from(tied.unmatched), [duplicatedPair]);

const invalidIds = [0, -1, '21', ' 21 ', 2.1, 2 ** 53, Infinity, NaN, null, true];
const invalidItems = invalidIds.map(id => local(2, id)).concat(local('2', 21));
const malformed = reconcile(
  [otherShow, show(9, ...invalidIds.map(id => source(id))), show('2', source(21)), null],
  scan('complete', [...invalidItems, null, false], [
    ...invalidIds.map(id => issue(id, 'inaccessible')), issue(21, 'broken'), null
  ])
);
assert.deepEqual(summarize(malformed), [
  [2, 'notSaved', 1, 0, 0, 0], [9, 'unconfirmed', 0, 0, 0, 0], ['2', 'unconfirmed', 0, 0, 0, 0]
]);
assert.deepEqual(Array.from(malformed.unmatched), invalidItems);

const catalog = JSON.parse(fs.readFileSync(path.join(root, 'catalog.json'), 'utf8'));
const empty = reconcile(catalog.shows, scan('complete'));
assert.equal(empty.rows.length, catalog.shows.length);
assert.equal(empty.rows.reduce((total, row) => total + row.archiveCopies, 0),
  catalog.shows.flatMap(show => show.sources).filter(source => source.status === 'OTD').length);
console.log('PASS recording coverage: catalog statuses, exact IDs, deduplicated copies, detached imports, incomplete scans, and no stale matches');

const versioned = (id, version, status) => Object.freeze({...source(id, status), version});
const dated = (id, date, ...sources) => Object.freeze({...show(id, ...sources), date});
const plex = (status, ...matches) => Object.freeze({status, matches: Object.freeze(matches)});
const filename = (date, version) => Object.freeze({date, version});
const summarizePlex = result => Array.from(result.rows, row => [
  row.show.id,
  row.status,
  Array.from(row.matchedSources, item => [item.sourceId, item.version]),
  row.candidateCount
]);
const unlinkedVersions = result => Array.from(result.unmatched, item => [item.date, item.version]);

const dateA = '2020-02-29';
const dateB = '2021-01-02';
const dateC = '2021-01-03';
const dateD = '2021-01-04';
const dateE = '2021-01-05';
const missingDate = '2021-01-06';
const plexShows = Object.freeze([
  dated(11, dateA, versioned(101, 'V.003', 'Confirmed'), versioned(102, 'V.01'), versioned(102, 'V.1'), versioned(103, 'V.00')),
  dated(12, dateB, versioned(111, 'V.01')),
  dated(13, dateC, versioned(121, 'V.00'), versioned(122, 'V.02\n'), versioned(123, 'v.05')),
  dated(14, dateD, versioned(131, 'V.01'), versioned(132, 'V.001', 'Confirmed')),
  dated(15, dateE, versioned(141, 'V.01')),
  dated(16, dateE, versioned(151, 'V.02'))
]);
const fullPlex = reconcilePlex(plexShows, plex('complete',
  filename(dateA, 3), filename(dateA, 1), filename(dateA, 1), filename(dateA, 8),
  filename(dateC, 0), filename(dateD, 1), filename(dateE, 2), filename(missingDate, 1)
));
assert.equal(fullPlex.inventoryStatus, 'complete');
assert.equal(fullPlex.rows[0].show, plexShows[0], 'Preserve the original catalog row for show navigation');
assert.deepEqual(summarizePlex(fullPlex), [
  [11, 'matched', [[102, 1], [101, 3]], 1],
  [12, 'notFound', [], 0],
  [13, 'possible', [], 1],
  [14, 'possible', [], 1],
  [15, 'possible', [], 1],
  [16, 'possible', [], 1]
]);
assert.deepEqual(unlinkedVersions(fullPlex), [[dateA, 8], [dateC, 0], [dateD, 1], [dateE, 2], [missingDate, 1]]);
const emptyPlex = reconcilePlex(plexShows, plex('complete'));
assert.deepEqual(summarizePlex(emptyPlex), [
  [11, 'notFound', [], 0], [12, 'notFound', [], 0], [13, 'unversioned', [], 0],
  [14, 'unversioned', [], 0], [15, 'unversioned', [], 0], [16, 'unversioned', [], 0]
]);
assert.deepEqual(summarizePlex(reconcilePlex(plexShows, plex('partial', filename(dateA, 1)))).slice(0, 2), [
  [11, 'matched', [[102, 1]], 0], [12, 'unchecked', [], 0]
]);
for (const [inventory, status] of [
  [null, 'idle'],
  [plex('idle', filename(dateA, 1)), 'idle'],
  [plex('loading', filename(dateA, 1)), 'loading'],
  [plex('unavailable', filename(dateA, 1)), 'unavailable'],
  [plex('unexpected', filename(dateA, 1)), 'unavailable'],
  [{status: 'complete'}, 'unavailable']
]) {
  const result = reconcilePlex(plexShows, inventory);
  assert.equal(result.inventoryStatus, status);
  assert.equal(result.unmatched.length, 0);
  assert.deepEqual(summarizePlex(result).slice(0, 2), [[11, 'unchecked', [], 0], [12, 'unchecked', [], 0]]);
}

const invalidPlex = reconcilePlex(plexShows, plex('complete',
  filename('2021-02-29', 1), filename('2020-02-30', 1), filename('2020-2-29', 1), filename('0000-01-01', 1),
  filename(dateB, -1), filename(dateB, '1'), filename(dateB, null), filename(dateB, 1000), filename(dateB, 1.5),
  Object.freeze({date: dateA, version: 99, file: 'private metadata'})
));
assert.equal(invalidPlex.inventoryStatus, 'partial');
assert.equal(invalidPlex.rows[1].status, 'unchecked');
assert.deepEqual(unlinkedVersions(invalidPlex), [[dateA, 99]]);
assert.deepEqual(Object.keys(invalidPlex.unmatched[0]), ['date', 'version']);
const catalogPlex = reconcilePlex(catalog.shows, plex('complete', filename('1997-06-25', 1), filename('2020-02-23', 1)));
assert.equal(catalogPlex.rows.length, catalog.shows.length);
assert.equal(catalogPlex.rows.find(row => row.show.date === '1997-06-25').status, 'possible', 'Two catalog sources share this date and version');
assert.equal(catalogPlex.rows.find(row => row.show.date === '2020-02-23').status, 'possible', 'Different source status cannot disambiguate matching versions');
assert.deepEqual(unlinkedVersions(catalogPlex), [['1997-06-25', 1], ['2020-02-23', 1]]);
console.log('PASS Plex recording coverage: exact dated versions, ambiguous and unmatched entries, inventory validation, and no stale absence claims');
