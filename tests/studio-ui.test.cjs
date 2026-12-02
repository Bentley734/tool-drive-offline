const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const path=require('node:path');
const root=path.resolve(__dirname,'..');
const read=relative=>fs.readFileSync(path.join(root,relative),'utf8');
const elements=new Map();
function element(id){if(!elements.has(id))elements.set(id,{id,innerHTML:'',textContent:'',value:'',disabled:false,events:{},setAttribute(){},append(x){this.child=x},addEventListener(n,f){this.events[n]=f},click(){this.events.click?.()},showModal(){this.open=true},close(){this.open=false;this.events.close?.()},focus(){this.focused=true},scrollIntoView(){this.scrolled=true}});return elements.get(id);}
function act(surface,dataset){
  const target=element(surface);
  const button={disabled:false,dataset};
  target.events.click({currentTarget:target,target:{closest:()=>button}});
}
const messages=[];
const documentEvents={};
const context={window:{windowsMedia:{send:(channel,body)=>messages.push({channel,body})}},document:{
  getElementById:element,querySelectorAll:()=>[],addEventListener(name,callback){documentEvents[name]=callback;}
}};
vm.runInNewContext(read('macOS App/studio.js'),context);
const state={servers:[{id:'server',name:'Music'}],libraries:[{id:'2',name:'Albums'}],serverId:'server',libraryId:'2',editions:[
{id:'1',originalTitle:'Salival (HDCD)',canonical:'Salival',preferred:true},
{id:'2',originalTitle:'Ænima <script>',canonical:'Ænima',preferred:false},
{id:'3',originalTitle:'Ænima [CD]',canonical:'Ænima',preferred:true},
{id:'4',originalTitle:'Opiate²',canonical:'Opiate²',preferred:true},
{id:'5',originalTitle:'Opiate',canonical:'Opiate',preferred:true}]};
state.detail={editionId:'3',title:'Ænima [CD]',tracks:[{index:0,id:'501',disc:1,number:1,title:'Stinkfist <tag>',durationSeconds:300,format:'flac',bitDepth:24,sampleRate:96000},{index:1,id:'502',disc:2,number:1,title:'Eulogy',durationSeconds:null,format:'flac'}]};
context.window.macStudioState(state);
assert.match(element('studio-albums').innerHTML,/Salival · Special release/);
assert.match(element('studio-albums').innerHTML,/2 editions/);
assert.doesNotMatch(element('studio-albums').innerHTML,/data-shuffle|Shuffle tracks/);
act('studio-panel',{studioAction:'Play',id:'3'});
assert.equal(messages.at(-1).body.action,'studioPlay');
assert.equal(messages.at(-1).body.editionId,'3');
assert.equal(messages.at(-1).body.shuffle,undefined);
assert.match(element('studio-albums').innerHTML,/<button class="primary" data-studio-action="Play" data-id="3"[^>]*>Play<\/button>/);
assert.doesNotMatch(element('studio-albums').innerHTML,/Play preferred edition|>1 edition</);
const salival=element('studio-albums').innerHTML.match(/<article [^>]*data-studio-search="Salival[^"]*"[^>]*>[\s\S]*?<\/article>/)[0];
assert.match(salival,/data-id="1"[^>]*>View tracks/,'Single editions retain their track controls');
assert.match(element('studio-albums').innerHTML,/Ænima &lt;script&gt;/);
assert.ok(!element('studio-albums').innerHTML.includes('<script>'));
assert.equal((element('studio-albums').innerHTML.match(/<h3>Opiate/g)||[]).length,2);
assert.equal(element('studio-refresh').disabled,false);
assert.equal(element('studio-detail').hidden,false);
assert.match(element('studio-tracks').innerHTML,/Stinkfist &lt;tag&gt;/);
assert.match(element('studio-tracks').innerHTML,/24 bit · 96 kHz/);
assert.match(element('studio-tracks').innerHTML,/Unknown duration/);
assert.match(element('studio-tracks').innerHTML,/data-track-id="502"/);
assert.match(element('studio-detail-summary').textContent,/some durations unavailable/);
assert.equal(element('studio-absent-control').hidden,true);
assert.doesNotMatch(element('studio-albums').innerHTML,/Absent from this scan/);
context.window.macStudioState({...state,connected:true,scanComplete:true});
assert.equal(element('studio-connect').textContent,'Plex settings');
element('studio-connect').click();
assert.equal(messages.at(-1).body.action,'studioStatus');
assert.equal(element('studio-source-title').focused,true);
assert.equal(element('studio-absent-control').hidden,false);
assert.match(element('studio-albums').innerHTML,/data-studio-absent[^>]*hidden><h3>Undertow/);
const fixtureCards=[['Ænima PBTHAL','data-studio-album'],['Salival','data-studio-album'],['Lateralus','data-studio-absent']].map(([label,kind])=>({
  dataset:{studioSearch:label},hasAttribute:name=>name===kind
}));
context.document.querySelectorAll=selector=>selector==='#studio-panel [data-studio-search]'?fixtureCards:[];
element('studio-query').value='aenima pbthal';element('studio-query').events.input();
assert.deepEqual(fixtureCards.map(card=>card.hidden),[false,true,true]);
assert.equal(element('studio-filter-status').textContent,'1 Plex release matches');
element('studio-query').value='';element('studio-show-absent').checked=true;element('studio-show-absent').events.change();
assert.deepEqual(fixtureCards.map(card=>card.hidden),[false,false,false]);
context.window.macStudioState({...state,editions:[],scanComplete:true});
assert.match(element('studio-albums').innerHTML,/data-studio-absent/,'An empty completed scan can report absence');
context.document.querySelectorAll=selector=>selector==='#studio-albums details[open]'?[{dataset:{group:'Ænima'}}]:[];
context.window.macStudioState({...state,message:'Updated state'});
assert.match(element('studio-albums').innerHTML, /data-group="Ænima" open/);
element('studio-panel').events.click({target:{closest:()=>({disabled:false,dataset:{studioAction:'Play',id:'3',index:'1',trackId:'502'}})}});
assert.equal(messages.at(-1).body.trackIndex,1);assert.equal(messages.at(-1).body.trackId,'502');
context.window.macStudioState({...state,editions:[]});
assert.equal(element('studio-detail').hidden,true);assert.equal(element('studio-tracks').innerHTML,'');

