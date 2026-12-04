'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const origin = 'https://tooldriveproject.net';
const script = fs.readFileSync(path.join(__dirname, '../Shared/tool-drive-review.js'), 'utf8');
const operation = new vm.Script('(async function(request) {\n' + script + '\n})');
const target = {showId: 1997062501, sourceId: 2801};
const recording = {id: target.sourceId, ver: 'V.01', status: 'OTD'};
const reviewPath = '/api/reviews/submit.php';
const sessionPath = '/api/auth/session.php';

function fixture() {
  const state = {
    username: 'alice',
    sources: {[target.showId]: [{id: 459, ver: 'V.01', status: 'OTD'}, recording]},
    reviews: [],
    ratings: [],
    origin,
    overrides: {},
    calls: [],
  };
  const ok = data => ({ok: true, data});
  const endpoints = {
    [sessionPath]: () => ok({
      loggedIn: Boolean(state.username),
      user: state.username ? {username: state.username, displayName: 'Public Name', email: 'private@example.test'} : null,
    }),
    '/api/reviews/mine.php': () => ok({reviews: state.reviews}),
    '/api/ratings/mine.php': () => ok({ratings: state.ratings}),
    '/data/02-sources.js': () => 'const SOURCES_DATA = ' + JSON.stringify(state.sources) + ';',
    [reviewPath]: () => ok({}),
  };
  state.invoke = async function(action, values = {}) {
    const location = new URL(state.origin + '/?show=1997062501&src=1&view=full');
    const context = vm.createContext({
      location, document: {location}, URL, AbortController, AbortSignal, Headers, TextEncoder, TextDecoder,
      setTimeout, clearTimeout,
      fetch: async (input, options = {}) => {
        const url = new URL(input.url || input, location);
        assert.equal(url.origin, origin, 'All requests stay on the official origin');
        const method = String(options.method || input.method || 'GET').toUpperCase();
        state.calls.push({url, method, body: options.body && JSON.parse(options.body)});
        const handler = state.overrides[url.pathname] || endpoints[url.pathname];
        assert.ok(handler, 'Unexpected request to ' + url.pathname);
        const data = handler(options);
        const reply = data instanceof Response ? data :
          new Response(typeof data === 'string' ? data : JSON.stringify(data), {
            headers: {'content-type': typeof data === 'string' ? 'text/javascript' : 'application/json'},
          });
        Object.defineProperty(reply, 'url', {value: url.href});
        return reply;
      },
    });
    vm.runInContext('window = self = top = globalThis', context);
    return operation.runInContext(context)({action, ...target, ...values});
  };
  state.posts = () => state.calls.filter(call => call.method === 'POST');
  return state;
}

