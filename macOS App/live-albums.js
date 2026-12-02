'use strict';
(() => {
  const {albums, plan} = window.IToolLiveAlbums;
  const byID = id => document.getElementById(id);
  const choices = byID('live-albums-choices');
  const tracks = byID('live-album-tracks');
  const status = byID('live-album-status');
  const play = byID('live-album-play');
  const cancel = byID('live-album-cancel');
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
    const {albumTitle, tracks: songs} = albumPlan;
    const chosen = request?.entries ?? new Map();
    const phase = request?.status;
    const busy = phase === 'preparing';
    const candidates = songs.filter(song => song.sources.length).length;
    byID('live-album-title').textContent = albumTitle;
    play.disabled = busy || !candidates;
    cancel.hidden = !busy;
    if (busy) status.textContent = `Checking archive track lists for ${songs.length} songs · ${request.completed} checked`;
    else if (phase === 'ready') {
      const skipped = songs.length - chosen.size;
      status.textContent = `${chosen.size} of ${songs.length} songs queued${skipped ? ` · ${skipped} unavailable` : ''}`;
    } else if (phase === 'unavailable') status.textContent = 'No playable songs were verified. Check the connection and try again.';
    else if (phase === 'cancelled') status.textContent = 'Canceled. Play the album to check again.';
    else status.textContent = `${candidates} of ${songs.length} songs have archive candidates. Playback checks the actual recorded tracks.`;
    if (!updateTracks) return;

    tracks.innerHTML = songs.map((song, index) => {
      const queued = phase === 'ready' && chosen.get(index);
      const candidate = queued || song.sources[0];
      let detail = 'No archive candidate';
      if (candidate && (phase === 'ready' || phase === 'unavailable') && !queued) detail = 'No playable version verified';
      else if (candidate) {
        const label = queued ? 'Queued' : 'Top candidate';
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
    if (id !== selected) stopPreparing();
    selected = id;
    request = null;
    albumPlan = plan(selected, window.CATALOG);
    render();
  }

  function catalogChanged() {
    stopPreparing();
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
  play.addEventListener('click', () => {
    request = {id: ++sequence, status: 'preparing', completed: 0, entries: new Map()};
    render();
    if (!send('liveAlbum', {...albumPlan, requestId: request.id})) {
      request.status = 'unavailable';
      render();
    }
  });
  cancel.addEventListener('click', () => { stopPreparing(); render(); play.focus(); });

  window.macLiveAlbumState = value => {
    if (request?.status !== 'preparing' || value?.requestId !== request.id ||
        !['preparing','ready','unavailable','cancelled'].includes(value.status)) return;
    request.status = value.status;
    if (Number.isInteger(value.completed)) request.completed = Math.max(0, Math.min(value.completed, albumPlan.tracks.length));
    if (Array.isArray(value.entries)) {
      for (const entry of value.entries) {
        const candidate = albumPlan.tracks[entry?.index]?.sources.find(source => pair(source) === pair(entry));
        if (candidate) request.entries.set(entry.index, candidate);
      }
    }
    render(value.status !== 'preparing');
  };
  window.itoolLiveAlbumsCatalogChanged = catalogChanged;
  catalogChanged();
})();