context.window.macStudioState({...state,busy:true});
assert.equal(element('studio-refresh').disabled,true);
assert.equal(element('studio-server').disabled,true);
assert.match(element('studio-manual').innerHTML,/disabled/);
element('studio-panel').hidden=false;documentEvents.catalogtabchange();
assert.equal(messages.at(-1).body.action,'studioStatus');
const entered=messages.length;documentEvents.catalogtabchange();assert.equal(messages.length,entered,'Status sent once per entry');
element('studio-refresh').events.click();assert.equal(messages.at(-1).body.action,'studioRefresh');
const fearEdition={id:'6',originalTitle:'Fear Inoculum',canonical:'Fear Inoculum',preferred:true};
const fearState={...state,editions:[...state.editions,fearEdition]};
context.window.macStudioState(fearState);
act('studio-panel',{studioAction:'Tracks',id:'6'});
assert.equal(messages.at(-1).body.action,'studioTracks');
context.window.macStudioState({...fearState,busy:true,detail:{}});
assert.match(element('studio-albums').innerHTML,/data-id="6"[^>]*disabled>Loading tracks…/);
const fearDetail={editionId:'6',title:'Fear Inoculum',playbackIssue:'The album has missing or duplicate track positions.',tracks:[
  {index:0,id:'601',disc:1,number:1,title:'Fear Inoculum'},
  {index:1,id:'602',disc:1,number:0,title:'Litanie contre la Peur'}
]};
context.window.macStudioState({...fearState,detail:fearDetail});
assert.equal(element('studio-detail-title').textContent,'Fear Inoculum');
assert.equal(element('studio-detail-title').focused,true);
assert.equal(element('studio-detail').scrolled,true);
assert.match(element('studio-playback-issue').textContent,/missing or duplicate track positions/);
assert.match(element('studio-tracks').innerHTML,/—[\s\S]*Litanie contre la Peur[\s\S]*data-track-id="602" disabled/);
act('studio-panel',{studioAction:'Tracks',id:'6'});
element('studio-detail').scrolled=false;
context.window.macStudioState({...fearState,busy:true,detail:{}});
context.window.macStudioState({...fearState,detail:{editionId:'6',title:'Fear Inoculum',error:'Plex returned a different music library.'}});
assert.equal(element('studio-detail-summary').textContent,'Plex returned a different music library.');
assert.equal(element('studio-tracks').innerHTML,'');
assert.equal(element('studio-detail').scrolled,true,'Inspection errors scroll into view from the album card');
element('studio-panel').hidden=true;documentEvents.catalogtabchange();
assert.equal(messages.at(-1).body.action,'studioCancel');
assert.ok(!messages.some(message=>message.body.action==='studioCancelDownload'),'Leaving the tab leaves downloads running');
context.window.macStudioState({...state,connected:true});
element('plex-dialog').showModal();
element('studio-plex-refresh').click();
assert.equal(messages.at(-1).body.action,'studioRefresh');
element('studio-manual').events.change({target:{closest:()=>({dataset:{edition:'3'},value:'Ænima'})}});
assert.equal(messages.at(-1).body.action,'studioMatch');
assert.equal(messages.at(-1).body.editionId,'3');
act('studio-plex',{studioAction:'Tracks',id:'3'});
assert.equal(messages.at(-1).body.action,'studioTracks');
context.window.macStudioState({...state,connected:true});
assert.equal(element('studio-detail').hidden,true);
assert.equal(element('studio-plex-detail').hidden,false);
assert.equal(element('studio-plex-detail-title').focused,true);
assert.match(element('studio-plex-tracks').innerHTML,/data-track-id="502"/);
element('plex-dialog').close();
context.window.macStudioState({connected:false});
assert.equal(element('studio-connect').textContent,'Configure in Plex');
assert.equal(element('studio-refresh').disabled,true);
assert.equal(element('studio-plex-detail').hidden,true);

