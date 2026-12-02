'use strict';
(() => {
  const $ = id => document.getElementById(id);
  const panel = $('studio-panel');
  const removeDialog = $('studio-remove-dialog');
  const titles = ['Opiate','Undertow','Ænima','Salival','Lateralus','10,000 Days','Fear Inoculum','Opiate²'];
  const fileSize=bytes=>Number(bytes)>=1048576?(Number(bytes)/1048576).toFixed(1)+' MiB':Math.max(1,Math.round(Number(bytes||0)/1024))+' KiB';
  const escape = value => String(value ?? '').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  let active=false, pendingTracks=null, removeID=null, removeOpener=null;
  let lastBrowser='', lastOffline='';
  let artwork={references:{},covers:{}};
  const coverSlot=ref=>state.artworkSupported?`<div data-artwork-ref="${escape(ref)}"></div>`:'';
  function renderCovers(){
    $('studio-artwork-message').textContent=artwork.message||'';
    for(const node of document.querySelectorAll?.('[data-artwork-ref]')||[]){
      const id=artwork.references?.[node.dataset.artworkRef];
      if(!id||!(/^[a-f0-9]{64}$/).test(id)){node.innerHTML='';continue;}
      const cover=artwork.covers?.[id], image=cover?.image;
      const valid=typeof image==='string'&&image.length<=350000&&(/^data:image\/jpeg;base64,[A-Za-z0-9+/=]+$/).test(image);
      node.innerHTML=`${valid?`<img alt="Local album cover" class="studio-cover" width="72" height="72" src="${image}"><p class="small muted">Local image · ${escape(cover.sourceName)}</p>`:''}<div class="studio-actions"><button data-studio-action="ArtworkChoose" data-scope-id="${id}" ${artwork.busy?'disabled':''}>${valid?'Replace local cover':'Choose local cover'}</button>${valid?`<button data-studio-action="ArtworkRemove" data-scope-id="${id}" ${artwork.busy?'disabled':''}>Remove local cover…</button>`:''}</div>`;
    }
  }
  window.macStudioArtworkState=value=>{artwork=value||{};renderCovers();};
  let state = {editions:[],servers:[],libraries:[],busy:false};
  function send(action, values={}) {
    const body = {action:'studio'+action,...values};
    if(window.windowsMedia)window.windowsMedia.send('plex',body);
    else window.webkit.messageHandlers.plex.postMessage(JSON.stringify(body));
  }
  document.addEventListener('catalogtabchange',()=>{
    const visible=!panel.hidden;
    if(visible===active)return;
    active=visible;
    pendingTracks=null;
    send(active?'Status':'Cancel');
  });
  $('studio-connect').addEventListener('click',()=>$('show-plex').click());
  $('studio-offline-budget').addEventListener('change',()=>send('Budget',{budgetGiB:Number($('studio-offline-budget').value)}));
  $('studio-cancel-download').addEventListener('click',()=>send('CancelDownload'));
  $('studio-remove-cancel').addEventListener('click',()=>removeDialog.close());
  $('studio-remove-confirm').addEventListener('click',()=>{const id=removeID;removeDialog.close();if(id)send('RemoveOffline',{editionId:id});});
  removeDialog.addEventListener('close',()=>{
    if(!panel.hidden&&removeOpener?.isConnected)removeOpener.focus();
    removeID=null;removeOpener=null;
  });
  $('studio-servers').addEventListener('click',()=>send('Servers'));
  $('studio-server').addEventListener('change',()=>send('Server',{serverId:$('studio-server').value}));
  $('studio-library').addEventListener('change',()=>send('Library',{libraryId:$('studio-library').value}));
  $('studio-refresh').addEventListener('click',()=>send('Refresh'));
  panel.addEventListener('click',event=>{
    const b=event.target.closest('button[data-studio-action]');if(!b)return;
    if(b.disabled)return;
    if(b.dataset.studioAction==='AskRemoveOffline'){removeID=b.dataset.id;removeOpener=b;removeDialog.showModal();return;}
    if(b.dataset.studioAction==='Tracks')pendingTracks=b.dataset.id;
    const values={editionId:b.dataset.id,title:b.dataset.title};
    if(b.dataset.scopeId)values.scopeId=b.dataset.scopeId;
    if(b.dataset.shuffle==='true')values.shuffle=true;
    if(b.dataset.index!==undefined){values.trackIndex=Number(b.dataset.index);values.trackId=b.dataset.trackId;}
    send(b.dataset.studioAction,values);
  });
  $('studio-manual').addEventListener('change',event=>{
    const select=event.target.closest('select[data-edition]');if(select)send('Match',{editionId:select.dataset.edition,title:select.value});
  });
  function searchText(value){
    return value.toLowerCase().replace(/æ/g,'ae').normalize('NFKD').replace(/[\u0300-\u036f]/g,'');
  }
  function searchAttribute(...titles){return `data-studio-search="${escape(titles.join(' '))}"`;}
  function filterAlbums(){
    const terms=searchText($('studio-query').value).trim().split(/\s+/).filter(Boolean);
    const showAbsent=state.scanComplete && $('studio-show-absent').checked;
    const cards=document.querySelectorAll('#studio-panel [data-studio-search]');
    let releaseCount=0,savedCount=0;
    for(const card of cards){
      const text=searchText(card.dataset.studioSearch);
      const absent=card.hasAttribute('data-studio-absent');
      card.hidden=(absent&&!showAbsent)||!terms.every(term=>text.includes(term));
      if(!card.hidden&&!absent){
        if(card.hasAttribute('data-studio-album'))releaseCount++;
        if(card.hasAttribute('data-studio-saved'))savedCount++;
      }
    }
    const status=terms.length
      ? `${releaseCount} Plex ${releaseCount===1?'release matches':'releases match'}${state.offlineSupported?` · ${savedCount} saved ${savedCount===1?'album matches':'albums match'}`:''}`
      : releaseCount ? `${releaseCount} matched ${releaseCount===1?'release':'releases'}`
      : state.scanComplete ? (state.editions.length?'Review unmatched editions in Manual album matching.':'No TOOL editions were found in this library.')
      : 'Refresh albums to browse this library.';
    if($('studio-filter-status').textContent!==status)$('studio-filter-status').textContent=status;
    $('studio-offline-empty').hidden=savedCount>0;
    $('studio-offline-empty').textContent=(state.offlineEntries||[]).length?'No saved albums match this search.':'Save an edition to listen without Plex.';
  }
  $('studio-query').addEventListener('input',filterAlbums);
  $('studio-show-absent').addEventListener('change',filterAlbums);
  function options(rows,selected,label){return '<option value="">'+label+'</option>'+rows.map(r=>`<option value="${escape(r.id)}" ${String(r.id)===String(selected)?'selected':''}>${escape(r.name)}</option>`).join('');}
  window.macStudioState = value => {
    state={editions:[],servers:[],libraries:[],...value};
    $('studio-offline').hidden=!state.offlineSupported;
    $('studio-offline-budget').value=String(state.offlineBudgetGiB || 0);
    $('studio-offline-budget').disabled=!!state.offlineBusy;
    const used=state.offlineStoredBytes;
    $('studio-offline-storage').textContent=Number.isFinite(used)&&used>=0?`${used===0?'0 bytes':fileSize(used)} stored in studio files${state.offlineBudgetGiB?' · '+state.offlineBudgetGiB+' GiB budget':''}`:'Storage usage unavailable. Files are preserved.';
    $('studio-offline-message').textContent=state.offlineMessage || '';
    $('studio-offline-activity').textContent=state.offlineActivity || '';
    $('studio-offline-progress').hidden=!state.offlineBusy;
    $('studio-offline-progress').value=Number.isFinite(state.offlineProgress)?Math.max(0,Math.min(1,state.offlineProgress)):0;
    $('studio-cancel-download').hidden=!state.offlineBusy || !state.offlineCanCancel;
    const offlineSignature=JSON.stringify([state.offlineEntries,state.busy,state.artworkSupported]);
    const offlineChanged=offlineSignature!==lastOffline;
    if(offlineChanged){
      lastOffline=offlineSignature;
      $('studio-offline-list').innerHTML=(state.offlineEntries||[]).map(entry=>`<article class="studio-card" data-studio-saved ${searchAttribute(entry.title,entry.originalTitle)}><h3>${escape(entry.title)}</h3><p class="small muted">${escape(entry.originalTitle)} · ${escape(entry.tracks)} ${entry.tracks===1?'track':'tracks'} · ${fileSize(entry.bytes)}${entry.available?'':' · Missing or incomplete files'}</p>${coverSlot('offline:'+entry.id)}<div class="studio-actions"><button class="primary" data-studio-action="PlayOffline" data-id="${escape(entry.id)}" ${state.busy||!entry.available?'disabled':''}>Play offline</button><button data-studio-action="PlayOffline" data-shuffle="true" data-id="${escape(entry.id)}" ${state.busy||!entry.available?'disabled':''}>Shuffle offline tracks</button><button data-studio-action="AskRemoveOffline" data-id="${escape(entry.id)}" ${state.busy?'disabled':''}>Remove saved copy</button></div></article>`).join('');
    }
    const signature=JSON.stringify([state.busy,state.message,state.connected,state.scanComplete,state.servers,state.libraries,state.editions,state.detail,state.serverId,state.libraryId,state.offlineSupported,state.artworkSupported]);
    if(signature===lastBrowser){
      if(offlineChanged){filterAlbums();renderCovers();}
      return;
    }
    lastBrowser=signature;
    $('studio-message').textContent=state.message || '';
    $('studio-connect').hidden=state.connected===true;
    $('studio-absent-control').hidden=state.scanComplete!==true;
    $('studio-matching').hidden=state.editions.length===0;
    const unmatched=state.editions.filter(e=>!titles.includes(e.canonical)).length;
    $('studio-unmatched').textContent=unmatched?` · ${unmatched} unmatched`:'';
    $('studio-server').innerHTML=options(state.servers,state.serverId,'Choose server');
    $('studio-library').innerHTML=options(state.libraries,state.libraryId,'Choose library');
    $('studio-server').disabled=state.busy || !state.servers.length;
    $('studio-library').disabled=state.busy || !state.libraries.length;
    $('studio-refresh').disabled=state.busy || !state.libraryId;
    $('studio-servers').disabled=state.busy;
    const action=(verb,e,title,label,primary=false)=>`<button ${primary?'class="primary" ':''}data-studio-action="${verb==='Shuffle'?'Play':verb}" data-id="${escape(e.id)}" data-title="${escape(title)}" ${verb==='Shuffle'?'data-shuffle="true"':''} ${state.busy||(verb==='Download'&&e.downloaded)?'disabled':''}>${verb==='Download'&&e.downloaded?'Saved offline':label}</button>`;
    const expanded=new Set([...(document.querySelectorAll?.('#studio-albums details[open]') || [])].map(node=>node.dataset.group));
    $('studio-albums').innerHTML=titles.map(title=>{
      const editions=state.editions.filter(e=>e.canonical===title);
      const heading=title==='Salival'?'Salival · Special release':title;
      if(!editions.length){
        return state.scanComplete?`<article class="studio-card" data-studio-absent ${searchAttribute(title)} hidden><h3>${heading}</h3><p class="small muted">Absent from this scan</p></article>`:'';
      }
      const preferred=editions.find(e=>e.preferred)||editions[0];
      return `<article class="studio-card" data-studio-album ${searchAttribute(title,...editions.map(e=>e.originalTitle))}><div class="studio-card-title"><h3>${heading}</h3><p class="small muted">${escape(preferred.originalTitle)}</p></div>${coverSlot('online:'+state.serverId+':'+state.libraryId+':'+title)}<div class="studio-actions">${action('Play',preferred,title,'Play preferred edition',true)}</div><details data-group="${escape(title)}" ${expanded.has(title)?'open':''}><summary>${editions.length} edition${editions.length===1?'':'s'}</summary>${editions.map(e=>`<div class="studio-edition"><p>${escape(e.originalTitle)}</p><div class="studio-actions">${action('Prefer',e,title,e.id===preferred.id?'Preferred':'Use this edition')} ${action('Play',e,title,'Play')} ${action('Shuffle',e,title,'Shuffle tracks')} ${action('Tracks',e,title,'View tracks')} ${state.offlineSupported?action('Download',e,title,'Save offline'):''}</div></div>`).join('')}</details></article>`;
    }).join('');
    const detail=state.detail || {};
    const tracks=Array.isArray(detail.tracks)?detail.tracks:[];
    // Details are scoped to the current edition list; never display an old library's tracks.
    const valid=state.editions.some(e=>e.id===detail.editionId);
    $('studio-detail').hidden=!valid || !tracks.length;
    $('studio-detail-title').textContent=valid ? detail.title || '' : '';
    const duration=seconds=>Number.isFinite(seconds)&&seconds>=0?`${Math.floor(seconds/60)}:${String(Math.floor(seconds%60)).padStart(2,'0')}`:'Unknown duration';
    const known=tracks.filter(t=>typeof t.durationSeconds==='number' && Number.isFinite(t.durationSeconds) && t.durationSeconds>=0);
    $('studio-detail-summary').textContent=valid?`${tracks.length} tracks · ${known.length?duration(known.reduce((sum,t)=>sum+t.durationSeconds,0)):'Total duration unavailable'}${known.length&&known.length<tracks.length?' known duration · some durations unavailable':''}`:'';
    $('studio-tracks').innerHTML=valid?tracks.map(track=>{
      const quality=[track.format,track.codec,track.bitDepth?track.bitDepth+' bit':null,track.sampleRate?(track.sampleRate/1000)+' kHz':null].filter(Boolean).join(' · ');
      return `<li><span class="track-num mono">${escape(track.disc)}.${escape(track.number)}</span><span>${escape(track.title)}<small class="song-info">${escape(duration(track.durationSeconds))}${quality?' · '+escape(quality):''}</small></span><button data-studio-action="Play" data-id="${escape(detail.editionId)}" data-index="${escape(track.index)}" data-track-id="${escape(track.id)}" ${state.busy?'disabled':''} aria-label="Play ${escape(track.title)}">Play from here</button></li>`;
    }).join(''):'';
    $('studio-manual').innerHTML=state.editions.map(e=>`<div class="studio-match" ${searchAttribute(e.originalTitle,e.canonical)}><div class="field"><label for="studio-match-${escape(e.id)}">${escape(e.originalTitle)}</label><select id="studio-match-${escape(e.id)}" data-edition="${escape(e.id)}" ${state.busy?'disabled':''}><option value="">Automatic / unmatched</option>${titles.map(t=>`<option ${e.canonical===t?'selected':''}>${escape(t)}</option>`).join('')}</select></div><div class="studio-actions">${action('Tracks',e,e.canonical||'','View tracks')} ${state.offlineSupported?action('Download',e,e.canonical||'','Save offline'):''}</div></div>`).join('');
    filterAlbums();
    renderCovers();
    if(!state.busy&&pendingTracks){
      if(active&&!$('studio-detail').hidden&&detail.editionId===pendingTracks){
        $('studio-detail-title').focus({preventScroll:true});
        $('studio-detail').scrollIntoView({block:'start'});
      }
      pendingTracks=null;
    }
  };
})();
