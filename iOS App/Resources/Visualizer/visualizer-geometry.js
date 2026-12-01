'use strict';
window.createGeometryVisualizer = canvas => {
  const ctx=canvas.getContext('2d');let preset='orbits',disposed=false;
  const clamp=value=>Number.isFinite(Number(value))?Math.max(0,Math.min(1,Number(value))):0;
  function draw(seconds,bands){
    if(disposed||!ctx||!canvas.width||!canvas.height)return;
    const t=Number.isFinite(seconds)?seconds:0, bass=clamp(bands?.[0]),mid=clamp(bands?.[1]),high=clamp(bands?.[2]);
    const w=canvas.width,h=canvas.height,scale=Math.min(w,h)*.43;
    ctx.setTransform(1,0,0,1,0,0);ctx.globalAlpha=1;ctx.globalCompositeOperation='source-over';ctx.fillStyle='#030611';ctx.fillRect(0,0,w,h);
    ctx.setTransform(scale,0,0,scale,w/2,h/2);ctx.lineWidth=.006;ctx.globalCompositeOperation='lighter';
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
        if(step)ctx.lineTo(x,y);else ctx.moveTo(x,y);
      }
      ctx.stroke();
    }
    ctx.setTransform(1,0,0,1,0,0);ctx.globalAlpha=1;ctx.globalCompositeOperation='source-over';
  }
  return {draw,setPreset(id){if(['orbits','lattice','rosette'].includes(id))preset=id;},dispose(){disposed=true;}};
};
