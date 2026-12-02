'use strict';

window.windowsMedia = (() => {
  const player = window.windowsPlayback;
  let request = 0, revision = 0, pendingAlbum = null;
  function post(channel, body) { window.chrome.webview.postMessage({channel,body}); }
  function send(channel,p) {
    if (channel === 'equalizer') { player.eq(p); return; }
    if (channel === 'visualizer') { player.visualize(p); return; }
    if (channel === 'player' && p.action === 'liveAlbumPlexInventory') {
      player.prepareAudio();
      post(channel,p);
      return;
    }
    if (channel === 'player' && p.action === 'liveAlbum') {
      player.prepareAudio();
      pendingAlbum = {id:p.requestId,plex:p.provider === 'plex'};
      revision = player.revision;
      post(channel,{...p,request:++request});
      return;
    }
    if (channel === 'player' && p.action === 'cancelLiveAlbum') {
      if (pendingAlbum?.id === p.requestId) { pendingAlbum = null; ++request; }
      post(channel,p);
      return;
    }
    if (channel === 'player' && !['load','playLibrary'].includes(p.action)) {
      player.action(p);
      if (p.action === 'close') { pendingAlbum = null; ++request; post('player',{action:'release'}); }
      return;
    }
    const changesPlexScope = channel === 'plex' && ['disconnect','selectServer','selectLibrary','connect'].includes(p.action);
    if (pendingAlbum?.plex && (changesPlexScope || (channel === 'plex' && ['servers','refreshLibraries'].includes(p.action)))) {
      const id = pendingAlbum.id;
      pendingAlbum = null;
      ++request;
      window.macLiveAlbumState?.({requestId:id,status:'cancelled'});
    }
    if (changesPlexScope && player.origin === 'plex') {
      pendingAlbum = null;
      player.reset(); ++request; post('player',{action:'release'});
    }
    if (channel === 'player' || (channel === 'plex' && ['play','playMatch','studioPlay'].includes(p.action))) {
      pendingAlbum = null;
      player.prepareAudio();
      revision = player.reset(p.venue || 'Opening recording…',channel === 'plex' ? 'plex' : 'archive');
      p = {...p,request:++request};
    }
    post(channel,p);
  }
  window.windowsMediaReply = answer => {
    if (!answer || answer.request !== request || revision !== player.revision) return;
    if (pendingAlbum !== null) {
      pendingAlbum = null;
      if (answer.error) return;
      revision = player.reset(answer.context,answer.origin === 'plex' ? 'plex' : 'archive');
    }
    if (answer.error) player.fail(answer.error);
    else player.queue(answer,answer.startIndex,revision);
  };
  return {send};
})();
window.windowsMediaNotice = message => {
  window.showWindowsNotice?.(message);
};
