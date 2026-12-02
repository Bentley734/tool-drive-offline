'use strict';
window.createGeometryVisualizer = canvas => {
  const ctx = canvas.getContext('2d');
  const turn = Math.PI * 2;
  const modes = new Map([
    ['orbits', drawOriginal],
    ['lattice', drawOriginal],
    ['rosette', drawOriginal],
    ['pendulum', drawPendulums],
    ['wavefront', drawWavefront],
    ['eclipse', drawEclipse]
  ]);
  let preset = 'orbits';
  let disposed = false;

  const clamp=value=>Number.isFinite(Number(value))?Math.max(0,Math.min(1,Number(value))):0;

  function vertex(step, x, y) {
    if (step === 0) ctx.moveTo(x, y);
    else ctx.lineTo(x, y);
  }

  function drawOriginal(t, bass, mid, high) {
    const lines=preset==='lattice'?24:preset==='rosette'?8:12;
    for(let line=0;line<lines;line++){
      ctx.strokeStyle=preset==='orbits'?`hsl(${35+line*6},85%,65%)`:preset==='lattice'?`hsl(${180+line*5},85%,60%)`:`hsl(${110+line*16},75%,60%)`;
      ctx.globalAlpha=.7+mid*.25;ctx.beginPath();
      for(let step=0;step<=128;step++){
        const u=step/128,angle=u*Math.PI*2;let x,y;
        if(preset==='lattice'){
          x=(u*2-1)*1.5;y=(line/(lines-1)*2-1)*.9+Math.sin(x*4+t*.45+line*.3)*(.07+bass*.12);
          x+=Math.sin(y*3-t*.25)*(.03+high*.04);
        }else if(preset==='rosette'){
          const radius=(.42+line*.065)*(1+(.17+bass*.12)*Math.cos(angle*7+t*.25));
          x=Math.cos(angle+t*.025)*radius;y=Math.sin(angle+t*.025)*radius;
        }else{
          const radius=.2+line*.065,tilt=line*.24+t*.035;
          const a=Math.cos(angle)*radius*(1+bass*.08),b=Math.sin(angle)*radius*(.3+mid*.12);
          x=a*Math.cos(tilt)-b*Math.sin(tilt);y=a*Math.sin(tilt)+b*Math.cos(tilt);
        }
        vertex(step, x, y);
      }
      ctx.stroke();
    }
  }

  function drawPendulums(t, bass, mid, high) {
    ctx.lineWidth = .007 + high * .003;
    for (let line = 0; line < 7; line++) {
      const offset = (line - 3) * (.095 + high * .079);
      ctx.strokeStyle = `hsl(${261 + line * 13}, 85%, 65%)`;
      ctx.globalAlpha = .38 + mid * .18;
      ctx.beginPath();
      for (let step = 0; step <= 192; step++) {
        const u = step / 192;
        const phase = u * 2 * turn;
        const damping = 1 - u * .35;
        const x = (.71 + bass * .12) * damping *
          (Math.sin(3 * phase + t * .32 + offset) + .22 * Math.sin(5 * phase - t * .19));
        const y = (.72 + mid * .12) * damping *
          (Math.sin(4 * phase - t * .25 - offset) + .19 * Math.cos(3 * phase + t * .21));
        vertex(step, x, y);
      }
      ctx.stroke();
    }
  }

  function drawWavefront(t, bass, mid, high) {
    const lines = 13;
    const drift = (t * .22 % 1 + 1) % 1;
    const direction = .14 * Math.sin(t * .32);
    ctx.lineWidth = .007 + high * .003;
    for (let line = 0; line < lines; line++) {
      const front = (drift + line / lines) % 1;
      const radius = .21 + front * 1.53;
      ctx.strokeStyle = `hsl(${160 + front * 46}, 92%, ${65 - front * 13}%)`;
      ctx.globalAlpha = (.76 + high * .18) * Math.sin(Math.PI * front);
      ctx.beginPath();
      for (let step = 0; step <= 96; step++) {
        const angle = (step / 96 * 2 - 1) * (.87 + mid * .16);
        const ripple = Math.sin(angle * 5 - t * .9 - front * turn) * (.026 + bass * .075);
        const x = -.82 + Math.cos(angle + direction) * (radius + ripple);
        const y = Math.sin(angle + direction) * (radius + ripple) * .64;
        vertex(step, x, y);
      }
      ctx.stroke();
    }
  }

  function drawEclipse(t, bass, mid, high) {
    for (let line = 0; line < 12; line++) {
      const progress = line / 11;
      const radius = .35 + progress * .54 + bass * .045;
      const rotation = t * .14 + progress * .88;
      const offset = .04 + progress * .17;
      const centerX = -offset * Math.cos(rotation);
      const centerY = -offset * Math.sin(rotation);
      const span = Math.PI * (.63 + mid * .09 + high * .05);
      ctx.lineWidth = .006 + progress * .003 + high * .002;
      ctx.strokeStyle = `hsl(${370 - progress * 31}, 87%, ${61 + progress * 11}%)`;
      ctx.globalAlpha = .37 + progress * .35 + high * .14;
      ctx.beginPath();
      for (let step = 0; step <= 96; step++) {
        const angle = rotation + (step / 96 * 2 - 1) * span;
        vertex(step, centerX + Math.cos(angle) * radius, centerY + Math.sin(angle) * radius);
      }
      ctx.stroke();
    }
  }

  function draw(seconds, bands) {
    if (disposed || !ctx || !canvas.width || !canvas.height) return;
    const t = Number.isFinite(seconds) ? seconds : 0;
    const bass = clamp(bands?.[0]);
    const mid = clamp(bands?.[1]);
    const high = clamp(bands?.[2]);
    const { width, height } = canvas;
    const scale = Math.min(width, height) * .43;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.globalAlpha = 1;
    ctx.globalCompositeOperation = 'source-over';
    ctx.fillStyle = '#030611';
    ctx.fillRect(0, 0, width, height);

    ctx.setTransform(scale, 0, 0, scale, width / 2, height / 2);
    ctx.lineWidth = .006;
    ctx.globalCompositeOperation = 'lighter';
    modes.get(preset)(t, bass, mid, high);

    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.globalAlpha = 1;
    ctx.globalCompositeOperation = 'source-over';
  }

  return {
    draw,
    setPreset(id) {
      if (modes.has(id)) preset = id;
    },
    dispose() {
      disposed = true;
    }
  };
};
