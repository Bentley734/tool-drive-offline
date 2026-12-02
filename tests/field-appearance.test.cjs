const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
const source=fs.readFileSync(path.join(__dirname,'../macOS App/field-appearance.js'),'utf8');
function run(windows=false,saved={},surfaces=[]){
  const map={},messages=[],frames=[],resizes=[],events=[],themePreviews=[];
  function element(tag){return {tagName:tag.toUpperCase(),dataset:{},options:[],events:{},value:'',textContent:'',classList:{contains(){return false},toggle(){}},setAttribute(){},append(...nodes){for(const node of nodes){if(node.tagName==='OPTION')this.options.push(node);if(node.id)map[node.id]=node;}},addEventListener(n,f){this.events[n]=f;}};}
  const properties=new Map();
  const root={dataset:{},style:{setProperty:(key,value)=>properties.set(key,String(value)),getPropertyValue:key=>properties.get(key)??''}};
  const group=element('div');
  const document={documentElement:root,body:element('body'),createElement:element,getElementById:()=>group,querySelectorAll:selector=>selector.startsWith('.topbar')?surfaces:[],addEventListener(){},dispatchEvent(event){events.push(event.type);}};
  const host={...saved,fieldAppearance:x=>messages.push(x),previewGlassThemeTransparency:percent=>themePreviews.push(percent)};
  const window={toolMac:host};if(windows)window.toolWindows={preferences:saved,remember:x=>messages.push(x)};
  const context={window,document,MutationObserver:class{observe(){}},ResizeObserver:class{constructor(fn){resizes.push(fn);}observe(){}},requestAnimationFrame:f=>frames.push(f),addEventListener(){},Event:class{constructor(type){this.type=type;}},TextEncoder,innerHeight:900,innerWidth:1200,getComputedStyle:el=>({position:el.position||'static',visibility:'visible',overflowX:'visible',overflowY:'visible'})};
  vm.runInNewContext(source,context);
  return {root,map,messages,window,frames,document,context,resizes,events,themePreviews};
}
const mac=run(false,{searchStyle:'violet',selectionStyle:'ocean',tableStyle:'forest',panelStyle:'amber',borderStyle:'slate',optionStyle:'forest'});
assert.equal(mac.root.dataset.searchStyle,'violet');assert.equal(mac.root.dataset.selectionStyle,'ocean');
assert.ok(mac.map['search-appearance'].options.some(o=>o.value==='clear-glass'));
mac.window.setFieldAppearance('search','rose');assert.equal(mac.root.dataset.selectionStyle,'ocean');assert.equal(mac.messages.at(-1).value,'rose');
assert.equal(mac.root.dataset.tableStyle,'forest');
mac.window.setFieldAppearance('table','clear-glass');
assert.deepEqual({...mac.messages.at(-1)},{action:'style',kind:'table',value:'clear-glass'});
assert.equal(mac.root.dataset.searchStyle,'rose');
assert.equal(mac.root.dataset.selectionStyle,'ocean');
assert.equal(mac.root.dataset.tableStyle,'clear-glass');
assert.equal(mac.root.dataset.panelStyle,'amber');
const macColors=['theme','slate','ocean','forest','violet','amber','rose','oled-black','clear-glass'];
assert.deepEqual(mac.map['panel-appearance'].options.map(o=>o.value),macColors);
assert.deepEqual(mac.map['border-appearance'].options.map(o=>o.value),macColors);
assert.deepEqual(mac.map['option-appearance'].options.map(o=>o.value),macColors);
for (const platform of [false,true]) {
 const kinds=['search','selection','rating','table','panel','border','option'];
 const saved=Object.fromEntries(kinds.map(kind=>[kind+'Style','oled-black']));
 const oled=run(platform,saved);
 for (const kind of kinds) {
  assert.equal(oled.map[kind+'-appearance'].value,'oled-black');
  assert.equal(oled.map[kind+'-appearance'].options.find(option=>option.value==='oled-black').textContent,'OLED Black');
  oled.window.setFieldAppearance(kind,'theme');
  oled.window.setFieldAppearance(kind,'oled-black');
  assert.equal(oled.root.dataset[kind+'Style'],'oled-black');
 }
}

