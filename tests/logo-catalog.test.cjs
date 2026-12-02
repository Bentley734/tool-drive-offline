'use strict';
const fs=require('node:fs'),crypto=require('node:crypto'),assert=require('node:assert/strict');
const root='iOS App/Resources/ThemeArt/',catalog=JSON.parse(fs.readFileSync(root+'catalog-logos.json')),checks=JSON.parse(fs.readFileSync('tests/logo-artwork-sha256.json'));
assert.equal(catalog.length,22);assert.equal(new Set(catalog.map(p=>p.id)).size,22);assert.deepEqual(catalog.slice(0,2).map(p=>p.id),['classic','2006']);
for(const row of catalog.slice(2)){
 const name='logo-'+row.id+'.png',data=fs.readFileSync(root+'Logos/'+name);
 assert.equal(crypto.createHash('sha256').update(data).digest('hex'),checks[name],name);
 assert.equal(data.subarray(0,8).toString('hex'),'89504e470d0a1a0a');assert.ok(data.readUInt32BE(16)>0&&data.readUInt32BE(20)>0);
}
const swift=fs.readFileSync('iOS App/App/MobileTheme.swift','utf8').split('enum MobileLogo:')[1].split('enum FrontRowPicture')[0];
const ids=[...swift.matchAll(/^\s*case (\w+)(?: = "([^"]+)")?/gm)].map(m=>m[2]||m[1]);assert.deepEqual(ids,catalog.map(p=>p.id));
console.log('PASS recovered logo catalog: 22 stable choices, exact 20 artwork hashes, PNG dimensions and native picker parity');

for (const {id} of catalog) {
 const ico = fs.readFileSync('Windows App/Icons/' + id + '.ico');
 if (['multicolor', 'classic', '2006'].includes(id)) continue;
 assert.equal(ico.readUInt16LE(2), 1, id);
 assert.equal(ico.readUInt16LE(4), 3, id);
 let offset = 6 + 3 * 16;
 for (const [frame, size] of [32, 48, 256].entries()) {
  const entry = 6 + frame * 16;
  assert.equal(ico[entry], size % 256, id);
  assert.equal(ico[entry + 1], size % 256, id);
  assert.equal(ico.readUInt16LE(entry + 6), 32, id);
  assert.equal(ico.readUInt32LE(entry + 12), offset, id);
  const length = ico.readUInt32LE(entry + 8);
  const data = ico.subarray(offset, offset + length);
  if (size === 256) {
   assert.deepEqual(data, fs.readFileSync('Shared/AppIcons/' + id + '.png'), id);
  } else {
   assert.equal(data.readUInt32LE(0), 40, id);
   assert.equal(data.readInt32LE(4), size, id);
   assert.equal(data.readInt32LE(8), size * 2, id);
   assert.equal(data.readUInt16LE(14), 32, id);
   assert.equal(data.readUInt32LE(16), 0, id);
   assert.equal(length, 40 + size * size * 4 + size * Math.ceil(size / 32) * 4, id);
  }
  offset += length;
 }
 assert.equal(offset, ico.length, id);
}
console.log('PASS Windows app icons: native 32px and 48px DIB frames plus unchanged 256px artwork');
