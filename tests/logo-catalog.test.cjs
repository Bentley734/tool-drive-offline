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
