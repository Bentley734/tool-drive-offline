'use strict';
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');

const presets = JSON.parse(fs.readFileSync('macOS App/visualizers.json'));
const originalGeometry = ['orbits', 'lattice', 'rosette'];
const newGeometry = ['pendulum', 'wavefront', 'eclipse'];
const geometryIds = [...originalGeometry, ...newGeometry];
assert.equal(new Set(presets.map(preset => preset.id)).size, presets.length);
assert.deepEqual(presets.slice(0, 4).map(preset => preset.id), ['ember', 'tidal', 'prism', 'tunnel']);
assert.equal(presets.length, 10);
assert.deepEqual(presets.filter(preset => preset.renderer === 'geometry').map(preset => preset.id), geometryIds);

let paths = [];
let points;
let paints = 0;
const ctx = {
  setTransform(...args) {
    assert.ok(args.every(Number.isFinite));
    this.transform = args;
  },
  fillRect() {
    paints++;
  },
  beginPath() {
    points = [];
  },
  moveTo(x, y) {
    assert.equal(points.length, 0);
    this.lineTo(x, y);
  },
  lineTo(...xy) {
    assert.ok(xy.every(Number.isFinite));
    points.push(xy);
  },
  stroke() {
    assert.ok(this.globalAlpha >= 0 && this.globalAlpha <= 1);
    assert.ok(this.lineWidth > 0);
    paths.push({ points, color: this.strokeStyle, alpha: this.globalAlpha, width: this.lineWidth });
  }
};
const context = { window: {} };
vm.runInNewContext(fs.readFileSync('macOS App/visualizer-geometry.js', 'utf8'), context);
const canvas = { width: 640, height: 360, getContext: () => ctx };
const renderer = context.window.createGeometryVisualizer(canvas);

function draw(time, bands) {
  paths = [];
  renderer.draw(time, bands);
  assert.deepEqual(ctx.transform, [1, 0, 0, 1, 0, 0]);
  assert.equal(ctx.globalAlpha, 1);
  assert.equal(ctx.globalCompositeOperation, 'source-over');
  return paths;
}

const initial = draw(3, [0, 0, 0]);
const silhouettes = [];
const palettes = [];
for (const id of geometryIds) {
  renderer.setPreset(id);
  const still = draw(3, [0, 0, 0]);
  const vertices = still.flatMap(path => path.points);
  assert.ok(vertices.length > 500 && vertices.length <= 24 * 129, id);
  silhouettes.push(JSON.stringify(vertices));
  palettes.push(still.map(path => path.color).join());
  assert.notEqual(JSON.stringify(draw(8, [0, 0, 0]).map(path => path.points)),
    JSON.stringify(still.map(path => path.points)), `${id} responds to time without audio`);
  assert.notEqual(JSON.stringify(draw(3, [1, .5, 1])), JSON.stringify(still),
    `${id} responds to audio without advancing time`);
  assert.deepEqual(draw(Infinity, [NaN, Infinity, -1]), draw(0, [0, 0, 0]), id);

  if (newGeometry.includes(id)) {
    for (const time of [-100, -1, 0, .5, 2, 50, 100]) {
      const active = draw(time, [1, 1, 1]);
      assert.ok(active.every(path => path.points.every(([x, y]) =>
        Math.abs(x) <= 1.16 && Math.abs(y) <= 1.16)), `${id} stays within the shorter canvas edge`);
    }
  }
}
assert.equal(new Set(silhouettes).size, geometryIds.length, 'Each mode has distinct geometry');
assert.equal(new Set(palettes).size, geometryIds.length, 'Each mode has a distinct palette');
renderer.setPreset('orbits');
assert.deepEqual(draw(3, [0, 0, 0]), initial, 'Golden Orbits remains the initial preset');
renderer.setPreset('unknown');
assert.deepEqual(draw(3, [0, 0, 0]), initial, 'Unknown IDs leave the preset selected');

const before = paints;
canvas.width = 0;
renderer.draw(3, [1, 1, 1]);
assert.equal(paints, before);
canvas.width = 640;
renderer.dispose();
renderer.draw(3, [1, 1, 1]);
assert.equal(paints, before);
console.log('PASS visualizer registry/geometry: 10 modes, stable IDs, distinct bounded paths, independent audio and time response, finite output, and disposal');
