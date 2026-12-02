'use strict';
(() => {
  const {albums, plan} = window.IToolLiveAlbums;
  const byID = id => document.getElementById(id);
  const choices = byID('live-albums-choices');
  const tracks = byID('live-album-tracks');
  const status = byID('live-album-status');
  const play = byID('live-album-play');
  const playPlex = byID('live-album-play-plex');
  const plexSetup = byID('live-album-plex-setup');
  const cancel = byID('live-album-cancel');
  const mode = byID('live-album-mode');
  const minimumRating = byID('live-album-min-rating');
  const ratingField = byID('live-album-min-rating-field');
  const escape = value => String(value ?? '').replace(/[&<>"']/g, char => ({'&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'}[char]));
  const pair = ({showId, sourceId}) => `${showId}:${sourceId}`;
  let selected = albums[0].id;
  let request = null;
  let sequence = Date.now();
  let albumPlan;
  let sourceIndex;

  function sourceLabel(candidate) {
    const source = sourceIndex.get(pair(candidate));
    const rating = Number(source?.rating);
    const score = rating > 0 && rating <= 10 ? `${rating.toFixed(1)}/10` : 'Unrated';
    return `${candidate.date} · V.${String(candidate.version).padStart(2,'0')} · ${score}`;
  }

  function render(updateTracks = true) {
    const {albumTitle, tracks: songs} = request?.plan ?? albumPlan;
    const chosen = request?.entries ?? new Map();
    const phase = request?.status;
    const busy = phase === 'preparing';
    const candidates = songs.filter(song => song.sources.length).length;
    const random = mode.value === 'random';
    const floor = Number(minimumRating.value);
    const threshold = random && floor > 0 ? `${floor.toFixed(1)}/10` : '';
    byID('live-album-title').textContent = albumTitle;
    const plex = request?.provider === 'plex';
    play.disabled = busy || !albumPlan.tracks.some(song => song.sources.length);
    playPlex.disabled = busy;
    plexSetup.hidden = phase !== 'setup';
    cancel.hidden = !busy;
    if (busy && request.scanning) status.textContent = 'Checking the selected Live Plex library…';
    else if (busy) status.textContent = `Checking ${plex ? 'Plex' : 'archive'} track lists for ${songs.length} songs · ${request.completed} checked`;
    else if (phase === 'setup') status.textContent = 'Choose a Live Plex server and music library to play from Plex.';
    else if (phase === 'ready') {
      const skipped = songs.length - chosen.size;
      status.textContent = `${chosen.size} of ${songs.length} songs queued${skipped ? ` · ${skipped} unavailable` : ''}`;
    } else if (phase === 'unavailable') status.textContent = request.message ||
      (plex ? 'No playable songs were verified in the selected Live Plex library.' :
        'No playable songs were verified. Check the connection and try again.');
    else if (phase === 'cancelled') status.textContent = 'Canceled. Play the album to check again.';
    else if (threshold && !candidates) status.textContent = `No archive recordings meet ${threshold}. Lower the minimum sound rating to play.`;
    else if (threshold) status.textContent = `${candidates} of ${songs.length} songs have archive candidates rated ${threshold} or higher.`;
    else status.textContent = `${candidates} of ${songs.length} songs have archive candidates. Playback checks the actual recorded tracks.`;
    if (!updateTracks) return;

    tracks.innerHTML = songs.map((song, index) => {
      const queued = phase === 'ready' && chosen.get(index);
      const candidate = queued || song.sources[0];
      let detail = threshold ? `No candidate at ${threshold} or higher` : 'No archive candidate';
      if (candidate && (phase === 'ready' || phase === 'unavailable') && !queued) detail = 'No playable version verified';
      else if (candidate && random && !queued) detail = 'Eligible for random selection';
      else if (candidate) {
        const label = queued ? 'Queued from ' + (plex ? 'Plex' : 'TDP') : 'Top candidate';
        detail = `<button type="button" data-open="${escape(candidate.showId)}" aria-label="${escape(`Show details for ${song.title}, ${candidate.date}`)}">${label} · ${escape(sourceLabel(candidate))}</button>`;
      }
      return `<li><div class="live-album-track-row"><strong>${escape(song.title)}</strong><span class="small muted">${detail}</span></div></li>`;
    }).join('');
    for (const button of choices.querySelectorAll('button')) button.setAttribute('aria-pressed', String(button.dataset.album === selected));
  }

  function send(action, body) {
    const handler = window.toolMac?.player;
    if (typeof handler !== 'function') return false;
    handler({action, ...body});
    return true;
  }

  function stopPreparing() {
    if (request?.status !== 'preparing') return;
    request.status = 'cancelled';
    send('cancelLiveAlbum', {requestId: request.id});
  }

  function select(id) {
    stopPreparing();
    selected = id;
    request = null;
    albumPlan = makePlan();
    render();
  }

  function makePlan(plexMatches) {
    return plan(selected, window.CATALOG, {mode: mode.value, minimumRating: Number(minimumRating.value), plexMatches});
  }

  function plexScope() {
    const context = window.itoolPlexCoverageContext?.();
    return context && {serverId: context.serverId, libraryId: context.libraryId};
  }

  function sameScope(a, b) {
    return a && b && a.serverId === b.serverId && a.libraryId === b.libraryId;
  }

  function submitPlan() {
    const {plan, provider, scope, id} = request;
    if (!send('liveAlbum', {...plan, ...scope, provider, requestId: id})) {
      request.status = 'unavailable';
      render();
    }
  }

  function begin(provider) {
    const plex = provider === 'plex';
    const scope = plex ? plexScope() : null;
    request = {id: ++sequence, status: 'preparing', completed: 0, entries: new Map(), provider, scope, scanning: plex};
    if (!plex) {
      request.plan = mode.value === 'random' ? makePlan() : albumPlan;
      render();
      submitPlan();
      return;
    }
    if (!scope) request.status = 'setup';
    else if (!send('liveAlbumPlexInventory', {...scope, requestId: request.id})) request.status = 'unavailable';
    render();
  }

  function updateOptions() {
    const random = mode.value === 'random';
    ratingField.hidden = !random;
    minimumRating.disabled = !random;
    select(selected);
  }

  function catalogChanged() {
    sourceIndex = new Map();
    for (const show of window.CATALOG?.shows || []) {
      for (const source of show.sources || []) sourceIndex.set(pair({showId: show.id, sourceId: source.id}), source);
    }
    select(selected);
  }

  choices.innerHTML = albums.map(album => `<li><button type="button" data-album="${escape(album.id)}" aria-pressed="false"><strong>${escape(album.title)}</strong>${album.year ? `<span class="small mono muted">${escape(album.year)}</span>` : ''}</button></li>`).join('');
  choices.addEventListener('click', event => {
    const item = event.target.closest('[data-album]');
    if (item && selected !== item.dataset.album) select(item.dataset.album);
  });
  for (let rating = 0.5; rating <= 10; rating += 0.5) {
    minimumRating.add(new Option(`${rating.toFixed(1)} / 10 or higher`, String(rating)));
  }
  mode.addEventListener('change', updateOptions);
  minimumRating.addEventListener('change', updateOptions);
  play.addEventListener('click', () => begin('tdp'));
  playPlex.addEventListener('click', () => begin('plex'));
  plexSetup.addEventListener('click', () => byID('show-plex').click());
  cancel.addEventListener('click', () => {
    stopPreparing();
    render();
    (request.provider === 'plex' ? playPlex : play).focus();
  });
  window.itoolLiveAlbumPlexContextChanged = () => {
    const scope = plexScope();
    if (request?.status === 'setup' && scope) select(selected);
    else if (request?.status === 'preparing' && request.provider === 'plex' && !sameScope(request.scope, scope)) {
      stopPreparing();
      render();
    }
  };

  window.macLiveAlbumState = value => {
    if (request?.status !== 'preparing' || value?.requestId !== request.id) return;
    if (value.status === 'inventory' && request.scanning) {
      if (!sameScope(request.scope, plexScope())) {
        stopPreparing();
        render();
        return;
      }
      request.scanning = false;
      request.plan = makePlan(Array.isArray(value.matches) ? value.matches : []);
      if (!request.plan.tracks.some(song => song.sources.length)) {
        send('cancelLiveAlbum', {requestId: request.id});
        request.status = 'unavailable';
        request.message = 'No recordings in the selected Live Plex library match this album and rating setting.';
        render();
        return;
      }
      render();
      submitPlan();
      return;
    }
    if (!['preparing','ready','unavailable','cancelled'].includes(value.status)) return;
    request.status = value.status;
    const songs = request.plan?.tracks ?? albumPlan.tracks;
    if (Number.isInteger(value.completed)) request.completed = Math.max(0, Math.min(value.completed, songs.length));
    if (Array.isArray(value.entries)) {
      for (const entry of value.entries) {
        const candidate = songs[entry?.index]?.sources.find(source => pair(source) === pair(entry));
        if (candidate) request.entries.set(entry.index, candidate);
      }
    }
    render(value.status !== 'preparing');
  };
  window.itoolLiveAlbumsCatalogChanged = catalogChanged;
  catalogChanged();
})();
