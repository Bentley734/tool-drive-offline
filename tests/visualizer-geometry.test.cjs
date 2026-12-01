'use strict';
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const presets=JSON.parse(fs.readFileSync('macOS App/visualizers.json'));
assert.equal(new Set(presets.map(p=>p.id)).size,presets.length);assert.deepEqual(presets.slice(0,4).map(p=>p.id),['ember','tidal','prism','tunnel']);assert.equal(presets.length,7);assert.deepEqual(presets.filter(p=>p.renderer==='geometry').map(p=>p.id),['orbits','lattice','rosette']);
let points=[],styles=[],calls=0;
const ctx={setTransform(...args){assert.ok(args.every(Number.isFinite));},fillRect(){calls++;},beginPath(){},moveTo(...xy){assert.ok(xy.every(Number.isFinite));points.push(xy);},lineTo(...xy){assert.ok(xy.every(Number.isFinite));points.push(xy);},stroke(){styles.push(this.strokeStyle);}};
const context={window:{}};vm.runInNewContext(fs.readFileSync('macOS App/visualizer-geometry.js','utf8'),context);
const canvas={width:640,height:360,getContext:()=>ctx},renderer=context.window.createGeometryVisualizer(canvas),signatures=[];
for(const id of ['orbits','lattice','rosette']){
 renderer.setPreset(id);points=[];styles=[];renderer.draw(3,[0,0,0]);
 assert.ok(points.length>500&&points.length<=24*129);const still=JSON.stringify(points);signatures.push(still);
 points=[];renderer.draw(8,[1,.5,1]);assert.notEqual(JSON.stringify(points),still);
 points=[];renderer.draw(Infinity,[NaN,Infinity,-1]);assert.ok(points.length>0);
}
assert.equal(new Set(signatures).size,3,'Each preset has distinct geometry');
const before=calls;renderer.dispose();renderer.draw(3,[1,1,1]);assert.equal(calls,before);
console.log('PASS visualizer registry/geometry: preserved IDs, seven presets, distinct bounded paths, audio/time response, finite output and disposal');
