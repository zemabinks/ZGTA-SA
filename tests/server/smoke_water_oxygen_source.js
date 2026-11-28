// SPDX-License-Identifier: AGPL-3.0-only
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const root = path.resolve(__dirname, '../..');
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'zgta-oxygen-'));
const previous = process.env.ZGTA_WATER_DATA;
let game;
try {
  for (const name of fs.readdirSync(root).filter(name => name.endsWith('.js')))
    fs.copyFileSync(path.join(root, name), path.join(dir, name));
  fs.mkdirSync(path.join(dir, 'local-only/selfhost'), {recursive:true});
  const source = path.join(dir, 'water.dat');
  function rectangle(x, width, flag) {
    const points = [[x,0],[x+width,0],[x,width],[x+width,width]];
    return points.map(([x,y]) => [x,y,20,0,0,0,0].join(' ')).join(' ')+' '+flag;
  }
  // Dimensions alone predict the opposite depth class for both rectangles.
  fs.writeFileSync(source,rectangle(100,80,3)+'\n'+rectangle(300,20,1)+'\n');
  process.env.ZGTA_WATER_DATA = source;
  game = require(path.join(dir, 'selfhost_backend'));
  const outside = {insideHome:null};
  assert.equal(game.movementWaterHeight(outside,140,40,14),20);
  assert.equal(game.movementWaterHeight(outside,140,40,13.9),null);
  assert.equal(game.movementWaterHeight(outside,310,10,-100),20);
  assert.equal(game.movementWaterHeight(outside,310,10,-181),null);
  assert.equal(game.movementWaterHeight({insideHome:'owned-home'},140,40,18),null);
  assert.equal(game.movementWaterHeight(outside,140,Infinity,18),null);
  assert.equal(game.movementWaterHeight(outside,5500,-4700,-3),0);
  console.log('Passed source-only exterior oxygen surfaces, depth flags, interior scope and open sea.');
} finally {
  clearInterval(game?.tick);
  clearInterval(game?.projectileTimer);
  if (previous === undefined) delete process.env.ZGTA_WATER_DATA;
  else process.env.ZGTA_WATER_DATA = previous;
  fs.rmSync(dir,{recursive:true,force:true});
}
