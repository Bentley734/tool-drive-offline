'use strict';

// Accumulate only plausible forward media progress. The seek marker also
// excludes short seeks that could otherwise pass the elapsed-time check.
window.createListeningHistoryRecorder = ({record, monotonic = () => performance.now(), wallTime = Date.now} = {}) => {
  let epoch = null;
  let active = null;

  function save(force = false) {
    if (!active || !active.qualified) return;
    const seconds = Math.floor(active.seconds);
    if (seconds <= active.saved || (!force && active.saved > 0 && seconds - active.saved < 30)) return;
    const entry = {id:active.id, kind:active.kind, title:active.title, context:active.context,
      playedAt:active.playedAt, seconds};
    if (record(epoch, entry)) active.saved = seconds;
  }

  function configure(state) {
    const next = state?.enabled === true && typeof state.epoch === 'string' && state.epoch ? state.epoch : null;
    if (next !== epoch) { active = null; epoch = next; }
  }

  function shortText(value, limit) {
    return value.trim().slice(0, limit).replace(/[\uD800-\uDBFF]$/, '');
  }

  function observe(state) {
    if (!epoch) return;
    const trackId = state?.historyTrackId;
    const kind = state?.historyKind;
    const valid = typeof trackId === 'string' && /^[A-Za-z0-9_-]{1,63}$/.test(trackId) &&
      (kind === 'live' || kind === 'studio') && typeof state.title === 'string' && state.title.trim();
    const playing = state?.status === 'playing' && state.historySeeking !== true;
    if (!valid || state.status === 'closed' || state.status === 'idle') {
      save(true);
      active = null;
      return;
    }
    const now = monotonic();
    const elapsed = Number.isFinite(state.elapsed) && state.elapsed >= 0 ? state.elapsed : null;
    const seekId = state.historySeekId;
    if (!active || trackId !== active.trackId || kind !== active.kind) {
      save(true);
      // Scope the playback identity to a consent interval, including resets in
      // the middle of a track. Player IDs are new for every selected item.
      active = {trackId, id:epoch.slice(0,36)+'_'+trackId, kind,
        title:shortText(state.title, 200), context:shortText(typeof state.context === 'string' ? state.context : '', 240),
        playedAt:null, seconds:0, saved:0, qualified:false, sample:null};
    }
    if (playing && active.playedAt === null) active.playedAt = wallTime();
    const previous = active.sample;
    if (previous?.playing && state.historySeeking !== true && previous.seekId === seekId &&
        previous.elapsed !== null && elapsed !== null) {
      const advanced = elapsed - previous.elapsed;
      const realSeconds = (now - previous.now) / 1000;
      if (advanced > 0 && realSeconds > 0 && advanced <= realSeconds + 0.6) {
        active.seconds = Math.min(86400, active.seconds + Math.min(advanced, realSeconds));
      }
    }
    active.sample = {now, elapsed, seekId, playing};
    const duration = state.duration;
    const threshold = Number.isFinite(duration) && duration > 0 ? Math.min(30, Math.max(1, duration / 2)) : 30;
    if (active.playedAt !== null && active.seconds >= threshold) active.qualified = true;
    save(!playing);
  }

  return Object.freeze({configure, observe, flush:() => save(true)});
};
