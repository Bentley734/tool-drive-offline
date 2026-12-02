const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const root = path.join(__dirname, '..');
const template = fs.readFileSync(path.join(root, 'app.template.html'), 'utf8');
const engineSource = template.match(/<script id="itool-discovery-engine">([\s\S]*?)<\/script>/)?.[1];
assert.ok(engineSource, 'Load the discovery engine used by the catalog');
const context = vm.createContext({window:{}});
vm.runInContext(engineSource, context);
vm.runInContext(fs.readFileSync(path.join(root, 'macOS App/live-albums-data.js'), 'utf8'), context);
const {albums,plan} = context.window.IToolLiveAlbums;

const list = rows => Array.from(rows);
const source = (id,rating,version='V.01',status='OTD') => ({id,rating,version,status});
const show = (id,date,songs,sources,setlist=[]) => ({id,date,songs,sources,setlist});
assert.deepEqual(list(albums).map(({title,year,tracks}) => [title,year,tracks.length]), [
  ['Opiate',1992,6], ['Undertow',1993,10], ['Ænima',1996,15], ['Salival',2000,9],
  ['Lateralus',2001,13], ['10,000 Days',2006,11], ['Fear Inoculum',2019,10], ['Covers',null,13]
]);
assert.deepEqual(list(plan('opiate', []).tracks).map(row => row.title), [
  'Sweat', 'Hush', 'Part of Me', 'Cold and Ugly', 'Jerk-Off', 'Opiate'
]);
assert.deepEqual(list(plan('lateralus', []).tracks).slice(5,7).map(row => row.title), ['Parabol','Parabola']);
assert.equal(plan('unknown', []), null);
assert.ok(plan('fear-inoculum', {}).tracks.every(row => !row.sources.length), 'Keep unavailable tracks visible in release order');

const sample = [
  show(100,'2004-02-29',['46 and 2'],[source(12,9,'V.02'),source(11,9),source(11,9),source(13,10,'V.03','VC')]),
  show(90,'2004-02-29',['Forty-Six & 2'],[source(10,8)]),
  show(15,'2003-05-04',[],[source(30,9)],[null,{title:'Forty Six and 2'}]),
  show(12,'2003-05-04',['Forty Six & 2'],[source(26,9,'V.03')]),
  show(94,'2004-03-01',['Forty Six & 2'],[source(14,10,'V.00'),source(15,10,'V.01\n'),source(16,10,'1'),source(0,10)]),
  show(123,'2001-02-29',['Forty Six & 2'],[source(20,10)]),
  show(0,'2001-01-01',['Forty Six & 2'],[source(21,10)]),
  show(22,'2001-01-01',['Forty Six & 2 + Stinkfist'],[source(22,10)]),
  show(28,'2004-02-28',['Forty Six & 2'],[source(25,null),source(27,null,'V.02')]),
  show(103,'2004-03-01',['Forty Six & 2'],[source(24,5)]),
  show(26,'2001-02-28',['Aenema','Cold & Ugly','Opiate²'],[source(23,10)])
];
const expected = [26,30,11,12,24,25];
const fortySix = plan('aenima', sample).tracks[4];
assert.equal(fortySix.title, 'Forty Six & 2');
assert.ok(fortySix.aliases.includes('46 and 2'));
assert.deepEqual(list(fortySix.sources).map(row => row.sourceId), expected,
  'Rank OTD sources by their own rating, use deterministic ties, remove duplicate addresses, and bound attempts');
assert.deepEqual(list(plan('aenima', [...sample].reverse()).tracks[4].sources).map(row => row.sourceId), expected,
  'Ordering does not depend on the incoming catalog order');
assert.deepEqual(Object.keys(fortySix.sources[0]).sort(), ['date','showId','sourceId','version'],
  'The native lookup gets catalog source identity without audio positions or URLs');
assert.equal(plan('aenima', sample).tracks[12].sources[0].sourceId, 23,
  'Accents and ligatures normalize with the existing explorer rules');
const opiate = plan('opiate', {shows:sample});
assert.equal(opiate.tracks[3].sources[0].sourceId, 23, 'The documented title alias matches an exact title');
assert.equal(opiate.tracks[5].sources.length, 0, 'Opiate² is a different arrangement');