const offlineID='a'.repeat(64);
const offlineState={...state,offlineSupported:true,offlineBudgetGiB:5,offlineStoredBytes:2048,offlineBusy:false,offlineEntries:[{id:offlineID,title:'Ænima <copy>',originalTitle:'Ænima (pbthal)',tracks:2,bytes:2048,available:true}]};
context.window.macStudioState(offlineState);
assert.equal(element('studio-offline').hidden,false);
assert.equal(element('studio-offline-jump').hidden,false);
element('show-library').click();
assert.equal(messages.at(-1).body.action,'studioStatus');
element('refresh-library').click();
assert.equal(messages.at(-1).body.action,'studioStatus');
element('studio-offline-jump').click();
assert.equal(element('studio-offline-title').focused,true);
assert.equal(element('studio-offline-budget').value,'5');
assert.match(element('studio-offline-storage').textContent,/2 KiB stored in studio files · 5 GiB budget/);
element('studio-offline-budget').value='10';element('studio-offline-budget').events.change();
assert.equal(messages.at(-1).body.action,'studioBudget');assert.equal(messages.at(-1).body.budgetGiB,10);
assert.match(element('studio-offline-list').innerHTML,/Ænima &lt;copy&gt;/);
assert.match(element('studio-offline-list').innerHTML,/>Play offline<\/button>/);
assert.doesNotMatch(element('studio-offline-list').innerHTML,/data-shuffle|Shuffle offline tracks/);
act('studio-offline',{studioAction:'PlayOffline',id:offlineID});
assert.equal(messages.at(-1).body.action,'studioPlayOffline');
assert.equal(messages.at(-1).body.editionId,offlineID);
assert.equal(messages.at(-1).body.shuffle,undefined);
assert.match(element('studio-albums').innerHTML,/Save offline/);
const beforeRemove=messages.length;
act('studio-offline',{studioAction:'AskRemoveOffline',id:offlineID});
assert.equal(element('studio-remove-dialog').open,true);assert.equal(messages.length,beforeRemove);
element('studio-remove-cancel').events.click();assert.equal(messages.length,beforeRemove);
act('studio-offline',{studioAction:'AskRemoveOffline',id:offlineID});
element('studio-remove-confirm').events.click();assert.equal(messages.at(-1).body.action,'studioRemoveOffline');assert.equal(messages.at(-1).body.editionId,offlineID);
context.window.macStudioState({...offlineState,busy:true,offlineBusy:true,offlineCanCancel:true,offlineProgress:.25});
const unchanged=element('studio-albums').innerHTML;
context.window.macStudioState({...offlineState,busy:true,offlineBusy:true,offlineCanCancel:true,offlineProgress:.75});
assert.equal(element('studio-offline-budget').disabled,true);
assert.equal(element('studio-albums').innerHTML,unchanged);assert.equal(element('studio-offline-progress').value,.75);
element('studio-cancel-download').events.click();assert.equal(messages.at(-1).body.action,'studioCancelDownload');
context.window.macStudioState({...state,offlineSupported:false});assert.equal(element('studio-offline').hidden,true);assert.ok(!element('studio-albums').innerHTML.includes('Save offline'));
assert.equal(element('studio-offline-jump').hidden,true);
// Artwork can only populate matching scoped slots; image data never contains a path.
const coverID='b'.repeat(64), onlineRef='online:server:2:Ænima';
const artworkNodes=[{dataset:{artworkRef:onlineRef},innerHTML:''},{dataset:{artworkRef:'offline:'+offlineID},innerHTML:''}];
const artworkControls=artworkNodes.map(node=>({dataset:{artworkControls:node.dataset.artworkRef},innerHTML:''}));
context.document.querySelectorAll=selector=>selector==='.studio-card [data-artwork-ref]'?artworkNodes:
  selector==='.studio-card [data-artwork-controls]'?artworkControls:[];
