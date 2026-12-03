// SPDX-License-Identifier: AGPL-3.0-only
'use strict';
// Independent self-host placement protocol. These are server admission rules,
// not a reconstruction of Rockstar's save/checkpoint or anti-cheat systems.
const DEFAULT_SPOT=Object.freeze([1480,-1738,13,0]);
const EAST_LOS_SANTOS_SPOT=Object.freeze([2046,-1613,12.3828125,0]);
function spawnForRegion(region){
  if(!region||region==='pershing-square')return DEFAULT_SPOT;
  if(region==='east-los-santos')return EAST_LOS_SANTOS_SPOT;
  throw new Error('ZGTA_SPAWN_REGION must be pershing-square or east-los-santos.');
}
const SOURCES=new Set(['spawn','respawn','home.enter','home.exit','home.visit','pilot','passenger']);
const key=v=>typeof v==='string'&&v.length>0&&v.length<=128;
const spot=v=>Array.isArray(v)&&v.length===4&&v.every(Number.isFinite)&&
  v.every(n=>Math.abs(n)<=1_000_000);
function record(value,kind){
  if(!value||typeof value!=='object'||Array.isArray(value)||!spot(value.spot)||
     !(value.home===null||key(value.home))||
     !(value.context===null||key(value.context))||
     !Number.isSafeInteger(value.updatedAt)||value.updatedAt<0||
     (kind==='intent'?!SOURCES.has(value.source):value.source!==kind))return null;
  return{spot:[...value.spot],home:value.home,source:value.source,
    context:value.context,updatedAt:value.updatedAt};
}
function normalize(value){
  if(!value||typeof value!=='object'||Array.isArray(value)||value.version!==1)
    return{version:1,foot:null,intent:null};
  const saved={version:1,foot:record(value.foot,'foot'),intent:record(value.intent,'intent')};
  const swim=record(value.swim,'swim');
  if(swim&&swim.home===null&&swim.context===null)saved.swim=swim;
  return saved;
}
const surfaceStroke = action => action===10 || action===11 || action===12;

function storeObservation(store,target){
  const kind=target.source, previous=store[kind];
  if(!store.intent && (kind==='swim'||!store.swim) && previous?.home===target.home &&
     previous.spot.every((n,i)=>Object.is(n,target.spot[i])))return false;
  store[kind]=target;
  store.intent=null;
  if(kind==='foot')delete store.swim;
  return true;
}

