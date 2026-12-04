'use strict';
(() => {
  const el = name => document.getElementById('poster-' + name);
  const panel = document.getElementById('posters-panel');
  const pageSize = 24;
  const pending = new Map();
  const editing = new Set();
  let posters = new Map();
  let shows = new Map();
  let page = 0;
  let sequence = Date.now();
  let ready = false;
  let listing = false;
  let picking = false;
  let session = null;
  let changedDuringImport = false;

  const api = () => window.itoolPosters;
  const status = message => { el('status').textContent = message; };
  const normalize = text => String(text || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  const location = show => [show?.city, show?.state, show?.country].filter(Boolean).join(', ');
  const showName = show => [show.date, show.venue, location(show)].filter(Boolean).join(' · ');
  const setCatalog = () => { shows = new Map(api().shows().map(show => [Number(show.id), show])); };

  function send(body) {
    if (typeof window.toolMac?.posters !== 'function') throw new Error('Poster storage is unavailable.');
    window.toolMac.posters(body);
  }

  function request(action, data) {
    return new Promise((resolve, reject) => {
      const requestId = ++sequence;
      pending.set(requestId, {resolve, reject});
      try { send({action, requestId, ...data}); }
      catch (error) { pending.delete(requestId); reject(error); }
    });
  }

  function updateButtons() {
    const disabled = !ready || listing || picking || !!session || editing.size > 0;
    el('pick-files').disabled = disabled;
    el('pick-folder').disabled = disabled;
  }

  function load() {
    if (listing || session || picking) return;
    setCatalog();
    if (ready) { renderWall(); return; }
    listing = true;
    updateButtons();
    status('Loading posters…');
    el('retry').hidden = true;
    try { send({action: 'list'}); }
    catch (error) { showNativeError(error.message); }
  }

  function showNativeError(message) {
    listing = picking = false;
    status(message || 'Could not load posters.');
    el('retry').hidden = ready;
    updateButtons();
  }

  function pick(folder) {
    if (!ready || session || picking || editing.size) return;
    picking = true;
    updateButtons();
    status('');
    try { send({action: 'pick', folder}); }
    catch (error) { showNativeError(error.message); }
  }

  function node(tag, className, text) {
    const result = document.createElement(tag);
    if (className) result.className = className;
    if (text != null) result.textContent = text;
    return result;
  }

  function button(text, action) {
    const result = node('button', '', text);
    result.type = 'button';
    result.dataset.action = action;
    return result;
  }

  function options(select, items) {
    select.replaceChildren(...items.map(([value, label]) => {
      const option = node('option', '', label);
      option.value = String(value);
      return option;
    }));
  }

  // Limit native decoding and keep only this page's images in the DOM.
  let imageObserver;
  let imagesInFlight = 0;
  let imageQueue = [];
  const grid = el('grid');
  function drainImages() {
    while (imagesInFlight < 3 && imageQueue.length) {
      const img = imageQueue.shift();
      if (!grid.contains(img) || panel.hidden) continue;
      imagesInFlight++;
      request('image', {showId: Number(img.dataset.showId)}).then(result => {
        if (!grid.contains(img)) return;
        if (result.event !== 'image' || Number(result.showId) !== Number(img.dataset.showId) || !result.dataURL) {
          throw new Error('Poster unavailable');
        }
        img.src = result.dataURL;
        img.hidden = false;
        img.previousElementSibling.hidden = true;
      }).catch(() => {
        if (grid.contains(img)) img.previousElementSibling.textContent = 'Poster unavailable';
      }).finally(() => { imagesInFlight--; drainImages(); });
    }
  }

  function observeImages() {
    const frames = grid.querySelectorAll('.poster-frame');
    if (!window.IntersectionObserver) {
      imageQueue.push(...Array.from(frames, frame => frame.querySelector('img')));
      drainImages();
      return;
    }
    if (!imageObserver) {
      imageObserver = new IntersectionObserver(entries => {
        for (const entry of entries) {
          if (entry.isIntersecting && grid.contains(entry.target) && !panel.hidden) {
            imageObserver.unobserve(entry.target);
            imageQueue.push(entry.target.querySelector('img'));
          }
        }
        drainImages();
      }, {rootMargin: '240px'});
    }
    for (const frame of frames) imageObserver.observe(frame);
  }

  function card(item) {
    const id = Number(item.showId);
    const show = shows.get(id);
    const sources = show ? api().sources(id) : [];
    const preferred = sources.find(source => Number(source.id) === Number(item.sourceId));
    const tile = node('li', 'poster-tile');
    tile.dataset.showId = String(id);
    const face = button('', 'play');
    face.className = 'poster-face';
    face.disabled = !show;
    const label = show ? showName(show) : item.filename;
    face.setAttribute('aria-label', (sources.length ? 'Play ' : 'Show details for ') + label);

    const frame = node('span', 'poster-frame');
    const img = node('img');
    img.alt = '';
    img.hidden = true;
    img.dataset.showId = String(id);
    frame.append(node('span', 'small muted', 'Loading poster…'), img);
    const caption = node('span', 'poster-caption');
    caption.append(node('span', 'poster-date', show?.date || 'Show unavailable'),
      node('strong', 'poster-title', show?.venue || item.filename),
      node('span', 'small muted', location(show)));
    face.append(frame, caption);
    const details = node('details');
    details.append(node('summary', '', 'Poster options'));
    if (sources.length) {
      const field = node('div', 'field');
      const label = node('label', '', 'Recording to play');
      const select = node('select');
      select.id = 'poster-source-' + id;
      select.dataset.role = 'source';
      select.disabled = !!session || picking || editing.has(id);
      label.htmlFor = select.id;
      options(select, [[0, 'Automatic (prefer offline)'], ...sources.map(source => [source.id, source.label])]);
      select.value = preferred ? String(preferred.id) : '0';
      field.append(label, select);
      details.append(field);
    }
    const actions = node('div', 'poster-actions');
    const open = button('Show details', 'open');
    open.disabled = !show;
    const cancel = button('Cancel', 'cancel-remove');
    cancel.hidden = true;
    const plex = button('Play from Plex', 'plex');
    plex.disabled = !sources.length || !api().plexReady?.();
    const remove = button('Remove poster…', 'remove');
    remove.disabled = !!session || picking || editing.has(id);
    actions.append(open, plex, remove, cancel);
    details.append(actions);
    tile.append(face, details);
    return tile;
  }

  function renderWall() {
    imageObserver?.disconnect();
    imageQueue = [];
    const query = normalize(el('filter').value.trim());
    const items = [...posters.values()].filter(item => {
      const show = shows.get(Number(item.showId));
      return normalize((show ? showName(show) + ' ' : '') + item.filename).includes(query);
    });
    const direction = el('sort').value === 'oldest' ? 1 : -1;
    items.sort((a, b) => {
      const left = shows.get(Number(a.showId))?.date || '';
      const right = shows.get(Number(b.showId))?.date || '';
      return direction * (left.localeCompare(right) || Number(a.showId) - Number(b.showId));
    });
    const pages = Math.ceil(items.length / pageSize);
    page = Math.max(0, Math.min(page, pages - 1));
    el('tools').hidden = posters.size === 0;
    el('empty').hidden = !ready || items.length > 0;
    el('empty').textContent = posters.size ? 'No posters match this search.' :
      'Add JPG or PNG posters to start your wall. Use show dates in the filenames for automatic matching.';
    el('count').textContent = items.length + (items.length === 1 ? ' poster' : ' posters');
    el('pages').hidden = pages < 2;
    el('page-number').textContent = 'Page ' + (page + 1) + ' of ' + pages;
    el('prev').disabled = page === 0;
    el('next').disabled = page + 1 >= pages;
    grid.replaceChildren(...items.slice(page * pageSize, (page + 1) * pageSize).map(card));
    observeImages();
  }

  function saveRecord(result, showId) {
    if (result.event !== 'saved' || Number(result.showId) !== showId) throw new Error('Could not confirm the saved poster.');
    posters.set(showId, {showId, filename: result.filename, sourceId: Number(result.sourceId) || 0});
  }

  const reasonText = {
    'no-date': 'Find the concert this poster belongs to.',
    'invalid-date': 'The filename contains an invalid date. Choose the concert.',
    'ambiguous-date': 'The date in this filename has more than one possible reading.',
    'multiple-dates': 'The filename includes several dates. Choose the concert.',
    'no-show': 'The catalog has no show on the date in this filename.',
    'multiple-shows': 'Several shows share this date. Choose the concert.',
    'duplicate': 'Several selected posters may belong to this show.',
    'occupied': 'This show already has a poster.'
  };

  function classify(items) {
    const all = [...shows.values()];
    const counts = new Map();
    const entries = items.map(item => {
      const match = api().match(item.filename, all);
      const ids = [...new Set(match.showIds.map(Number))].filter(id => shows.has(id));
      for (const id of ids) counts.set(id, (counts.get(id) || 0) + 1);
      return {...item, ids, reason: match.reason};
    });
    const automatic = [];
    const review = [];
    for (const entry of entries) {
      if (entry.reason === 'exact' && entry.ids.length === 1) {
        const id = entry.ids[0];
        if (posters.has(id)) entry.reason = 'occupied';
        else if (counts.get(id) > 1) entry.reason = 'duplicate';
        else { automatic.push(entry); continue; }
      }
      review.push(entry);
    }
    return {automatic, review};
  }

  function progress() {
    if (!session) return;
    const parts = [session.added + ' added'];
    if (session.review.length) parts.push(session.review.length + ' to review');
    if (session.skipped) parts.push(session.skipped + ' skipped');
    el('review-progress').textContent = parts.join(' · ');
  }

  function finish() {
    if (!session) return;
    if (session.automatic) {
      session.stopping = true;
      el('finish').disabled = true;
      el('review-title').textContent = 'Finishing current poster…';
      return;
    }
    if (session.busy) return;
    const added = session.added;
    const truncated = session.truncated;
    const skipped = session.skipped + session.review.length;
    session = null;
    changedDuringImport = false;
    let finishError = '';
    try { send({action: 'finish'}); } catch (error) { finishError = ' ' + error.message; }
    el('import').hidden = true;
    el('preview-image').removeAttribute('src');
    el('preview-image').hidden = true;
    status('Import finished. ' + added + (added === 1 ? ' poster added.' : ' posters added.') +
      (skipped ? ' ' + skipped + ' skipped.' : '') +
      (truncated ? ' Folder scan limit reached. Import smaller subfolders to finish.' : '') + finishError);
    updateButtons();
    renderWall();
  }

  async function startImport(items, skipped, truncated) {
    const batches = classify(items);
    const work = {review: batches.review, added: 0, skipped, truncated, busy: true, automatic: true, stopping: false, confirmId: 0};
    session = work;
    picking = false;
    updateButtons();
    el('import').hidden = false;
    el('review-body').hidden = true;
    el('finish').disabled = false;
    el('finish').textContent = 'Stop import';
    el('review-title').textContent = 'Importing posters';
    progress();
    for (const [index, entry] of batches.automatic.entries()) {
      if (work.stopping) {
        work.skipped += batches.automatic.length - index;
        break;
      }
      const id = entry.ids[0];
      // A catalog refresh can change date matches during a large batch.
      if (changedDuringImport) {
        const fresh = api().match(entry.filename, [...shows.values()]);
        if (fresh.reason !== 'exact' || fresh.showIds.length !== 1 || Number(fresh.showIds[0]) !== id) {
          work.review.push({...entry, reason: fresh.reason, ids: fresh.showIds.map(Number)});
          continue;
        }
      }
      if (posters.has(id)) { work.review.push({...entry, reason: 'occupied'}); continue; }
      try {
        saveRecord(await request('assign', {showId: id, token: entry.token}), id);
        work.added++;
      } catch (error) {
        work.review.push({...entry, error: error.message});
      }
      progress();
    }
    work.busy = false;
    work.automatic = false;
    if (work.stopping || !work.review.length) { finish(); return; }
    renderWall();
    renderReview();
    el('review-title').focus();
  }

  function updateChoice() {
    const id = Number(el('show-choice').value);
    const occupied = posters.get(id);
    el('replacement').hidden = !occupied;
    el('replacement').textContent = occupied ? 'Current poster: ' + occupied.filename : '';
    el('assign').textContent = occupied ?
      (session?.confirmId === id ? 'Confirm replacement' : 'Replace poster…') : 'Add to wall';
    el('assign').disabled = !shows.has(id) || !!session?.busy;
  }

  function showChoices() {
    const item = session?.review[0];
    if (!item) return;
    session.confirmId = 0;
    const query = normalize(el('show-search').value.trim());
    const choices = query ? [...shows.values()].filter(show => normalize(showName(show)).includes(query))
      : item.ids.map(id => shows.get(id)).filter(Boolean);
    choices.sort((a, b) => String(a.date).localeCompare(String(b.date)) || Number(a.id) - Number(b.id));
    const cap = 60;
    const select = el('show-choice');
    options(select, [['', 'Choose a show…'], ...choices.slice(0, cap).map(show => [show.id, showName(show)])]);
    if (choices.length === 1) select.value = String(choices[0].id);
    el('search-help').textContent = choices.length > cap ? 'Showing the first 60 matches. Narrow your search.' :
      query && !choices.length ? 'No matching shows.' : '';
    updateChoice();
  }

  function renderReview() {
    const work = session;
    if (!work || work.busy) return;
    if (!work.review.length) { finish(); return; }
    const item = work.review[0];
    const img = el('preview-image');
    img.hidden = true;
    img.removeAttribute('src');
    el('preview-message').textContent = 'Loading preview…';
    el('preview-message').hidden = false;
    el('review-title').textContent = 'Review poster';
    el('review-body').hidden = false;
    el('finish').textContent = 'Finish import';
    el('finish').disabled = false;
    el('skip').disabled = false;
    el('filename').textContent = item.filename;
    el('match-note').textContent = item.error || reasonText[item.reason] || 'Choose the concert for this poster.';
    el('show-search').value = '';
    showChoices();
    progress();
    request('preview', {token: item.token}).then(result => {
      if (session !== work || work.review[0] !== item) return;
      if (result.event !== 'image' || result.token !== item.token || !result.dataURL) throw new Error('Preview unavailable.');
      img.src = result.dataURL;
      img.hidden = false;
      el('preview-message').hidden = true;
    }).catch(error => {
      if (session === work && work.review[0] === item) el('preview-message').textContent = error.message;
    });
  }

  async function assignReviewed() {
    const work = session;
    const id = Number(el('show-choice').value);
    if (!work || work.busy || !shows.has(id)) return;
    const existing = posters.get(id);
    if (existing && work.confirmId !== id) { work.confirmId = id; updateChoice(); return; }
    const item = work.review[0];
    work.busy = true;
    for (const name of ['finish', 'skip', 'assign', 'show-search', 'show-choice']) el(name).disabled = true;
    try {
      // Image replacement preserves the current preference in the native store.
      saveRecord(await request('assign', {showId: id, token: item.token}), id);
      work.added++;
      work.review.shift();
      renderWall();
    } catch (error) {
      item.error = error.message;
    } finally {
      work.busy = false;
      el('show-search').disabled = el('show-choice').disabled = false;
      renderReview();
    }
  }

  async function prefer(select, id) {
    const item = posters.get(id);
    if (!item || session || picking || editing.has(id)) return;
    editing.add(id);
    updateButtons();
    select.disabled = true;
    try { saveRecord(await request('prefer', {showId: id, sourceId: Number(select.value)}), id); }
    catch (error) { status(error.message); select.value = String(item.sourceId || 0); }
    finally {
      editing.delete(id);
      updateButtons();
      select.disabled = false;
      if (!select.isConnected) renderWall();
    }
  }

  async function remove(tile, id, control) {
    if (session || picking || editing.has(id)) return;
    const cancel = tile.querySelector('[data-action="cancel-remove"]');
    if (cancel.hidden) {
      cancel.hidden = false;
      control.textContent = 'Confirm removal';
      return;
    }
    editing.add(id);
    updateButtons();
    control.disabled = cancel.disabled = true;
    try {
      const response = await request('remove', {showId: id});
      if (response.event !== 'removed' || Number(response.showId) !== id) throw new Error('Could not confirm poster removal.');
      posters.delete(id);
      renderWall();
      status('Poster removed.');
    } catch (error) { status(error.message); }
    finally {
      editing.delete(id);
      updateButtons();
      control.disabled = cancel.disabled = false;
    }
  }

  grid.addEventListener('click', event => {
    const control = event.target.closest('button[data-action]');
    if (!control) return;
    const tile = control.closest('.poster-tile');
    const id = Number(tile.dataset.showId);
    const action = control.dataset.action;
    if (action === 'play' || action === 'plex') {
      const sources = api().sources(id);
      const sourceId = Number(posters.get(id)?.sourceId) || 0;
      if (!sources.length) api().open(id);
      else if (!api().play(id, sources.some(source => Number(source.id) === sourceId) ? sourceId : 0, action === 'plex' ? 'plex' : undefined)) {
        status('This recording could not be played. Open show details to choose another source.');
      }
    } else if (action === 'open') api().open(id);
    else if (action === 'remove') remove(tile, id, control);
    else if (action === 'cancel-remove') {
      control.hidden = true;
      tile.querySelector('[data-action="remove"]').textContent = 'Remove poster…';
    }
  });
  grid.addEventListener('toggle', event => {
    const details = event.target;
    if (details.tagName !== 'DETAILS' || !details.open) return;
    const id = Number(details.closest('.poster-tile').dataset.showId);
    details.querySelector('[data-action="plex"]').disabled = !api().sources(id).length || !api().plexReady?.();
  }, true);
  grid.addEventListener('change', event => {
    if (event.target.dataset.role === 'source') prefer(event.target, Number(event.target.closest('.poster-tile').dataset.showId));
  });

  window.macPosterState = result => {
    if (!result || typeof result !== 'object') return;
    if (result.requestId != null) {
      const id = Number(result.requestId);
      const handler = pending.get(id);
      if (!handler) return;
      pending.delete(id);
      if (result.event === 'error') handler.reject(new Error(result.message || 'Poster operation failed.'));
      else handler.resolve(result);
      return;
    }
    if (result.event === 'error') { showNativeError(result.message); return; }
    if (result.event === 'list' && listing) {
      posters = new Map(result.items.map(item => [Number(item.showId), item]));
      ready = true;
      listing = false;
      status('');
      updateButtons();
      renderWall();
    } else if (result.event === 'cancelled' && picking) {
      picking = false;
      updateButtons();
    } else if (result.event === 'picked' && picking) {
      startImport(result.items, Math.max(0, Number(result.skipped) || 0), result.truncated === true);
    }
  };

  el('retry').addEventListener('click', load);
  el('pick-files').addEventListener('click', () => pick(false));
  el('pick-folder').addEventListener('click', () => pick(true));
  el('show-search').addEventListener('input', showChoices);
  el('show-choice').addEventListener('change', () => { if (session) session.confirmId = 0; updateChoice(); });
  el('assign').addEventListener('click', assignReviewed);
  el('skip').addEventListener('click', () => {
    if (!session || session.busy) return;
    session.skipped++;
    session.review.shift();
    renderReview();
  });
  el('finish').addEventListener('click', finish);
  el('filter').addEventListener('input', () => { page = 0; renderWall(); });
  el('sort').addEventListener('change', () => { page = 0; renderWall(); });
  el('prev').addEventListener('click', () => { page--; renderWall(); });
  el('next').addEventListener('click', () => { page++; renderWall(); });
  document.addEventListener('itool-posters-open', load);
  document.addEventListener('itool-posters-sources', () => {
    if (ready && !panel.hidden && !session) renderWall();
  });
  document.addEventListener('itool-posters-catalog', () => {
    setCatalog();
    if (session) changedDuringImport = true;
    if (session && !session.busy) showChoices();
    if (ready && !panel.hidden && !session) renderWall();
  });
})();