async function run() {
  const site = fixture();
  site.reviews = [{recordingId: 459, rating: 1, text: 'Another tape'}];
  site.ratings = [{recordingId: target.sourceId, rating: 7}];
  const legacy = await site.invoke('read');
  assert.equal(legacy.state, 'ready');
  assert.equal(legacy.rating, 7);
  assert.equal(legacy.review || '', '');
  assert.ok(legacy.account);
  assert.ok(!JSON.stringify(legacy).includes('private@example.test'));
  site.reviews.push({recordingId: String(target.sourceId), rating: 9, text: 'My older review'});
  const existing = await site.invoke('read');
  assert.equal(existing.rating, 9);
  assert.equal(existing.review, 'My older review');
  assert.deepEqual(site.posts(), [], 'Opening and reloading never write');

  const text = 'Ænema sounds great.\nLove this taper’s mix 🎧';
  const edit = {account: existing.account, rating: 10, review: '  ' + text + '\n'};
  site.sources[target.showId].reverse();
  const saved = await site.invoke('submit', edit);
  assert.equal(saved.state, 'saved');
  assert.equal(saved.rating, 10);
  assert.equal(saved.review, text);
  assert.equal(saved.account, existing.account);
  assert.equal(site.posts().length, 1);
  assert.equal(site.posts()[0].url.pathname, reviewPath);
  assert.deepEqual(site.posts()[0].body, {recordingId: target.sourceId, rating: 10, text});

  for (const change of [{rating: 0}, {rating: 11}, {rating: 3.5}, {review: ' \n '}, {account: ''}]) {
    assert.notEqual((await site.invoke('submit', {...edit, ...change})).state, 'saved');
  }
  assert.equal(site.posts().length, 1, 'Invalid drafts never reach the submission endpoint');

  site.username = 'bob';
  assert.notEqual((await site.invoke('submit', edit)).state, 'saved');
  site.username = null;
  assert.equal((await site.invoke('read')).state, 'signedOut');
  assert.equal((await site.invoke('submit', edit)).state, 'signedOut');
  assert.equal(site.posts().length, 1, 'Changing accounts or expiring a session cannot post the old draft');
  site.username = 'alice';
  let sessionReads = 0;
  site.overrides[sessionPath] = () => ({ok: true, data: {loggedIn: true, user: {username: ++sessionReads === 1 ? 'alice' : 'bob'}}});
  const switched = await site.invoke('read');
  assert.equal(switched.state, 'signedOut');
  assert.ok(!switched.review, 'A read overlapping a switch must not expose the previous user’s draft');
  site.overrides[sessionPath] = () => ({ok: true, data: {loggedIn: true, user: {username: 'alice', displayNameIsPlaceholder: true}}});
  assert.equal((await site.invoke('submit', edit)).state, 'signedOut');
  delete site.overrides[sessionPath];

  for (const sources of [
    {[target.showId]: [{...recording, status: 'Confirmed'}]},
    {[target.showId]: [recording, recording]},
    {[target.showId]: [recording], '2001091601': [recording]},
    {'2001091601': [recording]},
  ]) {
    site.sources = sources;
    assert.equal((await site.invoke('submit', edit)).state, 'error');
  }
  assert.equal(site.posts().length, 1, 'Unavailable, duplicate or moved sources cannot receive a review');
  site.sources = {[target.showId]: [recording]};

  for (const response of [() => new Response('maintenance', {status: 502}), () => new Response('{')]) {
    site.overrides[sessionPath] = response;
    assert.equal((await site.invoke('submit', edit)).state, 'error');
  }
  delete site.overrides[sessionPath];
  const sourceFile = '/data/02-sources.js';
  for (const response of [
    () => 'const SOURCES_DATA = {"1997062501":[bad]};',
    () => new Response('unavailable', {headers: {'content-length': '8388608'}}),
  ]) {
    site.overrides[sourceFile] = response;
    assert.equal((await site.invoke('submit', edit)).state, 'error');
  }
  delete site.overrides[sourceFile];
  assert.equal(site.posts().length, 1, 'Failed preflight never writes');
  site.overrides[reviewPath] = () => ({ok: false, error: 'rate_limited'});
  assert.equal((await site.invoke('submit', edit)).state, 'error');
  site.overrides[reviewPath] = () => ({ok: false, error: 'not_logged_in'});
  assert.equal((await site.invoke('submit', edit)).state, 'signedOut');
  for (const response of [
    () => { throw new TypeError('connection lost'); },
    () => new Response('{'),
    () => ({message: 'unexpected reply'}),
    () => new Response('{"ok":true}', {status: 503}),
  ]) {
    site.overrides[reviewPath] = response;
    const before = site.posts().length;
    assert.equal((await site.invoke('submit', edit)).state, 'unknown');
    assert.equal(site.posts().length, before + 1, 'Uncertain writes are never replayed automatically');
  }

  site.origin = 'https://other.example';
  const before = site.calls.length;
  assert.equal((await site.invoke('submit', edit)).state, 'error');
  assert.equal(site.calls.length, before, 'A different document origin cannot use the review transport');
  console.log('PASS signed-in reviews: prefill, account and recording identity, validation, write confirmation and recovery');
}

run().catch(error => { console.error(error); process.exitCode = 1; });