mac.window.setFieldAppearance('panel','violet');
assert.deepEqual({...mac.messages.at(-1)},{action:'style',kind:'panel',value:'violet'});
assert.equal(mac.root.dataset.searchStyle,'rose');
assert.equal(mac.root.dataset.selectionStyle,'ocean');
assert.equal(mac.root.dataset.tableStyle,'clear-glass');
mac.window.setFieldAppearance('panel','clear-glass');
assert.deepEqual({...mac.messages.at(-1)},{action:'style',kind:'panel',value:'clear-glass'});
assert.equal(mac.root.dataset.panelStyle,'clear-glass');
assert.equal(mac.root.dataset.borderStyle,'slate');
mac.window.setFieldAppearance('border','clear-glass');
assert.deepEqual({...mac.messages.at(-1)},{action:'style',kind:'border',value:'clear-glass'});
assert.equal(mac.root.dataset.borderStyle,'clear-glass');
assert.equal(mac.root.dataset.panelStyle,'clear-glass');
assert.equal(mac.root.dataset.tableStyle,'clear-glass');
mac.window.setFieldAppearance('panel','theme');
assert.equal(mac.root.dataset.panelStyle,'theme');
assert.equal(mac.root.dataset.borderStyle,'clear-glass');
const {optionStyle: macOptionStyle,...macOtherStyles}=mac.root.dataset;
const macOptionPicker=mac.map['option-appearance'];
assert.equal(macOptionStyle,'forest');
assert.equal(macOptionPicker.value,'forest');
macOptionPicker.value='clear-glass';macOptionPicker.events.change();
assert.deepEqual({...mac.messages.at(-1)},{action:'style',kind:'option',value:'clear-glass'});
assert.deepEqual(mac.root.dataset,{...macOtherStyles,optionStyle:'clear-glass'});
const macRestored=run(false,{panelStyle:'clear-glass',borderStyle:'clear-glass',optionStyle:'clear-glass'});
assert.equal(macRestored.map['panel-appearance'].value,'clear-glass');
assert.equal(macRestored.map['border-appearance'].value,'clear-glass');
assert.equal(macRestored.map['option-appearance'].value,'clear-glass');
assert.equal(macRestored.root.dataset.optionStyle,'clear-glass');
const macMessageCount=mac.messages.length;
mac.window.setFieldAppearance('option','invalid');
assert.equal(mac.root.dataset.optionStyle,'clear-glass');
assert.equal(mac.messages.length,macMessageCount);
assert.equal(run().root.dataset.optionStyle,'theme');
assert.equal(run(false,{optionStyle:'invalid'}).root.dataset.optionStyle,'theme');
const macRating = run(false,{ratingStyle:'violet',panelStyle:'rose',selectionStyle:'ocean'});
assert.deepEqual(macRating.map['rating-appearance'].options.map(o=>o.value),macColors);
assert.equal(macRating.map['rating-appearance'].value,'violet');
const {ratingStyle:macRatingStyle,...macBeforeRating}=macRating.root.dataset;
assert.equal(macRatingStyle,'violet');
macRating.window.setFieldAppearance('rating','clear-glass');
assert.deepEqual({...macRating.messages.at(-1)},{action:'style',kind:'rating',value:'clear-glass'});
assert.deepEqual(macRating.root.dataset,{...macBeforeRating,ratingStyle:'clear-glass'});
assert.equal(run(false,{ratingStyle:'invalid'}).root.dataset.ratingStyle,'theme');
mac.window.setFieldAppearance('selection','invalid');assert.equal(mac.root.dataset.selectionStyle,'ocean');
assert.equal(run(false,{searchStyle:'invalid'}).root.dataset.searchStyle,'theme');
assert.equal(run(false,{tableStyle:'invalid'}).root.dataset.tableStyle,'theme');
const win=run(true,{searchStyle:'forest',panelStyle:'slate',borderStyle:'violet',optionStyle:'amber'});
assert.ok(!win.map['search-appearance'].options.some(o=>o.value==='clear-glass'));
win.window.setFieldAppearance('selection','amber');assert.equal(win.messages.at(-1).selectionStyle,'amber');
win.window.setFieldAppearance('search','clear-glass');assert.equal(win.root.dataset.searchStyle,'forest');
assert.ok(!win.map['table-appearance'].options.some(o=>o.value==='clear-glass'));
win.window.setFieldAppearance('table','ocean');assert.equal(win.messages.at(-1).tableStyle,'ocean');
win.window.setFieldAppearance('table','clear-glass');assert.equal(win.root.dataset.tableStyle,'ocean');
assert.equal(win.root.dataset.panelStyle,'slate');
win.window.setFieldAppearance('panel','rose');
assert.equal(win.messages.at(-1).panelStyle,'rose');
assert.equal(win.root.dataset.panelStyle,'rose');
assert.equal(win.root.dataset.tableStyle,'ocean');
assert.equal(win.root.dataset.searchStyle,'forest');
assert.equal(win.root.dataset.selectionStyle,'amber');
for(const kind of ['panel','border','option','rating']){
  assert.deepEqual(win.map[kind+'-appearance'].options.map(o=>o.value),macColors.slice(0,-1));
  const previous=win.root.dataset[kind+'Style'];
  win.window.setFieldAppearance(kind,'clear-glass');assert.equal(win.root.dataset[kind+'Style'],previous);
}
win.window.setFieldAppearance('border','ocean');
assert.equal(win.messages.at(-1).borderStyle,'ocean');
assert.equal(win.root.dataset.borderStyle,'ocean');
assert.equal(win.root.dataset.panelStyle,'rose');
const {optionStyle: winOptionStyle,...winOtherStyles}=win.root.dataset;
const winOptionPicker=win.map['option-appearance'];
assert.equal(winOptionStyle,'amber');
assert.equal(winOptionPicker.value,'amber');
win.window.setFieldAppearance('option','violet');
assert.deepEqual({...win.messages.at(-1)},{optionStyle:'violet'});
assert.deepEqual(win.root.dataset,{...winOtherStyles,optionStyle:'violet'});
assert.equal(winOptionPicker.value,'violet');
assert.equal(run(true,{optionStyle:'clear-glass'}).map['option-appearance'].value,'theme');
const {ratingStyle:winRatingStyle,...winBeforeRating}=win.root.dataset;
assert.equal(winRatingStyle,'theme');
win.window.setFieldAppearance('rating','forest');
assert.deepEqual({...win.messages.at(-1)},{ratingStyle:'forest'});
assert.deepEqual(win.root.dataset,{...winBeforeRating,ratingStyle:'forest'});
assert.equal(run(true,{ratingStyle:'forest'}).map['rating-appearance'].value,'forest');
assert.equal(run(true,{ratingStyle:'clear-glass'}).map['rating-appearance'].value,'theme');

