'use strict';
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const root='iOS App/Resources/Visualizer/',catalog=JSON.parse(fs.readFileSync('macOS App/visualizers.json'));
const swift=fs.readFileSync('iOS App/App/MobileVisualizerView.swift','utf8');
const pickerStyles = [...swift.matchAll(/\("([a-z]+)", "([^"]+)"\)/g)]
  .map(([, id, title]) => ({ id, title }))
  .sort((left, right) => left.id.localeCompare(right.id));
const catalogStyles = catalog.map(({ id, title }) => ({ id, title }))
  .sort((left, right) => left.id.localeCompare(right.id));
assert.deepEqual(pickerStyles, catalogStyles);
assert.equal(fs.readFileSync(root+'visualizer-geometry.js','utf8'),fs.readFileSync('macOS App/visualizer-geometry.js','utf8'));
const calls={geometry:0,gpu:0,flame:0,fallback:0,disposed:0};let nextFrame=null;
let lastGeometryPreset;
const canvas=()=>({hidden:false,width:0,height:0,events:{},addEventListener(name,fn){this.events[name]=fn;}}),tunnel=canvas(),flat=canvas();
const renderer=kind=>({draw(time,bands){assert.ok(Number.isFinite(time));assert.ok(bands.every(Number.isFinite));calls[kind]++;if(kind==='geometry')lastGeometryPreset=this.preset;},setPreset(id){this.preset=id;},dispose(){calls.disposed++;}});
const document={hidden:false,querySelector:id=>id==='#tunnel'?tunnel:flat,addEventListener(name,fn){this[name]=fn;}};
const context={window:{createGeometryVisualizer:()=>renderer('geometry'),createFlameVisualizer:()=>renderer('flame'),createHyperspaceTunnel:()=>renderer('gpu'),createTunnelFallback:()=>renderer('fallback')},document,innerWidth:1200,innerHeight:800,devicePixelRatio:2,addEventListener(){},requestAnimationFrame:fn=>{nextFrame=fn;return 1;},cancelAnimationFrame:()=>{nextFrame=null;}};
vm.createContext(context);vm.runInContext(fs.readFileSync(root+'visualizer-catalog.js','utf8'),context);
assert.deepEqual(JSON.parse(JSON.stringify(context.window.IToolVisualizerPresets)),catalog);
vm.runInContext(fs.readFileSync(root+'mobile.js','utf8'),context);
const newGeometryPresets = ['pendulum', 'wavefront', 'eclipse'];
const geometryPresets = ['orbits', 'lattice', 'rosette', ...newGeometryPresets];
assert.deepEqual(catalog.filter(preset => preset.renderer === 'geometry').map(preset => preset.id), geometryPresets);
for (const id of geometryPresets) {
  const before = calls.geometry;
  context.window.mobileVisual(id, false);
  assert.ok(calls.geometry > before);
  assert.equal(lastGeometryPreset, id);
  assert.equal(nextFrame, null);
  assert.equal(flat.hidden, false);
  assert.ok(flat.width <= 1000);
}
context.window.mobileVisual('eclipse',true);assert.ok(nextFrame);
context.window.mobileBands([NaN,Infinity]);for(let i=1;i<10;i++){const frame=nextFrame;frame(i*40);}
document.hidden=true;document.visibilitychange();assert.equal(nextFrame,null);
document.hidden=false;document.visibilitychange();assert.ok(nextFrame);
context.window.mobileVisual('eclipse',false);assert.equal(nextFrame,null);
context.window.mobileVisual('tunnel',false);assert.ok(calls.gpu>0&&calls.disposed>0);
tunnel.events.webglcontextlost({preventDefault(){}});assert.ok(calls.fallback>0);
const before=calls.flame;context.window.mobileVisual('unknown',false);assert.equal(calls.flame,before);
context.window.mobileVisual('ember',false);assert.ok(calls.flame>before);
console.log('PASS mobile visualizers: registry/renderer parity, ten modes, paused rendering, visibility, malformed bands, fallback, disposal and original presets');

function drawsOverThreeSeconds(preset, rendererKind, lowPower) {
  context.window.mobileVisual(preset, false, lowPower);
  assert.equal(nextFrame, null, 'Changing power mode while paused renders only the still');
  const before = calls[rendererKind];
  context.window.mobileVisual(preset, true, lowPower);
  for (let frame = 1; frame <= 180; frame++) nextFrame(frame * 1000 / 60);
  context.window.mobileVisual(preset, false, lowPower);
  return calls[rendererKind] - before;
}
assert.equal(drawsOverThreeSeconds('ember', 'flame', true), 45);
assert.equal(Math.max(flat.width, flat.height), 800);
assert.equal(drawsOverThreeSeconds('ember', 'flame', false), 90);
assert.equal(Math.max(flat.width, flat.height), 1000);
for (const id of newGeometryPresets) {
  assert.equal(drawsOverThreeSeconds(id, 'geometry', true), 45);
  assert.equal(Math.max(flat.width, flat.height), 800);
  assert.equal(drawsOverThreeSeconds(id, 'geometry', false), 90);
  assert.equal(Math.max(flat.width, flat.height), 1000);
}
assert.equal(drawsOverThreeSeconds('tunnel', 'fallback', true), 45);
assert.equal(Math.max(flat.width, flat.height), 800);

tunnel.events.webglcontextrestored();
assert.equal(drawsOverThreeSeconds('tunnel', 'gpu', true), 90);
assert.equal(Math.max(tunnel.width, tunnel.height), 800, 'Expected low-power frame rate does not trigger adaptive resolution drops');
assert.equal(drawsOverThreeSeconds('tunnel', 'gpu', false), 180);
assert.equal(Math.max(tunnel.width, tunnel.height), 960);
console.log('PASS mobile Low power: frame rates, canvas caps, GPU fallback, paused updates and original defaults');
