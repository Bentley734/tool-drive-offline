const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const source = fs.readFileSync('app.template.html','utf8').match(/<script id="itool-discovery-engine">([\s\S]*?)<\/script>/)[1];
const context = {window:{}}; vm.runInNewContext(source,context);
const engine = context.window.IToolDiscovery;
const show = (id,date,songs,rating=8,status='OTD') => ({id,date,songs,sources:[{rating,status}]});
const rows = [show(1,'2001-01-01',['Ænema']),show(2,'2001-02-01',['Aenema']),show(3,'1993-01-01',['Sober'],10),show(4,'2002-01-01',['Sober'],10,'Unknown')];
assert.equal(engine.explore(rows,'aenema').length,2);
assert.equal(engine.explore(rows,'aen').length,0);
assert.equal(engine.matches('Forty Six & 2','46 and'),true);
assert.equal(engine.recommend(rows,new Set(['1']))[0].show.id,2);
assert.match(engine.recommend(rows,new Set(['1']))[0].reasons.join(' '),/Shares Aenema/);
assert.equal(engine.recommend(rows,new Set())[0].show.id,3);
assert.equal(engine.recommend(rows,new Set()).some(r=>r.show.id===4),false);
assert.equal(engine.recommend(rows,new Set([1,2,3])).length,0);
assert.equal(engine.recommend([show(5,'2000-01-01',[],null)],new Set())[0].reasons[0].includes('unrated'),true);
assert.equal(engine.recommend([],new Set()).length,0);
for(const [title,variants] of engine.aliasGroups){
 const raw=[title,...variants];
 const aliases=raw.map((value,i)=>show(100+i,'2001-01-01',[value,title]));
 assert.equal(new Set(aliases.flatMap(engine.songs).map(engine.key)).size,1);
 for(const value of raw){assert.equal(engine.matches(title,value),true);assert.equal(engine.explore(aliases,value).length,raw.length);assert.equal(engine.displayTitle(value),title);}
 assert.deepEqual(Array.from(engine.spellings(aliases,title)),raw.sort());
}
for(const [left,right] of [['Parabol','Parabola'],['Ænema','Ænima'],['Pushit','Pushit (Salival)'],['Opiate','Opiate²'],['Sober','Sober (live)']])assert.notEqual(engine.key(left),engine.key(right));
assert.equal(engine.explore(rows,'aen').length,0);
const aliasSeeds=[show(100,'2001-01-01',['Jerk-Off','Jerk Off']),show(101,'2001-02-01',['Jerk Off','Jerk-Off'])];
assert.equal(engine.recommend(aliasSeeds,new Set([100]))[0].score,11);
assert.deepEqual(aliasSeeds[0].songs,['Jerk-Off','Jerk Off']);
console.log('PASS discovery: original scenarios, 8 explicit alias groups, preserved spellings, distinct versions and no score inflation');
