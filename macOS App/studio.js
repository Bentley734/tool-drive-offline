'use strict';
(() => {
  const $ = id => document.getElementById(id);
  const panel = $('studio-panel');
  const plexSettings = $('studio-plex');
  const offlinePanel = $('studio-offline');
  const removeDialog = $('studio-remove-dialog');
  const titles = ['Opiate','Undertow','Ænima','Salival','Lateralus','10,000 Days','Fear Inoculum','Opiate²'];
  const fileSize=bytes=>Number(bytes)>=1048576?(Number(bytes)/1048576).toFixed(1)+' MiB':Math.max(1,Math.round(Number(bytes||0)/1024))+' KiB';
  const escape = value => String(value ?? '').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  let active=false, pendingTracks=null, removeID=null, removeOpener=null;
  let detailSurface='studio';
  let lastBrowser='', lastOffline='';
  let artwork={references:{},covers:{}};
  let coverScope='', coverRequest=0;
  const plexCovers=new Map(), pendingCovers=new Map(), shownCovers=new WeakMap();
  const validCover=image=>typeof image==='string'&&image.length<=350000&&/^data:image\/jpeg;base64,[A-Za-z0-9+/]+={0,2}$/.test(image);
  const coverSlot=(ref,edition)=>`<div class="studio-cover-preview" data-artwork-ref="${escape(ref)}"${edition?` data-cover-edition="${escape(edition.id)}"`:''}></div>`;
  const coverControls=ref=>state.artworkSupported?`<div data-artwork-controls="${escape(ref)}"></div>`:'';
  function cardHeader(ref,title,subtitle,edition){
    return `<div class="studio-card-heading">${coverSlot(ref,edition)}<div class="studio-card-title"><h3>${escape(title)}</h3><p class="small muted">${escape(subtitle)}</p></div></div>${coverControls(ref)}`;
  }
  function localCover(ref){
    const id=artwork.references?.[ref];
    return /^[a-f0-9]{64}$/.test(id||'')?artwork.covers?.[id]:null;
  }
  function renderCovers(){
    for(const node of document.querySelectorAll('.studio-card [data-artwork-ref]')){
      const local=localCover(node.dataset.artworkRef)?.image;
      const image=validCover(local)?local:plexCovers.get(node.dataset.coverEdition)||'';
      if(shownCovers.get(node)===image)continue;
      shownCovers.set(node,image);
      node.innerHTML=image?`<img alt="Album cover" loading="lazy" width="120" height="120" src="${image}">`:'';
    }
  }
  function renderArtworkControls(){
    $('studio-artwork-message').textContent=artwork.message||'';
    $('studio-offline-artwork-message').textContent=artwork.message||'';
    for(const node of document.querySelectorAll('.studio-card [data-artwork-controls]')){
      const ref=node.dataset.artworkControls;
      const id=artwork.references?.[ref];
      if(!id||!(/^[a-f0-9]{64}$/).test(id)){node.innerHTML='';continue;}
      const cover=localCover(ref), valid=validCover(cover?.image);
      node.innerHTML=`${valid?`<p class="small muted">Local image · ${escape(cover.sourceName)}</p>`:''}<div class="studio-actions"><button data-studio-action="ArtworkChoose" data-scope-id="${id}" ${artwork.busy?'disabled':''}>${valid?'Replace local cover':'Choose local cover'}</button>${valid?`<button data-studio-action="ArtworkRemove" data-scope-id="${id}" ${artwork.busy?'disabled':''}>Remove local cover…</button>`:''}</div>`;
    }
  }
  function requestPlexCovers(){
    if(!active||!state.connected)return;
    for(const node of document.querySelectorAll('#studio-albums [data-cover-edition]')){
      if(pendingCovers.size>=2)break;
      const editionId=node.dataset.coverEdition;
      if(node.closest('[hidden]')||plexCovers.has(editionId)||[...pendingCovers.values()].includes(editionId)||
          validCover(localCover(node.dataset.artworkRef)?.image))continue;
      const requestId=String(++coverRequest);
      pendingCovers.set(requestId,editionId);
      send('Cover',{editionId,requestId});
    }
  }
  window.macStudioArtworkState=value=>{
    artwork=value||{};
    renderCovers();
    renderArtworkControls();
    requestPlexCovers();
  };
  window.itoolStudioCoverState=value=>{
    const {editionId,requestId,image}=value||{};
    if(!pendingCovers.has(requestId)||pendingCovers.get(requestId)!==editionId)return;
    pendingCovers.delete(requestId);
    plexCovers.set(editionId,validCover(image)?image:'');
    renderCovers();
    requestPlexCovers();
  };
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
    if(!active)pendingCovers.clear();
    send(active?'Status':'Cancel');
    if(active)requestPlexCovers();
  });
  for(const id of ['show-plex','show-library','refresh-library']){
    $(id).addEventListener('click',()=>send('Status'));
  }
  $('studio-connect').addEventListener('click',()=>{
    $('show-plex').click();
    if(!$('plex-browser').hidden)$('studio-source-title').focus();
  });
  $('studio-offline-jump').addEventListener('click',()=>$('studio-offline-title').focus());
  $('studio-offline-budget').addEventListener('change',()=>send('Budget',{budgetGiB:Number($('studio-offline-budget').value)}));
  $('studio-cancel-download').addEventListener('click',()=>send('CancelDownload'));
  $('studio-remove-cancel').addEventListener('click',()=>removeDialog.close());
  $('studio-remove-confirm').addEventListener('click',()=>{const id=removeID;removeDialog.close();if(id)send('RemoveOffline',{editionId:id});});
  removeDialog.addEventListener('close',()=>{
    if($('library-dialog').open&&removeOpener?.isConnected)removeOpener.focus();
    removeID=null;removeOpener=null;
  });
  $('studio-servers').addEventListener('click',()=>send('Servers'));
  $('studio-server').addEventListener('change',()=>send('Server',{serverId:$('studio-server').value}));
  $('studio-library').addEventListener('change',()=>send('Library',{libraryId:$('studio-library').value}));
  $('studio-refresh').addEventListener('click',()=>send('Refresh'));
  $('studio-plex-refresh').addEventListener('click',()=>send('Refresh'));
  function studioAction(event){
    const b=event.target.closest('button[data-studio-action]');if(!b)return;
    if(b.disabled)return;
    if(b.dataset.studioAction==='AskRemoveOffline'){removeID=b.dataset.id;removeOpener=b;removeDialog.showModal();return;}
    if(b.dataset.studioAction==='Tracks'){
      detailSurface=event.currentTarget===plexSettings?'studio-plex':'studio';
      pendingTracks=b.dataset.id;
    }
    const values={editionId:b.dataset.id,title:b.dataset.title};
    if(b.dataset.scopeId)values.scopeId=b.dataset.scopeId;
    if(b.dataset.shuffle==='true')values.shuffle=true;
    if(b.dataset.index!==undefined){values.trackIndex=Number(b.dataset.index);values.trackId=b.dataset.trackId;}
    send(b.dataset.studioAction,values);
  }
  for(const surface of [panel,plexSettings,offlinePanel])surface.addEventListener('click',studioAction);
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
    let releaseCount=0;
    for(const card of cards){
      const text=searchText(card.dataset.studioSearch);
      const absent=card.hasAttribute('data-studio-absent');
      card.hidden=(absent&&!showAbsent)||!terms.every(term=>text.includes(term));
      if(!card.hidden&&!absent&&card.hasAttribute('data-studio-album'))releaseCount++;
    }
    const status=terms.length
      ? `${releaseCount} Plex ${releaseCount===1?'release matches':'releases match'}`
      : releaseCount ? `${releaseCount} matched ${releaseCount===1?'release':'releases'}`
      : state.scanComplete ? (state.editions.length?'Review unmatched editions in Plex under Manual album matching.':'No TOOL editions were found in this library.')
      : state.libraryId ? 'Refresh albums to browse this library.' : '';
    if($('studio-filter-status').textContent!==status)$('studio-filter-status').textContent=status;
    requestPlexCovers();
  }
  $('studio-query').addEventListener('input',filterAlbums);
  $('studio-show-absent').addEventListener('change',filterAlbums);
  function options(rows,selected,label){return '<option value="">'+label+'</option>'+rows.map(r=>`<option value="${escape(r.id)}" ${String(r.id)===String(selected)?'selected':''}>${escape(r.name)}</option>`).join('');}
  window.macStudioState = value => {
    state={editions:[],servers:[],libraries:[],...value};
    const scope=JSON.stringify([state.connected,state.serverId,state.libraryId,state.coverRevision]);
    if(scope!==coverScope){
      coverScope=scope;
      plexCovers.clear();
      pendingCovers.clear();
    }
    offlinePanel.hidden=!state.offlineSupported;
    $('studio-offline-jump').hidden=offlinePanel.hidden;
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
      const entries=state.offlineEntries||[];
      $('studio-offline-empty').hidden=entries.length>0;
      $('studio-offline-list').innerHTML=entries.map(entry=>{
        const subtitle=`${entry.originalTitle} · ${entry.tracks} ${entry.tracks===1?'track':'tracks'} · ${fileSize(entry.bytes)}${entry.available?'':' · Missing or incomplete files'}`;
        const header=cardHeader('offline:'+entry.id,entry.title,subtitle);
        return `<article class="studio-card">${header}<div class="studio-actions"><button class="primary" data-studio-action="PlayOffline" data-id="${escape(entry.id)}" ${state.busy||!entry.available?'disabled':''}>Play offline</button><button data-studio-action="PlayOffline" data-shuffle="true" data-id="${escape(entry.id)}" ${state.busy||!entry.available?'disabled':''}>Shuffle offline tracks</button><button data-studio-action="AskRemoveOffline" data-id="${escape(entry.id)}" ${state.busy?'disabled':''}>Remove saved copy</button></div></article>`;
      }).join('');
    }
    const signature=JSON.stringify([coverScope,state.busy,state.message,state.scanComplete,state.servers,state.libraries,state.editions,state.detail,detailSurface,state.offlineSupported,state.artworkSupported]);
    if(signature===lastBrowser){
      if(offlineChanged){renderCovers();renderArtworkControls();}
      return;
    }
    lastBrowser=signature;
    $('studio-message').textContent=state.message || '';
    $('studio-browse-message').textContent=state.libraryId||state.busy?state.message||'':'Choose your album server and library in Plex.';
    $('studio-connect').textContent=state.libraryId?'Plex settings':'Configure in Plex';
    $('studio-absent-control').hidden=state.scanComplete!==true;
    $('studio-matching').hidden=state.editions.length===0;
    const unmatched=state.editions.filter(e=>!titles.includes(e.canonical)).length;
    $('studio-unmatched').textContent=unmatched?` · ${unmatched} unmatched`:'';
    $('studio-server').innerHTML=options(state.servers,state.serverId,'Choose server');
    $('studio-library').innerHTML=options(state.libraries,state.libraryId,'Choose library');
    $('studio-server').disabled=state.busy || !state.servers.length;
    $('studio-library').disabled=state.busy || !state.libraries.length;
    $('studio-refresh').disabled=state.busy || !state.libraryId;
    $('studio-plex-refresh').disabled=$('studio-refresh').disabled;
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
      const editionWithCover=preferred.hasCover===true?preferred:editions.find(e=>e.hasCover===true);
      const header=cardHeader('online:'+state.serverId+':'+state.libraryId+':'+title,heading,preferred.originalTitle,editionWithCover);
      const tools=e=>`${action('Shuffle',e,title,'Shuffle tracks')} ${action('Tracks',e,title,'View tracks')} ${state.offlineSupported?action('Download',e,title,'Save offline'):''}`;
      const editionsControl=editions.length===1
        ? `<div class="studio-actions">${action('Play',preferred,title,'Play',true)}${tools(preferred)}</div>`
        : `<div class="studio-actions">${action('Play',preferred,title,'Play',true)}</div><details data-group="${escape(title)}" ${expanded.has(title)?'open':''}><summary>${editions.length} editions</summary>${editions.map(e=>`<div class="studio-edition"><p>${escape(e.originalTitle)}</p><div class="studio-actions">${action('Prefer',e,title,e.id===preferred.id?'Preferred':'Use this edition')} ${action('Play',e,title,'Play')} ${tools(e)}</div></div>`).join('')}</details>`;
      return `<article class="studio-card" data-studio-album ${searchAttribute(title,...editions.map(e=>e.originalTitle))}>${header}${editionsControl}</article>`;
    }).join('');
    const detail=state.detail || {};
    const tracks=Array.isArray(detail.tracks)?detail.tracks:[];
    // Details are scoped to the current edition list; never display an old library's tracks.
    const valid=state.editions.some(e=>e.id===detail.editionId);
    const duration=seconds=>Number.isFinite(seconds)&&seconds>=0?`${Math.floor(seconds/60)}:${String(Math.floor(seconds%60)).padStart(2,'0')}`:'Unknown duration';
    const known=tracks.filter(t=>typeof t.durationSeconds==='number' && Number.isFinite(t.durationSeconds) && t.durationSeconds>=0);
    const summary=`${tracks.length} tracks · ${known.length?duration(known.reduce((sum,t)=>sum+t.durationSeconds,0)):'Total duration unavailable'}${known.length&&known.length<tracks.length?' known duration · some durations unavailable':''}`;
    const trackRows=valid?tracks.map(track=>{
      const quality=[track.format,track.codec,track.bitDepth?track.bitDepth+' bit':null,track.sampleRate?(track.sampleRate/1000)+' kHz':null].filter(Boolean).join(' · ');
      return `<li><span class="track-num mono">${escape(track.disc)}.${escape(track.number)}</span><span>${escape(track.title)}<small class="song-info">${escape(duration(track.durationSeconds))}${quality?' · '+escape(quality):''}</small></span><button data-studio-action="Play" data-id="${escape(detail.editionId)}" data-index="${escape(track.index)}" data-track-id="${escape(track.id)}" ${state.busy?'disabled':''} aria-label="Play ${escape(track.title)}">Play from here</button></li>`;
    }).join(''):'';
    for(const surface of ['studio','studio-plex']){
      const visible=surface===detailSurface&&valid&&tracks.length>0;
      $(surface+'-detail').hidden=!visible;
      $(surface+'-detail-title').textContent=visible?detail.title||'':'';
      $(surface+'-detail-summary').textContent=visible?summary:'';
      $(surface+'-tracks').innerHTML=visible?trackRows:'';
    }
    $('studio-manual').innerHTML=state.editions.map(e=>`<div class="studio-match"><div class="field"><label for="studio-match-${escape(e.id)}">${escape(e.originalTitle)}</label><select id="studio-match-${escape(e.id)}" data-edition="${escape(e.id)}" ${state.busy?'disabled':''}><option value="">Automatic / unmatched</option>${titles.map(t=>`<option ${e.canonical===t?'selected':''}>${escape(t)}</option>`).join('')}</select></div><div class="studio-actions">${action('Tracks',e,e.canonical||'','View tracks')} ${state.offlineSupported?action('Download',e,e.canonical||'','Save offline'):''}</div></div>`).join('');
    filterAlbums();
    renderCovers();
    renderArtworkControls();
    if(!state.busy&&pendingTracks){
      const surfaceOpen=detailSurface==='studio'?active:$('plex-dialog').open;
      const section=$(detailSurface+'-detail');
      if(surfaceOpen&&!section.hidden&&detail.editionId===pendingTracks){
        $(detailSurface+'-detail-title').focus({preventScroll:true});
        section.scrollIntoView({block:'start'});
      }
      pendingTracks=null;
    }
  };
})();
