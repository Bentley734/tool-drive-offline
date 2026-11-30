'use strict';
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const source=fs.readFileSync('macOS App/mac.js','utf8');
const start=source.indexOf('  window.macPlayerArtwork = value => {'),end=source.indexOf('  window.macPlayerState =',start);
const node={hidden:true,src:'',removeAttribute(name){if(name==='src')this.src='';}};
const context={window:{},byID:id=>{assert.equal(id,'mac-player-artwork');return node;}};
vm.runInNewContext(source.slice(start,end),context);
context.window.macPlayerArtwork({image:'data:image/jpeg;base64,/9j/2Q=='});
assert.equal(node.hidden,false);assert.match(node.src,/^data:image\/jpeg;base64,/);
for(const image of ['',null,'https://example.com/cover.jpg','file:///private/cover.jpg','data:image/svg+xml;base64,AAAA','data:image/jpeg;base64,'+'A'.repeat(350001)]){
 context.window.macPlayerArtwork({image});assert.equal(node.hidden,true);assert.equal(node.src,'');
}
console.log('PASS player artwork UI: bounded inline JPEGs, reset and unsafe URL/type refusal');
