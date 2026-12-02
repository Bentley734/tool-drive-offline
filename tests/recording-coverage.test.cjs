'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const root = path.resolve(__dirname, '..');
const window = {};
vm.runInNewContext(fs.readFileSync(path.join(root, 'macOS App/recording-coverage-data.js'), 'utf8'), {window});
const {reconcile} = window.IToolRecordingCoverage;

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