const randomOptions = {mode:'random', random:() => 0.999};
const randomAlbum = plan('aenima', sample, randomOptions);
const shuffled = list(randomAlbum.tracks[4].sources);
assert.deepEqual(list(randomAlbum.tracks).map(track => track.title), list(albums[2].tracks),
  'Random changes source selection while preserving album track order');
assert.equal(shuffled[0].sourceId, 27, 'No minimum can choose an unrated source outside the six highest');
assert.equal(shuffled.length, 6);
assert.equal(new Set(shuffled.map(({date,version}) => `${date}/${version}`)).size, shuffled.length,
  'Random sampling is without replacement across unique archive addresses');
const firstDraws = [...expected, 27].map((_, i, all) => plan('aenima', sample, {
  mode:'random', random:() => (i + 0.5) / all.length
}).tracks[4].sources[0].sourceId);
assert.deepEqual(firstDraws, [...expected, 27], 'Every eligible archive address has an equal first-draw interval');
const exactFloor = plan('aenima', sample, {...randomOptions, minimumRating:9});
assert.deepEqual(list(exactFloor.tracks[4].sources).map(row => row.sourceId), [12,26,30,11],
  'Random fallback candidates meet the minimum including sources rated exactly at it');
assert.equal(plan('aenima', sample, {...randomOptions, minimumRating:9.1}).tracks[4].sources.length, 0,
  'Unavailable songs remain empty at a fractional threshold above the best source rating');
assert.deepEqual(list(plan('aenima', sample, {minimumRating:10}).tracks[4].sources).map(row => row.sourceId), expected,
  'The Random rating floor has no effect on Highest rated mode');

const plexCatalog = [
  show(301,'2005-01-01',['Sober'],[source(31,7,'V.01','Confirmed'),source(32,10,'V.02')]),
  show(302,'2005-01-02',['Sober'],[source(33,8),source(34,10)]),
  show(303,'2005-01-03',['Sober'],[source(35,10)]),
  show(304,'2005-01-03',['Sober'],[source(36,9)]),
  show(305,'2005-01-04',['Sober'],[source(37,8)])
];
const plexMatches = [
  {date:'2005-01-01',version:1},{date:'2005-01-02',version:1},
  {date:'2005-01-03',version:1},{date:'2005-01-04',version:1}
];
const plexSongs = options => list(plan('undertow',plexCatalog,{plexMatches,...options}).tracks[2].sources).map(row=>row.sourceId);
assert.deepEqual(plexSongs({}), [37,31],
  'Plex ranks the selected library copies, including non-OTD copies, and rejects ambiguous catalog dates and versions');
assert.deepEqual(plexSongs({mode:'random',minimumRating:8,random:()=>0}),[37],
  'Random applies the rating floor after limiting candidates to the Plex inventory');
assert.deepEqual(plexSongs({plexMatches:[]}), [], 'An empty Plex inventory never falls back to TDP');

const archive = JSON.parse(fs.readFileSync(path.join(root, 'catalog.json'), 'utf8'));
const catalogShows = new Map(archive.shows.map(show => [show.id,show]));
for (const album of albums) {
  const playlist = plan(album.id, archive);
  assert.equal(playlist.albumTitle, album.title);
  assert.deepEqual(list(playlist.tracks).map(track => track.title), list(album.tracks));
  assert.ok(playlist.tracks.some(track => track.sources.length), `${album.title} is represented in the current archive`);
  for (const track of playlist.tracks) {
    assert.ok(track.sources.length <= 6);
    for (const candidate of track.sources) {
      const performance = catalogShows.get(candidate.showId);
      const recording = performance.sources.find(source => source.id === candidate.sourceId);
      assert.equal(candidate.date, performance.date);
      assert.equal(candidate.version, Number(recording.version.slice(2)));
      assert.equal(recording.status, 'OTD');
    }
  }
}
const covers = plan('covers', archive);
assert.ok(covers.tracks.find(({title}) => title === 'No Quarter').sources.length);
assert.ok(covers.tracks.find(({title}) => title === 'You Lied').sources.length);
console.log('PASS live albums: release order, exact aliases, source identity, highest and random selection, rating floor, and bounded fallback');
