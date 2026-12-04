// Run with node and Playwright WebKit, or use --fixture PATH and open the HTML in a desktop browser.
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const {pathToFileURL} = require('node:url');

function installFixture() {
  const shows = [
    {id: 1, date: '2020-01-22', venue: 'American Airlines Center', city: 'Dallas', state: 'TX'},
    {id: 2, date: '2020-01-23', venue: 'Boston Garden', city: 'Boston', state: 'MA'},
    {id: 3, date: '2020-01-24', venue: 'Austin Music Hall', city: 'Austin', state: 'TX'},
    {id: 4, date: '2020-01-25', venue: 'State Theatre', city: 'Detroit', state: 'MI'}
  ];
  const files = [
    {token: 'a', filename: '2020-01-22 Dallas.jpg'},
    {token: 'b', filename: '2020-01-23 Boston new.jpg'},
    {token: 'c', filename: 'Austin unsigned.png'},
    {token: 'd', filename: '2020-01-25 Detroit A.jpg'},
    {token: 'e', filename: '2020-01-25 Detroit B.jpg'}
  ];
  const savedKey = 'poster-wall-test-library';
  const stageKey = 'poster-wall-test-stage';
  if (sessionStorage.getItem(stageKey) !== 'reloaded') {
    sessionStorage.setItem(savedKey, JSON.stringify([{showId: 2, filename: 'original.jpg', sourceId: 22}]));
  }
  const records = new Map(JSON.parse(sessionStorage.getItem(savedKey)).map(record => [record.showId, record]));
  const commands = [], plays = [];
  const jpeg = document.createElement('canvas').toDataURL('image/jpeg');
  const fixture = {records, commands, plays, stageKey, savedKey, files, delay: 0};
  window.posterFixture = fixture;
  window.itoolPosters = {
    shows: () => shows,
    match: (filename, catalog) => window.itoolPosterMatch(filename, catalog),
    sources: id => [1, 2].map(number => ({id: id * 10 + number, label: 'V.0' + number})),
    plexReady: () => true,
    play: (showId, sourceId, route) => { plays.push({showId, sourceId, route}); return true; },
    open: () => {}
  };
  window.toolMac = {posters(request) {
    commands.push(request);
    const showId = Number(request.showId);
    const record = records.get(showId);
    let reply;
    switch (request.action) {
      case 'list': reply = {event: 'list', items: [...records.values()]}; break;
      case 'pick': reply = {event: 'picked', items: files, skipped: 0}; break;
      case 'preview': case 'image':
        reply = {event: 'image', showId: request.showId, token: request.token, dataURL: jpeg}; break;
      case 'assign': {
        const file = files.find(item => item.token === request.token);
        if (!file) throw Error('Assign used an unknown token');
        const assigned = {showId, filename: file.filename, sourceId: request.sourceId || record?.sourceId || 0};
        records.set(showId, assigned);
        reply = {...assigned, event: 'saved'};
        break;
      }
      case 'prefer':
        if (!record) throw Error('Updated preference for an unknown show');
        record.sourceId = Number(request.sourceId);
        reply = {...record, event: 'saved'};
        break;
      case 'remove':
        records.delete(showId);
        reply = {showId, event: 'removed'}; break;
      case 'finish': break;
      default: throw Error('Unknown poster request: ' + request.action);
    }
    sessionStorage.setItem(savedKey, JSON.stringify([...records.values()]));
    if (reply) setTimeout(() => window.macPosterState({...reply, requestId: request.requestId}), request.action === 'assign' ? fixture.delay : 0);
  }};
}

