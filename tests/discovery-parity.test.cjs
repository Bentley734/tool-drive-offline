const fs=require('node:fs'),path=require('node:path'),vm=require('node:vm'),assert=require('node:assert/strict');
const root=path.resolve(__dirname,'..');
const source=fs.readFileSync(path.join(root,'app.template.html'),'utf8').match(/<script id="itool-discovery-engine">([\s\S]*?)<\/script>/)[1];
const context={window:{}};vm.runInNewContext(source,context);const engine=context.window.IToolDiscovery;
for(const fixture of JSON.parse(fs.readFileSync(path.join(__dirname,'discovery-fixtures.json'),'utf8'))){
  assert.deepEqual(Array.from(engine.recommend(fixture.shows,new Set(fixture.savedIDs)),p=>p.show.id),fixture.expectedIDs,fixture.name);
}
if(process.argv[2]){
 const native=JSON.parse(fs.readFileSync(process.argv[2],'utf8'));
 assert.deepEqual(JSON.parse(JSON.stringify(engine.aliasGroups)),native.aliasGroups,'Every explicit alias group agrees across native and desktop');
 const shows=JSON.parse(fs.readFileSync(path.join(root,'catalog.json'),'utf8')).shows;
 for(const scenario of native.scenarios){
  const picks=engine.recommend(shows,new Set(scenario.savedIDs));
  assert.deepEqual(Array.from(picks,p=>p.show.id),scenario.ids,'Real catalog recommendation IDs');
  assert.deepEqual(Array.from(picks,p=>p.score),scenario.scores,'Real catalog recommendation scores');
 }
 for(const [title,spellings] of Object.entries(native.spellings))assert.deepEqual(Array.from(engine.spellings(shows,title)),spellings,'Original spellings: '+title);
 for(const [title,ids] of Object.entries(native.performances))assert.deepEqual(Array.from(engine.explore(shows,title),s=>s.id),ids,'Real catalog performance order: '+title);
}
console.log('PASS discovery fixtures and '+(process.argv[2]?'native/desktop real-catalog parity':'portable recommendation scenarios'));