context.window.macStudioState({...offlineState,artworkSupported:true});
assert.match(element('studio-albums').innerHTML,/data-artwork-ref="online:server:2:Ænima"/);
context.window.macStudioArtworkState({references:{[onlineRef]:coverID,['offline:'+offlineID]:coverID},covers:{[coverID]:{image:'data:image/jpeg;base64,/9j/2Q==',sourceName:'Cover <script>.png'}}});
assert.match(artworkControls[0].innerHTML,/Replace local cover/);
assert.match(artworkControls[0].innerHTML,/Cover &lt;script&gt;.png/);
assert.match(artworkNodes[1].innerHTML,/data:image\/jpeg;base64,/);
act('studio-offline',{studioAction:'ArtworkChoose',scopeId:coverID});
assert.equal(messages.at(-1).body.scopeId,coverID);assert.equal(messages.at(-1).body.action,'studioArtworkChoose');
artworkNodes[0].dataset.artworkRef='online:other:9:Ænima';
context.window.macStudioArtworkState({references:{[onlineRef]:coverID},covers:{[coverID]:{image:'data:image/jpeg;base64,/9j/2Q==',sourceName:'Cover.png'}}});
assert.equal(artworkNodes[0].innerHTML,'','Old library cover cannot populate a different scoped slot');
artworkNodes[0].dataset.artworkRef=onlineRef;
context.window.macStudioArtworkState({busy:true,references:{[onlineRef]:coverID},covers:{[coverID]:{image:'https://untrusted.invalid/image.jpg',sourceName:'bad'}}});
assert.ok(!artworkNodes[0].innerHTML.includes('<img'));assert.match(artworkControls[0].innerHTML,/disabled/);
context.window.macStudioArtworkState({references:{},covers:{}});
assert.equal(artworkNodes[0].innerHTML,'','Removed mappings clear stale covers');
context.window.macStudioState({...state,artworkSupported:false});
assert.ok(!element('studio-albums').innerHTML.includes('data-artwork-controls'));
assert.match(element('studio-albums').innerHTML,/data-artwork-ref/,'Windows has preview slots without local artwork controls');

