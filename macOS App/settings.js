'use strict';
(() => {
  const panel = document.getElementById('settings-panel');
  const controls = document.getElementById('settings-source-controls');
  const content = panel.querySelector('.settings-content');
  const hero = document.querySelector('#archive-panel > .hero');
  const bridge = window.toolMac;
  const icons = document.getElementById('app-icon-choice');
  const useGlass = document.getElementById('liquid-glass-choice');
  const wallpaperFiles = new Map(window.IToolWallpapers.map(({id, file}) => [id, file]));
  const updateGroups = [];

  function element(tag, className, text) {
    const node = document.createElement(tag);
    if(className)node.className = className;
    if(text)node.textContent = text;
    return node;
  }

  function preview(type, option) {
    const value = option.value;
    const frame = element('span', 'settings-preview');
    frame.setAttribute('aria-hidden', 'true');
    if(type === 'tab-text'){
      frame.textContent = 'Aa';
      frame.style.setProperty('--tab-text-sample', option.dataset.textColor);
    }
    if(type === 'logo'){
      const symbolID = value === 'classic' ? 'tool-logo' : 'tool-logo-' + value;
      const symbol = document.getElementById(symbolID);
      const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
      const use = document.createElementNS(svg.namespaceURI, 'use');
      svg.setAttribute('viewBox', symbol.getAttribute('viewBox'));
      use.setAttribute('href', '#' + symbolID);
      svg.append(use);
      frame.append(svg);
    }
    if(type === 'icon' || type === 'photo'){
      let source;
      if(type === 'icon')source = bridge.appIconPreviews?.[value];
      else if(wallpaperFiles.has(value))source = 'Wallpapers/' + wallpaperFiles.get(value);
      else source = document.getElementById('art-' + value)?.content.firstElementChild.getAttribute('src');
      if(source){
        const image = element('img');
        image.alt = '';
        image.loading = 'lazy';
        image.decoding = 'async';
        image.src = source;
        frame.append(image);
      }else if(value === 'shuffle'){
        frame.textContent = '⤨';
      }
    }
    return frame;
  }

  function addGlassTransparency(group, source, kind, title) {
    if(window.fieldGlassTransparency(kind)===undefined)return;
    const theme=kind==='theme';
    const labelText=theme?'Theme transparency':'Transparency';
    const row=element('div','settings-glass-transparency');
    const range=element('input');
    range.id=kind+'-glass-transparency';
    range.type='range';
    range.min='0';
    range.max='100';
    range.step='1';
    range.setAttribute('aria-label',theme?labelText:title+' transparency');
    const label=element('label','',labelText);
    label.htmlFor=range.id;
    const output=element('output');
    output.setAttribute('for',range.id);
    output.setAttribute('aria-hidden','true');
    row.append(label,range,output);
    group.append(row);
    const syncValue=()=>{
      const value=String(window.fieldGlassTransparency(kind));
      const percentage=value+'%';
      if(range.value!==value)range.value=value;
      if(output.textContent!==percentage){
        range.setAttribute('aria-valuetext',percentage);
        output.textContent=percentage;
      }
    };
    range.addEventListener('input',()=>window.setFieldGlassTransparency(kind,range.valueAsNumber));
    range.addEventListener('change',()=>window.setFieldGlassTransparency(kind,range.valueAsNumber,true));
    document.addEventListener('fieldglasstransparencychange',syncValue);
    const sync=()=>{
      row.hidden=theme ? !(useGlass.checked&&source.value==='liquid-glass') : source.value!=='clear-glass';
      range.disabled=source.disabled;
      syncValue();
    };
    if(theme){
      source.addEventListener('change',sync);
      useGlass.addEventListener('change',sync);
    }
    updateGroups.push(sync);
  }

  function addChoices(section, id, title, type) {
    const source = document.getElementById(id);
    if(!source)return;
    const group = element('fieldset', 'settings-group');
    group.dataset.setting = id;
    const choices = element('div', 'settings-choices settings-choices--' + type);
    group.append(element('legend', '', title), choices);
    section.append(group);
    let options = [], radios = [];
    const sync = () => {
      const next = [...source.options];
      if(next.length !== options.length || next.some((option, index) => options[index] !== option)){
        options = next;
        radios = options.map(option => {
          const label = element('label', 'settings-choice');
          label.dataset.value = option.value;
          const radio = element('input');
          radio.type = 'radio'; radio.name = 'setting-' + id; radio.value = option.value;
          const card = element('span', 'settings-choice-card');
          if(type !== 'option')card.append(preview(type, option));
          card.append(element('span', 'settings-choice-label', option.textContent));
          label.append(radio, card);
          radio.addEventListener('change', () => {
            source.value = radio.value;
            source.dispatchEvent(new Event('change', {bubbles:true}));
          });
          return radio;
        });
        choices.replaceChildren(...radios.map(radio => radio.parentElement));
      }
      for(const [index, radio] of radios.entries()){
        radio.checked = source.value === radio.value;
        radio.disabled = source.disabled || options[index].disabled;
      }
    };
    source.addEventListener('change', sync);
    updateGroups.push(sync);
    if(type==='theme'&&bridge.liquidGlassAvailable)addGlassTransparency(group,source,'theme',title);
    else if(id.endsWith('-appearance')&&[...source.options].some(option=>option.value==='clear-glass')){
      addGlassTransparency(group,source,id.slice(0,-'-appearance'.length),title);
    }
  }

  function addSection(title, groups) {
    const section = element('section', 'settings-section');
    section.append(element('h2', '', title));
    for(const group of groups)addChoices(section, ...group);
    content.append(section);
    return section;
  }

  const appearance = addSection('Appearance', [
    ['theme-choice', 'Theme', 'theme'],
    ['app-icon-choice', 'App icon', 'icon']
  ]);
  if(!document.getElementById('liquid-glass-control').hidden){
    const toggle = element('label', 'settings-toggle');
    const input = element('input');
    input.type = 'checkbox';
    input.setAttribute('role', 'switch');
    input.addEventListener('change', () => {
      useGlass.checked = input.checked;
      useGlass.dispatchEvent(new Event('change', {bubbles:true}));
    });
    toggle.append(input, element('span', '', 'Enable Liquid Glass theme'));
    appearance.insertBefore(toggle, appearance.querySelector('fieldset'));
    updateGroups.push(() => {input.checked = useGlass.checked;});
  }
  const heroToggle = element('label', 'settings-toggle');
  const showHero = element('input');
  showHero.id = 'show-hero';
  showHero.type = 'checkbox';
  showHero.setAttribute('role', 'switch');
  hero.hidden = bridge.showHero === false;
  showHero.checked = !hero.hidden;
  showHero.addEventListener('change', () => {
    hero.hidden = !showHero.checked;
    bridge.showHero = showHero.checked;
    bridge.setShowHero(showHero.checked);
  });
  heroToggle.append(showHero, element('span', '', 'Show hero'));
  appearance.insertBefore(heroToggle, appearance.querySelector('fieldset'));
  const account = addSection('Tool Drive Project', []);
  const accountButton = element('button', '', 'Open Tool Drive account');
  accountButton.id = 'tdp-account';
  accountButton.type = 'button';
  accountButton.addEventListener('click', () => bridge.toolDriveAccount({action: 'open'}));
  account.append(accountButton);

  addSection('Logos', [
    ['logo-choice', 'Header logo', 'logo'],
    ['hero-logo-choice', 'Hero logo', 'logo']
  ]);
  addSection('Artwork', [
    ['picture-choice', 'Front Row picture', 'photo'],
    ['glass-wallpaper-picker', 'Liquid Glass wallpaper', 'photo']
  ]);
  addSection('Colors', [
    ['search-appearance', 'Search fields', 'color'],
    ['selection-appearance', 'Drop-down boxes', 'color'],
    ['rating-appearance', 'Minimum rating box', 'color'],
    ['table-appearance', 'Table background', 'color'],
    ['panel-appearance', 'Panel color', 'color'],
    ['border-appearance', 'Option border color', 'border'],
    ['option-appearance', 'Option background color', 'color'],
    ['unselectedTabText-appearance', 'Unselected tab text color', 'tab-text'],
    ['selectedTabText-appearance', 'Selected tab text color', 'tab-text']
  ]);
  if(document.getElementById('windows-layout'))addSection('Display', [
    ['windows-layout', 'Show list', 'option'],
    ['windows-zoom', 'Zoom', 'option']
  ]);

  const refresh = () => {for(const update of updateGroups)update();};
  window.syncIToolAppIcon = id => {
    if([...icons.options].some(option => option.value === id))icons.value = id;
    refresh();
  };
  window.syncIToolAppIcon(bridge.appIcon);
  icons.addEventListener('change', () => bridge.setAppIcon(icons.value));
  document.getElementById('show-appearance').addEventListener('click', window.openIToolSettings);
  for(const event of ['catalogtabchange', 'fieldappearancechange', 'settingschange']){
    document.addEventListener(event, refresh);
  }
  new MutationObserver(refresh).observe(controls, {subtree:true, childList:true});
})();
