'use strict';

(() => {
  const byID = id => document.getElementById(id);
  const panel = byID('history-panel');
  const toggle = byID('history-enabled');
  const list = byID('history-list');
  const filter = byID('history-filter');
  const exportButton = byID('history-export');
  const clear = byID('history-clear');
  const confirmation = byID('history-clear-dialog');
  const showMore = byID('history-more');
  const status = byID('history-status');
  const dateFormat = new Intl.DateTimeFormat(undefined, {month:'short', day:'numeric', year:'numeric', hour:'numeric', minute:'2-digit'});
  const pageSize = 40;
  let visibleCount = pageSize;
  let state = null;
  let changing = null;

  function send(payload) {
    const handler = window.toolMac?.history;
    if (typeof handler !== 'function') return false;
    try { handler(payload); return true; }
    catch { return false; }
  }

  const recorder = window.createListeningHistoryRecorder({record: (epoch, entry) => send({action:'record', epoch, entry})});
  window.itoolObserveListening = recorder.observe;
  window.addEventListener('pagehide', recorder.flush);

  function elapsedLabel(seconds) {
    const hours = Math.floor(seconds / 3600);
    const minutes = Math.floor(seconds / 60) % 60;
    if (hours) return hours + 'h ' + minutes + 'm';
    if (minutes) return minutes + 'm ' + seconds % 60 + 's';
    return seconds + 's';
  }

  function addText(parent, tag, text, className) {
    const node = document.createElement(tag);
    node.textContent = text;
    if (className) node.className = className;
    parent.append(node);
    return node;
  }

  function render() {
    const entries = state?.entries || [];
    toggle.checked = state?.enabled === true;
    toggle.disabled = !state || changing !== null;
    exportButton.disabled = !entries.length || changing !== null;
    clear.disabled = (!entries.length && !state?.error) || changing !== null;
    const live = entries.filter(entry => entry.kind === 'live').length;
    byID('history-live-count').textContent = live.toLocaleString();
    byID('history-studio-count').textContent = (entries.length - live).toLocaleString();
    byID('history-time').textContent = elapsedLabel(entries.reduce((total, entry) => total + entry.seconds, 0));
    const filtered = entries.filter(entry => filter.value === 'all' || entry.kind === filter.value);
    const recent = filtered.slice(0, visibleCount);
    const empty = byID('history-empty');
    empty.hidden = recent.length !== 0;
    empty.textContent = !state ? 'Loading history…' : entries.length ? 'No listens match this filter.' :
      state.enabled ? 'No listens recorded yet.' : 'Turn on listening history to start recording listens.';
    showMore.hidden = filtered.length <= visibleCount;
    if (!showMore.hidden) showMore.textContent = 'Show more (' + Math.min(pageSize, filtered.length - visibleCount) + ')';
    list.replaceChildren(...recent.map(entry => {
      const item = document.createElement('li');
      const when = new Date(entry.playedAt);
      addText(item, 'strong', entry.title);
      const timestamp = addText(item, 'time', dateFormat.format(when), 'small muted');
      timestamp.dateTime = when.toISOString();
      const details = [entry.kind === 'studio' ? 'Studio' : 'Live', entry.context, elapsedLabel(entry.seconds)].filter(Boolean);
      addText(item, 'span', details.join(' · '), 'history-entry-context small muted');
      return item;
    }));
  }

  function showMessage(message, error = false) {
    status.textContent = message;
    status.dataset.error = String(error);
  }

  function update(payload) {
    changing = {epoch:state.epoch, enabled:payload.enabled};
    recorder.configure(null);
    render();
    if (!send(payload)) {
      changing = null;
      recorder.configure(state);
      showMessage('Listening history is unavailable.', true);
      render();
    }
  }

  window.itoolListeningHistoryState = value => {
    if (!value || typeof value.epoch !== 'string' || !Array.isArray(value.entries)) return;
    if (changing && value.epoch === changing.epoch && value.enabled !== changing.enabled && !value.error) return;
    const requestFinished = changing !== null;
    changing = null;
    state = {...value, entries:value.entries.slice().sort((a, b) => b.playedAt - a.playedAt)};
    recorder.configure(state);
    if (value.message || requestFinished) showMessage(value.message || '', value.error === true);
    if (!panel.hidden) render();
  };

  document.addEventListener('catalogtabchange', () => {
    if (!panel.hidden) {
      render();
      send({action:'status'});
    }
  });
  toggle.addEventListener('change', () => {
    if (state) update({action:'setEnabled', enabled:toggle.checked});
  });
  filter.addEventListener('change', () => { visibleCount = pageSize; render(); });
  showMore.addEventListener('click', () => { visibleCount += pageSize; render(); });
  exportButton.addEventListener('click', () => {
    if (!send({action:'export'})) showMessage('Listening history is unavailable.', true);
  });
  clear.addEventListener('click', () => { confirmation.returnValue = ''; confirmation.showModal(); });
  confirmation.addEventListener('close', () => {
    if (confirmation.returnValue === 'clear' && state) update({action:'clear'});
  });
  if (!send({action:'status'})) showMessage('Listening history is unavailable.', true);
})();
