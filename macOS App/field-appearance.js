'use strict';
(() => {
  const root=document.documentElement, host=window.toolMac, windows=window.toolWindows;
  const choices=[['theme','Follow theme'],['slate','Slate'],['ocean','Ocean blue'],['forest','Forest green'],['violet','Violet'],['amber','Amber'],['rose','Rose'],['oled-black','OLED Black']];
  const tabTextColors=new Map([
    ['white','#fff'], ['slate','#a6b5c7'], ['ocean','var(--settings-edge-ocean)'],
    ['forest','var(--settings-edge-forest)'], ['violet','var(--settings-edge-violet)'],
    ['amber','var(--settings-edge-amber)'], ['rose','var(--settings-edge-rose)'], ['oled-black','#000']
  ]);
  const textChoices=[choices[0], ['white','White'], ...choices.slice(1)];
  if(!windows)choices.push(['clear-glass','Clear Liquid Glass']);
  const applyStyles=Object.create(null);
  const glassTransparency=Object.create(null);
  const group=document.getElementById('settings-source-controls');
  const controls=[
    ['search','Search fields',100], ['selection','Drop-down boxes',100],
    ['rating','Minimum rating box',100],
    ['table','Table background',42], ['panel','Panel color',74],
    ['border','Option border color',57], ['option','Option background color',76],
    ['unselectedTabText','Unselected tab text color',null,'--unselected-tab-text'],
    ['selectedTabText','Selected tab text color',null,'--selected-tab-text']
  ];
  const isTransparency=value=>Number.isInteger(value)&&value>=0&&value<=100;
  function applyTransparency(kind, value) {
    glassTransparency[kind]=value;
    root.style.setProperty('--'+kind+'-glass-transparency',String(value/100));
  }
  const themeTransparency=windows ? windows.preferences.themeTransparency : host?.glassTransparency?.theme;
  applyTransparency('theme',isTransparency(themeTransparency)?themeTransparency:50);
  for(const [kind,label,defaultTransparency,textVariable] of controls){
    const wrap=document.createElement('div');wrap.className='theme-picker';
    const caption=document.createElement('label');caption.htmlFor=kind+'-appearance';caption.textContent=label;
    const picker=document.createElement('select');picker.id=caption.htmlFor;
    const options=textVariable?textChoices:choices;
    const allowed=new Set(options.map(([value])=>value));
    for(const [value,title] of options){
      const option=document.createElement('option');option.value=value;option.textContent=title;
      if(textVariable)option.dataset.textColor=tabTextColors.get(value)||'';
      picker.append(option);
    }
    wrap.append(caption,picker);group.append(wrap);
    const apply=value=>{
      if(!allowed.has(value))return false;
      root.dataset[kind+'Style']=value;picker.value=value;
      if(textVariable)root.style.setProperty(textVariable,tabTextColors.get(value)||'');
      return true;
    };
    applyStyles[kind]=apply;
    const saved=windows?.preferences[kind+'Style'] ?? host?.[kind+'Style'];
    if(!apply(saved))apply('theme');
    if(!windows&&defaultTransparency!==null){
      const transparency=host?.glassTransparency?.[kind];
      applyTransparency(kind,isTransparency(transparency)?transparency:defaultTransparency);
    }
    picker.addEventListener('change',()=>window.setFieldAppearance(kind,picker.value));
  }
  window.setFieldAppearance=(kind,value)=>{
    if(!applyStyles[kind]?.(value))return;
    if(windows)windows.remember({[kind+'Style']:value});
    else host?.fieldAppearance?.({action:'style',kind,value});
    document.dispatchEvent(new Event('fieldappearancechange'));schedule();
  };
  window.fieldGlassTransparency=kind=>glassTransparency[kind];
  window.setFieldGlassTransparency=(kind,value,persist=false)=>{
    if(glassTransparency[kind]===undefined||!isTransparency(value))return false;
    if(glassTransparency[kind]!==value){
      applyTransparency(kind,value);
      document.dispatchEvent(new Event('fieldglasstransparencychange'));
      if(!windows&&kind==='theme')host?.previewGlassThemeTransparency?.(value);
      if(kind==='search'||kind==='selection'||kind==='rating')schedule();
    }
    if(persist===true){
      if(windows)windows.remember({themeTransparency:value});
      else host?.fieldAppearance?.({action:'transparency',kind,value});
    }
    return true;
  };
  const surfaces = [...document.querySelectorAll('.topbar, #mac-player, #mac-tracklist-panel, #mac-eq-panel, #mac-visualizer')];
  const animatedLayout = [...surfaces, ...document.querySelectorAll('main')];
  const intersects = (a,b) => a.left < b.right && a.right > b.left && a.top < b.bottom && a.bottom > b.top;

  // AppKit fields paint above WebKit. Only promote a field when fixed or sticky
  // content in the page would leave its entire surface uncovered.
  function blockers(dialog){
    const candidates = dialog ? [...dialog.querySelectorAll('.dialog-top')] : surfaces;
    return candidates.flatMap(element => {
      const {position,visibility} = getComputedStyle(element);
      const rect = element.getBoundingClientRect();
      return visibility==='visible' && (position==='fixed'||position==='sticky') && rect.width>0 && rect.height>0
        ? [{element,rect}] : [];
    });
  }
  function clippedByAncestor(element, rect) {
    for (let parent = element.parentElement; parent; parent = parent.parentElement) {
      // WebKit can expose a rectangle for content in a closed disclosure.
      if (parent.tagName === 'DETAILS' && !parent.open && !parent.querySelector(':scope > summary')?.contains(element)) return true;
      const style = getComputedStyle(parent);
      if (style.contentVisibility === 'hidden') return true;
      const clip = parent.getBoundingClientRect();
      if ((/(auto|scroll|hidden|clip)/.test(style.overflowY) && (rect.top < clip.top || rect.bottom > clip.bottom)) ||
          (/(auto|scroll|hidden|clip)/.test(style.overflowX) && (rect.left < clip.left || rect.right > clip.right))) return true;
    }
    return false;
  }
  let nextID=0, pending=false,lastLayout='',fields=new Map();
  function layout(){
    pending=false;
    const native=host?.nativeClearFields && (root.dataset.glassReduceTransparency??String(host.fieldReduceTransparency))!=='true' && (root.dataset.glassIncreaseContrast??String(host.fieldIncreaseContrast))!=='true';
    const dialogs=[...document.querySelectorAll('dialog[open]')];const dialog=dialogs[dialogs.length-1];
    const covers = native ? blockers(dialog) : [];
    const rows=[];let budget=0,focusAfterLayout=null;fields=new Map();
    for(const element of document.querySelectorAll('input[type="search"],select,#minimum-rating')){
      const kind=element.id==='minimum-rating'?'rating':element.tagName==='SELECT'?'selection':'search';
      const followsSearch=kind==='rating'&&root.dataset.ratingStyle==='theme'&&root.dataset.theme==='liquid-glass'&&root.dataset.liquidGlass==='true';
      const styleKind=followsSearch?'search':kind;
      const bounds=kind==='rating'?element.parentElement:element;
      const rect=bounds.getBoundingClientRect();
      const visible=rect.width>0&&rect.height>0&&rect.top>=0&&rect.left>=0&&rect.bottom<=innerHeight&&rect.right<=innerWidth
        &&(!dialog||dialog.contains(element))&&getComputedStyle(element).visibility==='visible'&&!clippedByAncestor(element,rect);
      const label=element.getAttribute('aria-label')||element.labels?.[0]?.textContent||element.placeholder||element.id||'Selection';
      const options=kind==='selection'?[...element.options].map(o=>({value:o.value,title:o.textContent,disabled:o.disabled})):[];
      const size=new TextEncoder().encode(JSON.stringify(options)+element.value+label).length+600;
      const covered=covers.some(cover=>!cover.element.contains(element)&&intersects(rect,cover.rect));
      const active=native&&visible&&!covered&&!element.closest('[inert]')&&root.dataset[styleKind+'Style']==='clear-glass'&&rows.length<80&&options.length<=2000&&budget+size<100000;
      const wasNative=element.classList.contains('native-clear-field');
      if(active&&!wasNative){
        element.dataset.fieldAria=element.getAttribute('aria-hidden')||'';
        element.dataset.fieldTab=element.getAttribute('tabindex')||'';
        element.setAttribute('aria-hidden','true');
        // Keep the rating input in the page's tab order to reach the native editor.
        if(kind!=='rating')element.tabIndex=-1;
      }
      if(!active&&wasNative){for(const [name,value] of [['aria-hidden',element.dataset.fieldAria],['tabindex',element.dataset.fieldTab]]){if(value)element.setAttribute(name,value);else element.removeAttribute(name);}}
      element.classList.toggle('native-clear-field',Boolean(active));
      if(!active)continue;
      if(!element.dataset.nativeField)element.dataset.nativeField='field-'+(++nextID);
      const id=element.dataset.nativeField;fields.set(id,element);
      if(!wasNative&&!element.disabled&&document.activeElement===element)focusAfterLayout=id;
      budget+=size;
      rows.push({id,kind,x:rect.x,y:rect.y,width:rect.width,height:rect.height,value:element.value,disabled:element.disabled,label:label.trim(),placeholder:element.placeholder||'',
        transparency:glassTransparency[styleKind],options});
    }
    const payload=JSON.stringify({action:'layout',fields:rows});
    if(payload!==lastLayout){lastLayout=payload;host?.fieldAppearance?.(JSON.parse(payload));}
    if(focusAfterLayout)host.fieldAppearance?.({action:'focus',id:focusAfterLayout});
    // Side tracklists move via transforms, which do not trigger ResizeObserver.
    if(native&&animatedLayout.some(element=>element.getAnimations().some(animation=>animation.pending||animation.playState==='running')))schedule();
  }
  function schedule(){if(!pending){pending=true;requestAnimationFrame(layout);}}
  window.applyNativeFieldValue=(id,value)=>{
    const element=fields.get(id);if(!element||element.disabled)return;
    element.value=value;element.dispatchEvent(new Event(element.tagName==='SELECT'?'change':'input',{bubbles:true}));schedule();
  };
  window.focusAfterNativeRating=(id,backwards)=>{
    if(fields.get(id)?.id!=='minimum-rating'||document.querySelector('dialog[open]'))return;
    const destination=document.querySelector(backwards?'#reset-filters':'.rating-chips button:not(:disabled)');
    destination?.focus();
  };
  document.addEventListener('focusin',event=>{const id=event.target.dataset?.nativeField;if(id&&event.target.classList.contains('native-clear-field'))host?.fieldAppearance?.({action:'focus',id});});
  document.addEventListener('click',event=>{if(event.target.closest?.('#reset-filters, .rating-chips [data-min]'))schedule();});
  document.addEventListener('input',schedule);document.addEventListener('change',schedule);
  document.addEventListener('scroll',schedule,true);addEventListener('resize',schedule);
  new MutationObserver(schedule).observe(document.body,{childList:true,subtree:true,attributes:true,attributeFilter:['open','hidden','disabled','inert','data-tracklist-side']});
  new MutationObserver(schedule).observe(root,{attributes:true,attributeFilter:['data-theme','data-liquid-glass','data-glass-reduce-transparency','data-glass-increase-contrast']});
  if(host?.nativeClearFields){
    const geometryObserver = new ResizeObserver(schedule);
    for(const element of animatedLayout)geometryObserver.observe(element);
    document.addEventListener('transitionrun',event=>{if(animatedLayout.includes(event.target))schedule();});
  }
  window.refreshFieldAppearance=immediate=>{
    if(immediate===true){
      // An occluded WebKit window does not run animation frames during a smoke test.
      lastLayout='';
      layout();
    }else schedule();
  };
  schedule();
})();
