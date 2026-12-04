'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const match = require('../macOS App/poster-match.js');
const {shows} = require('../catalog.json');
const dallas = 2020012201;

for (const name of ['TOOL - 2020-01-22 Dallas.jpg', 'poster_2020_01_22.png', '2020.01.22.jpg',
                    'tool20200122v2.jpg', '1-22-2020.jpeg', '22.01.2020.png']) {
  assert.deepEqual(match(name, shows), {showIds: [dallas], reason: 'exact'}, name);
}
for (const name of ['Dallas poster.png', '1202001220.jpg', '2020-01-220.jpg', '/2020-01-22/Untitled.jpg',
                    'C:\\2020-01-22\\Untitled.png', 'poster-01.22.20.jpg']) {
  assert.deepEqual(match(name, shows), {showIds: [], reason: 'no-date'}, name);
}
for (const name of ['2020-00-22.png', '2019-02-29.jpg', '20200431.jpg', '31.02.2020.jpg']) {
  assert.deepEqual(match(name, shows), {showIds: [], reason: 'invalid-date'}, name);
}
const dates = [{id: 8, date: '2020-01-02'}, {id: 9, date: '2020-02-01'}];
assert.deepEqual(match('01-02-2020.png', dates), {showIds: [8, 9], reason: 'ambiguous-date'});
assert.deepEqual(match('01-02-2020.png', dates.slice(0, 1)), {showIds: [8], reason: 'ambiguous-date'});
assert.deepEqual(match('2.2.2020.png', [{id: 8, date: '2020-02-02'}]), {showIds: [8], reason: 'exact'});
assert.deepEqual(match('2000.02.29.png', [{id: 6, date: '2000-02-29'}]), {showIds: [6], reason: 'exact'});
assert.deepEqual(match('2100.02.29.png', []), {showIds: [], reason: 'invalid-date'});
assert.deepEqual(match('Poster 2020-01-02 and 20200201.png', dates), {showIds: [8, 9], reason: 'multiple-dates'});
assert.deepEqual(match('Poster 2020-01-02_2020-12-24.png', dates), {showIds: [8], reason: 'multiple-dates'});
assert.deepEqual(match('Poster 2020-01-02–03.png', dates), {showIds: [8], reason: 'multiple-dates'});
assert.deepEqual(match('Poster 2020-02-29.png', dates), {showIds: [], reason: 'no-show'});
assert.deepEqual(match('Poster 2020-01-02.png', [...dates, {id: 15, date: dates[0].date}]),
                 {showIds: [8, 15], reason: 'multiple-shows'});

const context = {window: {}};
vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../macOS App/poster-match.js'), 'utf8'), context);
assert.equal(context.window.itoolPosterMatch('Dallas_2020-01-22.jpg', shows).reason, 'exact');
console.log('Poster filename matching passed.');