for (const windows of [false, true]) {
  const tabChoices=['theme','white','slate','ocean','forest','violet','amber','rose','oled-black'];
  const defaults=run(windows);
  assert.equal(defaults.root.dataset.selectedTabTextStyle,'theme');
  assert.equal(defaults.root.dataset.unselectedTabTextStyle,'theme');
  const tabs=run(windows,{selectedTabTextStyle:'violet',unselectedTabTextStyle:'white',panelStyle:'slate'});
  const selected=tabs.map['selectedTabText-appearance'];
  const unselected=tabs.map['unselectedTabText-appearance'];
  assert.deepEqual(selected.options.map(option=>option.value),tabChoices);
  assert.deepEqual(unselected.options.map(option=>option.value),tabChoices);
  assert.equal(selected.value,'violet');
  assert.equal(unselected.value,'white');
  assert.equal(tabs.root.style.getPropertyValue('--selected-tab-text'),'var(--settings-edge-violet)');
  assert.equal(tabs.root.style.getPropertyValue('--unselected-tab-text'),'#fff');
  selected.value='amber'; selected.events.change();
  assert.deepEqual({...tabs.messages.at(-1)},windows?{selectedTabTextStyle:'amber'}:{action:'style',kind:'selectedTabText',value:'amber'});
  assert.equal(tabs.root.dataset.unselectedTabTextStyle,'white');
  assert.equal(tabs.root.dataset.panelStyle,'slate');
  tabs.window.setFieldAppearance('unselectedTabText','oled-black');
  assert.deepEqual({...tabs.messages.at(-1)},windows?{unselectedTabTextStyle:'oled-black'}:{action:'style',kind:'unselectedTabText',value:'oled-black'});
  assert.equal(tabs.root.style.getPropertyValue('--unselected-tab-text'),'#000');
  const messages=tabs.messages.length;
  tabs.window.setFieldAppearance('unselectedTabText','clear-glass');
  tabs.window.setFieldAppearance('panel','white');
  assert.equal(tabs.messages.length,messages,'Text and background choices validate separately');
  assert.equal(tabs.window.fieldGlassTransparency('unselectedTabText'),undefined);
  assert.equal(run(windows,{unselectedTabTextStyle:'clear-glass',selectedTabTextStyle:'invalid'}).root.dataset.unselectedTabTextStyle,'theme');
  tabs.window.setFieldAppearance('selectedTabText','theme');
  assert.equal(tabs.root.style.getPropertyValue('--selected-tab-text'),'');
  assert.equal(tabs.root.dataset.unselectedTabTextStyle,'oled-black');
}
console.log('PASS independent selected and unselected tab text palettes and persistence');