function create({isCurrent,validFoot,validTarget,validSwim=()=>false,spawnSpot=DEFAULT_SPOT,now=()=>Date.now()}={}){
  if(typeof isCurrent!=='function'||typeof validFoot!=='function'||typeof validTarget!=='function')
    throw new Error('Placement validation callbacks are required.');
  const current=peer=>!!(peer?.positionAckEnabled&&peer.inventoryAckEnabled&&peer.healthAckEnabled&&
    typeof peer.inventoryConnection==='string'&&isCurrent(peer));
  const admits=(player,value,intent)=>{
    if(!value)return false;
    try{
      if(intent)return !!validTarget(player,value);
      if(value.source==='swim')return !!validSwim(player,value);
      return !!validFoot(player,value);
    }catch{return false;}
  };
  function saved(player){
    const value=normalize(player.reconnectPlacement);player.reconnectPlacement=value;return value;
  }
  function select(player,allowSwim=false){
    const value=saved(player);
    if(admits(player,value.intent,true))return value.intent;
    if(allowSwim&&admits(player,value.swim,false))return value.swim;
    if(admits(player,value.foot,false))return value.foot;
    return{spot:[...spawnSpot],home:null,source:'spawn',context:null,updatedAt:now()};
  }
  function begin(peer){
    if(!current(peer))return null;
    if(peer.placementSession?.connection===peer.inventoryConnection)return hello(peer);
    const target=select(peer.player,true);
    peer.placementSession={connection:peer.inventoryConnection,revision:0,target,
      hello:{spot:[...target.spot],home:target.home,
        placement:{connection:peer.inventoryConnection,revision:0}}};
    peer.player.insideHome=target.home;
    return hello(peer);
  }
  function envelope(peer){
    const value=peer?.placementSession;
    if(!current(peer)||value?.connection!==peer.inventoryConnection)return null;
    return{connection:value.connection,revision:value.revision};
  }
  function hello(peer){
    const value=peer?.placementSession?.hello;
    return envelope(peer)&&value?{spot:[...value.spot],home:value.home,
      placement:{...value.placement}}:null;
  }
  function matches(peer,value){
    const expected=envelope(peer);
    return !!expected&&value!==null&&typeof value==='object'&&!Array.isArray(value)&&
      value.connection===expected.connection&&Number.isSafeInteger(value.revision)&&
      value.revision>=0&&value.revision===expected.revision;
  }
  function issue(peer,packet,{source,home=null,context=null}={}){
    const value=peer?.placementSession,expected=envelope(peer);
    const target=record({spot:[packet.x,packet.y,packet.z,packet.h*Math.PI/180],
      home,source,context,updatedAt:now()},'intent');
    if(!expected||!target||value.revision===Number.MAX_SAFE_INTEGER)
      throw new Error('Invalid or exhausted placement session. Reconnect before teleporting.');
    // Persistent intent is committed before the wire command. A queued old
    // position can never replace it just because the client has not read it.
    const store=saved(peer.player);store.intent=target;delete store.swim;
    value.revision++;value.target=target;
    return{...packet,placement:envelope(peer)};
  }
  function canIssue(peer){
    return !!envelope(peer)&&peer.placementSession.revision<Number.MAX_SAFE_INTEGER;
  }
  function observe(peer,state){
    if(!matches(peer,state?.placement)||peer.player.health<=0||state.walking!==true||
       state.driving===true||state.passenger===true||state.riding||state.on||
       state.air===true||state.crouch===true||
       ![state.x,state.y,state.z,state.heading].every(Number.isFinite))return false;
    const action=state.act??0;
    const surfaceSwim=surfaceStroke(action);
    if(!surfaceSwim&&action!==0)return false;
    if(surfaceSwim&&(state.vehicle||peer.player.insideHome))return false;
    const kind=surfaceSwim?'swim':'foot';
    const target=record({spot:[state.x,state.y,state.z,state.heading],
      home:peer.player.insideHome||null,source:kind,context:null,updatedAt:now()},kind);
    if(!admits(peer.player,target,false))return false;
    if(!storeObservation(saved(peer.player),target))return false;
    peer.placementSession.target=target;
    return true;
  }
  return{begin,hello,envelope,matches,issue,canIssue,observe,select,snapshot:saved};
}
// Browser recovery is a distinct, explicitly negotiated admission policy.
const browserSources=new Set(['spawn','respawn','home.enter','home.exit','home.visit','pilot','passenger']);
const browserEnvelope=v=>v&&typeof v==='object'&&!Array.isArray(v)&&typeof v.connection==='string'&&
  /^[A-Za-z0-9_-]{24}$/.test(v.connection)&&Number.isSafeInteger(v.revision)&&v.revision>=0;
