// SPDX-License-Identifier: AGPL-3.0-only
'use strict';
const assert = require('node:assert/strict');
const placement = require('../../player_placement');
const account = {health: 100, insideHome: null};
const road = [2046,-1613,12.3828125,0];
const sea = [5500,-4694,-1.55,0.12];
let current;
const owner = placement.create({
  spawnSpot: road,
  isCurrent: peer => peer === current,
  validTarget: (_, row) => row.source === 'respawn',
  validFoot: (_, row) => row.spot.every((v,i) => v === road[i]),
  validSwim: (_, row) => row.spot.every((v,i) => v === sea[i])
});
function join(label) {
  current = {player: account, inventoryConnection: label, positionAckEnabled: true, inventoryAckEnabled: true, healthAckEnabled: true};
  return owner.begin(current).spot;
}
function frame(spot, action) {
  const [x,y,z,heading] = spot;
  return {x,y,z,heading,act:action,walking:true,placement:owner.envelope(current)};
}
assert.deepEqual(join('first'),road);
assert.equal(owner.observe(current,frame(road,0)),true);
const swimmer = frame(sea,11);
for (const extra of [{driving:true},{passenger:true},{on:{v:'boat'}},{riding:true},{vehicle:'boat'},
  {air:true},{crouch:true},{act:14},{act:13},{x:NaN},{z:120}]) {
  assert.equal(owner.observe(current,{...swimmer,...extra}),false);
}
account.insideHome='room';
assert.equal(owner.observe(current,swimmer),false);
account.insideHome=null;
assert.equal(owner.observe(current,swimmer),true);
assert.equal(owner.observe(current,swimmer),false);
assert.deepEqual(owner.select(account).spot,road);
account.reconnectPlacement = placement.normalize(JSON.parse(JSON.stringify(account.reconnectPlacement)));
const retired=current;
assert.deepEqual(join('replacement'),sea);
assert.equal(owner.observe(retired,swimmer),false);
assert.equal(owner.observe(current,swimmer),false);
assert.equal(owner.observe(current,frame(road,0)),true);
assert.equal(account.reconnectPlacement.swim,undefined);
assert.deepEqual(join('back-on-land'),road);
assert.equal(owner.observe(current,frame(sea,10)),true);
owner.issue(current,{x:road[0],y:road[1],z:road[2],h:0},{source:'respawn'});
assert.equal(account.reconnectPlacement.swim,undefined);
assert.deepEqual(join('after-respawn'),road);
assert.equal(owner.observe(current,frame(sea,12)),true);
const browserPeer = {player:account,browserRecoveryEnabled:true};
const browser = placement.createBrowser({
  isCurrent: peer => peer === browserPeer,
  select: player => owner.select(player),
  validFoot: (_, row) => row.spot.every((v,i) => v === road[i])
});
const browserPlacement = browser.begin(browserPeer);
assert.deepEqual(browser.state(browserPeer).target.spot,road);
const grounded = {x:road[0],y:road[1],z:road[2],heading:road[3],walking:true,health:100,browserPlacement};
assert.equal(browser.observe(browserPeer,grounded),true);
assert.equal(account.reconnectPlacement.swim,undefined);
assert.deepEqual(join('native-after-browser'),road);
// A current browser uses the same wet checkpoint and feeds its own ordinary
// swimming frames back to the next native connection.
assert.equal(owner.observe(current,frame(sea,11)),true);
const swimmerBrowser={player:account,browserRecoveryEnabled:true,browserSwimRecovery:true};
const newBrowser=placement.createBrowser({
  isCurrent:peer=>peer===swimmerBrowser,
  select:(player,wet)=>owner.select(player,wet),
  validFoot:(_,v)=>v.spot.every((n,i)=>n===road[i]),
  validSwim:(_,v)=>v.spot.every((n,i)=>n===sea[i])
});
const wetEnvelope=newBrowser.begin(swimmerBrowser);
const wetPacket=newBrowser.packet(swimmerBrowser);
assert.equal(wetPacket.g,0);
assert.equal(wetPacket.surfaceSwim,1);
assert.deepEqual([wetPacket.x,wetPacket.y,wetPacket.z],sea.slice(0,3));
const report={...frame(sea,10),browserPlacement:wetEnvelope,health:100};
assert.equal(newBrowser.canAdmit(swimmerBrowser,{...report,act:0}),false);
assert.equal(newBrowser.canAdmit(swimmerBrowser,{...report,air:true}),false);
assert.equal(newBrowser.canAdmit(swimmerBrowser,{...report,act:14}),false);
assert.equal(newBrowser.observe(swimmerBrowser,report),true);
assert.deepEqual(join('native-after-web-swim'),sea);
assert.equal(newBrowser.observe(swimmerBrowser,{...grounded,browserPlacement:wetEnvelope}),true);
assert.deepEqual(join('native-after-web-shore'),road);
const legacy={version:1, foot:null, intent:null};
assert.deepEqual(placement.normalize(legacy),legacy);
assert.deepEqual(placement.normalize({...legacy,swim:{source:'swim',spot:[0,0,NaN,0],home:null,context:null,updatedAt:0}}),legacy);
console.log('Passed native surface-swim reconnect, dry fallback, stale peer, unsupported action and original save checks');