const glassDefaults={search:100,selection:100,table:42,panel:74,border:57,option:76,rating:100};
const glass=run();
const malformedGlass=run(false,{glassTransparency:{search:-1,selection:101,table:null,panel:2.5,border:'33',option:NaN,rating:101}});
for(const [kind,expected] of Object.entries(glassDefaults)){
  assert.equal(glass.window.fieldGlassTransparency(kind),expected,kind+' default transparency');
  assert.equal(malformedGlass.window.fieldGlassTransparency(kind),expected,kind+' invalid saved value falls back');
}
const savedGlass={search:0,selection:100,table:19,panel:33,border:58,option:71,rating:29};
const restoredGlass=run(false,{glassTransparency:savedGlass});
for(const [kind,expected] of Object.entries(savedGlass)){
  assert.equal(restoredGlass.window.fieldGlassTransparency(kind),expected,kind+' saved transparency');
  assert.equal(restoredGlass.root.style.getPropertyValue('--'+kind+'-glass-transparency'),String(expected/100));
}
const glassStyles={...glass.root.dataset};
const editedGlass={...glassDefaults};
for(const [index,kind] of Object.keys(editedGlass).entries()){
  const percent=[0,20,40,60,80,100,33][index];
  const previousCount=glass.messages.length;
  glass.window.setFieldGlassTransparency(kind,percent);
  assert.equal(glass.messages.length,previousCount,'A live preview does not save');
  assert.equal(glass.root.style.getPropertyValue('--'+kind+'-glass-transparency'),String(percent/100));
  assert.equal(glass.events.at(-1),'fieldglasstransparencychange');
  glass.window.setFieldGlassTransparency(kind,percent,true);
  assert.deepEqual({...glass.messages.at(-1)},{action:'transparency',kind,value:percent});
  editedGlass[kind]=percent;
  for(const [other,value] of Object.entries(editedGlass))assert.equal(glass.window.fieldGlassTransparency(other),value);
}
assert.deepEqual(glass.root.dataset,glassStyles,'Editing transparency preserves every color choice');
const glassMessageCount=glass.messages.length;
for(const invalid of [-1,101,4.5,'20',null,NaN])assert.equal(glass.window.setFieldGlassTransparency('option',invalid,true),false);
assert.equal(glass.window.setFieldGlassTransparency('unknown',50,true),false);
assert.equal(glass.window.fieldGlassTransparency('option'),100);
assert.equal(glass.messages.length,glassMessageCount);
const windowsGlass=run(true,{glassTransparency:savedGlass});
assert.equal(windowsGlass.window.setFieldGlassTransparency('option',12,true),false);
assert.equal(windowsGlass.root.style.getPropertyValue('--option-glass-transparency'),'');
assert.equal(windowsGlass.window.setFieldGlassTransparency('rating',12,true),false);
assert.equal(windowsGlass.root.style.getPropertyValue('--rating-glass-transparency'),'');
assert.equal(windowsGlass.messages.length,0);