function createBrowser({isCurrent,select,validFoot,validSwim=()=>false,now=()=>Date.now(),nonce=()=>require('node:crypto').randomBytes(18).toString('base64url')}={}){
  const current=peer=>!!(peer?.browserRecoveryEnabled&&isCurrent(peer)&&peer.browserPlacement);
  const state=peer=>current(peer)?peer.browserPlacement:null;
  function view(peer){const s=state(peer);return s?{connection:s.connection,revision:s.revision}:null;}
  function begin(peer){
    if(peer.browserPlacement)return view(peer);
    const target=select(peer.player,peer.browserSwimRecovery===true),connection=nonce();
    if(!browserEnvelope({connection,revision:0}))throw Error('Invalid browser placement namespace.');
    peer.browserPlacement={connection,revision:0,target,applied:false,retries:0};
    peer.player.insideHome=target.home;return view(peer);
  }
  function matches(peer,value){const expected=view(peer);return !!expected&&browserEnvelope(value)&&
    value.connection===expected.connection&&value.revision===expected.revision;}
  function packet(peer){const s=state(peer);if(!s||peer.player.health<=0)return null;
    return{t:'tp',x:s.target.spot[0],y:s.target.spot[1],z:s.target.spot[2],
      h:s.target.spot[3]*180/Math.PI,g:s.target.source==='swim'?0:1,browserPlacement:view(peer),
      ...(s.target.source==='swim'?{surfaceSwim:1}:{})};}
  function issue(peer,wire,{source,home=null,context=null}={}){
    const s=state(peer);
    if(!s||s.revision===Number.MAX_SAFE_INTEGER||!browserSources.has(source)||
      ![wire.x,wire.y,wire.z,wire.h].every(Number.isFinite))throw Error('Invalid browser placement.');
    const intent={spot:[wire.x,wire.y,wire.z,wire.h*Math.PI/180],home,context,source,updatedAt:now()};
    const saved=normalize({version:1,intent});
    if(!saved.intent)throw Error('Invalid browser placement target.');
    peer.player.reconnectPlacement=normalize(peer.player.reconnectPlacement);
    peer.player.reconnectPlacement.intent=saved.intent;
    delete peer.player.reconnectPlacement.swim;
    s.target=saved.intent;s.revision++;s.applied=false;s.retries=0;
    return{...wire,browserPlacement:view(peer)};
  }
  function reportedFoot(peer,report){
    if(!matches(peer,report?.browserPlacement)||peer.player.health<=0||report.walking!==true||
      report.driving===true||report.passenger===true||report.riding||report.on||report.vehicle||
      !Number.isFinite(report.health)||report.health<=0||report.air===true||
      ![report.x,report.y,report.z,report.heading].every(Number.isFinite))return null;
    return {spot:[report.x,report.y,report.z,report.heading],home:peer.player.insideHome||null,
      context:null,source:'foot',updatedAt:now()};
  }
  function foot(peer,report){
    const target=reportedFoot(peer,report);if(!target)return null;
    try{
      if(peer.browserSwimRecovery && surfaceStroke(report.act) && report.crouch!==true){
        if(target.home!==null)return null;
        target.source='swim';
        return validSwim(peer.player,target)?target:null;
      }
      return validFoot(peer.player,target)?target:null;
    }catch{return null;}
  }
  function nearTarget(s,target){
    // Independent bounded arrival policy, not an original-game movement constant.
    return Math.hypot(target.spot[0]-s.target.spot[0],target.spot[1]-s.target.spot[1])<=2&&
      Math.abs(target.spot[2]-s.target.spot[2])<=3;
  }
  function canAdmit(peer,report){
    const s=state(peer),target=foot(peer,report);
    return !!s && !!target && ((s.target.source==='swim')===(target.source==='swim')) && nearTarget(s,target);
  }
  function retryArrival(peer,report){
    const s=state(peer),target=reportedFoot(peer,report);
    if(!s||s.applied||!target||s.retries>=3||!nearTarget(s,target))return false;
    s.retries++;return true;
  }
  function observe(peer,report){
    const s=state(peer),target=foot(peer,report);if(!s||!target||(!s.applied&&!canAdmit(peer,report)))return false;
    const saved=normalize(peer.player.reconnectPlacement);s.changed=false;
    if(target.source==='swim' || (report.crouch!==true && (report.act??0)===0)){
      s.changed=storeObservation(saved,target);
      if(s.changed)peer.player.reconnectPlacement=saved;
    }
    s.applied=true;return true;
  }
  return{begin,view,matches,packet,issue,canAdmit,retryArrival,observe,state};
}

module.exports={DEFAULT_SPOT,spawnForRegion,normalize,create,createBrowser};
