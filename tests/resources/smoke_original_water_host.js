// SPDX-License-Identifier: AGPL-3.0-only
'use strict';
const assert = require('node:assert/strict');
const {exteriorRows,loadExteriorRows} = require('../../original_water');
const parse = s => exteriorRows(Buffer.from(s,'ascii'));
const vertex = (x,y,z) => [x,y,z,0,0,0,0].join(' ');
const quad = [[4,4,8],[0,4,4],[4,0,4],[0,0,0]].map(p=>vertex(...p)).join(' ');
const tri = (h) => [[10,10,h],[16,10,h],[10,16,h]].map(p=>vertex(...p)).join(' ');
const expectedQuad=[0,0,0,4,0,4,0,4,4,4,4,8];
assert.deepEqual(parse('processed\r\n'+quad+' 1 ; comment\r\n'+tri(20)+' 2\n'+tri(24)+'\n'+tri(951)+' 3'),[expectedQuad]);
assert.deepEqual(parse(tri(12)+' 3'),[[10,10,12,16,10,12,10,16,12]]);
assert.deepEqual(parse(tri(12)+' 0'),[]);
assert.deepEqual(exteriorRows(Buffer.from(tri(12)+' 3\n'+tri(12)+' 1'),{withFlags:true}).map(row=>row.shallow),[true,false]);
for(const wrong of ['', 'processed', quad+' 5', quad.replace('4 4 8','2 4 8')+' 1',
  tri(12).replace('12','nan')+' 1',tri(12).replace('12','0x12')+' 1',
  tri(12).replace('10 10','35000 10')+' 1',tri(12).replace('0 0 0 0','0 0 10 0')+' 1',
  [vertex(0,0,0),vertex(1,1,2),vertex(2,2,3)].join(' ')+' 2'])
  assert.throws(()=>parse(wrong));
assert.throws(()=>exteriorRows(Buffer.alloc(262145)));
assert.throws(()=>exteriorRows(Buffer.from([0xff])));
const fs=require('node:fs'),path=require('node:path'),os=require('node:os'),crypto=require('node:crypto');
const dir=fs.mkdtempSync(path.join(os.tmpdir(),'zgta-water-source-'));
const file=path.join(dir,'fixture.zgta');
function receipt(value) {
  const bytes=Buffer.from(JSON.stringify({waterData:value}));
  const prefix=Buffer.alloc(44);
  prefix.write('ZGTA-LA4');prefix.writeUInt32LE(bytes.length,8);
  crypto.createHash('sha256').update(bytes).digest().copy(prefix,12);
  return Buffer.concat([prefix,bytes]);
}
try {
  const valid=receipt(Buffer.from(quad+' 1').toString('base64'));
  fs.writeFileSync(file,Buffer.concat([valid,Buffer.from('unused test geometry')]));
  assert.deepEqual(loadExteriorRows(file),[expectedQuad]);
  const badDigest=Buffer.from(valid);badDigest[12]^=1;
  const oversized=Buffer.from(valid);oversized.writeUInt32LE(4*1024*1024+1,8);
  for(const bad of [badDigest,oversized,valid.subarray(0,43),valid.subarray(0,-1),receipt('???'),receipt(null)]) {
    fs.writeFileSync(file,bad);
    assert.throws(()=>loadExteriorRows(file));
  }
} finally { fs.rmSync(dir,{recursive:true,force:true}); }
if(process.argv[2]) {
  const rows=loadExteriorRows(process.argv[2]);
  assert.ok(rows.length);
  console.log('Read',rows.length,'original exterior polygons.');
}
console.log('Original water host format tests passed.');