for(const windows of [false,true]){
  assert.equal(run(windows).window.fieldGlassTransparency('theme'),50);
  const malformedTheme=run(windows,{themeTransparency:'40',glassTransparency:{theme:'40'}});
  assert.equal(malformedTheme.window.fieldGlassTransparency('theme'),50);
  const themed=run(windows,{
    optionStyle:'slate',borderStyle:'forest',panelStyle:'ocean',
    themeTransparency:windows?0:91,glassTransparency:{...savedGlass,theme:windows?91:0}
  });
  const colorChoices={...themed.root.dataset};
  assert.equal(themed.window.fieldGlassTransparency('theme'),0);
  assert.equal(themed.root.style.getPropertyValue('--theme-glass-transparency'),'0');
  assert.equal(themed.messages.length,0,'Loading the preference does not write it back');
  assert.deepEqual(themed.themePreviews,[],'Loading the preference does not request a live preview');
  assert.equal(themed.window.setFieldGlassTransparency('theme',100),true);
  assert.equal(themed.window.fieldGlassTransparency('theme'),100);
  assert.equal(themed.root.style.getPropertyValue('--theme-glass-transparency'),'1');
  assert.equal(themed.events.at(-1),'fieldglasstransparencychange');
  assert.deepEqual(themed.themePreviews,windows?[]:[100]);
  assert.equal(themed.messages.length,0,'A theme preview does not save');
  assert.equal(themed.window.setFieldGlassTransparency('theme',100,true),true);
  assert.deepEqual({...themed.messages.at(-1)},windows?{themeTransparency:100}:{action:'transparency',kind:'theme',value:100});
  for(const invalid of [-1,101,4.5,'20',null,NaN])assert.equal(themed.window.setFieldGlassTransparency('theme',invalid,true),false);
  assert.equal(themed.messages.length,1);
  assert.equal(themed.window.fieldGlassTransparency('theme'),100);
  for(const [kind,amount] of Object.entries(savedGlass)){
    assert.equal(themed.window.fieldGlassTransparency(kind),windows?undefined:amount);
  }
  assert.deepEqual(themed.root.dataset,colorChoices,'Editing theme transparency preserves each color choice');
}
const rect=(x,y,width,height)=>({x,y,left:x,top:y,right:x+width,bottom:y+height,width,height});
const surface=(position,frame)=>({
 position,frame,children:[],animations:[],contains(el){return this.children.includes(el);},
 getBoundingClientRect(){return this.frame;},getAnimations(){return this.animations;}
});
const player=surface('fixed',rect(0,820,1200,80));
const tracklist=surface('fixed',rect(-200,0,200,400));
const header=surface('sticky',rect(0,-80,1200,80));
const native=run(false,{nativeClearFields:true,selectionStyle:'clear-glass',glassTransparency:{search:0,selection:65}},[player,tracklist,header]);
const classes=new Set(),attrs={};
const search={tagName:'INPUT',value:'Sober',placeholder:'Search',dataset:{},disabled:false,options:[],
 getBoundingClientRect:()=>rect(10,20,300,44),closest:()=>null,
 getAttribute:name=>attrs[name]||null,setAttribute:(name,value)=>attrs[name]=value,removeAttribute:name=>delete attrs[name],
 classList:{contains:name=>classes.has(name),toggle:(name,active)=>active?classes.add(name):classes.delete(name)},dispatchEvent(){this.changed=true;}};
const selectClasses=new Set(),selectAttrs={};
const selection={...search,tagName:'SELECT',value:'oldest',dataset:{},options:[{value:'oldest',textContent:'Oldest first'}],
 getAttribute:name=>selectAttrs[name]||null,setAttribute:(name,value)=>selectAttrs[name]=value,removeAttribute:name=>delete selectAttrs[name],
 getBoundingClientRect:()=>rect(10,72,130,35),classList:{contains:name=>selectClasses.has(name),toggle:(name,active)=>active?selectClasses.add(name):selectClasses.delete(name)}};
