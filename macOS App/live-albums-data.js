'use strict';
window.IToolLiveAlbums = (() => {
  const discovery = window.IToolDiscovery;
  const candidateLimit = 6;
  // Release sequences follow the digital release metadata or Salival audio CD.
  // Covers follow the Tool Drive Project's cover category in data/03-songs.js.
  const albums = Object.freeze([
    ['opiate', 'Opiate', 1992, [
      'Sweat', 'Hush', 'Part of Me', 'Cold and Ugly', 'Jerk-Off', 'Opiate'
    ]],
    ['undertow', 'Undertow', 1993, [
      'Intolerance', 'Prison Sex', 'Sober', 'Bottom', 'Crawl Away', 'Swamp Song',
      'Undertow', '4°', 'Flood', 'Disgustipated'
    ]],
    ['aenima', 'Ænima', 1996, [
      'Stinkfist', 'Eulogy', 'H.', 'Useful Idiot', 'Forty Six & 2',
      'Message to Harry Manback', 'Hooker with a Penis', 'Intermission', 'Jimmy',
      'Die Eier von Satan', 'Pushit', 'Cesaro Summability', 'Ænema', '(-) Ions', 'Third Eye'
    ]],
    ['salival', 'Salival', 2000, [
      'Third Eye', 'Part of Me', 'Pushit', 'Message to Harry Manback II',
      'You Lied', 'Merkaba', 'No Quarter', 'LAMC', "Maynard's Dick"
    ]],
    ['lateralus', 'Lateralus', 2001, [
      'The Grudge', 'Eon Blue Apocalypse', 'The Patient', 'Mantra', 'Schism',
      'Parabol', 'Parabola', 'Ticks & Leeches', 'Lateralus', 'Disposition',
      'Reflection', 'Triad', 'Faaip de Oiad'
    ]],
    ['10000-days', '10,000 Days', 2006, [
      'Vicarious', 'Jambi', 'Wings for Marie (Pt 1)', '10,000 Days (Wings, Pt 2)',
      'The Pot', 'Lipan Conjuring', 'Lost Keys (Blame Hofmann)', 'Rosetta Stoned',
      'Intension', 'Right in Two', 'Viginti Tres'
    ]],
    ['fear-inoculum', 'Fear Inoculum', 2019, [
      'Fear Inoculum', 'Pneuma', 'Litanie contre la Peur', 'Invincible', 'Legion Inoculant',
      'Descending', 'Culling Voices', 'Chocolate Chip Trip', '7empest', 'Mockingbeat'
    ]],
    ['covers', 'Covers', null, [
      'You Lied', 'No Quarter', "B'Boom", 'Hand of Doom', 'Stranglehold',
      'Commando', 'Demon Cleaner', 'Spasm', 'Soundscapes', 'Happy Birthday to You',
      "Some Days It's Dark", 'Holiday in Cambodia', 'A Passage to Bangkok'
    ]]
  ].map(([id, title, year, tracks]) => Object.freeze({id, title, year, tracks: Object.freeze(tracks)})));

  // Alternate release spellings carry the same track identity. Distinct
  // arrangements and combined titles must not match by substring.
  const alternateTitles = new Map([
    ['Cold and Ugly', ['Cold & Ugly', 'Cold and Ugly (Live)']],
    ['Jerk-Off', ['Jerk-Off (Live)']],
    ['Wings for Marie (Pt 1)', ['Wings for Marie, Pt. 1']],
    ['LAMC', ['L.A.M.C.']]
  ]);
  const validID = value => Number.isSafeInteger(value) && value > 0;
  const validDate = value => {
    if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value) || value.startsWith('0000')) return false;
    const date = new Date(value + 'T00:00:00Z');
    return Number.isFinite(date.getTime()) && date.toISOString().slice(0,10) === value;
  };
  const compare = (a,b) => b.rating-a.rating || a.date.localeCompare(b.date)
    || a.showId-b.showId || a.version-b.version || a.sourceId-b.sourceId;

  function indexShows(shows, plexMatches) {
    const plex = Array.isArray(plexMatches);
    const plexVersions = new Map();
    const dateCounts = new Map();
    if (plex) {
      for (const match of plexMatches) {
        if (!validDate(match?.date) || !Number.isInteger(match.version) || match.version < 1 || match.version > 999) continue;
        if (!plexVersions.has(match.date)) plexVersions.set(match.date, new Set());
        plexVersions.get(match.date).add(match.version);
      }
      for (const show of shows) {
        if (validID(show?.id) && validDate(show.date)) dateCounts.set(show.date, (dateCounts.get(show.date) || 0) + 1);
      }
    }
    return shows.flatMap(show => {
      if (!validID(show?.id) || !validDate(show.date) || !Array.isArray(show.sources)) return [];
      const inventory = plexVersions.get(show.date);
      if (plex && (!inventory || dateCounts.get(show.date) !== 1)) return [];
      const versionIds = new Map();
      const sources = show.sources.flatMap(source => {
        if (!validID(source?.id) || (!plex && source.status !== 'OTD') || typeof source.version !== 'string') return [];
        const versionText = /^V\.(\d{1,3})$/.exec(source.version);
        if (!versionText || versionText[0] !== source.version || Number(versionText[1]) < 1) return [];
        const version = Number(versionText[1]);
        if (plex && !inventory.has(version)) return [];
        if (plex) {
          if (!versionIds.has(version)) versionIds.set(version, new Set());
          versionIds.get(version).add(source.id);
        }
        const rating = Number.isFinite(source.rating) && source.rating > 0 && source.rating <= 10 ? source.rating : 0;
        return [{showId:show.id, sourceId:source.id, date:show.date, version, rating}];
      }).filter(source => !plex || versionIds.get(source.version).size === 1);
      if (!sources.length) return [];
      const songs = Array.isArray(show.songs) ? show.songs.filter(song => typeof song === 'string') : [];
      const setlist = Array.isArray(show.setlist)
        ? show.setlist.filter(entry => typeof entry === 'string' || typeof entry?.title === 'string') : [];
      const performed = new Set(discovery.songs({songs,setlist}).map(discovery.key));
      return [{performed,sources}];
    });
  }

  function plan(albumId, catalog, {mode = 'highest', minimumRating = 0, random = Math.random, plexMatches} = {}) {
    const album = albums.find(edition => edition.id === albumId);
    if (!album) return null;
    const randomMode = mode === 'random';
    const ratingFloor = randomMode && Number.isFinite(minimumRating) ? minimumRating : 0;
    const shows = Array.isArray(catalog) ? catalog : catalog?.shows;
    const indexed = indexShows(Array.isArray(shows) ? shows : [], plexMatches);
    const tracks = album.tracks.map(title => {
      const group = discovery.aliasGroups.find(([name]) => discovery.key(name) === discovery.key(title));
      const aliases = [...new Set([...(group?.[1] || []), ...(alternateTitles.get(title) || [])])];
      const names = [...new Set([title,...aliases].map(discovery.key))];
      const ranked = indexed.flatMap(show => names.some(name => show.performed.has(name)) ? show.sources : []).sort(compare);
      const sources = [];
      const addresses = new Set();
      for (const {showId,sourceId,date,version,rating} of ranked) {
        const address = `${date}/${version}`;
        if (rating < ratingFloor || addresses.has(address)) continue;
        addresses.add(address);
        sources.push({showId,sourceId,date,version});
        if (!randomMode && sources.length === candidateLimit) break;
      }
      if (randomMode) {
        // Pick only the needed positions from the full pool, without replacement.
        for (let i = 0; i < Math.min(candidateLimit, sources.length); i++) {
          const pick = i + Math.floor(random() * (sources.length - i));
          [sources[i], sources[pick]] = [sources[pick], sources[i]];
        }
      }
      return {title,aliases,sources:sources.slice(0, candidateLimit)};
    });
    return {albumTitle:album.title,tracks};
  }

  return Object.freeze({albums,plan});
})();
