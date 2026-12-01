'use strict';
(() => {
  const root=document.documentElement, host=window.toolMac, windows=window.toolWindows;
  const choices=[['theme','Follow theme'],['slate','Slate'],['ocean','Ocean blue'],['forest','Forest green'],['violet','Violet'],['amber','Amber'],['rose','Rose']];
  if(!windows)choices.push(['clear-glass','Clear Liquid Glass']);
  const allowed=new Set(choices.map(x=>x[0]));
  const clean=value=>allowed.has(value)?value:'theme';
  const picks={};
  let group=document.querySelector('.topbar-tools');
  if(!windows){
    const launch=document.createElement('button');launch.id='show-field-colors';launch.textContent='Field colors';launch.setAttribute('aria-haspopup','dialog');
    const dialog=document.createElement('dialog');dialog.id='field-appearance-dialog';dialog.setAttribute('aria-labelledby','field-colors-title');
    const top=document.createElement('div');top.className='dialog-top';
    const title=document.createElement('h2');title.id='field-colors-title';title.textContent='Field colors';
    const close=document.createElement('button');close.className='dialog-close';close.textContent='×';close.setAttribute('aria-label','Close field colors');
    top.append(title,close);dialog.append(top);
    const content=document.createElement('div');content.className='dialog-content';
    const note=document.createElement('p');note.className='muted small';note.textContent='Clear Liquid Glass uses native Apple controls on macOS 26 or later. Earlier systems use a translucent material. Reduce Transparency uses a solid surface.';
    content.append(note);dialog.append(content);group.append(launch);document.body.append(dialog);group=content;
    launch.addEventListener('click',()=>dialog.showModal());close.addEventListener('click',()=>dialog.close());
    dialog.addEventListener('close',()=>launch.focus());
  }
  for(const [kind,label] of [['search','Search fields'],['selection','Drop-down boxes']]){
    const wrap=document.createElement('div');wrap.className='theme-picker';
    const caption=document.createElement('label');caption.htmlFor=kind+'-appearance';caption.textContent=label;
    const picker=document.createElement('select');picker.id=caption.htmlFor;
    for(const [value,title] of choices){const option=document.createElement('option');option.value=value;option.textContent=title;picker.append(option);}
    wrap.append(caption,picker);group.append(wrap);picks[kind]=picker;
    const value=clean(windows?.preferences[kind+'Style'] ?? host?.[kind+'Style']);
    root.dataset[kind+'Style']=value;picker.value=value;
    picker.addEventListener('change',()=>window.setFieldAppearance(kind,picker.value));
  }
  window.setFieldAppearance=(kind,value)=>{
    if(!picks[kind]||!allowed.has(value))return;
    root.dataset[kind+'Style']=value;picks[kind].value=value;
    if(windows)windows.remember({[kind+'Style']:value});
    else host?.fieldAppearance?.({action:'style',kind,value});
    document.dispatchEvent(new Event('fieldappearancechange'));schedule();
  };
  let nextID=0, pending=false,lastLayout='',fields=new Map();
  function layout(){
    pending=false;
    const native=host?.nativeClearFields && (root.dataset.glassReduceTransparency??String(host.fieldReduceTransparency))!=='true' && (root.dataset.glassIncreaseContrast??String(host.fieldIncreaseContrast))!=='true';
    const dialogs=[...document.querySelectorAll('dialog[open]')];const dialog=dialogs[dialogs.length-1];
    const rows=[];let budget=0;fields=new Map();
    for(const element of document.querySelectorAll('input[type="search"],select')){
      const kind=element.tagName==='SELECT'?'selection':'search',rect=element.getBoundingClientRect();
      let clipped=false;
      for(let parent=element.parentElement;parent;parent=parent.parentElement){const style=getComputedStyle(parent),clip=parent.getBoundingClientRect();if((/(auto|scroll|hidden|clip)/.test(style.overflowY)&&(rect.top<clip.top||rect.bottom>clip.bottom))||(/(auto|scroll|hidden|clip)/.test(style.overflowX)&&(rect.left<clip.left||rect.right>clip.right))){clipped=true;break;}}
      const visible=!clipped&&getComputedStyle(element).visibility!=='hidden'&&rect.width>0&&rect.height>0&&rect.top>=0&&rect.left>=0&&rect.bottom<=innerHeight&&rect.right<=innerWidth&&(!dialog||dialog.contains(element));
      const label=element.getAttribute('aria-label')||element.labels?.[0]?.textContent||element.placeholder||element.id||'Selection';
      const options=kind==='selection'?[...element.options].map(o=>({value:o.value,title:o.textContent,disabled:o.disabled})):[];
      const size=new TextEncoder().encode(JSON.stringify(options)+element.value+label).length+600;
      const active=native&&visible&&root.dataset[kind+'Style']==='clear-glass'&&rows.length<80&&options.length<=2000&&budget+size<100000;
      const wasNative=element.classList.contains('native-clear-field');
      if(active&&!wasNative){element.dataset.fieldAria=element.getAttribute('aria-hidden')||'';element.dataset.fieldTab=element.getAttribute('tabindex')||'';element.setAttribute('aria-hidden','true');element.tabIndex=-1;}
      if(!active&&wasNative){for(const [name,value] of [['aria-hidden',element.dataset.fieldAria],['tabindex',element.dataset.fieldTab]]){if(value)element.setAttribute(name,value);else element.removeAttribute(name);}}
      element.classList.toggle('native-clear-field',Boolean(active));
      if(!active)continue;
      if(!element.dataset.nativeField)element.dataset.nativeField='field-'+(++nextID);
      const id=element.dataset.nativeField;fields.set(id,element);
      budget+=size;
      rows.push({id,kind,x:rect.x,y:rect.y,width:rect.width,height:rect.height,value:element.value,disabled:element.disabled,label:label.trim(),placeholder:element.placeholder||'',
        options});
    }
    const payload=JSON.stringify({action:'layout',fields:rows});
    if(payload!==lastLayout){lastLayout=payload;host?.fieldAppearance?.(JSON.parse(payload));}
  }
  function schedule(){if(!pending){pending=true;requestAnimationFrame(layout);}}
  window.applyNativeFieldValue=(id,value)=>{
    const element=fields.get(id);if(!element||element.disabled)return;
    element.value=value;element.dispatchEvent(new Event(element.tagName==='SELECT'?'change':'input',{bubbles:true}));schedule();
  };
  document.addEventListener('focusin',event=>{const id=event.target.dataset?.nativeField;if(id&&event.target.classList.contains('native-clear-field'))host?.fieldAppearance?.({action:'focus',id});});
  document.addEventListener('input',schedule);document.addEventListener('change',schedule);
  document.addEventListener('scroll',schedule,true);addEventListener('resize',schedule);
  new MutationObserver(schedule).observe(document.body,{childList:true,subtree:true,attributes:true,attributeFilter:['open','hidden','disabled']});
  new MutationObserver(schedule).observe(root,{attributes:true,attributeFilter:['data-theme','data-glass-reduce-transparency','data-glass-increase-contrast']});
  window.refreshFieldAppearance=schedule;schedule();
})();