let modal;
native.document.querySelectorAll=selector=>selector.startsWith('input')?[search,selection]:selector==='dialog[open]'&&modal?[modal]:[];
native.window.setFieldAppearance('search','clear-glass');
assert.equal(native.messages.at(-1).action,'style','The normal layout waits for an animation frame');
native.window.refreshFieldAppearance(true);
assert.ok(classes.has('native-clear-field'));assert.equal(attrs['aria-hidden'],'true');
assert.equal(native.messages.at(-1).fields[0].value,'Sober');
assert.equal(native.messages.at(-1).fields.find(field=>field.kind==='search').transparency,0);
assert.equal(native.messages.at(-1).fields.find(field=>field.kind==='selection').transparency,65);
const lastLayout=native.messages.at(-1);
native.window.refreshFieldAppearance(true);
assert.notEqual(native.messages.at(-1),lastLayout,'An explicit refresh resends the layout without an animation frame');
assert.deepEqual(native.messages.at(-1),lastLayout);
const layoutCount=native.messages.length;
native.frames.shift()();
assert.equal(native.messages.length,layoutCount,'The pending animation frame does not resend the same layout');
native.window.applyNativeFieldValue(search.dataset.nativeField,'Lateralus');assert.equal(search.value,'Lateralus');assert.ok(search.changed);
player.frame=rect(0,55,1200,845);native.resizes[0]();native.frames.shift()();
assert.ok(!classes.has('native-clear-field')&&!selectClasses.has('native-clear-field'),'Partially covered archive fields use WebKit underneath Now Playing');
assert.equal(native.messages.at(-1).fields.length,0);
player.children=[selection];native.window.refreshFieldAppearance();native.frames.shift()();
assert.ok(selectClasses.has('native-clear-field'),'A selection inside the player keeps native glass');
assert.equal(native.messages.at(-1).fields[0].kind,'selection');
modal={contains:element=>element===search,querySelectorAll:()=>[]};
native.window.refreshFieldAppearance();native.frames.shift()();
assert.ok(classes.has('native-clear-field')&&!selectClasses.has('native-clear-field'),'Open dialogs keep their own fields above playback surfaces');
modal=null;player.children=[];player.frame=rect(0,820,1200,80);
header.frame=rect(0,0,1200,61);
native.window.refreshFieldAppearance();native.frames.shift()();
assert.ok(!classes.has('native-clear-field')&&selectClasses.has('native-clear-field'),'Fields beneath the sticky header use WebKit');
header.frame=rect(0,-80,1200,80);
tracklist.animations=[{playState:'running'}];native.window.refreshFieldAppearance();native.frames.shift()();
assert.ok(classes.has('native-clear-field'));
tracklist.frame=rect(0,0,200,400);native.frames.shift()();
assert.ok(!classes.has('native-clear-field')&&!selectClasses.has('native-clear-field'),'Animating side drawers continuously prevent overlapping native fields');
tracklist.animations=[];tracklist.frame=rect(-200,0,200,400);native.frames.shift()();
assert.ok(classes.has('native-clear-field')&&selectClasses.has('native-clear-field'),'Native fields return after the overlap ends');
const disclosure=surface('static',rect(0,60,300,200));
disclosure.tagName='DETAILS';
disclosure.open=false;
disclosure.querySelector=()=>({contains:element=>element===search});
search.parentElement=disclosure;
selection.parentElement=disclosure;
native.window.refreshFieldAppearance(true);
assert.ok(classes.has('native-clear-field')&&!selectClasses.has('native-clear-field'),'Closed details only promote fields in their summary even if the content has layout rectangles');
disclosure.open=true;
native.window.refreshFieldAppearance(true);
assert.ok(selectClasses.has('native-clear-field'),'Expanded disclosure promotes its visible controls');
disclosure.open=false;
native.window.refreshFieldAppearance(true);
assert.equal(selectAttrs['aria-hidden'],undefined,'Collapsing a disclosure clears the native control immediately');
native.root.dataset.glassReduceTransparency='true';native.window.refreshFieldAppearance();native.frames.shift()();
assert.ok(!classes.has('native-clear-field'));assert.equal(attrs['aria-hidden'],undefined);

