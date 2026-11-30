const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),path=require('node:path');
const source=fs.readFileSync(path.join(__dirname,'../macOS App/field-appearance.js'),'utf8');
function run(windows=false,saved={}){
  const map={},messages=[],frames=[];
  function element(tag){return {tagName:tag.toUpperCase(),dataset:{},options:[],events:{},value:'',textContent:'',classList:{contains(){return false},toggle(){}},setAttribute(){},append(...nodes){for(const node of nodes){if(node.tagName==='OPTION')this.options.push(node);if(node.id)map[node.id]=node;}},addEventListener(n,f){this.events[n]=f;}};}
  const root={dataset:{}};
  const group=element('div');
  const document={documentElement:root,body:element('body'),createElement:element,querySelector:()=>group,querySelectorAll:()=>[],addEventListener(){},dispatchEvent(){}};
  const host={searchStyle:saved.searchStyle,selectionStyle:saved.selectionStyle,fieldAppearance:x=>messages.push(x)};
  const window={toolMac:host};if(windows)window.toolWindows={preferences:saved,remember:x=>messages.push(x)};
  const context={window,document,MutationObserver:class{observe(){}},requestAnimationFrame:f=>frames.push(f),addEventListener(){},Event:class{},TextEncoder,innerHeight:900,innerWidth:1200,getComputedStyle:()=>({visibility:'visible',overflowX:'visible',overflowY:'visible'})};
  vm.runInNewContext(source,context);
  return {root,map,messages,window,frames,document,context};
}
const mac=run(false,{searchStyle:'violet',selectionStyle:'ocean'});
assert.equal(mac.root.dataset.searchStyle,'violet');assert.equal(mac.root.dataset.selectionStyle,'ocean');
assert.ok(mac.map['search-appearance'].options.some(o=>o.value==='clear-glass'));
mac.window.setFieldAppearance('search','rose');assert.equal(mac.root.dataset.selectionStyle,'ocean');assert.equal(mac.messages.at(-1).value,'rose');
mac.window.setFieldAppearance('selection','invalid');assert.equal(mac.root.dataset.selectionStyle,'ocean');
assert.equal(run(false,{searchStyle:'invalid'}).root.dataset.searchStyle,'theme');
const win=run(true,{searchStyle:'forest'});
assert.ok(!win.map['search-appearance'].options.some(o=>o.value==='clear-glass'));
win.window.setFieldAppearance('selection','amber');assert.equal(win.messages.at(-1).selectionStyle,'amber');
win.window.setFieldAppearance('search','clear-glass');assert.equal(win.root.dataset.searchStyle,'forest');
const native=run();native.window.toolMac.nativeClearFields=true;
const classes=new Set(),attrs={};
const search={tagName:'INPUT',value:'Sober',placeholder:'Search',dataset:{},disabled:false,options:[],
 getBoundingClientRect:()=>({x:10,y:20,left:10,top:20,right:310,bottom:64,width:300,height:44}),
 getAttribute:name=>attrs[name]||null,setAttribute:(name,value)=>attrs[name]=value,removeAttribute:name=>delete attrs[name],
 classList:{contains:name=>classes.has(name),toggle:(name,active)=>active?classes.add(name):classes.delete(name)},dispatchEvent(){this.changed=true;}};
native.document.querySelectorAll=selector=>selector.startsWith('input')?[search]:[];
native.window.setFieldAppearance('search','clear-glass');native.frames.shift()();
assert.ok(classes.has('native-clear-field'));assert.equal(attrs['aria-hidden'],'true');
assert.equal(native.messages.at(-1).fields[0].value,'Sober');
native.window.applyNativeFieldValue(search.dataset.nativeField,'Lateralus');assert.equal(search.value,'Lateralus');assert.ok(search.changed);
native.root.dataset.glassReduceTransparency='true';native.window.refreshFieldAppearance();native.frames.shift()();
assert.ok(!classes.has('native-clear-field'));assert.equal(attrs['aria-hidden'],undefined);
// Rendered palette surfaces retain high contrast with their white foreground.
for(const rgb of ['25313d','123e59','184333','413259','503a17','522c3d']){
 const luminance=[0,2,4].map(i=>parseInt(rgb.slice(i,i+2),16)/255).map(c=>c<=.04045?c/12.92:((c+.055)/1.055)**2.4).reduce((sum,c,i)=>sum+c*[.2126,.7152,.0722][i],0);
 assert.ok(1.05/(luminance+.05)>=7,rgb+' text contrast');
}
console.log('PASS field appearance: saved values, independent choices, validation, Apple-only clear option and palette contrast');