const remoteImage='data:image/jpeg;base64,/9j/2Q==', localImage='data:image/jpeg;base64,/9j/AQ==';
const plexNodes=[['3',onlineRef],['1','online:server:2:Salival'],['4','online:server:2:Opiate²']].map(([coverEdition,artworkRef])=>({
  dataset:{coverEdition,artworkRef},innerHTML:'',closest:()=>null
}));
context.document.querySelectorAll=selector=>['.studio-card [data-artwork-ref]','#studio-albums [data-cover-edition]'].includes(selector)?plexNodes:[];
const withCovers={...state,connected:true,coverRevision:1,editions:state.editions.map(edition=>({...edition,hasCover:true}))};
context.window.macStudioState(withCovers);
assert.match(element('studio-albums').innerHTML,/data-artwork-ref="online:server:2:Ænima" data-cover-edition="3"/);
const beforeEnter=messages.length;
element('studio-panel').hidden=false;documentEvents.catalogtabchange();
const requests=()=>messages.slice(beforeEnter).filter(message=>message.body.action==='studioCover').map(message=>message.body);
assert.deepEqual(requests().map(r=>r.editionId),['3','1'],'Only two image requests run at once');
const answer=(r,image)=>context.window.itoolStudioCoverState({requestId:r.requestId,editionId:r.editionId,image});
answer(requests()[0],remoteImage);
assert.match(plexNodes[0].innerHTML,/src="data:image\/jpeg;base64,/);
assert.equal(requests().at(-1).editionId,'4','Completion advances the cover queue');
context.window.macStudioArtworkState({references:{[onlineRef]:coverID},covers:{[coverID]:{image:localImage,sourceName:'Local.jpg'}}});
assert.ok(plexNodes[0].innerHTML.includes(localImage),'Local cover overrides Plex');
context.window.macStudioArtworkState({references:{[onlineRef]:coverID},covers:{}});
assert.ok(plexNodes[0].innerHTML.includes(remoteImage),'Removing local art restores the Plex cover');
answer(requests()[1],'https://untrusted.invalid/cover.jpg');
assert.equal(plexNodes[1].innerHTML,'','Non-image bridge replies never become remote img URLs');
const late=requests().at(-1);
context.window.macStudioState({...withCovers,coverRevision:2});
assert.equal(plexNodes[0].innerHTML,'','A fresh scan invalidates previously cached previews');
answer(late,remoteImage);
assert.equal(plexNodes[2].innerHTML,'','Replies from a prior scan are ignored');
element('studio-panel').hidden=true;documentEvents.catalogtabchange();
// Mac uses the same UI and native-only bridge contract.
delete context.window.windowsMedia;
context.window.webkit={messageHandlers:{plex:{postMessage:text=>messages.push(JSON.parse(text))}}};
element('studio-servers').events.click();assert.equal(messages.at(-1).action,'studioServers');
const calls=[];
const player={revision:0,prepareAudio(){calls.push('prepare')},reset(title,origin){this.origin=origin;return ++this.revision},queue(answer){calls.push(answer)},fail(error){calls.push(error)}};
const win={window:{windowsPlayback:player,chrome:{webview:{postMessage:x=>calls.push(x)}}}};
vm.runInNewContext(read('Windows App/windows-services.js'),win);
win.window.windowsMedia.send('plex',{action:'studioPlay',editionId:'3'});
assert.equal(calls[0],'prepare');assert.equal(calls[1].body.request,1);assert.equal(player.origin,'plex');
win.window.windowsMediaReply({request:0,tracks:[]});assert.equal(calls.length,2);
win.window.windowsMediaReply({request:1,tracks:[]});assert.equal(calls.length,3);
const revision=player.revision;
win.window.windowsMedia.send('plex',{action:'studioTracks',editionId:'3'});
assert.equal(player.revision,revision);assert.equal(calls.at(-1).body.request,undefined);
win.window.windowsMedia.send('plex',{action:'studioCover',editionId:'3',requestId:'1'});
assert.equal(player.revision,revision);assert.equal(calls.at(-1).body.requestId,'1');
console.log('PASS studio UI: focused browsing, preferred Play, single-edition actions, Plex settings and manual tracks, Library offline controls, artwork, cancellation, and both desktop bridges');
