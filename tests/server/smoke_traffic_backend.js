// SPDX-License-Identifier: AGPL-3.0-only
'use strict';
// Actual independent backend and two WebSocket clients. Roads/world are
// authored boundaries; this is not native/browser rendering or retail AI.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),os=require('node:os'),http=require('node:http');
const {square}=require('./traffic_fixture'),{crc32}=require('../../server/population/pedestrian_paths');
const {TrafficRoads}=require('../../server/population/traffic_roads'),{Traffic}=require('../../server/population/traffic');
const {Pedestrians}=require('../../server/population/pedestrians');
const root=path.resolve(__dirname,'../..'),temporary=fs.mkdtempSync(path.join(os.tmpdir(),'zgta-traffic-backend-'));
let game,server,checks=0;const clients=[];const check=(v,message)=>{assert(v,message);checks++;};
const delay=ms=>new Promise(resolve=>setTimeout(resolve,ms));
async function wait(condition,message){const end=Date.now()+7000;while(Date.now()<end){if(condition())return;await delay(20);}throw Error(message);}
function records(data){
 const result=[];let at=0;
 while(at+2<=data.length){const tag=data[at++],first=data[at++];let length=first;if(first&128){if(at===data.length)break;length=(first&127)|(data[at++]<<7);}if(at+length>data.length)break;result.push({tag,payload:data.subarray(at,at+length)});at+=length;}
 return result;
}
async function connect(hello){
 const socket=new WebSocket('ws://127.0.0.1:'+server.address().port+'/api/world/live');socket.binaryType='arraybuffer';
 const client={socket,events:[],messages:[],binary:[],send(value){
   if(value.t==='me' && client.placement)value={...value,placement:client.placement};
   socket.send(JSON.stringify(value));
  }};clients.push(client);
 socket.addEventListener('message',event=>{
  if(typeof event.data==='string'){const value=JSON.parse(event.data);client.messages.push(value);client.events.push({json:value});}
  else{const value=Buffer.from(event.data);client.binary.push(...records(value));client.events.push({binary:records(value)});}
 });
 await new Promise((resolve,reject)=>{socket.addEventListener('open',resolve,{once:true});socket.addEventListener('error',reject,{once:true});});
 client.send({t:'hi',...hello});await wait(()=>client.messages.some(m=>m.t==='hello'),'No actual hello');
 client.placement=client.messages.find(m=>m.t==='hello')?.placement;
 client.send({t:'me',walking:true,skin:7,x:0,y:0,z:13,h:0,weapon:0});
 return client;
}
(async()=>{
 try{
  for(const name of ['selfhost_backend.js','optional_discord.js','weapon_inventory.js','world_collision.js','local_projectiles.js','player_placement.js'])fs.copyFileSync(path.join(root,name),path.join(temporary,name));
  game=require(path.join(temporary,'selfhost_backend'));
  clearInterval(game.tick);clearInterval(game.projectileTimer);
  const bytes=square(),graph=new TrafficRoads(bytes,crc32(bytes));
  const fromRight=process.argv.includes('--right-door');
  const driverExit={offset:[-3,-1],opening:.1,duration:.2,recovery:1.2};
  if(fromRight)driverExit.right={offset:[2,1],opening:0,duration:.4,recovery:1.2};
  game.traffic=new Traffic({graph,models:[{id:410,length:4,width:2,colors:[[2,3]],driverExit}],ground:()=>13,clear:()=>true,random:()=>.55,
   maximum:1,perObserver:1,occupants:{schema:1,fallback:[12,26],overrides:{410:87},hiddenModels:[]},
   reserved:()=>new Set([...game.vehicles.values()].filter(v=>v.trafficOrigin).map(v=>v.trafficOrigin.id))});
  server=http.createServer((req,res)=>req.url==='/game/native/traffic-occupants.json'?
    game.trafficOccupantCatalog(req,res):game.http(req,res));server.on('upgrade',(req,socket,head)=>game.upgrade(req,socket,head));
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const catalogURL='http://127.0.0.1:'+server.address().port+'/game/native/traffic-occupants.json';
  const catalogReply=await fetch(catalogURL);
  check(catalogReply.status===200&&(await catalogReply.json()).overrides['410']===87,'Normal native catalog and server seats disagree');
  const head=await fetch(catalogURL,{method:'HEAD'});
  check(head.status===200&&Number(head.headers.get('content-length'))>0&&(await head.text())==='','Catalog HEAD contract');
  check((await fetch(catalogURL,{method:'POST'})).status===405,'Catalog accepted an unsupported method');
  const native=await connect({nativeInventory:true,inventoryAck:1,healthAck:1,positionAck:1,trafficProtocol:38}),browser=await connect({});
  await wait(()=>game.peers.size===2&&[...game.peers].every(p=>p.state),'Actual peer positions missing');
  check(native.messages.find(m=>m.t==='hello').trafficProtocol===38,'Native traffic capability missing');
  check(browser.messages.find(m=>m.t==='hello').traffic===1,'Browser compact traffic not announced');
  check(game.population===null&&native.messages.find(m=>m.t==='hello').peds===0,'Traffic incorrectly requires/enables pedestrian population');
  let trafficClock = Date.now();
  // Socket waits do not choose the physical step or the heading at transfer.
  const advanceTraffic = (milliseconds = 50) => game.publishTraffic(trafficClock += milliseconds, true);
  advanceTraffic(0);
  await wait(()=>native.binary.some(r=>r.tag===4)&&browser.binary.some(r=>r.tag===4),'Shared binary traffic base missing');
  const actor=[...game.traffic.actors.values()][0],id=actor.id;
  check(native.binary.find(r=>r.tag===4).payload.readUInt16BE(4)===id&&browser.binary.find(r=>r.tag===4).payload.readUInt16BE(4)===id,'Clients received different traffic identities');
  check(game.peers.size===2,'Traffic counted as a human player');
  native.send({t:'tcar',id,why:'door'});
  await wait(()=>native.messages.some(m=>m.t==='note'&&m.text.includes('no longer available')),'Distant materialization not rejected');
  check(![...game.vehicles.values()].some(v=>v.trafficOrigin),'Distant request created registered vehicle');
  const near={x:actor.pose.position[0],y:actor.pose.position[1],z:13};
  native.send({t:'me',walking:true,skin:7,...near,h:0,weapon:0});browser.send({t:'me',walking:true,skin:7,...near,h:0,weapon:0});
  await wait(()=>[...game.peers].every(p=>Math.abs(p.state.x-near.x)<.01),'Near positions not accepted');
  const nativePeer=[...game.peers].find(p=>p.inventoryEnabled);
  actor.state.speed=18;actor.state.wanted=18;
  const startNotes=native.messages.filter(m=>m.t==='note').length;
  native.send({t:'tcar',id,why:'door'});
  await wait(()=>native.messages.filter(m=>m.t==='note').length>startNotes,'Fast passing traffic was not rejected');
  check(!game.trafficDoorRequests.size && game.traffic.actors.get(id)===actor,'Out-of-reach stopping point claimed the car');
  actor.state.speed=3;actor.state.wanted=3;
  native.send({t:'tcar',id,why:'door'});
  await wait(()=>game.trafficDoorRequests.has(nativePeer),'Moving traffic did not start braking for the door');
  const pending=game.trafficDoorRequests.get(nativePeer);
  check(native.placement?.revision===0 && native.messages.find(m=>m.t==='hello').trafficDoorBrake===1,'Native placement and door negotiation missing');
  check(game.traffic.actors.get(id)===actor && ![...game.vehicles.values()].some(v=>v.trafficOrigin),'Moving driver disappeared before the car stopped');
  native.send({t:'tcar',id,why:'door'});
  browser.send({t:'tcar',id,why:'door'});
  await wait(()=>browser.messages.some(m=>m.t==='note'&&m.text.includes('no longer available')),'Second peer took over the same approach');
  browser.send({t:'tcarCancel',id});
  await delay(40);
  check(game.trafficDoorRequests.get(nativePeer)===pending,'Duplicate request or another peer replaced the door approach');
  native.send({t:'tcarCancel',id});
  await wait(()=>!game.trafficDoorRequests.has(nativePeer),'Cancelling entry retained the braking request');
  check(game.traffic.actors.get(id)===actor&&!game.vehicleClaims.size,'Cancelling entry transferred the vehicle');
  native.send({t:'tcar',id,why:'door'});
  await wait(()=>game.trafficDoorRequests.has(nativePeer),'Second approach did not start');
  native.send({t:'me',walking:true,skin:7,x:near.x+24,y:near.y,z:near.z,h:0,weapon:0});
  await wait(()=>nativePeer.state.x===near.x+24,'Player walking away was not reported');
  advanceTraffic();
  check(!game.trafficDoorRequests.size && game.traffic.actors.get(id)===actor,'Walking out of reach still took the taxi');
  native.send({t:'me',walking:true,skin:7,...near,h:0,weapon:0});
  await wait(()=>nativePeer.state.x===near.x,'Player did not return to the road');
  actor.state.speed=3;actor.state.wanted=3;
  const initial=actor.pose.position.slice();
  native.send({t:'tcar',id,why:'door'});
  await wait(()=>game.trafficDoorRequests.has(nativePeer),'Cancelled approach could not be retried');
  // Begin this authored braking window at the request's real receipt time.
  // Earlier asynchronous fixture setup has no pending physical steps.
  assert.equal(game.traffic.remainder, 0);
  trafficClock = game.trafficDoorRequests.get(nativePeer).requestedAt;
  game.traffic.previousTime = trafficClock;
  const speeds=[];
  for(let step=0;step<32 && game.trafficDoorRequests.size;step++){
    native.send({t:'me',walking:true,skin:7,...near,h:0,weapon:0});
    await delay(55);advanceTraffic();speeds.push(actor.state.speed);
  }
  check(speeds.some(speed=>speed>0&&speed<3)&&speeds.at(-1)===0,'The transfer did not brake across physical steps');
  check(speeds.every((speed,index)=>index===0||speed<=speeds[index-1]),'Door approach accelerated before its transfer: '+speeds.join(', '));
  await wait(()=>[...game.vehicles.values()].some(v=>v.trafficOrigin?.id===id),'Nearby traffic not materialized');
  const vehicle=[...game.vehicles.values()].find(v=>v.trafficOrigin?.id===id),registered=vehicle.id;
  check(Math.hypot(...vehicle.row.slice(3,6).map((v,i)=>v-initial[i]))>.1&&
    Math.hypot(...vehicle.row.slice(3,6).map((v,i)=>v-actor.pose.position[i]))<.003,'The car jumped when control changed');
  await wait(()=>browser.messages.some(m=>m.t==='veh'&&m.v[0]===registered)&&browser.binary.some(r=>r.tag===5),'Other client missed registry/removal');
  check(vehicle.row[14]===id&&game.traffic.actors.size===0,'Transfer duplicated or lost source identity');
  check(Math.abs(actor.pose.direction[0])>.1&&Math.abs(actor.pose.direction[1])>.1,'Transfer fixture failed to exercise a non-axial heading');
  check(Math.hypot(-Math.sin(vehicle.row[6])-actor.pose.direction[0],Math.cos(vehicle.row[6])-actor.pose.direction[1])<.001,
   'Compact-to-registered transfer mirrored or snapped the vehicle heading');
  check(vehicle.row[11]===null&&!game.vehicleClaim(vehicle),'Materialization fabricated a driver or seat permission');
  check(JSON.stringify(browser.messages.find(m=>m.t==='veh'&&m.v[0]===registered).v[13])==='[87,0]',
   'Original sitter disappeared at compact-to-registered handoff');
  const registryIndex=browser.events.findIndex(e=>e.json?.t==='veh'&&e.json.v[0]===registered),goneIndex=browser.events.findIndex(e=>e.binary?.some(r=>r.tag===5));
  check(registryIndex>=0&&registryIndex<goneIndex,'Compact removal preceded registered identity');
  native.send({t:'tcar',id,why:'door'});await delay(60);
  check([...game.vehicles.values()].filter(v=>v.trafficOrigin).length===1,'Repeated materialization duplicated a car');
  browser.send({t:'jack',s:1,v:registered,request:12});
  await wait(()=>browser.messages.some(m=>m.t==='jack'&&m.request===12&&m.ok),'Browser NPC jack reservation failed');
  browser.send({t:'exit',v:registered});
  await wait(()=>!game.vehicleClaim(vehicle),'Cancelled browser jack retained claim');
  check(vehicle.row[13][1]===0,'Cancelled reservation ejected the driver');
  native.send({t:'enter',v:registered,request:1});
  await wait(()=>native.messages.some(m=>m.t==='enter'&&m.request===1),'Normal native entry reply missing');
  check(native.messages.find(m=>m.t==='enter'&&m.request===1).ok===true,'Normal vehicle permission denied after transfer');
  browser.send({t:'enter',v:registered,request:2});
  await wait(()=>browser.messages.some(m=>m.t==='enter'&&m.request===2),'Second seat request missing');
  check(browser.messages.find(m=>m.t==='enter'&&m.request===2).ok===false,'Two drivers reserved the same car');
  const drive={t:'me',driving:true,vehicle:registered,car:vehicle.row[2],skin:7,...near,heading:Math.PI/2,pitch:0,roll:0,life:100};
  const stopped=vehicle.row.slice(3,7);
  const [dx,dy]=(fromRight?driverExit.right:driverExit).offset;
  const feet=[stopped[0]+dx*Math.cos(stopped[3])-dy*Math.sin(stopped[3]),stopped[1]+dx*Math.sin(stopped[3])+dy*Math.cos(stopped[3]),13];
  const pathPoint=id=>[feet[0]+1,feet[1]+id*8,13];
  game.population=new Pedestrians({graph:{point:pathPoint,nearest:()=>({id:0,distance:1}),neighbors:id=>[{id:1-id,kind:0}]},
    models:[7],maximum:1,perObserver:1,ground:()=>13,clear:()=>true});
  native.send({t:'hi',nativeInventory:true,inventoryAck:1,healthAck:1,positionAck:1,trafficProtocol:38,npcProtocol:38,driverRecovery:1});
  browser.send({t:'hi'});
  await wait(()=>[...game.peers].every(p=>p.populationEnabled)&&nativePeer.driverRecoveryEnabled,'Populated world renegotiation failed');
  native.send({...drive,act:fromRight?6:5});
  await wait(()=>game.vehicleDriver(vehicle),'Reserved client did not become actual driver');
  check(vehicle.row[11]===String(game.vehicleDriver(vehicle).player.number),'Registry driver identity not shared');
  await wait(()=>browser.messages.some(m=>m.t==='veh'&&m.v[0]===registered&&m.v[13]?.[0]===87&&m.v[13][1]===(fromRight?41:40)),
    'Other socket lost the original sitter or received the wrong door action');
  const handoff=vehicle.trafficOrigin.release,ready=handoff.readyAt;
  const delayedEntrant=process.argv.includes('--delayed-entrant');
  if(delayedEntrant) {
    const before=browser.events.length;
    game.publishPopulation(ready,true);
    const released=[...game.population.actors.values()][0];
    check(!!released && vehicle.row[13]===null,'A driver exists both on the road and in the registered car');
    await wait(()=>browser.events.slice(before).some(e=>e.binary?.some(r=>r.tag===10)),'Released driver was not streamed');
    const events=browser.events.slice(before);
    const cleared=events.findIndex(e=>e.json?.t==='veh' && e.json.v[0]===registered && e.json.v[13]===null);
    const born=events.findIndex(e=>e.binary?.some(r=>r.tag===10 && r.payload.length>=25 && r.payload.readUInt16BE(4)===released.id));
    check(cleared>=0 && cleared<born,'The browser received the new pedestrian before the old seat was retired');
  }
  native.send({...drive,act:0});
  await wait(()=>browser.messages.some(m=>m.t==='veh'&&m.v[0]===registered&&m.v[11]&&m.v[13]===null),'Seated entrant did not retire the pulled-out sitter');
  // Observe the actual backend-to-planner boundary after a normal driving
  // report, retaining the production tick and existing socket ownership.
  const tick=game.traffic.tick;let observedObstacles;
  game.traffic.tick=function(now,observers,obstacles){observedObstacles=obstacles;return tick.call(this,now,observers,obstacles);};
  try{game.publishTraffic(Date.now(),true);}finally{game.traffic.tick=tick;}
  check(observedObstacles.filter(o=>o.id===410&&o.length===4&&o.width===2&&Math.abs(o.direction[0]+1)<.001&&Math.abs(o.direction[1])<.001).length===2,
   'Registered/driven vehicle obstacles lost prepared dimensions or wire heading');
  const parked={...near,x:near.x+1,heading:vehicle.row[6],pitch:0,roll:0,health:1000};
  native.send({t:'me',walking:true,vehicle:registered,car:vehicle.row[2],skin:7,...near,heading:0,parked,health:100});
  await wait(()=>!game.vehicleClaim(vehicle),'Normal exit retained driver ownership');
  check(vehicle.id===registered&&vehicle.row[11]===null&&Math.abs(vehicle.row[3]-parked.x)<.001,'Exit changed identity or lost final parked pose');
  check(Math.hypot(...handoff.feet.map((n,i)=>n-feet[i]))<.001,'Released driver used the moving or parked body');
  if(!delayedEntrant)game.publishPopulation(ready,true);
  const released=[...game.population.actors.values()][0];
  check(released.skin===87&&released.flags===1&&Math.hypot(...released.position.map((n,i)=>n-feet[i]))<.001,'New pedestrian did not preserve the expelled driver');
  check(!vehicle.trafficOrigin.release,'Published driver was scheduled again');
  await wait(()=>native.messages.some(m=>m.t==='driverFoot'),'Native handoff identity never arrived');
  const notice=native.messages.find(m=>m.t==='driverFoot');
  check(notice.id===released.id&&notice.skin===released.skin&&notice.seed===released.seed&&notice.vehicle===registered,'Native pedestrian mapped to the wrong driver');
  game.publishPopulation(ready+100,true);
  check(game.population.actors.size===1&&game.population.actors.get(released.id)===released,'Duplicate pedestrian after another publication');
  check(!browser.messages.some(m=>m.t==='driverFoot')&&native.messages.filter(m=>m.t==='driverFoot').length===1,'Leaked or repeated native-only handoff');
  browser.send({t:'jack',s:1,v:registered,request:14});
  await wait(()=>browser.messages.some(m=>m.t==='jack'&&m.request===14&&!m.ok),'Stale jack request reserved an empty taxi');
  check(!game.vehicleClaim(vehicle),'Rejected late jack acquired a seat');
  browser.send({t:'enter',v:registered,request:13});
  await wait(()=>browser.messages.some(m=>m.t==='enter'&&m.request===13&&m.ok),'Empty parked taxi re-entry failed');
  browser.send({...drive,act:1});
  await wait(()=>game.vehicleDriver(vehicle)&&game.vehicleDriver(vehicle)!==nativePeer,'Second driver never acquired the parked car');
  check(vehicle.row[13]===null,'Empty re-entry resurrected an ejected NPC');
  browser.send({t:'exit',v:registered,...parked});
  browser.send({t:'me',walking:true,vehicle:registered,car:vehicle.row[2],skin:7,...near,heading:0,parked});
  await wait(()=>!game.vehicleClaim(vehicle),'Second driver did not release the taxi');
  game.publishTraffic(Date.now(),true);
  await wait(()=>game.traffic.interest.has(nativePeer),'Second visible traffic lifetime missing before capability revocation');
  native.send({t:'hi',nativeInventory:true,inventoryAck:1,trafficProtocol:0});
  await wait(()=>!nativePeer.trafficEnabled,'Server did not revoke traffic capability');
  check(!game.traffic.interest.has(nativePeer),'Revoked capability retained server traffic interest');
  native.socket.close();await wait(()=>game.peers.size===1,'Disconnected driver peer retained');
  check(game.traffic.interest.size<=1,'Disconnected traffic interest leaked');
  game.publishTraffic(Date.now()+61000,true);
  check(!game.vehicles.has(registered),'Unobserved unclaimed traffic registry never retired');
  console.log('PASS actual traffic/backend two-WebSocket handoff '+checks+' checks; authored road/world, not rendered browser/native or retail acceptance');
 }finally{
  for(const client of clients)client.socket.close();for(const peer of game?.peers||[])peer.close();
  if(server)await new Promise(resolve=>server.close(resolve));
  if(game){clearInterval(game.tick);clearInterval(game.projectileTimer);game.flushSync();}
  fs.rmSync(temporary,{recursive:true,force:true});
 }
})().catch(error=>{console.error(error);process.exitCode=1;});
