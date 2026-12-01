'use strict';
(() => {
  const tunnel = document.querySelector('#tunnel');
  const filaments = document.querySelector('#filaments');
  let canvas, renderer, kind, preset, gpuLost = false;
  let lowPower = false;
  let moving = false, tick = 0, last = 0, t = 0, samples = 0, sampleStart = 0, edge = 960;
  let bands = [0, 0, 0], envelope = [0, 0, 0];
  const catalog=window.IToolVisualizerPresets || ['tunnel','ember','tidal','prism'].map(id=>({id,renderer:id==='tunnel'?'tunnel':'flame'}));
  const presets = new Set(catalog.map(p=>p.id));

  function resetQuality() {
    edge = lowPower ? 800 : kind === 'gpu' ? 960 : 1000;
    sampleStart = samples = 0;
  }

  function resize() {
    if (!canvas) return;
    const width = innerWidth, height = innerHeight;
    const scale = Math.min(devicePixelRatio, edge / Math.max(1, width, height));
    canvas.width = Math.max(1, Math.round(width * scale));
    canvas.height = Math.max(1, Math.round(height * scale));
    renderer.draw(preset === 'tunnel' ? t % 48 : t, envelope);
  }
  function choose(value) {
    const spec=catalog.find(p=>p.id===value);
    const requested = value === 'tunnel' ? (gpuLost ? 'fallback' : 'gpu') : spec?.renderer==='geometry'?'geometry':'flame';
    if (kind !== requested) {
      renderer?.dispose();
      kind = requested;
      if (kind === 'gpu') {
        renderer = window.createHyperspaceTunnel(tunnel);
        if (!renderer) { kind = 'fallback'; gpuLost = true; }
      }
      canvas = kind === 'gpu' ? tunnel : filaments;
      if (kind === 'fallback') renderer = window.createTunnelFallback(canvas);
      if (kind === 'geometry') renderer = window.createGeometryVisualizer(canvas);
      if (kind === 'flame') renderer = window.createFlameVisualizer(canvas);
      tunnel.hidden = canvas !== tunnel;
      filaments.hidden = canvas !== filaments;
    }
    preset = value;
    if (kind === 'flame' || kind === 'geometry') renderer.setPreset(preset);
    resetQuality();
    resize();
  }
  function frame(now) {
    tick = 0;
    if (!moving || document.hidden) return;
    const targetFPS = kind === 'gpu' ? 60 : 30;
    const interval = 1000 / (lowPower ? targetFPS / 2 : targetFPS);
    if (!last || now - last + 0.75 >= interval) {
      const dt = last ? Math.min((now - last) / 1000, 0.1) : 0;
      last = now;
      t += dt;
      envelope = envelope.map((old, i) => old + (bands[i] - old) * (1 - Math.exp(-dt / 0.12)));
      renderer.draw(preset === 'tunnel' ? t % 48 : t, envelope);
      if (kind === 'gpu' && edge > 480) {
        if (!sampleStart) sampleStart = now;
        samples++;
        if (now - sampleStart >= 1600) {
          const minimumFPS = lowPower ? 25 : 50;
          if (1000 * samples / (now - sampleStart) < minimumFPS) { edge = Math.max(480, Math.round(edge * 0.8)); resize(); }
          sampleStart = now; samples = 0;
        }
      }
    }
    tick = requestAnimationFrame(frame);
  }
  function schedule() {
    cancelAnimationFrame(tick);
    last = tick = sampleStart = samples = 0;
    if (moving && !document.hidden) tick = requestAnimationFrame(frame);
  }
  window.mobileVisual = (value, animate, reducedPower) => {
    if (!presets.has(value)) return;
    const powerChanged = lowPower !== (reducedPower === true);
    lowPower = reducedPower === true;
    if (preset !== value) choose(value);
    else if (powerChanged) { resetQuality(); resize(); }
    if (moving !== animate || powerChanged) { moving = animate; schedule(); }
  };
  window.mobileBands = values => { bands = [0,1,2].map(i => Number.isFinite(values?.[i]) ? Math.max(0, Math.min(1, values[i])) : 0); };
  tunnel.addEventListener('webglcontextlost', e => { e.preventDefault(); gpuLost = true; if (preset === 'tunnel') choose(preset); });
  tunnel.addEventListener('webglcontextrestored', () => { gpuLost = false; if (preset === 'tunnel') choose(preset); });
  addEventListener('resize', resize);
  document.addEventListener('visibilitychange', schedule);
})();