const ratingNative=run(false,{nativeClearFields:true,searchStyle:'clear-glass',glassTransparency:{search:65,rating:92}},[player]);
const ratingOutline=surface('static',rect(15,100,190,46));
const ratingClasses=new Set(), ratingAttrs={};
const rating={...search,id:'minimum-rating',value:'8.5',dataset:{},parentElement:ratingOutline,tabIndex:0,
 getAttribute:name=>ratingAttrs[name]||null,setAttribute:(name,value)=>ratingAttrs[name]=value,removeAttribute:name=>delete ratingAttrs[name],
 getBoundingClientRect:()=>rect(20,105,150,36),classList:{contains:name=>ratingClasses.has(name),toggle:(name,active)=>active?ratingClasses.add(name):ratingClasses.delete(name)}};
ratingNative.document.querySelectorAll=selector=>selector.startsWith('input')?[rating]:[];
const focused=[];
ratingNative.document.querySelector=selector=>selector==='dialog[open]'?null:{focus:()=>focused.push(selector)};
const ratingField=()=>ratingNative.messages.at(-1).fields[0];
ratingNative.window.refreshFieldAppearance(true);
assert.equal(ratingField(),undefined,'Follow theme stays standard outside Liquid Glass');
ratingNative.root.dataset.theme='liquid-glass';
ratingNative.root.dataset.liquidGlass='true';
ratingNative.window.refreshFieldAppearance(true);
assert.equal(ratingField().kind,'rating');
assert.equal(ratingField().width,190,'Glass covers the rating input and its suffix');
assert.equal(ratingField().value,'8.5');
assert.equal(ratingField().transparency,65,'Follow theme inherits Clear Liquid Glass from the search field');
assert.equal(rating.tabIndex,0,'Keyboard traversal can reach the native rating editor');
ratingNative.window.applyNativeFieldValue(rating.dataset.nativeField,'9');
assert.equal(rating.value,'9');
assert.ok(rating.changed);
ratingNative.window.focusAfterNativeRating(rating.dataset.nativeField,false);
ratingNative.window.focusAfterNativeRating(rating.dataset.nativeField,true);
assert.deepEqual(focused,['.rating-chips button:not(:disabled)','#reset-filters']);
ratingNative.window.setFieldAppearance('rating','clear-glass');
ratingNative.window.refreshFieldAppearance(true);
assert.equal(ratingField().transparency,92,'Explicit rating glass has independent transparency');
ratingNative.frames.shift()();
ratingNative.window.setFieldGlassTransparency('rating',20);
ratingNative.frames.shift()();
assert.equal(ratingField().transparency,20,'The rating slider updates the native effect');
rating.disabled=true;
ratingNative.window.refreshFieldAppearance(true);
assert.equal(ratingField().disabled,true);
ratingNative.window.applyNativeFieldValue(rating.dataset.nativeField,'10');
assert.equal(rating.value,'9','Native changes respect the rating availability filter');
player.frame=rect(0,145,1200,755);
ratingNative.window.refreshFieldAppearance(true);
assert.equal(ratingField(),undefined,'An overlap on the rating suffix also demotes the glass control');
assert.equal(ratingAttrs['aria-hidden'],undefined);
player.frame=rect(0,820,1200,80);
ratingNative.window.setFieldAppearance('rating','violet');
ratingNative.window.refreshFieldAppearance(true);
assert.equal(ratingField(),undefined,'Explicit rating colors override the search material');
console.log('PASS minimum rating glass uses native bounds, independent tint, keyboard routing and HTML fallback');
// Rendered palette surfaces retain high contrast with their white foreground.
for(const rgb of ['25313d','123e59','184333','413259','503a17','522c3d','000000']){
 const luminance=[0,2,4].map(i=>parseInt(rgb.slice(i,i+2),16)/255).map(c=>c<=.04045?c/12.92:((c+.055)/1.055)**2.4).reduce((sum,c,i)=>sum+c*[.2126,.7152,.0722][i],0);
 assert.ok(1.05/(luminance+.05)>=7,rgb+' text contrast');
}
console.log('PASS appearance: independent field, minimum rating, table, panel, option border and background colors, saved values and Apple-only clear choices');
console.log('PASS clear glass transparency: seven independent saved controls, live preview, zero to full transparency and per-field native layouts');
console.log('PASS Liquid Glass theme transparency: independent previews and preferences on Mac and Windows');
console.log('PASS native field visibility: player and sticky header overlap, closed disclosures, dialog ownership, and animated drawer geometry');
console.log('PASS explicit native layout refresh without animation frames');