async function runChecks() {
  const {records, commands, plays, stageKey, savedKey} = window.posterFixture;
  const id = key => document.getElementById(key);
  const check = (condition, label) => { if (!condition) throw Error(label); };
  const until = async (condition, label) => {
    const deadline = Date.now() + 10000;
    while (!condition()) {
      if (Date.now() >= deadline) throw Error('Timed out: ' + label + '. ' + id('poster-status').textContent);
      await new Promise(resolve => setTimeout(resolve, 15));
    }
  };
  const edit = (element, value, event) => {
    element.value = value;
    element.dispatchEvent(new Event(event, {bubbles: true}));
  };
  const tiles = () => [...id('poster-grid').querySelectorAll('li')];
  const openDetails = tile => {
    const details = tile.querySelector('details');
    if (!details.open) details.querySelector('summary').click();
  };
  id('posters-panel').hidden = false;
  document.dispatchEvent(new Event('itool-posters-open'));
  await until(() => !id('poster-pick-folder').disabled && tiles().length > 0, 'initial library');

  const firstFrame = tiles()[0].querySelector('.poster-frame');
  firstFrame.scrollIntoView();
  await until(() => {
    const image = firstFrame.querySelector('img');
    return !image.hidden && image.complete && image.naturalWidth > 0;
  }, 'loading and decoding a visible poster');

  if (sessionStorage.getItem(stageKey) === 'reloaded') {
    check(tiles().length === 4, 'Recovered four posters after page reload');
    edit(id('poster-filter'), 'Dallas', 'input');
    await until(() => tiles().length === 1, 'filtering Dallas after reload');
    const tile = tiles()[0];
    openDetails(tile);
    const preference = tile.querySelector('[data-role="source"]');
    check(preference && preference.value === '12', 'Recovered preferred source after page reload');
    tile.querySelector('.poster-face').click();
    check(plays.length === 1 && plays[0].showId === 1 && plays[0].sourceId === 12, 'Preferred source playback');
    tile.querySelector('[data-action="plex"]').click();
    check(plays[1]?.sourceId === 12 && plays[1]?.route === 'plex', 'Preferred source Plex playback');
    tile.querySelector('[data-action="remove"]').click();
    check(records.has(1), 'First remove click preserves the poster');
    tile.querySelector('[data-action="cancel-remove"]').click();
    check(records.has(1), 'Cancel remove preserves the poster');
    tile.querySelector('[data-action="remove"]').click();
    tile.querySelector('[data-action="remove"]').click();
    await until(() => !records.has(1) && !tiles().length, 'confirmed removal');
    edit(id('poster-filter'), '', 'input');
    await until(() => tiles().length === 3, 'three remaining posters');
    // Stop a folder import while the first native write is still in flight.
    const fixture = window.posterFixture;
    fixture.files.splice(0, fixture.files.length,
      {token: 'again', filename: '2020-01-22 Dallas again.jpg'},
      {token: 'review', filename: 'Poster to review.png'});
    fixture.delay = 250;
    id('poster-pick-folder').click();
    await until(() => records.has(1), 'in-flight import');
    id('poster-finish').click();
    await until(() => id('poster-import').hidden, 'stopped import');
    check(tiles().length === 4 && /1 skipped/.test(id('poster-status').textContent), 'Stopped import retained the completed file and skipped review');
    sessionStorage.removeItem(stageKey);
    sessionStorage.removeItem(savedKey);
    id('test-result').textContent = 'PASS — folder import, safe duplicate review, manual assignment, replacement, filtering, recording choice, Plex and direct playback, reload, removal, and stopping a bulk import.';
    id('test-result').dataset.outcome = 'pass';
    return;
  }

  id('poster-pick-folder').click();
  await until(() => records.has(1) && !id('poster-review-body').hidden, 'one exact match and a review queue');
  check(commands.some(request => request.action === 'pick' && request.folder === true), 'Folder picker request');
  check(commands.filter(request => request.action === 'assign').length === 1, 'Only Dallas auto-saved');
  check(records.get(2).filename === 'original.jpg' && !records.has(4), 'Existing artwork and competing files await review');
  const seen = new Set();
  while (seen.size !== 4) {
    await until(() => !id('poster-review-body').hidden && !id('poster-skip').disabled &&
      id('poster-filename').textContent && !seen.has(id('poster-filename').textContent), 'next file for review');
    const filename = id('poster-filename').textContent;
    seen.add(filename);
    if (filename.includes('Detroit B')) { id('poster-skip').click(); continue; }
    const [city, showId] = filename.includes('Boston') ? ['Boston', 2] :
      filename.includes('Detroit A') ? ['Detroit', 4] : ['Austin', 3];
    edit(id('poster-show-search'), city, 'input');
    await until(() => [...id('poster-show-choice').options].some(option => option.value === String(showId)), 'manual show search');
    edit(id('poster-show-choice'), String(showId), 'change');
    check(!id('poster-assign').disabled, 'Can assign ' + city);
    id('poster-assign').click();
    if (city === 'Boston') {
      check(records.get(2).filename === 'original.jpg', 'First replace click preserves original poster');
      id('poster-assign').click();
    }
    await until(() => records.get(showId)?.filename === filename, 'assigned ' + city);
  }
  await until(() => commands.some(request => request.action === 'finish') && tiles().length === 4, 'completed import');
  check(records.get(2).sourceId === 22, 'Replacement preserves preferred recording');
  edit(id('poster-filter'), 'Dallas', 'input');
  await until(() => tiles().length === 1 && /Dallas/i.test(tiles()[0].textContent), 'wall city filter');
  openDetails(tiles()[0]);
  edit(tiles()[0].querySelector('[data-role="source"]'), '12', 'change');
  await until(() => records.get(1).sourceId === 12, 'persisting preferred recording');
  sessionStorage.setItem(stageKey, 'reloaded');
  location.reload();
}

function writeFixture(destination) {
  const source = name => fs.readFileSync(path.join(__dirname, '..', 'macOS App', name), 'utf8');
  const blocks = [source('poster-match.js'), '(' + installFixture.toString() + ')();', source('poster-wall.js'),
    '(' + runChecks.toString() + `)().catch(error => {
       const result = document.getElementById('test-result');
       result.textContent = 'FAIL — ' + error.message;
       result.dataset.outcome = 'fail';
     });`];
  const scripts = blocks.map(script => '<script>' + script.replace(/<\/script>/gi, '<\\/script>') + '</script>');
  fs.writeFileSync(destination, '<!DOCTYPE html><meta charset="utf-8"><title>iTool poster wall tests</title>' +
    '<style>[hidden]{display:none!important}' + source('poster-wall.css') + '</style>' +
    '<h1 id="test-result">Running concert poster wall checks…</h1>' + source('poster-wall.html') + scripts.join('\n'));
}

async function main() {
  if (process.argv[2] === '--fixture' && process.argv[3]) {
    writeFixture(process.argv[3]);
    return;
  }
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'itool-poster-tests-'));
  let browser;
  try {
    const fixture = path.join(directory, 'posters.html');
    writeFixture(fixture);
    browser = await require('playwright').webkit.launch();
    const page = await browser.newPage();
    await page.goto(pathToFileURL(fixture).href);
    const result = page.locator('#test-result[data-outcome]');
    await result.waitFor({timeout: 60000});
    const message = await result.textContent();
    if (await result.getAttribute('data-outcome') !== 'pass') throw Error(message);
    console.log(message);
  } finally {
    if (browser) await browser.close();
    fs.rmSync(directory, {recursive: true, force: true});
  }
}
main().catch(error => { console.error(error.message); process.exitCode = 1; });
