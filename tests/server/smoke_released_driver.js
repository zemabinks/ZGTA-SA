// SPDX-License-Identifier: AGPL-3.0-only
'use strict';
const assert=require('node:assert/strict');
const {Pedestrians}=require('../../server/population/pedestrians');
const points=[[0,0,10],[0,12,10]],feet=[1,-3,10];
const graph={point:i=>points[i],nearest:()=>({id:0,distance:3}),neighbors:i=>[{id:1-i,kind:0}]};
function population(extra={}){
 return new Pedestrians({graph,models:[7],ground:()=>10,clear:()=>true,random:()=>.5,maximum:1,perObserver:1,...extra});
}
for(const hz of [30,60,120]){
 const world=population();
 const born=2000,seconds=82/60;
 const driver=world.releaseDriver(87,feet,born,seconds);
 assert(driver);
 assert.equal(driver.skin,87);
 assert.deepEqual(driver.position,feet);
 assert.equal(world.releaseDriver(87,feet,born,seconds),null);
 world.tick(born,[feet]);
 const decodeIdentity=buffer=>({id:buffer.readUInt16BE(6),packed:buffer.readUInt16BE(8)});
 const compact=world.packets('native',feet,born)[0];
 assert.deepEqual(compact,world.packets('browser',feet,born)[0]);
 const first=decodeIdentity(compact);
 assert.equal(first.id,driver.id);assert.equal(first.packed&4095,87);assert.equal((first.packed>>12)&1,1);
 world.tick(born+1,[feet]);
 assert.equal(driver.flags&1,0);assert.equal(driver.speed,0);
 for(let tick=1;tick<=hz*2;tick++){
  const now=born+1+tick*1000/hz;
  world.tick(now,[feet]);
  assert.equal(world.get('p'+driver.id),driver);
  if(tick/hz<=seconds){assert.deepEqual(driver.position,feet);assert.equal(driver.speed,0);}
 }
 assert(driver.position[1]>feet[1]&&driver.position[1]<0);
 const end=decodeIdentity(world.packets('browser',feet,born+2001)[0]);
 assert.equal(end.id,first.id);assert.equal(end.packed>>12,0);
 console.log('PASS same driver admitted on the road, original recovery interval and continuous approach to pavement at',hz,'Hz');
}
for(const conditions of [{maximum:0},{ground:()=>20},{clear:()=>false},{graph:{...graph,nearest:()=>null}}]){
 assert.equal(population(conditions).releaseDriver(87,feet,0,1),null);
}
const injured=population();
const driver=injured.releaseDriver(87,feet,0,1);
injured.packets('observer',feet,0);
assert(injured.damage('p'+driver.id,100,{weapon:0,from:feet,now:200}));
injured.tick(2500,[feet]);
assert.equal(driver.health,0);assert.equal(driver.flags&9,9);assert.deepEqual(driver.position,feet);
console.log('PASS geometry, capacity and death guard the released driver lifetime');
