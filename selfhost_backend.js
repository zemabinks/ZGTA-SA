// An independent, local-only starting point for the archived browser client.
// This intentionally implements a small, documented part of the live protocol.
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const OptionalDiscord = require('./optional_discord');
const weaponInventory = require('./weapon_inventory');
const worldCollision = require('./world_collision');
const LocalProjectiles = require('./local_projectiles');
const PlayerPlacement = require('./player_placement');
let meleeProfiles=[];
try {meleeProfiles=JSON.parse(fs.readFileSync(path.join(__dirname,'local-only/native/melee.json'),'utf8')).weapons;}
catch(error){if(error.code!=='ENOENT')console.error('Could not load melee profiles:',error.message);}
const parriesMelee=weaponInventory.createParry(meleeProfiles);
// Optional imported geometry enables this core feature. Source-only/older
// installations continue running without claiming coupling support.
let couplingCatalog=null;
try {couplingCatalog=JSON.parse(fs.readFileSync(path.join(__dirname,'local-only/selfhost/coupling-catalog.json'),'utf8'));}
catch(error){if(error.code!=='ENOENT')console.error('Could not load coupling geometry:',error.message);}
const VehicleCoupling=couplingCatalog ? require('./vehicle_coupling'):null;
// Exact seat indices from the existing owner-local bv/DFF preparation. A
// missing/invalid model does not silently become a four-seat car.
const passengerSeats=new Map();
try {
  const file=path.join(__dirname,'local-only/site/game/native/riders.json');
  if(fs.statSync(file).size>2*1024*1024)throw Error('Seat catalog exceeds2MiB');
  const catalog=JSON.parse(fs.readFileSync(file,'utf8'));
  if(catalog.version!==2 || !catalog.models || Object.keys(catalog.models).length>1024)
    throw Error('Invalid seat catalog');
  for(const [model,definition] of Object.entries(catalog.models)) {
    if(!/^\d{1,6}$/.test(model) || !Array.isArray(definition.seats) || definition.seats.length>16 ||
       !definition.seats.every(seat=>Array.isArray(seat.at)&&seat.at.length===3&&
         seat.at.every(value=>Number.isFinite(value)&&Math.abs(value)<=100)))continue;
    passengerSeats.set(Number(model),definition.seats.length);
  }
} catch(error) {if(error.code!=='ENOENT')console.error('Could not load exact vehicle seats:',error.message);}

const MAX_FRAME = 64 * 1024;
const MAX_PEERS = 32;
const MAX_CASH = 100000000;
const RESPRAY_COST = 120;
const DISCORD_BONUS = 500;
const SUPPLIES = Object.freeze([
  {id: 'repair_kit', name: 'Repair kit', price: 125, capacity: 5},
  {id: 'paint_can', name: 'Paint can', price: 100, capacity: 5},
]);
const MISSION_RADIUS = 12;
const TAXI_STREAK_WINDOW_MS = 600000;
const TAXI_CLEAN_BONUS = 75;
const TAXI_QUICK_BONUS = 50;
const TAXI_STREAK_BONUS = 50;
const TAXI_CABS = Object.freeze([
  {model: 420, name: 'Taxi', level: 1, premium: 0, car: '420.6.1.0.'},
  {model: 438, name: 'Cabbie', level: 8, premium: 75, car: '438.6.1.0.'},
  {model: 409, name: 'Limousine', level: 20, premium: 200, car: '409.1.1.0.'},
]);
const MECHANIC_STAGES = Object.freeze(['engine', 'tyres', 'bodywork']);
const MECHANIC_STAGE_MS = 3000;
const TIME_TRIAL_MS = 180000;
const PATROL_MS = 240000;
const PIZZA_MS = 360000;
const TRUCKER_MS = 420000;
const PILOT_MS = 600000;
const PILOT_SMOOTH_BONUS = 150;
const PILOT_EARLY_BONUS = 100;
const PILOT_STREAK_BONUS = 500;
const FIRE_MS = 480000;
const FIRE_OFFSETS = Object.freeze([[0, 0], [18, 0], [-18, 0]]);
const HEIST_MS = 600000;
const HEIST_COOLDOWN_MS = 300000;
const HEIST_CREW_BONUS = 200;
const CONVOY_BONUS = 100;
const CONVOY_RADIUS = 80;
const CAR_THEFT_MS = 300000;
const MULTIPLAYER_RACE_MS = 300000;
const WANTED_DECAY_MS = 120000;
const PASSIVE_WAIT_MS = 120000;
const PARTY_INVITE_MS = 60000;
const PARTY_LIMIT = 4;
const TURF_CAPTURE_MS = 30000;
const GANG_SWITCH_MS = 600000;
const GANGS = Object.freeze([
  {id: 'green', name: 'Green Crew'},
  {id: 'violet', name: 'Violet Crew'},
  {id: 'gold', name: 'Gold Crew'},
]);
const TURFS = Object.freeze(['elcorona', 'willowfield', 'jefferson']);
const DISCOVERY_IDS = Object.freeze(['elcorona', 'willowfield', 'jefferson',
  'santamaria', 'mulholland', 'hashbury', 'queens', 'calton',
  'clownspocket', 'creek', 'fortcarson', 'angelpine']);
const DISCOVERY_PAY = 75;
const DISCOVERY_XP = 20;
const DISCOVERY_FINISH_PAY = 500;
const DISCOVERY_FINISH_XP = 100;
const WEAPON_DAMAGE = Object.freeze({0: 8, 1: 10, 2: 14, 3: 14, 4: 25,
  5: 16, 6: 18, 7: 20, 8: 18, 9: 30, 22: 18, 23: 20, 24: 40,
  25: 35, 26: 28, 27: 32, 28: 12, 29: 18, 30: 24, 31: 24,
  32: 14, 33: 36, 34: 70});
// Public stream geometry/cadence, independent self-host damage policy. The
// public client requests hit(...,1,weapon); private/retail damage is unknown.
// Extinguisher only suppresses existing fires; it never damages pedestrians.
const AREA_EFFECTS = Object.freeze({37:{range:5.1,damage:1},41:{range:6.1,damage:1},42:{range:10.1,damage:0}});
const AREA_HIT_MS=300, AREA_EVIDENCE_MS=350;
const JOBS = Object.freeze([
  {id: 'courier', name: 'Courier', pay: 250, distance: 38},
  {id: 'taxi', name: 'Taxi', pay: 300, distance: 48},
  {id: 'mechanic', name: 'Mechanic', pay: 350, distance: 55},
  {id: 'medic', name: 'Medic', pay: 350, distance: 55},
  {id: 'trial', name: 'Street time trial', pay: 450, distance: 75},
  {id: 'patrol', name: 'Police patrol', pay: 400, distance: 75},
  {id: 'pizza', name: 'Pizza delivery', pay: 400, distance: 75},
  {id: 'trucker', name: 'Freight delivery', pay: 500, distance: 90},
  {id: 'pilot', name: 'Pilot flight', pay: 700, distance: 120},
  {id: 'fire', name: 'Fire response', pay: 650, distance: 100},
  {id: 'heist', name: 'Getaway heist', pay: 900, distance: 100},
  {id: 'carthief', name: 'Getaway car', pay: 550, distance: 65},
]);
const CATALOG_FILE = path.join(__dirname, 'local-only', 'selfhost', 'client-catalog.json');
let clientCatalog = {vehicles: [], homes: []};
try { clientCatalog = JSON.parse(fs.readFileSync(CATALOG_FILE, 'utf8')); }
catch (error) { if (error.code !== 'ENOENT') console.error('Could not load local client catalog:', error.message); }
// Prepare polygon bounds once. Movement and oxygen updates query this table
// repeatedly for each online player.
function prepareWater(rows) {
  const table=[];
  for (const record of rows) {
    const row = Array.isArray(record) ? record : record?.vertices;
    if (!Array.isArray(row) || ![9,12].includes(row.length) || !row.every(Number.isFinite)) continue;
    const points=Array.from({length:row.length/3},(_,n)=>row.slice(n*3,n*3+3));
    const xs=points.map(p=>p[0]), ys=points.map(p=>p[1]);
    const minX=Math.min(...xs),maxX=Math.max(...xs),minY=Math.min(...ys),maxY=Math.max(...ys);
    const shallow = typeof record.shallow === 'boolean' ? record.shallow :
      Math.min(...points.map(p=>p[2]))>1 && maxX-minX<=40 && maxY-minY<=40;
    table.push({points,minX,maxX,minY,maxY,drop:shallow?6:200});
  }
  return table;
}
const originalExteriorWater = process.env.ZGTA_WATER_DATA
  ? prepareWater(require('./original_water').loadExteriorRows(process.env.ZGTA_WATER_DATA, {withFlags:true})) : null;
let waterPolygons = [];
try { waterPolygons = prepareWater(JSON.parse(fs.readFileSync(path.join(__dirname, 'local-only/site/game/world/index.json'), 'utf8')).water || []); }
catch (error) { if (error.code !== 'ENOENT') console.error('Could not load water geometry:', error.message); }
function waterHeight(x, y, z, polygons = waterPolygons) {
  if (Math.abs(x) > 3000 || Math.abs(y) > 3000) return 0;
  let highest = null;
  for (const {points,minX,maxX,minY,maxY,drop} of polygons) {
    if (x < minX || x > maxX || y < minY || y > maxY) continue;
    let surface;
    if (points.length === 4) {
      const u = (x-points[0][0])/(points[1][0]-points[0][0]);
      const v = (y-points[0][1])/(points[2][1]-points[0][1]);
      surface = (points[0][2]*(1-u)+points[1][2]*u)*(1-v)+(points[2][2]*(1-u)+points[3][2]*u)*v;
    } else {
      const [a,b,c] = points;
      const den = (b[1]-c[1])*(a[0]-c[0])+(c[0]-b[0])*(a[1]-c[1]);
      const u = ((b[1]-c[1])*(x-c[0])+(c[0]-b[0])*(y-c[1]))/den;
      const v = ((c[1]-a[1])*(x-c[0])+(a[0]-c[0])*(y-c[1]))/den;
      if (u < 0 || v < 0 || u+v > 1) continue;
      surface = u*a[2]+v*b[2]+(1-u-v)*c[2];
    }
    if (Number.isFinite(surface) && surface-z <= drop && (highest === null || surface > highest)) highest = surface;
  }
  return highest;
}
const STARTER_CARS = [
  {model: 410, name: 'Manana', price: 500, car: '410.52.39.0.', source: 'starter'},
  {model: 400, name: 'Landstalker', price: 900, car: '400.52.39.0.', source: 'starter'},
  {model: 560, name: 'Sultan', price: 2500, car: '560.52.39.0.', source: 'starter'},
];
const starterModels = new Set(STARTER_CARS.map(car => car.model));
const CAR_CATALOG = Object.freeze([...STARTER_CARS, ...(clientCatalog.vehicles || [])
  .filter(item => Number.isInteger(item.model) && Number.isSafeInteger(item.price) && item.price > 0 &&
    Array.isArray(item.dealers) && item.dealers.length > 0 &&
    ['car', 'bike', 'bicycle', 'quad', 'plane', 'helicopter'].includes(item.type) &&
    !starterModels.has(item.model))
  .map(item => ({model: item.model, name: String(item.name).slice(0, 80), price: item.price,
    car: `${item.model}.${Number.isInteger(item.colors?.[0]) ? item.colors[0] : 1}.` +
      `${Number.isInteger(item.colors?.[1]) ? item.colors[1] : 1}.0.`,
    type: item.type, dealers: item.dealers, source: 'archived'}))]);
const PILOT_AIRCRAFT = Object.freeze([
  {model: 593, name: 'Dodo', level: 1, premium: 0, radius: 70},
  {model: 511, name: 'Beagle', level: 4, premium: 150, radius: 75},
  {model: 487, name: 'Maverick', level: 8, premium: 300, radius: 70},
  {model: 519, name: 'Shamal', level: 12, premium: 500, radius: 85},
  {model: 553, name: 'Nevada', level: 18, premium: 650, radius: 95},
  {model: 417, name: 'Leviathan', level: 24, premium: 800, radius: 80},
  {model: 577, name: 'AT-400', level: 30, premium: 1200, radius: 130},
  {model: 592, name: 'Andromada', level: 40, premium: 1500, radius: 140},
]);
function pilotAircraft(model) { return PILOT_AIRCRAFT.find(item => item.model === model); }
function pilotLevel(player) { return Math.min(50, 1 + Math.floor((player.pilotFlights || 0) / 3)); }
function taxiCab(model) { return TAXI_CABS.find(item => item.model === model); }
function taxiLevel(player) { return Math.min(50, 1 + Math.floor((player.taxiFares || 0) / 3)); }
const HOME_CATALOG = Object.freeze([
  {id: 'starter', name: 'Starter apartment', price: 1500, source: 'starter'},
  {id: 'loft', name: 'City loft', price: 5000, source: 'starter'},
  ...(clientCatalog.homes || [])
    .filter(item => typeof item.key === 'string' && Number.isSafeInteger(item.price) && item.price > 0 &&
      Array.isArray(item.out) && item.out.length === 4 && item.out.every(Number.isFinite))
    .map(item => ({id: item.key, name: String(item.name).slice(0, 80), price: item.price,
      city: String(item.city || '').slice(0, 8), tier: String(item.tier || '').slice(0, 20),
      kind: String(item.kind || '').slice(0, 24),
      out: item.out, source: 'archived'})),
]);
// Local pilot routes begin on the visible runways, rather than at dealership
// doors. These points were checked against the archived map and SCL2 ground.
const PILOT_RUNWAYS = Object.freeze({
  ls: [1570, -2460, 12.55, Math.PI / 2],
  sf: [-1700, -200, 13.15, 0.69],
  lv: [1492, 1250, 9.82, 0],
  vm: [320, 2512, 15.56, 3 * Math.PI / 2],
});
const AIRPORTS = Object.freeze((clientCatalog.dealers || [])
  .filter(item => typeof item.key === 'string' && typeof item.air === 'string' &&
    Array.isArray(item.stand) && item.stand.length === 3 && item.stand.every(Number.isFinite))
  .map(item => ({id: item.air, dealer: item.key,
    name: String(item.name).slice(0, 80), stand: item.stand,
    runway: PILOT_RUNWAYS[item.air] || [...item.stand, 0]})));
const GROUND_DEALERS = Object.freeze((clientCatalog.dealers || [])
  .filter(item => typeof item.key === 'string' && !item.air &&
    Array.isArray(item.stand) && item.stand.length === 3 && item.stand.every(Number.isFinite))
  .map(item => ({id: item.key, name: String(item.name).slice(0, 80), stand: item.stand})));
function airportAt(id) { return AIRPORTS.find(airport => airport.id === id); }
function isAircraft(car) { return car?.type === 'plane' || car?.type === 'helicopter'; }
function nearestGroundDealer(pos) {
  if (!pos) return null;
  return GROUND_DEALERS.slice().sort((a, b) =>
    Math.hypot(pos.x - a.stand[0], pos.y - a.stand[1]) -
    Math.hypot(pos.x - b.stand[0], pos.y - b.stand[1]))[0] || null;
}
function groundDealerFor(pos, car) {
  if (!pos || !car?.dealers) return null;
  return GROUND_DEALERS.find(dealer => car.dealers.includes(dealer.id) &&
    Math.hypot(pos.x - dealer.stand[0], pos.y - dealer.stand[1]) <= 100) || null;
}
function nearestHangar(pos, car) {
  if (!pos) return null;
  return AIRPORTS.filter(airport => !car || car.dealers?.includes(airport.dealer))
    .sort((a, b) => Math.hypot(pos.x - a.stand[0], pos.y - a.stand[1]) -
      Math.hypot(pos.x - b.stand[0], pos.y - b.stand[1]))[0] || null;
}
function hangarFor(pos, car) {
  const hangar = nearestHangar(pos, car);
  return hangar && Math.hypot(pos.x - hangar.stand[0], pos.y - hangar.stand[1]) <= 100 ?
    hangar : null;
}
const STATE_FILE = path.join(__dirname, 'local-only', 'selfhost', 'players.json');
const DISCORD_CONFIG_FILE = path.join(__dirname, 'local-only', 'selfhost', 'discord-oauth.json');
let discordConfig = {};
try { discordConfig = JSON.parse(fs.readFileSync(DISCORD_CONFIG_FILE, 'utf8')); }
catch (error) { if (error.code !== 'ENOENT') throw error; }
const COOKIE = 'zgta_local';
const COOKIE_MAX_AGE = 365 * 24 * 60 * 60;
const JOIN_CODE = process.env.ZGTA_JOIN_CODE || (process.env.ZGTA_JOIN_CODE_FILE
  ? fs.readFileSync(process.env.ZGTA_JOIN_CODE_FILE, 'utf8').trim() : '');
if (JOIN_CODE && JOIN_CODE.length < 12) throw new Error('ZGTA_JOIN_CODE must be at least 12 characters.');
const ACCESS_TOKEN = JOIN_CODE ? crypto.createHmac('sha256', JOIN_CODE).update('ZGTA:SA local access v1').digest('hex') : '';

function json(res, status, body) {
  const data = Buffer.from(JSON.stringify(body));
  res.writeHead(status, {'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': data.length, 'Cache-Control': 'no-store'});
  res.end(data);
}

function readBody(req, limit = 16 * 1024) {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks = [];
    req.on('data', chunk => {
      size += chunk.length;
      if (size > limit) { reject(new Error('Request too large')); req.destroy(); }
      else chunks.push(chunk);
    });
    req.on('end', () => {
      try { resolve(JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}')); }
      catch { reject(new Error('Invalid JSON')); }
    });
    req.on('error', reject);
  });
}

function cookieId(req) {
  const match = /(?:^|;\s*)zgta_local=([0-9a-f]{32})(?:;|$)/.exec(req.headers.cookie || '');
  return match ? match[1] : null;
}

function safeName(value) {
  return String(value || '').trim().replace(/[^\p{L}\p{N} _.-]/gu, '').slice(0, 24);
}

function finite(value, fallback = 0) { return Number.isFinite(value) ? value : fallback; }
// The tp wire heading is degrees. Vehicle/runway headings are radians;
// imported home exterior/interior headings are already degrees.
function tpHeadingFromRadians(value) { return value * 180 / Math.PI; }
function limited(value, limit, fallback = 0) {
  return Number.isFinite(value) ? Math.max(-limit, Math.min(limit, value)) : fallback;
}
function rounded(value, fallback = 0) { return Math.round(finite(value, fallback) * 1000) / 1000; }
function money(value) { return Number.isSafeInteger(value) ? Math.max(0, Math.min(MAX_CASH, value)) : 0; }
function savedSupplies(value) {
  return Object.fromEntries(SUPPLIES.map(item => [item.id,
    Math.max(0, Math.min(item.capacity, Math.floor(finite(value?.[item.id]))))]));
}
function homeAt(id) { return HOME_CATALOG.find(home => home.id === id && home.out); }
function taxiQuickWindow(job) {
  const pickup = homeAt(job?.pickupHome), drop = homeAt(job?.drop);
  return pickup && drop ? Math.max(60000, Math.min(240000,
    Math.round(Math.hypot(pickup.out[0] - drop.out[0],
      pickup.out[1] - drop.out[1]) / 12) * 1000)) : 60000;
}
function fireSpot(job) {
  const home = homeAt(job?.incidentHome);
  const offset = FIRE_OFFSETS[job?.index];
  return home && offset ? [home.out[0] + offset[0], home.out[1] + offset[1], home.out[2]] : null;
}
function advanceFireSpot(fire) {
  fire.index++;
  if (fire.index===FIRE_OFFSETS.length) {fire.stage='rescue';return 'All fires are out. Get out and rescue the person near the call location.';}
  return `Fire ${fire.index}/${FIRE_OFFSETS.length} out. Move to the next fire spot.`;
}
function areaCylinder(origin,direction,point,range,radius) {
  const offset=point.map((n,i)=>n-origin[i]),along=offset.reduce((sum,n,i)=>sum+n*direction[i],0);
  return along>=0 && along<=range && Math.hypot(...offset.map((n,i)=>n-along*direction[i]))<=radius;
}
function nearestHome(pos, minimum = 120, excluded = []) {
  return HOME_CATALOG.filter(home => home.out && !excluded.includes(home.id) &&
    Math.hypot(home.out[0] - pos.x, home.out[1] - pos.y) >= minimum)
    .sort((a, b) => Math.hypot(a.out[0] - pos.x, a.out[1] - pos.y) -
      Math.hypot(b.out[0] - pos.x, b.out[1] - pos.y))[0];
}
function missionId() { return `mission-${crypto.randomBytes(8).toString('hex')}`; }
function validMissionId(value) { return /^mission-[0-9a-f]{16}$/.test(value || ''); }
function savedGarage(value, cars) {
  return cars.map((_, slot) => {
    const item = Array.isArray(value) ? value[slot] : null;
    const position = Array.isArray(item?.position) && item.position.length === 4 &&
      item.position.every(Number.isFinite) && Math.abs(item.position[0]) <= 6000 &&
      Math.abs(item.position[1]) <= 6000 && item.position[2] >= -200 &&
      item.position[2] <= 1000 ? item.position.map(rounded) : null;
    const paint = Array.isArray(item?.paint) && item.paint.length === 2 &&
      item.paint.every(color => Number.isInteger(color) && color >= 0 && color <= 127) ?
      item.paint : null;
    return {health: Math.max(0, Math.min(1000, Math.round(finite(item?.health, 1000)))),
      damage: typeof item?.damage === 'string' ? item.damage.slice(0, 512) : '',
      pitch:rounded(item?.pitch),roll:rounded(item?.roll),
      work:Math.round(Math.max(0,Math.min(2500,finite(item?.work)))),
      active: item?.active === true && !!position, position, paint,
      parkedHome: homeAt(item?.parkedHome) ? item.parkedHome : null};
  });
}
// Independent persistence of an admitted mission BODY, never its occupant or
// a driver's queued actions. The exact current factory code is checked again
// when the task reconstructs its vehicle after loading. The angle bound uses
// the existing placement-record numeric domain; it is a persistence sanity
// bound, not a retail steering/rotation limit or a suspension adjustment.
function savedMissionVehicle(value,job,code=null) {
  if(!job?.vehicleId||!validMissionId(job.vehicleId)||!value||value.version!==1||
     value.id!==job.vehicleId||value.job!==job.id||typeof value.code!=='string'||
     !value.code.length||value.code.length>64||(code!==null&&value.code!==code)||
     !Array.isArray(value.pose)||value.pose.length!==6||!value.pose.every(Number.isFinite)||
     Math.abs(value.pose[0])>6000||Math.abs(value.pose[1])>6000||value.pose[2]< -200||value.pose[2]>1000||
     value.pose.slice(3).some(angle=>Math.abs(angle)>1_000_000)||
     !Number.isInteger(value.health)||value.health<0||value.health>1000||
     typeof value.damage!=='string'||value.damage.length>512||
     !Number.isInteger(value.work)||value.work<0||value.work>2500)return null;
  return{version:1,job:job.id,id:job.vehicleId,code:value.code,pose:[...value.pose],
    health:value.health,damage:value.damage,work:value.work};
}
function repairCost(entry) {
  return entry.health >= 1000 && !entry.damage ? 0 :
    Math.max(50, Math.ceil((1000 - entry.health) / 5));
}
function savedJob(value) {
  if (!value || !JOBS.some(job => job.id === value.id) ||
      !Number.isFinite(value.started) || Date.now() - value.started >= 86400000) return null;
  if (value.id === 'patrol' && Date.now() - value.started > PATROL_MS) return null;
  if (value.id === 'pizza' && Date.now() - value.started > PIZZA_MS) return null;
  if (value.id === 'trucker' && Date.now() - value.started > TRUCKER_MS) return null;
  if (value.id === 'pilot' && Date.now() - value.started > PILOT_MS) return null;
  if (value.id === 'fire' && Date.now() - value.started > FIRE_MS) return null;
  if (value.id === 'heist' && Date.now() - value.started > HEIST_MS) return null;
  if (value.id === 'pilot' && value.mode === 'flight') {
    const model = value.model === undefined ? 593 : value.model;
    if (!airportAt(value.from) || !airportAt(value.to) || value.from === value.to ||
        !validMissionId(value.vehicleId) || !pilotAircraft(model) ||
        !['takeoff', 'landing'].includes(value.stage)) return null;
    return {id: value.id, mode: 'flight', from: value.from, to: value.to,
      vehicleId: value.vehicleId, model, stage: value.stage, landingSince: null,
      minHealth: Math.max(0, Math.min(1000, finite(value.minHealth, 1000))),
      reportedHealth: value.reportedHealth === true,
      started: value.started};
  }
  if (value.id === 'pilot') return null;
  if (value.id === 'fire' && value.mode === 'fire') {
    if (!homeAt(value.incidentHome) || !validMissionId(value.vehicleId) ||
        !Array.isArray(value.station) || value.station.length !== 3 ||
        !value.station.every(Number.isFinite) ||
        !['respond', 'extinguish', 'rescue'].includes(value.stage) ||
        !Number.isInteger(value.index) || value.index < 0 || value.index > FIRE_OFFSETS.length ||
        (value.stage === 'rescue' && value.index !== FIRE_OFFSETS.length) ||
        (value.stage === 'extinguish' && value.index >= FIRE_OFFSETS.length)) return null;
    return {id: value.id, mode: 'fire', incidentHome: value.incidentHome,
      vehicleId: value.vehicleId, station: value.station, stage: value.stage,
      index: value.index, started: value.started};
  }
  if (value.id === 'fire') return null;
  if (value.id === 'heist' && value.mode === 'heist') {
    if (!homeAt(value.site) || !homeAt(value.drop) || value.site === value.drop ||
        !validMissionId(value.vehicleId) ||
        !Array.isArray(value.station) || value.station.length !== 3 ||
        !value.station.every(Number.isFinite) ||
        !['plan', 'escape'].includes(value.stage)) return null;
    return {id: value.id, mode: 'heist', site: value.site, drop: value.drop,
      station: value.station, vehicleId: value.vehicleId, stage: value.stage,
      crewIds: [...new Set(Array.isArray(value.crewIds) ? value.crewIds.filter(id =>
        typeof id === 'string' && /^[0-9a-f]{32}$/.test(id)).slice(0, 3) : [])],
      started: value.started};
  }
  if (value.id === 'heist') return null;
  if (['courier', 'taxi', 'medic', 'carthief', 'trucker'].includes(value.id) && value.mode === 'route') {
    if ((value.id === 'courier' && (!Array.isArray(value.pickup) || value.pickup.length !== 2 ||
        !value.pickup.every(Number.isFinite))) ||
        (value.id !== 'courier' && !homeAt(value.pickupHome)) ||
        (value.id !== 'medic' && !homeAt(value.drop)) ||
        (value.id === 'medic' && (!Array.isArray(value.station) || value.station.length !== 3 ||
          !value.station.every(Number.isFinite) || !validMissionId(value.vehicleId))) ||
        (value.id === 'taxi' && (!Array.isArray(value.station) || value.station.length !== 3 ||
          !value.station.every(Number.isFinite) || !validMissionId(value.vehicleId))) ||
        (value.id === 'carthief' && !validMissionId(value.vehicleId)) ||
        (value.id === 'trucker' && (!validMissionId(value.vehicleId) ||
          !Array.isArray(value.station) || value.station.length !== 3 ||
          !value.station.every(Number.isFinite))) ||
        !['pickup', 'delivery'].includes(value.stage)) return null;
    return {id: value.id, mode: 'route',
      ...(value.id === 'courier' ? {pickup: value.pickup} : {pickupHome: value.pickupHome}),
      ...(value.id === 'medic' ? {station: value.station, vehicleId: value.vehicleId} : {drop: value.drop}),
      ...(value.id === 'taxi' ? {station: value.station, vehicleId: value.vehicleId,
        model: taxiCab(value.model)?.model || 420,
        shiftFares: Math.max(0, Math.min(999, Math.floor(finite(value.shiftFares)))),
        pickedUpAt: value.stage === 'delivery' && Number.isFinite(value.pickedUpAt) ?
          Math.max(value.started, value.pickedUpAt) : null,
        minHealth: Math.max(0, Math.min(1000, finite(value.minHealth, 1000))),
        reportedHealth: value.reportedHealth === true} : {}),
      ...(value.id === 'carthief' ? {vehicleId: value.vehicleId} : {}),
      ...(value.id === 'trucker' ? {vehicleId: value.vehicleId, station: value.station,
        bonusAwarded: value.bonusAwarded === true} : {}),
      stage: value.stage, started: value.started};
  }
  if (value.id === 'mechanic' && value.mode === 'service') {
    if (!homeAt(value.targetHome) || !validMissionId(value.vehicleId)) return null;
    return {id: value.id, mode: 'service', targetHome: value.targetHome,
      vehicleId: value.vehicleId,
      repairStep: Number.isInteger(value.repairStep) && value.repairStep >= 0 &&
        value.repairStep <= MECHANIC_STAGES.length ? value.repairStep : 0,
      repairProgress: Math.max(0, Math.min(MECHANIC_STAGE_MS - 1,
        finite(value.repairProgress))),
      started: value.started};
  }
  if (['trial', 'patrol', 'pizza'].includes(value.id) && value.mode === 'checkpoints') {
    if (!Array.isArray(value.points) || value.points.length !== 3 ||
        !value.points.every(homeAt) || new Set(value.points).size !== 3 ||
        !Number.isInteger(value.index) || value.index < 0 || value.index > 2 ||
        (['patrol', 'pizza'].includes(value.id) && (!validMissionId(value.vehicleId) ||
          !Array.isArray(value.station) || value.station.length !== 3 ||
          !value.station.every(Number.isFinite)))) return null;
    return {id: value.id, mode: 'checkpoints', points: value.points,
      index: value.index, started: value.started,
      ...(['patrol', 'pizza'].includes(value.id) ?
        {vehicleId: value.vehicleId, station: value.station} : {})};
  }
  const goal = JOBS.find(job => job.id === value.id).distance;
  return {id: value.id, goal, progress: Math.max(0, Math.min(goal,
    finite(value.progress))), started: value.started};
}

class LocalGame {
  get requiresJoinCode() { return !!JOIN_CODE; }

  constructor() {
    this.discord = new OptionalDiscord(discordConfig);
    this.players = new Map();
    this.peers = new Set();
    this.vehicles = new Map();
    // A claim refers to this particular vehicle object and transport peer;
    // neither an account number nor a reused wire ID grants driving rights.
    this.vehicleClaims = new Map();
    this.trafficDoorRequests = new Map();
    // Bind accepted foot stand-ins to their exact registered vehicle object.
    // A weak key releases the old proof when the peer replaces its report.
    this.parkedVehicleReports = new WeakMap();
    this.passengerClaims = new Map(); // transport -> {vehicle incarnation, seat}
    // Death releases occupancy immediately. One final native get-out report
    // may still be in flight behind the acknowledged fatal-health message.
    // This record grants no seat, driving, reservation or repair authority.
    this.terminalVehicleReports = new Map();
    this.spawnSpot=PlayerPlacement.spawnForRegion(process.env.ZGTA_SPAWN_REGION);
    this.placement=PlayerPlacement.create({
      spawnSpot:this.spawnSpot,
      isCurrent:peer=>this.peers.has(peer)&&peer.ready&&!peer.closed,
      validFoot:(player,value)=>this.validPlacementFoot(player,value),
      validTarget:(player,value)=>this.validPlacementTarget(player,value),
      validSwim:(player,value)=>this.validSurfaceSwim(player,value),
    });
    this.browserPlacement=PlayerPlacement.createBrowser({
      isCurrent:peer=>this.peers.has(peer)&&peer.ready&&!peer.closed,
      select:(player,allowSwim)=>this.placement.select(player,allowSwim),
      validSwim:(player,value)=>this.validSurfaceSwim(player,value),
      validFoot:(player,value)=>this.validPlacementFoot(player,value),
    });
    this.coupling=VehicleCoupling?.create(couplingCatalog) || null;
    this.nextVehicle = 1;
    this.race = null;
    this.parties = new Map();
    this.partyInvites = new Map();
    this.chat = [];
    this.chatSequence = 0;
    this.nextNumber = 1;
    this.population=null;
    // Opt-in requires verified owner-local graph and model selection. Older
    // source-only installations keep their existing empty population policy.
    if(fs.existsSync(path.join(__dirname,'local-only/selfhost/population.json'))){
      try{this.population=require('./server/population/load')(__dirname,{
        ground:point=>{const value=worldCollision.height(point[0],point[1],point[2]+2,5);return worldCollision.lastQueryComplete?value:null;},
        clear:(from,to)=>worldCollision.lineOfSight(from.map((v,i)=>v+(i===2?0.9:0)),to.map((v,i)=>v+(i===2?0.9:0)))
      });}catch(error){console.error('Original pedestrian population unavailable:',error.message);}
    }
    this.traffic=null;
    if(fs.existsSync(path.join(__dirname,'local-only/selfhost/traffic.json'))){
      try{this.traffic=require('./server/population/load_traffic')(__dirname,{
        ground:point=>{const value=worldCollision.height(point[0],point[1],point[2]+2,5);return worldCollision.lastQueryComplete?value:null;},
        clear:(from,to)=>worldCollision.lineOfSight(from,to),
        reserved:()=>new Set([...this.vehicles.values()].filter(v=>v.trafficOrigin).map(v=>v.trafficOrigin.id)),
      });}catch(error){console.error('Prepared road traffic unavailable:',error.message);}
    }
    this.lastPoliceTick = 0;
    this.lastTurfTick = 0;
    this.territories = Object.fromEntries(TURFS.map(id => [id, null]));
    this.turfCaptures = new Map();
    this.projectiles = LocalProjectiles.create({
      // Only inventory-authorized shots enter this manager. Do not apply a
      // second, differently timed raw-stats gate after consuming ammunition.
      interval: () => 0,
      trace: (origin, direction, distance) => worldCollision.trace(origin, direction, distance),
      ground: (x,y,z) => worldCollision.height(x,y,z,8),
      complete: () => worldCollision.lastQueryComplete,
      players: () => [...this.peers].filter(p => p.ready && this.position(p.player)).map(p => ({
        id: String(p.player.number), position: [p.state.x,p.state.y,p.state.z], health: p.player.health,
        passive: p.player.passive, dimension: p.player.insideHome || null})).concat(
          this.population?[...this.population.actors.values()].map(actor=>({id:'p'+actor.id,position:actor.position.slice(),health:actor.health,passive:false,dimension:null})):[]),
      onHit: (target, damage, event) => this.applyBlastHit(target, damage, event),
      onEvent: event => { for (const p of this.peers)
        if (p.ready && (p.player.insideHome || null) === (event.dimension || null))
          p.send({t:'projectile', event}); },
    });
    let lastPhysics = Date.now(), lastBroadcast = 0, lastCount = 0;
    this.projectileTimer = setInterval(() => {
      const now = Date.now();
      this.projectiles.tick(Math.min(1,Math.max(0.001,(now-lastPhysics)/1000))); lastPhysics = now;
      if (now-lastBroadcast >= 100 && (this.projectiles.size || lastCount)) {
        const rows = this.projectiles.snapshot(); lastCount = rows.length; lastBroadcast = now;
        for (const p of this.peers) if (p.ready && p.inventoryEnabled)
          p.send({t:'projectiles',rows: rows.filter(row =>
            (row.dimension || null) === (p.player.insideHome || null))});
      }
    },20);
    this.projectileTimer.unref();
    try {
      const data = JSON.parse(fs.readFileSync(STATE_FILE, 'utf8'));
      for (const id of TURFS) if (GANGS.some(gang => gang.id === data.territories?.[id]))
        this.territories[id] = data.territories[id];
      for (const [id, value] of Object.entries(data.players || {})) {
        if (!/^[0-9a-f]{32}$/.test(id)) continue;
        const cars = Array.isArray(value.cars) ? value.cars.filter(car =>
          CAR_CATALOG.some(item => item.model === car)).slice(0, 12) : [];
        this.players.set(id, {number: this.nextNumber++, name: safeName(value.name) || 'Local player',
          cash: money(value.cash), xp: money(value.xp), jobsDone: money(value.jobsDone), inventory: value.inventory,
          pilotFlights: money(value.pilotFlights), pilotStreak:
            value.job?.id === 'pilot' && !savedJob(value.job) ? 0 : money(value.pilotStreak),
          taxiFares: money(value.taxiFares), taxiStreak: money(value.taxiStreak),
          taxiLastFareAt: Math.max(0, finite(value.taxiLastFareAt)),
          heistCooldownUntil: Math.max(0, finite(value.heistCooldownUntil)),
          racesFinished: money(value.racesFinished), racesWon: money(value.racesWon),
          health: Math.max(0, Math.min(100, Math.round(finite(value.health, 100)))),
          lastDeath:Math.max(0,finite(value.lastDeath)),
          armour: Math.max(0, Math.min(100, Math.round(finite(value.armour)))),
          wanted: Math.max(0, Math.min(6, Math.round(finite(value.wanted)))),
          wantedUntil: finite(value.wantedUntil), passive: value.passive === true,
          passiveWaitUntil: finite(value.passiveWaitUntil),
          kills: money(value.kills), deaths: money(value.deaths), arrests: money(value.arrests),
          policeDuty: savedJob(value.job)?.id === 'patrol',
          gang: GANGS.some(gang => gang.id === value.gang) ? value.gang : null,
          gangSwitchUntil: finite(value.gangSwitchUntil), turfCaptures: money(value.turfCaptures),
          discoveries: [...new Set(Array.isArray(value.discoveries) ?
            value.discoveries.filter(id => DISCOVERY_IDS.includes(id)) : [])],
          trackedDiscovery: DISCOVERY_IDS.includes(value.trackedDiscovery) ?
            value.trackedDiscovery : null,
          supplies: savedSupplies(value.supplies),
          flightGear:{parachute:value.flightGear?.parachute===true,jetpack:value.flightGear?.jetpack===true},
          cars, garage: savedGarage(value.garage, cars),
          homes: Array.isArray(value.homes) ? value.homes.filter(home => HOME_CATALOG.some(item => item.id === home)).slice(0, 32) : [],
          job: savedJob(value.job),
          missionVehicle:savedMissionVehicle(value.missionVehicle,savedJob(value.job)),
          discord: value.discord && /^\d{17,22}$/.test(String(value.discord.id || '')) ?
            {id: String(value.discord.id), name: safeName(value.discord.name) || 'Discord player',
              bonusClaimed: value.discord.bonusClaimed === true} : null,
          reconnectPlacement:PlayerPlacement.normalize(value.reconnectPlacement),
          settings: value.settings && typeof value.settings === 'object' ? value.settings : {}});
      }
    } catch (error) { if (error.code !== 'ENOENT') console.error('Could not load local players:', error.message); }
    for (const player of this.players.values()) {
      for (let slot = 0; slot < player.garage.length; slot++)
        if (player.garage[slot].active) this.addOwnedVehicle(player, slot);
      if (player.job?.vehicleId) this.addMissionVehicle(player);
    }
    this.saveTimer = null;
    this.tick = setInterval(() => this.broadcastPositions(), 200);
    this.tick.unref();
  }

  save() {
    if (this.saveTimer) return;
    this.saveTimer = setTimeout(() => {
      this.saveTimer = null;
      try { this.flushSync(); }
      catch (error) { console.error('Could not save local players:', error.message); }
    }, 300);
    this.saveTimer.unref();
  }

  flushSync() {
    if (this.saveTimer) {clearTimeout(this.saveTimer); this.saveTimer = null;}
    const players = Object.fromEntries([...this.players].map(([id, p]) =>
      [id, {name: p.name, cash: p.cash, xp: p.xp, jobsDone: p.jobsDone,
        pilotFlights: p.pilotFlights, pilotStreak: p.pilotStreak,
        taxiFares: p.taxiFares, taxiStreak: p.taxiStreak,
        taxiLastFareAt: p.taxiLastFareAt,
        heistCooldownUntil: p.heistCooldownUntil,
        racesFinished: p.racesFinished, racesWon: p.racesWon,
        health: p.health, lastDeath:p.lastDeath, armour: p.armour, wanted: p.wanted,
        wantedUntil: p.wantedUntil, passive: p.passive,
        passiveWaitUntil: p.passiveWaitUntil,
        kills: p.kills, deaths: p.deaths, arrests: p.arrests,
        gang: p.gang, gangSwitchUntil: p.gangSwitchUntil, turfCaptures: p.turfCaptures,
        discoveries: p.discoveries, trackedDiscovery: p.trackedDiscovery,
        supplies: p.supplies,
        flightGear:p.flightGear,cars: p.cars, garage: p.garage, homes: p.homes, job: p.job,
        discord: p.discord, settings: p.settings, inventory: p.inventory,
        missionVehicle:this.missionVehicleSnapshot(p),
        reconnectPlacement:this.placement.snapshot(p)}]));
    fs.mkdirSync(path.dirname(STATE_FILE), {recursive: true});
    fs.writeFileSync(STATE_FILE + '.partial', JSON.stringify({version: 1,
      territories: this.territories, players}, null, 2) + '\n', {mode: 0o600});
    fs.renameSync(STATE_FILE + '.partial', STATE_FILE);
  }

  ensurePlayer(req, res) {
    let id = cookieId(req);
    if (!id || !this.players.has(id)) {
      id = crypto.randomBytes(16).toString('hex');
      this.players.set(id, {number: this.nextNumber++, name: `Local ${this.nextNumber - 1}`,
        cash: 0, xp: 0, jobsDone: 0, pilotFlights: 0, pilotStreak: 0,
        taxiFares: 0, taxiStreak: 0, taxiLastFareAt: 0,
        heistCooldownUntil: 0,
        racesFinished: 0, racesWon: 0,
        health: 100, armour: 0, wanted: 0, wantedUntil: 0, passive: false,
        passiveWaitUntil: 0, kills: 0, deaths: 0, arrests: 0, policeDuty: false,
        gang: null, gangSwitchUntil: 0, turfCaptures: 0,
        discoveries: [], trackedDiscovery: null,
        supplies: savedSupplies(),
        flightGear:{parachute:false,jetpack:false},cars: [], garage: [], homes: [], job: null,missionVehicle:null,
        discord: null, settings: {}});
      this.save();
    }
    const secure = req.headers['x-forwarded-proto'] === 'https' ? '; Secure' : '';
    if (res) res.setHeader('Set-Cookie',
      `${COOKIE}=${id}; Path=/; HttpOnly; SameSite=Lax; Max-Age=${COOKIE_MAX_AGE}${secure}`);
    return {id, player: this.players.get(id)};
  }

  authorized(req) {
    if (!JOIN_CODE) return true;
    const remote = req.socket.remoteAddress;
    const localSocket = remote === '127.0.0.1' || remote === '::1' || remote === '::ffff:127.0.0.1';
    const localHost = /^((127\.0\.0\.1)|(localhost)):\d+$/.test(req.headers.host || '');
    // A local reverse proxy is still a remote visitor. Do not let a rewritten
    // loopback Host header bypass the access code.
    if (localSocket && localHost && !req.headers['x-forwarded-for'] &&
        !req.headers['x-forwarded-proto']) return true;
    const match = /(?:^|;\s*)zgta_access=([0-9a-f]{64})(?:;|$)/.exec(req.headers.cookie || '');
    return !!match && crypto.timingSafeEqual(Buffer.from(match[1], 'hex'), Buffer.from(ACCESS_TOKEN, 'hex'));
  }

  onFoot(peer) {
    // The original wire uses walking:true for seated characters too.
    return peer?.state?.walking===true&&!this.passengerClaim(peer)?.active;
  }

  position(player) {
    const peer = [...this.peers].find(item => item.player === player && item.ready &&
      Date.now() - item.lastSeen < 10000 && item.state &&
      (item.state.walking === true || item.state.driving === true) &&
      Number.isFinite(item.state.x) && Number.isFinite(item.state.y));
    const passenger=peer && this.passengerClaim(peer);
    if(passenger?.active)peer.state=this.passengerPose(passenger);
    return peer ? {x: peer.state.x, y: peer.state.y,
      z: finite(peer.state.z, 13), peer} : null;
  }

  placementHome(player,id) {
    return typeof id==='string'&&player.homes.includes(id)?homeAt(id):null;
  }

  validPlacementFoot(player,value) {
    const [x,y,z,heading]=value.spot;
    if(![x,y,z,heading].every(Number.isFinite)||Math.abs(x)>6000||Math.abs(y)>6000)return false;
    if(value.home) {
      const home=this.placementHome(player,value.home),entry=home&&clientCatalog.interior_spawns?.[home.kind];
      if(!Array.isArray(entry)||entry.length!==4||!entry.every(Number.isFinite)||
         Math.hypot(x-entry[0],y-entry[1],z-entry[2])>80)return false;
    } else {
      if(z< -200||z>1000)return false;
      // A final walking report can still arrive as the actor enters swimming.
      // Preserve the supported wading/land position for ground-only clients.
      if(originalExteriorWater) {
        const water=waterHeight(x,y,z,originalExteriorWater);
        if(water!==null && water-z>1.6)return false;
      }
    }
    // Reuse the bounded SCL2 downward query and its coverage flag. This is a
    // grounded-foot admission check, not capsule clearance or anti-cheat.
    const ground=worldCollision.height(x,y,z);
    // The browser serializes feet to four decimal places. An original floor
    // may round down on the wire, e.g. 12.3828125 becomes 12.3828. Accept
    // that exact representation while still rejecting a lower wire step.
    return worldCollision.lastQueryComplete&&Number.isFinite(ground)&&
      (ground<=z+1e-6 || Math.round(ground*10000)/10000===z);
  }

  movementWaterHeight(player,x,y,z) {
    if (![x,y,z].every(Number.isFinite)) return null;
    const table = originalExteriorWater && !player.insideHome ? originalExteriorWater : waterPolygons;
    return waterHeight(x,y,z,table);
  }

  validSurfaceSwim(player,value) {
    const [x,y,z]=value.spot;
    const extent=Math.max(Math.abs(x),Math.abs(y));
    if(value.home!==null || player.health<=0 || extent>6000) return false;
    if(extent>3000) return z<=0 && z>=-3;
    if(!originalExteriorWater) return false;
    const surface=waterHeight(x,y,z,originalExteriorWater);
    if(surface===null || z>surface || z<surface-3) return false;
    // Original water polygons can extend underneath dry terrain. Require a
    // submerged floor or an unobstructed water column in a known SCL2 cell.
    const floor=worldCollision.height(x,y,surface,200);
    if(!worldCollision.lastQueryComplete) return false;
    if(floor!==null) return floor<=z;
    const above=worldCollision.trace([x,y,z],[0,0,1],Math.max(1,700-z));
    return worldCollision.lastQueryComplete && above===null;
  }

  validPlacementTarget(player,value) {
    const same=(a,b)=>a.length===b.length&&a.every((v,i)=>Math.abs(v-b[i])<1e-9);
    if(value.source==='spawn'||value.source==='respawn')
      return value.home===null&&same(value.spot,this.spawnSpot);
    if(value.source.startsWith('home.')) {
      const home=this.placementHome(player,value.context);
      const inside=value.source==='home.enter';
      const at=home&&(inside?clientCatalog.interior_spawns?.[home.kind]:home.out);
      return !!home&&Array.isArray(at)&&at.length===4&&at.every(Number.isFinite)&&
        value.home===(inside?home.id:null)&&same(value.spot,[at[0],at[1],at[2],at[3]*Math.PI/180]);
    }
    if(value.source==='pilot') {
      const airport=airportAt(value.context),r=airport?.runway;
      return value.home===null&&!!r&&same(value.spot,[rounded(r[0]-Math.sin(r[3])*7),
        rounded(r[1]-Math.cos(r[3])*7),r[2]+1,r[3]]);
    }
    // A passenger correction uses a body origin. It fences the live command,
    // but is not proof of a safe reconnect foot point beside that hull.
    return false;
  }

  sendTeleport(peer,packet,options) {
    this.trafficDoorRequests.delete(peer);
    if(!peer.positionAckEnabled&&!peer.browserRecoveryEnabled){peer.send(packet);return;}
    const wire=peer.positionAckEnabled?this.placement.issue(peer,packet,options):
      this.browserPlacement.issue(peer,packet,options);
    this.terminalVehicleReports.delete(peer);
    for(const claim of this.vehicleClaims.values())if(claim.peer===peer)
      this.releaseVehicleClaim(claim,{removeActor:claim.driving});
    const passenger=this.passengerClaims.get(peer);
    if(passenger)this.releasePassengerClaim(passenger);
    if(this.coupling?.releasePeer(peer))this.broadcastCouplings();
    peer.player.insideHome=options.home||null;
    // Old me frames must not complete an exit, grant a seat, damage a hull or
    // count job distance after this server-authored placement transaction.
    peer.state=null;peer.lastSeen=0;
    for(const other of this.peers)if(other!==peer&&other.ready)
      other.send({t:'gone',id:String(peer.player.number)});
    this.save();peer.send(wire);
  }

  partyOf(player) {
    return [...this.parties.values()].find(party => party.members.has(player)) || null;
  }

  partyView(player) {
    const party = this.partyOf(player);
    const invite = this.partyInvites.get(player);
    if (invite && (Date.now() >= invite.expires ||
        !this.parties.get(invite.partyId)?.members.has(invite.from)))
      this.partyInvites.delete(player);
    const activeInvite = this.partyInvites.get(player);
    return {you: player.number, group: party ? {id: party.id, leader: party.leader.name,
      leaderNumber: party.leader.number,
      isLeader: party.leader === player,
      members: [...party.members].map(member => ({number: member.number,
        name: member.name, online: [...this.peers].some(peer => peer.ready && peer.player === member)}))} : null,
    invite: activeInvite ? {from: activeInvite.from.name,
      secondsLeft: Math.max(0, Math.ceil((activeInvite.expires - Date.now()) / 1000))} : null,
    candidates: [...this.peers].filter(peer => peer.ready && peer.player !== player &&
      !this.partyOf(peer.player)).map(peer => ({number: peer.player.number,
      name: peer.player.name}))};
  }

  leaveParty(player) {
    const party = this.partyOf(player);
    if (!party) return false;
    party.members.delete(player);
    this.partyInvites.delete(player);
    for (const [target, invite] of this.partyInvites)
      if (invite.from === player) this.partyInvites.delete(target);
    if (party.members.size === 0) {
      this.parties.delete(party.id);
      for (const [target, invite] of this.partyInvites)
        if (invite.partyId === party.id) this.partyInvites.delete(target);
    } else {
      if (party.leader === player) party.leader = party.members.values().next().value;
      for (const member of party.members) this.note(member,
        `${player.name} left the group. ${party.leader.name} is the leader.`);
    }
    return true;
  }

  removeRaceCar(member) {
    if (!member?.carId || !this.deleteVehicle(member.carId)) return;
    for (const peer of this.peers) if (peer.ready) peer.send({t: 'vgone', id: member.carId});
    member.carId = null;
  }

  finishRaceIfDone() {
    const race = this.race;
    if (!race || race.stage !== 'running' ||
        [...race.members.values()].some(member => !member.finishedAt && !member.left)) return;
    race.stage = 'finished';
    race.finishedAt = Date.now();
    for (const member of race.members.values()) this.removeRaceCar(member);
    for (const player of race.members.keys()) this.note(player, 'The multiplayer race has ended. Results are in F6.');
  }

  expireRace() {
    const race = this.race;
    if (!race) return;
    if (race.stage === 'lobby' && Date.now() - race.created > 600000) {
      this.race = null;
    } else if (race.stage === 'running' && Date.now() - race.started > MULTIPLAYER_RACE_MS) {
      for (const member of race.members.values()) if (!member.finishedAt) {
        member.left = true;
        this.removeRaceCar(member);
      }
      this.finishRaceIfDone();
    }
  }

  raceView(player, pos) {
    this.expireRace();
    const race = this.race;
    if (!race) return null;
    const member = race.members.get(player);
    const home = member && race.stage === 'running' && !member.finishedAt && !member.left ?
      homeAt(race.points[member.index]) : null;
    const target = home ? {x: rounded(home.out[0]), y: rounded(home.out[1]), name: home.name} : null;
    return {stage: race.stage, started: race.started, host: race.host.name, isHost: race.host === player,
      joined: !!member, start: {x: race.start[0], y: race.start[1]},
      startDistance: pos ? Math.ceil(Math.hypot(pos.x - race.start[0], pos.y - race.start[1])) : null,
      players: [...race.members].map(([racer, entry]) => ({name: racer.name,
        status: entry.finishedAt ? `#${entry.place}` : entry.left ? 'DNF' :
          race.stage === 'lobby' ? 'ready' : 'racing'})),
      index: home ? member.index + 1 : null, total: race.points.length,
      target, remaining: target && pos ? Math.ceil(Math.hypot(pos.x - target.x, pos.y - target.y)) : null,
      radius: MISSION_RADIUS,
      secondsLeft: race.stage === 'running' ?
        Math.max(0, Math.ceil((MULTIPLAYER_RACE_MS - (Date.now() - race.started)) / 1000)) : null,
      results: race.results.map(result => ({name: result.name, place: result.place,
        seconds: result.seconds, pay: result.pay}))};
  }

  wantedPacket(player) {
    return {t: 'wanted', l: player.wanted, p: 0, h: player.wanted, s: null};
  }

  setWanted(player, level) {
    player.wanted = Math.max(0, Math.min(6, Math.round(level)));
    if (player.wanted > 0) player.policeDuty = false;
    player.wantedUntil = player.wanted ? Date.now() + WANTED_DECAY_MS : 0;
    for (const peer of this.peers) if (peer.ready && peer.player === player)
      peer.send(this.wantedPacket(player));
    this.save();
  }

  policeTick() {
    const now = Date.now();
    if (now - this.lastPoliceTick < 5000) return;
    this.lastPoliceTick = now;
    for (const player of this.players.values())
      if (player.wanted > 0 && now > player.wantedUntil)
        this.setWanted(player, player.wanted - 1);
  }

  turfTick() {
    const now = Date.now();
    if (now - this.lastTurfTick < 1000) return;
    this.lastTurfTick = now;
    for (const [id, capture] of this.turfCaptures) {
      const home = homeAt(id);
      const leader = this.position(capture.player);
      if (!home || !leader || !this.onFoot(leader.peer) ||
          capture.player.health <= 0 || capture.player.passive ||
          capture.player.gang !== capture.gang ||
          Math.hypot(leader.x - home.out[0], leader.y - home.out[1]) > 20) {
        this.turfCaptures.delete(id);
        this.note(capture.player, `${home?.name || id} capture cancelled.`);
        continue;
      }
      const contested = [...this.peers].some(peer => peer.ready &&
        peer.player.gang && peer.player.gang !== capture.gang &&
        peer.player.health > 0 && !peer.player.passive && (() => {
          const at = this.position(peer.player);
          return at && Math.hypot(at.x - home.out[0], at.y - home.out[1]) <= 25;
        })());
      capture.contested = contested;
      if (contested) {capture.lastTick = now; continue;}
      capture.progress += Math.max(0, Math.min(1500, now - capture.lastTick));
      capture.lastTick = now;
      if (capture.progress < TURF_CAPTURE_MS) continue;
      this.turfCaptures.delete(id);
      this.territories[id] = capture.gang;
      const rewarded = new Set();
      for (const peer of this.peers) {
        const player = peer.player;
        const at = this.position(player);
        if (!peer.ready || !at || rewarded.has(player) || player.gang !== capture.gang ||
            Math.hypot(at.x - home.out[0], at.y - home.out[1]) > 25) continue;
        rewarded.add(player);
        player.cash = money(player.cash + 200);
        player.xp = money(player.xp + 40);
        player.turfCaptures = money(player.turfCaptures + 1);
        this.updatePlayer(player);
        this.note(player, `${home.name} captured for ${GANGS.find(gang => gang.id === capture.gang).name}: +$200, +40 XP.`);
      }
      this.save();
      for (const peer of this.peers) if (peer.ready)
        peer.send({t: 'note', text: `${home.name} is now controlled by ${GANGS.find(gang => gang.id === capture.gang).name}.`});
    }
  }

  handleShot(peer, message) {
    const acknowledged=peer.inventoryAckEnabled===true;
    const reply=(accepted,reason='')=>this.sendInventory(peer,null,{sequence:Number.isSafeInteger(message.s)?message.s:null,accepted,reason});
    const reject=reason=>{if(acknowledged)reply(false,reason);};
    if (acknowledged) {
      if (message.c!==peer.inventoryConnection) return reject('Inventory connection changed.');
      if (!Number.isSafeInteger(message.s) || message.s<1) return reject('Invalid shot sequence.');
      if (message.s<=(peer.processedShotSequence || 0)) return reject('Shot sequence already processed.');
      // Every lower sequence is now permanently settled (accepted, rejected or
      // skipped). A late/retried lower packet can never mutate the inventory.
      peer.processedShotSequence=message.s;
    }
    const point = value => Array.isArray(value) && value.length === 3 &&
      value.every(Number.isFinite) && value.every(n => Math.abs(n) <= 10000);
    const position = this.position(peer.player);
    if (!Number.isInteger(message.w) || message.w < 0 || message.w > 46 ||
        !point(message.o) || !point(message.h) || !position ||
        peer.player.passive) return reject('Invalid shot or player cannot attack.');
    let ordinary=null;
    if(message.rays!==undefined){
      if(!peer.ordinaryShotGroupsEnabled || !peer.inventoryEnabled || !acknowledged ||
          !(ordinary=weaponInventory.ordinaryGroups(message.w,message.rays)))return reject('Invalid grouped ordinary shot.');
      if(ordinary.groups.some(group=>Math.hypot(group.o[0]-position.x,group.o[1]-position.y,group.o[2]-position.z)>15))
        return reject('Grouped shot origin is invalid.');
    }
    if (Math.hypot(message.o[0] - position.x, message.o[1] - position.y,
      message.o[2] - position.z) > 15 ||
      Math.hypot(message.h[0] - message.o[0], message.h[1] - message.o[1],
        message.h[2] - message.o[2]) > (ordinary?weaponInventory.ordinaryRange(message.w,true)+0.05:200))
      return reject('Shot origin or range is invalid.');
    const ray=message.h.map((n,i)=>n-message.o[i]),length=Math.hypot(...ray);
    if (AREA_EFFECTS[message.w] && (length<0.000001 ||
        Math.hypot(message.o[0]-position.x,message.o[1]-position.y,message.o[2]-position.z-0.9)>3.5)) return reject('Stream origin is invalid.');
    const now = Date.now();
    if (!peer.inventoryEnabled && now - (peer.lastShotAt || 0) < 70) return;
    if (peer.inventoryEnabled) {
      const accepted = weaponInventory.acceptShot(peer.player, message.w, now,{sequence:message.s,sequenceScope:peer});
      if (!accepted.ok) {this.sendInventory(peer,null,{sequence:message.s ?? null,accepted:false,reason:accepted.reason});this.note(peer.player,accepted.reason);return;}
      const records=peer.acceptedShots || (peer.acceptedShots=[]);
      const record={sequence:message.s ?? null,weapon:message.w,at:now,origin:[...message.o],
        direction:ray.map(n=>n/Math.max(0.000001,length)),hit:[...message.h],
        dimension:peer.player.insideHome || null,used:false,areaTargets:new Set()};
      if(ordinary){
        for(const group of ordinary.groups){
          const way=group.h.map((n,i)=>n-group.o[i]),size=Math.hypot(...way);
          records.push({...record,origin:group.o,direction:way.map(n=>n/Math.max(0.000001,size)),hit:group.h,
            used:group.ht!==1,ordinary:true,ordinaryTarget:group.id,ordinaryPiece:group.bp,
            ordinaryDamage:Math.min(1000,ordinary.damage*group.n)});
        }
      }else records.push(record);
      peer.acceptedShots=records.filter(record=>now-record.at<=2000).slice(-128);
      if (message.w===42) this.applyExtinguisher(peer,record,now);
      this.save();
    }
    peer.lastShotAt = now;
    peer.lastWeapon = message.w;
    peer.lastShotHit = message.h;
    if(message.w>=22&&message.w<=38&&!peer.player.insideHome)this.population?.gunshot(message.o,now);
    if (peer.inventoryEnabled && [16,17,18,19,20,35,36,39].includes(message.w)) {
      const direction = message.h.map((n,i) => n-message.o[i]);
      const result = this.projectiles.launch(String(peer.player.number),message.w,message.o,direction);
      if (!result.ok) this.note(peer.player,result.reason);
    }
    for(const group of ordinary?.groups || [message]){
      const shot = {t: 'shot', from: String(peer.player.number), w: message.w,
        o: group.o, h: group.h, ht: Number.isInteger(group.ht) ?
          Math.max(0, Math.min(10, group.ht)) : 0};
      if (typeof group.id === 'string' && group.id.length <= 64) shot.id = group.id;
      if (Number.isInteger(group.bp)) shot.bp = group.bp;
      if(ordinary){if(group.n>1)shot.n=group.n;if(group.wh!==undefined)shot.wh=group.wh;}
      for (const other of this.peers) if (other !== peer && other.ready &&
        (other.player.insideHome || null) === (peer.player.insideHome || null)) other.send(shot);
    }
    if(ordinary)for(const group of ordinary.groups)if(group.ht===1)
      this.handleHit(peer,{t:'hit',to:group.id,w:message.w,c:message.c,s:message.s});
    // Every batch claim is settled at this emission, including a blocked,
    // protected or out-of-dimension target. It cannot become a later hit.
    if(ordinary)for(const record of peer.acceptedShots || [])
      if(record.ordinary&&record.sequence===message.s)record.used=true;
    if (peer.inventoryEnabled) reply(true);
  }

  handleHit(peer, message) {
    if (peer.inventoryAckEnabled && message.c!==peer.inventoryConnection) return;
    if(this.population?.get(message.to)){this.handlePedestrianHit(peer,message);return;}
    const target = [...this.peers].find(other => other.ready &&
      String(other.player.number) === message.to);
    const from = this.position(peer.player);
    const to = target && this.position(target.player);
    if (!from || !to || !target || target === peer ||
        peer.player.health <= 0 || peer.player.passive || target.player.passive || target.player.health <= 0 ||
        (peer.player.insideHome || null) !== (target.player.insideHome || null)) return;
    const weapon = peer.inventoryEnabled && Number.isInteger(message.w) ? message.w : Date.now() - (peer.lastShotAt || 0) <= 2000 ? peer.lastWeapon :
      Number.isInteger(peer.state?.weapon) ? peer.state.weapon : 0;
    const area=AREA_EFFECTS[weapon],baseDamage=area ? area.damage:WEAPON_DAMAGE[weapon];
    if (!area && !baseDamage) return;
    const distance = Math.hypot(from.x - to.x, from.y - to.y);
    const gun = weapon >= 22;
    const melee = weapon >= 0 && weapon <= 15;
    if (peer.inventoryEnabled && !gun && weaponInventory.ensure(peer.player).selected !== weapon) return;
    // Melee has no ammunition emission. Ownership/current selection above,
    // visibility and the existing melee cadence validate its independent path.
    if (peer.inventoryEnabled && !gun && !melee && peer.lastWeapon !== weapon) return;
    const now = Date.now();
    const authorized = peer.inventoryEnabled && gun ? [...(peer.acceptedShots || [])].reverse().find(record=>
      !record.used && record.weapon===weapon && now-record.at>=0 && now-record.at<=(area ? AREA_EVIDENCE_MS:2000) &&
      (record.ordinaryTarget===undefined || record.ordinaryTarget===message.to) &&
      (message.s===undefined ? record.sequence===null:record.sequence===message.s)) : null;
    if (peer.inventoryEnabled && gun && !authorized) return;
    const damage=authorized?.ordinaryDamage ?? baseDamage;
    if (area) {
      if (!peer.inventoryEnabled || !authorized) return;
      const inventory=weaponInventory.ensure(peer.player,now),centre=[to.x,to.y,to.z+0.9];
      if (inventory.selected!==weapon || inventory.reload || authorized.dimension!==(peer.player.insideHome || null) ||
          Math.hypot(authorized.origin[0]-from.x,authorized.origin[1]-from.y,authorized.origin[2]-from.z-0.9)>3.5 ||
          !areaCylinder(authorized.origin,authorized.direction,centre,area.range,0.8)) return;
      // One accepted emission may affect multiple people, as the original
      // stream loop does, but never the same target twice or faster than300ms.
      if (authorized.areaTargets.has(message.to)) return;
      authorized.areaTargets.add(message.to);
      const times=peer.areaHitTimes || (peer.areaHitTimes=new Map());
      for (const [id,time]of times)if(now-time>AREA_EVIDENCE_MS)times.delete(id);
      if (now-(times.get(message.to) ?? -Infinity)<AREA_HIT_MS) return;
      times.set(message.to,now);
      if (!worldCollision.lineOfSight(authorized.origin,centre)) return;
      if (!damage) return;
    }
    // Independent-server collision policy: a close punch must not pass through
    // a wall merely because it has no ammunition/shot ticket. This is not a
    // claim about the original retail game's damage or hit-box rules.
    const meleeHeight = target.state?.down ? 0.25 : target.state?.crouch ? 0.8 : 1.2;
    if (!area && !worldCollision.lineOfSight([from.x,from.y,from.z+(melee ? 1:1.35)],
      [to.x,to.y,to.z+(melee ? meleeHeight:1.15)])) return;
    const range = peer.inventoryEnabled && gun ?
      (authorized?.ordinary?weaponInventory.ordinaryRange(weapon):Math.min(200,weaponInventory.catalog.items.find(item => item.id === weapon)?.stats?.range || 90)) : gun ? 90 : 4;
    if(authorized?.ordinary&&Math.hypot(...authorized.hit.map((v,i)=>v-authorized.origin[i]))>range+0.05)return;
    if (!area && (distance > range ||
        (gun && !authorized && (now - (peer.lastShotAt || 0) > 2000 || peer.lastWeapon !== weapon)) ||
        (gun && (!(authorized?.hit || peer.lastShotHit) || Math.hypot((authorized?.hit || peer.lastShotHit)[0] - to.x,
            (authorized?.hit || peer.lastShotHit)[1] - to.y, (authorized?.hit || peer.lastShotHit)[2] - to.z) > 8)))) return;
    if (!(peer.inventoryEnabled && gun) && now - (peer.lastHitAt || 0) < (gun ? 90 : 300)) return;
    if (authorized && !area) authorized.used=true;
    peer.lastHitAt = now;
    const victim = target.player;
    const beforeHealth=victim.health,beforeArmour=victim.armour;
    const defenderWeapon=target.inventoryEnabled ? weaponInventory.ensure(victim).selected:target.state?.weapon;
    const parried=parriesMelee(weapon,defenderWeapon,target.state,from,to);
    if (!parried) {
      const absorbed = Math.min(victim.armour, damage);
      victim.armour -= absorbed;
      victim.health = Math.max(0, victim.health - (damage - absorbed));
    }
    // Allocate once per accepted event, before send: retransmitting an event
    // must retain its identity even when its health revision did not change.
    const feedback=target.healthAckEnabled ? {fromAt:[from.x,from.y,from.z],beforeHealth,parried,
      hitAck:{connection:target.inventoryConnection,sequence:target.hitSequence=(target.hitSequence || 0)+1}}:{};
    target.send({t: 'hit', from: String(peer.player.number), w: weapon, d: damage,...feedback});
    if(authorized?.ordinary&&(victim.health<beforeHealth||victim.armour<beforeArmour))
      peer.send({t:'struck',c:peer.inventoryConnection,s:authorized.sequence,from:String(peer.player.number),
        w:weapon,ht:1,id:message.to,o:authorized.origin,h:authorized.hit,
        ...(authorized.ordinaryPiece===undefined?{}:{bp:authorized.ordinaryPiece})});
    this.setWanted(peer.player, Math.max(1, peer.player.wanted + 1));
    if (victim.health === 0) {
      victim.deaths = money(victim.deaths + 1);
      victim.lastDeath = now;
      victim.policeDuty = false;
      this.abortHeist(victim, 'you were defeated');
      peer.player.kills = money(peer.player.kills + 1);
      const feed = {t: 'kill', vn: victim.name, kn: peer.player.name,
        v: String(peer.player.number), w: weapon};
      for (const other of this.peers) if (other.ready) other.send(feed);
      this.note(victim, 'You were defeated. Respawn to rejoin the world.');
    }
    this.save();
  }

  handlePedestrianHit(peer,message) {
    const now=Date.now();
    const actor=this.population?.get(message.to),from=this.position(peer.player);
    if(!actor||actor.health<=0||!from||peer.player.health<=0||peer.player.passive||peer.player.insideHome)return;
    const weapon=peer.inventoryEnabled&&Number.isInteger(message.w)?message.w:
      now-(peer.lastShotAt||0)<=2000?peer.lastWeapon:peer.state?.weapon;
    const gun=weapon>=22,melee=Number.isInteger(weapon)&&weapon>=0&&weapon<=15,area=AREA_EFFECTS[weapon];
    const baseDamage=area?area.damage:WEAPON_DAMAGE[weapon];if(!baseDamage||(!gun&&!melee))return;
    if(peer.inventoryEnabled&&!gun&&weaponInventory.ensure(peer.player).selected!==weapon)return;
    const authorized=peer.inventoryEnabled&&gun?[...(peer.acceptedShots||[])].reverse().find(record=>
      !record.used&&record.weapon===weapon&&now-record.at>=0&&now-record.at<=(area?AREA_EVIDENCE_MS:2000)&&
      (record.ordinaryTarget===undefined||record.ordinaryTarget===message.to)&&
      (message.s===undefined?record.sequence===null:record.sequence===message.s)):null;
    if(peer.inventoryEnabled&&gun&&!authorized)return;
    if(!area&&!(peer.inventoryEnabled&&gun)&&now-(peer.lastHitAt||0)<(gun?90:300))return;
    // Settle the preceding task before spatial validation and event mutation.
    // Ordinary gunfire has already reached this same clock via gunshot().
    this.population?.advanceTo?.(now);
    const origin=[from.x,from.y,from.z+(melee?1:1.35)],centre=actor.position.map((v,i)=>v+(i===2?1:0));
    if(!worldCollision.lineOfSight(origin,centre))return;
    const damage=authorized?.ordinaryDamage??baseDamage;
    if(area){
      if(!authorized||!peer.inventoryEnabled||authorized.dimension!==null)return;
      const inventory=weaponInventory.ensure(peer.player,now);
      if(inventory.selected!==weapon||inventory.reload||!areaCylinder(authorized.origin,authorized.direction,centre,area.range,0.8)||
        Math.hypot(authorized.origin[0]-from.x,authorized.origin[1]-from.y,authorized.origin[2]-from.z-0.9)>3.5||
        authorized.areaTargets.has(message.to))return;
      authorized.areaTargets.add(message.to);
      const times=peer.areaHitTimes||(peer.areaHitTimes=new Map());
      for(const[id,time]of times)if(now-time>AREA_EVIDENCE_MS)times.delete(id);
      if(now-(times.get(message.to)??-Infinity)<AREA_HIT_MS||!worldCollision.lineOfSight(authorized.origin,centre))return;
      times.set(message.to,now);
    }else{
      const range=gun?(authorized?.ordinary?weaponInventory.ordinaryRange(weapon):Math.min(200,weaponInventory.catalog.items.find(item=>item.id===weapon)?.stats?.range||90)):4;
      if(authorized?.ordinary&&Math.hypot(...authorized.hit.map((v,i)=>v-authorized.origin[i]))>range+0.05)return;
      if(Math.hypot(from.x-actor.position[0],from.y-actor.position[1],from.z-actor.position[2])>range)return;
      const hit=authorized?.hit||peer.lastShotHit;
      if(gun&&(!authorized&&(now-(peer.lastShotAt||0)>2000||peer.lastWeapon!==weapon)||
        !Array.isArray(hit)||Math.hypot(...hit.map((v,i)=>v-actor.position[i]))>8))return;
      if(authorized)authorized.used=true;
    }
    peer.lastHitAt=now;
    // Use only metadata retained by the accepted ordinary emission. A late
    // hit claim cannot replace it. Protocol38 has no representation for 1/2;
    // older/absent pieces keep the previous torso fallback without changing
    // ammunition, damage, range, visibility or one-use ticket authority.
    const admittedPiece=authorized?.ordinaryPiece;
    const piece=Number.isInteger(admittedPiece)&&admittedPiece>=3&&admittedPiece<=9?admittedPiece:3;
    if(this.population.damage(message.to,damage,{weapon,from:[from.x,from.y,from.z],now,piece,melee})){
      this.setWanted(peer.player,Math.max(1,peer.player.wanted+1));this.publishPopulation(now,false);this.save();
    }
  }

  applyExtinguisher(peer,shot,now) {
    const player=peer.player,from=this.position(player),fire=player.job,target=fireSpot(fire);
    if (!from || player.health<=0 || player.passive || !this.onFoot(from.peer) ||
        fire?.mode!=='fire' || fire.stage!=='extinguish' || now-fire.started>FIRE_MS || !target ||
        shot.dimension!==(player.insideHome || null) || shot.dimension!==null ||
        !areaCylinder(shot.origin,shot.direction,target,AREA_EFFECTS[42].range,1) ||
        !worldCollision.lineOfSight(shot.origin,[target[0],target[1],target[2]+0.05])) {peer.areaDousing=null;return;}
    let douse=peer.areaDousing;
    if (!douse || douse.job!==fire || douse.index!==fire.index) douse={job:fire,index:fire.index,seconds:0,at:now};
    // Duration comes from server time. Network catch-up packets at the same
    // timestamp add no extra spray; a disconnected trigger cannot bank time.
    const seconds=douse.seconds===0 ? 0.02:Math.max(0,Math.min(0.1,(now-douse.at)/1000));
    douse.seconds += now-douse.at>AREA_EVIDENCE_MS ? 0.02:seconds;douse.at=now;peer.areaDousing=douse;
    if (douse.seconds+1e-8<0.5) return;
    // Existing mission spots have one logical fire. Their visual flame's
    // unit strength at2/sec yields a0.5s suppression policy; no vehicle health
    // is increased to imitate putting out a server-untracked engine fire.
    const message=advanceFireSpot(fire);peer.areaDousing=null;this.note(player,message);this.save();
  }

  applyBlastHit(target, damage, event) {
    const populationNow=Date.now();
    this.population?.advanceTo?.(populationNow);
    const actor=this.population?.get(String(target.id));
    if(actor){
      const centre=actor.position.map((v,i)=>v+(i===2?0.9:0));
      if(event.dimension==null&&worldCollision.lineOfSight(event.position,centre)){
        this.population.damage(String(target.id),Math.min(1000,Math.max(0,Math.ceil(damage))),{weapon:event.weapon,from:event.position,now:populationNow});
      }
      return;
    }
    const peer = [...this.peers].find(p => p.ready && String(p.player.number) === String(target.id));
    if (!peer || peer.player.health <= 0 || peer.player.passive) return;
    const centre = [peer.state.x,peer.state.y,peer.state.z+0.9];
    const offset = centre.map((n,i) => n-event.position[i]), length = Math.hypot(...offset);
    const origin = event.position.map((n,i) => n+offset[i]/Math.max(0.001,length)*0.05);
    if (!worldCollision.lineOfSight(origin,centre)) return;
    const victim = peer.player, amount = Math.max(0,Math.ceil(damage));
    const absorbed = Math.min(victim.armour,amount);
    victim.armour -= absorbed; victim.health = Math.max(0,victim.health-(amount-absorbed));
    peer.send({t:'vitals',health:victim.health,armour:victim.armour});
    const owner = [...this.peers].find(p => String(p.player.number) === event.owner)?.player;
    if (owner && owner !== victim) this.setWanted(owner,Math.max(1,owner.wanted+1));
    if (victim.health === 0) {
      victim.deaths = money(victim.deaths+1); victim.lastDeath = Date.now(); victim.policeDuty = false;
      this.abortHeist(victim,'you were defeated');
      if (owner && owner !== victim) owner.kills = money(owner.kills+1);
      for (const p of this.peers) if (p.ready) p.send({t:'kill',vn:victim.name,kn:owner?.name || victim.name,v:event.owner,w:event.weapon});
    }
    this.save();
  }

  inventoryState(player,peer=null) {
    const state=weaponInventory.state(player,this.position(player));
    if (peer?.inventoryAckEnabled && peer.player===player && peer.ready && !peer.closed && this.peers.has(peer))
      state.ack={connection:peer.inventoryConnection,processedShot:peer.processedShotSequence || 0};
    return state;
  }
  sendInventory(peer,state=null,result=null) {
    if (!peer?.inventoryEnabled) return;
    const snapshot=state ? {...state}:this.inventoryState(peer.player,peer);
    if (state && peer.inventoryAckEnabled)
      snapshot.ack={connection:peer.inventoryConnection,processedShot:peer.processedShotSequence || 0};
    else if (!peer.inventoryAckEnabled) delete snapshot.ack;
    peer.send({t:'inventory',state:snapshot,...(result ? {result}: {})});
  }
  requestInventoryPeer(req,player) {
    const id=req.headers['x-zgta-inventory-connection'];
    if (id===undefined) return null;
    if (typeof id!=='string' || !/^[a-zA-Z0-9_-]{16,80}$/.test(id)) throw new Error('Invalid inventory connection.');
    const peer=[...this.peers].find(p=>p.player===player && p.ready && !p.closed && p.inventoryAckEnabled && p.inventoryConnection===id);
    if (!peer) throw new Error('Inventory connection expired. Reconnect before refreshing or changing weapons.');
    return peer;
  }

  healthState(peer) {
    if (!peer?.healthAckEnabled || !peer.inventoryAckEnabled || !peer.ready || peer.closed || !this.peers.has(peer)) return {};
    const view=[peer.player.health,peer.player.armour,peer.processedHealthSequence || 0];
    if (!peer.healthView) peer.healthRevision=0;
    else if (view.some((value,index)=>value!==peer.healthView[index])) peer.healthRevision=(peer.healthRevision || 0)+1;
    peer.healthView=view;
    return {health:peer.player.health,armour:peer.player.armour,
      healthAck:{connection:peer.inventoryConnection,processed:peer.processedHealthSequence || 0,
        revision:peer.healthRevision,respawned:peer.lastRespawnSequence || 0}};
  }

  applySelfHealth(peer,message) {
    if (!peer.ready || !peer.healthAckEnabled || message.c!==peer.inventoryConnection ||
        !Number.isSafeInteger(message.s) || message.s<=0) return;
    const reply=()=>peer.send({t:'vitals',...this.healthState(peer)});
    const processed=peer.processedHealthSequence || 0;
    if (message.s<=processed) return reply();
    if (message.s!==processed+1) return reply();
    peer.processedHealthSequence=message.s;
    let changed=false;
    if (['hurt','impact'].includes(message.kind) && Number.isInteger(message.damage) && message.damage>0 &&
        message.damage<=(message.kind==='impact' ? 200:100) && peer.player.health>0) {
      const absorbed=message.kind==='impact' ? Math.min(peer.player.armour,message.damage):0;
      peer.player.armour-=absorbed;
      peer.player.health=Math.max(0,peer.player.health-(message.damage-absorbed));changed=true;
      if (peer.player.health===0) {
        peer.player.deaths=money(peer.player.deaths+1);peer.player.lastDeath=Date.now();
        this.abortHeist(peer.player,'you were defeated');
      }
    } else if (message.kind==='respawn' && peer.player.health===0 &&
               Date.now()-(peer.player.lastDeath || 0)>2000 &&
               (!peer.positionAckEnabled||this.placement.canIssue(peer))) {
      this.terminalVehicleReports.delete(peer);
      peer.player.health=100;peer.player.armour=0;
      peer.lastRespawnSequence=message.s;
      peer.nativeOxygen=1150;peer.nativeDrownFraction=0;peer.nativeOxygenTime=0;
      peer.nativeOxygenAt=Date.now();changed=true;
      if(peer.positionAckEnabled){
        const [x,y,z,h]=this.spawnSpot;
        this.sendTeleport(peer,{t:'tp',x,y,z,h,g:1},{source:'respawn'});
      }
    }
    if (changed) this.save();
    reply();
  }

  requestBrowserActionPeer(req,player) {
    const connection=req.headers['x-zgta-browser-connection'],revision=req.headers['x-zgta-browser-revision'];
    const peers=[...this.peers].filter(peer=>peer.player===player&&peer.ready&&!peer.closed&&peer.browserRecoveryEnabled);
    if(connection===undefined&&revision===undefined){
      if(peers.length)throw Error('Wait for the current browser placement before using local actions.');
      return null; // Genuine unnegotiated legacy behavior is unchanged.
    }
    if(req.headers['x-zgta-inventory-connection']!==undefined||typeof connection!=='string'||
      typeof revision!=='string'||!/^(0|[1-9][0-9]{0,15})$/.test(revision))
      throw Error('Invalid browser action placement.');
    const envelope={connection,revision:Number(revision)};
    const peer=peers.find(value=>this.browserPlacement.matches(value,envelope));
    if(!peer||!this.browserPlacement.state(peer)?.applied||peer.player.health<=0)
      throw Error('Browser action belongs to an unavailable or replaced placement.');
    return peer;
  }

  gameplayState(player,inventoryPeer=null) {
    const pos = this.position(player);
    const nearHangar = nearestHangar(pos);
    const active = player.job;
    let objective = null;
    if (active?.mode === 'route') {
      const pickupHome = active.id === 'courier' ? null : homeAt(active.pickupHome);
      const dropHome = active.id === 'medic' ? null : homeAt(active.drop);
      const target = active.stage === 'pickup' ?
        (active.id === 'courier' ? active.pickup : pickupHome?.out) :
        (active.id === 'medic' ? active.station : dropHome?.out);
      if (target) objective = {mode: 'route', stage: active.stage,
        target: {x: rounded(target[0]), y: rounded(target[1]),
          name: active.stage === 'pickup' ? (pickupHome?.name || 'Package pickup') :
            (dropHome?.name || 'Aid station')},
        remaining: pos ? Math.ceil(Math.hypot(pos.x - target[0], pos.y - target[1])) : null,
        radius: MISSION_RADIUS,
        ...(['carthief', 'trucker'].includes(active.id) ? {secondsLeft:
          Math.max(0, Math.ceil(((active.id === 'trucker' ? TRUCKER_MS : CAR_THEFT_MS) -
            (Date.now() - active.started)) / 1000))} : {})};
    } else if (active?.mode === 'flight') {
      const from = airportAt(active.from);
      const to = airportAt(active.to);
      const aircraft = pilotAircraft(active.model || 593);
      if (from && to) objective = {mode: 'flight', stage: active.stage,
        from: from.name, plane: aircraft?.name || 'Dodo', model: aircraft?.model || 593,
        target: {x: rounded(to.runway[0]), y: rounded(to.runway[1]), name: to.name},
        remaining: pos ? Math.ceil(Math.hypot(pos.x - to.runway[0], pos.y - to.runway[1])) : null,
        altitude: pos ? Math.max(0, Math.round(pos.z - from.runway[2])) : null,
        takeoffAltitude: 35, radius: aircraft?.radius || 70,
        smoothEligible: active.reportedHealth && active.minHealth >= 950,
        earlyEligible: PILOT_MS - (Date.now() - active.started) >= 120000,
        landingReady: !!active.landingSince && Date.now() - active.landingSince >= 2000,
        landingSeconds: active.landingSince ? Math.max(0,
          Math.ceil((2000 - (Date.now() - active.landingSince)) / 1000)) : 2,
        secondsLeft: Math.max(0, Math.ceil((PILOT_MS -
          (Date.now() - active.started)) / 1000))};
    } else if (active?.mode === 'fire') {
      const home = homeAt(active.incidentHome);
      const target = active.stage === 'extinguish' ? fireSpot(active) : home?.out;
      if (target) objective = {mode: 'fire', stage: active.stage,
        target: {x: rounded(target[0]), y: rounded(target[1]),
          name: `${active.stage === 'extinguish' ? `Fire ${active.index + 1} near` :
            active.stage === 'rescue' ? 'Rescue near' : 'Fire call near'} ${home.name}`},
        remaining: pos ? Math.ceil(Math.hypot(pos.x - target[0], pos.y - target[1])) : null,
        radius: active.stage === 'respond' ? 25 : active.stage === 'rescue' ? 10 : 8,
        index: active.index, total: FIRE_OFFSETS.length,
        secondsLeft: Math.max(0, Math.ceil((FIRE_MS -
          (Date.now() - active.started)) / 1000))};
    } else if (active?.mode === 'heist') {
      const home = homeAt(active.stage === 'plan' ? active.site : active.drop);
      if (home) objective = {mode: 'heist', stage: active.stage,
        target: {x: rounded(home.out[0]), y: rounded(home.out[1]),
          name: `${active.stage === 'plan' ? 'Robbery site' : 'Drop-off'} near ${home.name}`},
        remaining: pos ? Math.ceil(Math.hypot(pos.x - home.out[0],
          pos.y - home.out[1])) : null, radius: MISSION_RADIUS,
        wanted: player.wanted, crewBonus: HEIST_CREW_BONUS,
        crewCount: active.crewIds?.length || 0,
        secondsLeft: Math.max(0, Math.ceil((HEIST_MS -
          (Date.now() - active.started)) / 1000))};
    } else if (active?.mode === 'service') {
      const home = homeAt(active.targetHome);
      const vehicle = this.vehicles.get(active.vehicleId);
      const target = vehicle?.row || home?.out;
      if (target) {
        const x = vehicle ? target[3] : target[0], y = vehicle ? target[4] : target[1];
        objective = {mode: 'service', stage: 'repair',
          target: {x: rounded(x), y: rounded(y), name: `Roadside call near ${home.name}`},
          remaining: pos ? Math.ceil(Math.hypot(pos.x - x, pos.y - y)) : null,
          radius: 8, repairStep: active.repairStep || 0,
          repairTotal: MECHANIC_STAGES.length,
          repairPart: MECHANIC_STAGES[active.repairStep || 0] || 'finishing',
          repairProgress: Math.floor(100 * (active.repairProgress || 0) / MECHANIC_STAGE_MS)};
      }
    } else if (active?.mode === 'checkpoints') {
      const home = homeAt(active.points[active.index]);
      if (home) objective = {mode: 'checkpoints', stage: 'checkpoint',
        target: {x: rounded(home.out[0]), y: rounded(home.out[1]), name: home.name},
        remaining: pos ? Math.ceil(Math.hypot(pos.x - home.out[0], pos.y - home.out[1])) : null,
        radius: MISSION_RADIUS, index: active.index + 1, total: active.points.length,
        secondsLeft: Math.max(0, Math.ceil(((active.id === 'patrol' ? PATROL_MS :
          active.id === 'pizza' ? PIZZA_MS : TIME_TRIAL_MS) -
          (Date.now() - active.started)) / 1000))};
    }
    const suspects = player.policeDuty && pos ? [...this.peers]
      .filter(peer => peer.ready && peer.player !== player && peer.player.wanted > 0)
      .map(peer => ({player: peer.player, at: this.position(peer.player)}))
      .filter(item => item.at && Math.hypot(pos.x - item.at.x, pos.y - item.at.y) <= 30)
      .map(item => ({number: item.player.number, name: item.player.name,
        wanted: item.player.wanted,
        distance: Math.ceil(Math.hypot(pos.x - item.at.x, pos.y - item.at.y))})) : [];
    const nearbyPlayers = pos ? [...this.peers]
      .filter(peer => peer.ready && peer.player !== player)
      .map(peer => ({player: peer.player, at: this.position(peer.player)}))
      .filter(item => item.at && Math.hypot(pos.x - item.at.x, pos.y - item.at.y) <= 15)
      .map(item => ({number: item.player.number, name: item.player.name,
        distance: Math.ceil(Math.hypot(pos.x - item.at.x, pos.y - item.at.y)),
        onFoot: this.onFoot(item.at.peer)})) : [];
    const leaderboard = [...this.players.values()].filter(entry => entry.xp > 0 ||
      [...this.peers].some(peer => peer.ready && peer.player === entry))
      .sort((a, b) => b.xp - a.xp ||
      b.jobsDone - a.jobsDone || a.number - b.number).slice(0, 10)
      .map((entry, index) => ({place: index + 1, name: entry.name, xp: entry.xp,
        jobsDone: entry.jobsDone, racesWon: entry.racesWon || 0,
        turfCaptures: entry.turfCaptures || 0}));
    const raceLeaders = [...this.players.values()]
      .filter(entry => (entry.racesFinished || 0) > 0)
      .sort((a, b) => (b.racesWon || 0) - (a.racesWon || 0) ||
        b.racesFinished - a.racesFinished || a.number - b.number)
      .slice(0, 10)
      .map((entry, index) => ({place: index + 1, name: entry.name,
        wins: entry.racesWon || 0, finishes: entry.racesFinished}));
    const turfs = TURFS.map(id => {
      const home = homeAt(id);
      if (!home) return null;
      const capture = this.turfCaptures.get(id);
      return {id, name: home.name, x: rounded(home.out[0]), y: rounded(home.out[1]),
        owner: this.territories[id], capturing: capture?.gang || null,
        capturingYou: capture?.player === player,
        progress: capture ? Math.floor(100 * capture.progress / TURF_CAPTURE_MS) : 0,
        contested: capture?.contested || false,
        distance: pos ? Math.ceil(Math.hypot(pos.x - home.out[0], pos.y - home.out[1])) : null};
    }).filter(Boolean);
    const discoveries = DISCOVERY_IDS.map(id => {
      const home = homeAt(id);
      if (!home) return null;
      return {id, name: home.name, city: home.city,
        x: rounded(home.out[0]), y: rounded(home.out[1]),
        found: player.discoveries.includes(id),
        distance: pos ? Math.ceil(Math.hypot(pos.x - home.out[0], pos.y - home.out[1])) : null};
    }).filter(Boolean);
    const tracked = discoveries.find(item => item.id === player.trackedDiscovery && !item.found) || null;
    const nearDealer = nearestGroundDealer(pos);
    const nearHome = pos ? player.homes.map(homeAt).filter(Boolean)
      .sort((a, b) => Math.hypot(pos.x - a.out[0], pos.y - a.out[1]) -
        Math.hypot(pos.x - b.out[0], pos.y - b.out[1]))[0] : null;
    return {name: player.name, cash: player.cash, xp: player.xp, jobsDone: player.jobsDone,
      weaponInventory: this.inventoryState(player,inventoryPeer),
      pilot: {flights: player.pilotFlights || 0, streak: player.pilotStreak || 0,
        level: pilotLevel(player),
        aircraft: PILOT_AIRCRAFT.map(item => ({...item,
          unlocked: pilotLevel(player) >= item.level})),
        smoothBonus: PILOT_SMOOTH_BONUS, earlyBonus: PILOT_EARLY_BONUS,
        fifthBonus: PILOT_STREAK_BONUS},
      taxi: {fares: player.taxiFares || 0, streak: player.taxiStreak || 0,
        level: taxiLevel(player), cabs: TAXI_CABS.map(item => ({model: item.model,
          name: item.name, level: item.level, premium: item.premium,
          unlocked: taxiLevel(player) >= item.level})),
        cleanBonus: TAXI_CLEAN_BONUS, quickBonus: TAXI_QUICK_BONUS,
        streakBonus: TAXI_STREAK_BONUS},
      heistCooldown: Math.max(0, Math.ceil(((player.heistCooldownUntil || 0) -
        Date.now()) / 1000)),
      racesFinished: player.racesFinished || 0, racesWon: player.racesWon || 0,
      health: player.health, armour: player.armour,...this.healthState(inventoryPeer), wanted: player.wanted,
      passive: player.passive, passiveWait: Math.max(0,
        Math.ceil((player.passiveWaitUntil - Date.now()) / 1000)),
      kills: player.kills, deaths: player.deaths, arrests: player.arrests,
      policeDuty: player.policeDuty, nearbyWanted: suspects,
      nearbyPlayers, leaderboard, raceLeaders,
      supplies: {...player.supplies},
      party: this.partyView(player),
      gang: player.gang, gangSwitchWait: Math.max(0,
        Math.ceil((player.gangSwitchUntil - Date.now()) / 1000)),
      turfCaptures: player.turfCaptures, gangs: GANGS, turfs,
      exploration: {found: player.discoveries.length, total: discoveries.length,
        tracked, items: discoveries, reward: DISCOVERY_PAY, finishReward: DISCOVERY_FINISH_PAY},
      discord: {available: this.discord.enabled, linked: !!player.discord,
        name: player.discord?.name || null, bonus: DISCORD_BONUS},
      flightGear:player.flightGear || {parachute:false,jetpack:false},
      connected: !!pos, position: pos ? {x: rounded(pos.x), y: rounded(pos.y)} : null,
      breath: pos?.peer.inventoryEnabled ? Math.ceil(100*(pos.peer.nativeOxygen ?? 1150)/1150) :
        pos?.peer.submergedSince ? Math.max(0, Math.round(100-(Date.now()-pos.peer.submergedSince)/200)) : 100,
      hangar: nearHangar ? {
        id: nearHangar.id, name: nearHangar.name,
        distance: Math.ceil(Math.hypot(pos.x - nearHangar.stand[0],
          pos.y - nearHangar.stand[1])),
        within: !!hangarFor(pos), x: nearHangar.stand[0],
        y: nearHangar.stand[1]} : null,
      dealer: nearDealer ? {id: nearDealer.id, name: nearDealer.name,
        distance: Math.ceil(Math.hypot(pos.x - nearDealer.stand[0],
          pos.y - nearDealer.stand[1])),
        within: Math.hypot(pos.x - nearDealer.stand[0],
          pos.y - nearDealer.stand[1]) <= 100,
        x: nearDealer.stand[0], y: nearDealer.stand[1]} : null,
      homeParking: nearHome ? {id: nearHome.id, name: nearHome.name,
        distance: Math.ceil(Math.hypot(pos.x - nearHome.out[0], pos.y - nearHome.out[1])),
        within: Math.hypot(pos.x - nearHome.out[0], pos.y - nearHome.out[1]) <= 25,
        occupied: player.garage.filter(entry => entry.parkedHome === nearHome.id).length,
        capacity: 2} : null,
      job: active ? {id: active.id, name: JOBS.find(job => job.id === active.id)?.name,
        vehicleId: active.vehicleId || null,
        inMarkedVehicle: !!(active.vehicleId && pos?.peer.state.driving === true &&
          pos.peer.state.vehicle === active.vehicleId),
        ...(objective || {goal: active.goal, progress: Math.floor(active.progress),
          remaining: Math.max(0, Math.ceil(active.goal - active.progress))}),
        ...(active.id === 'taxi' ? {fare: {base: 300,
          cab: taxiCab(active.model)?.name || 'Taxi',
          cabPremium: taxiCab(active.model)?.premium || 0,
          shiftFares: active.shiftFares || 0,
          cleanBonus: TAXI_CLEAN_BONUS, quickBonus: TAXI_QUICK_BONUS,
          quickSeconds: Math.ceil(taxiQuickWindow(active) / 1000),
          rideSeconds: active.pickedUpAt ? Math.max(0,
            Math.ceil((Date.now() - active.pickedUpAt) / 1000)) : 0,
          cleanEligible: active.reportedHealth === true &&
            active.minHealth >= 950 && player.wanted === 0,
          streak: player.taxiStreak || 0,
          streakBonus: player.taxiStreak > 0 &&
            Date.now() - player.taxiLastFareAt <= TAXI_STREAK_WINDOW_MS ?
              Math.min(5, player.taxiStreak) * TAXI_STREAK_BONUS : 0}} : {}),
        ...(active.id === 'trucker' ? {convoyBonusAwarded: active.bonusAwarded === true,
          convoyBonus: CONVOY_BONUS} : {}),
        started: active.started} : null,
      cars: player.cars.map(model => CAR_CATALOG.find(car => car.model === model)).filter(Boolean),
      garage: player.garage.map((entry, slot) => {
        const vehicle = this.ownedVehicle(player, slot);
        const location = vehicle?.row || entry.position;
        const x = vehicle ? location[3] : location?.[0];
        const y = vehicle ? location[4] : location?.[1];
        return {slot, active: !!vehicle, health: entry.health, paint: entry.paint,
          parkedHome: entry.parkedHome,
          parkedHomeName: homeAt(entry.parkedHome)?.name || null,
          repairCost: repairCost(entry), resprayCost: RESPRAY_COST,
          distance: pos && x !== undefined && y !== undefined ?
            Math.ceil(Math.hypot(pos.x - x, pos.y - y)) : null};
      }),
      onFoot: this.onFoot(pos?.peer),
      driving: pos?.peer.state.driving === true,
      drivingVehicle: typeof pos?.peer.state.vehicle === 'string' ?
        pos.peer.state.vehicle : null,
      race: this.raceView(player, pos),
      homes: player.homes.map(id => HOME_CATALOG.find(home => home.id === id)).filter(Boolean),
      insideHome: player.insideHome ? {id: player.insideHome, name: homeAt(player.insideHome)?.name} : null,
      catalog: {jobs: JOBS,
        supplies: SUPPLIES,
        cars: CAR_CATALOG.map(car => ({model: car.model, name: car.name,
          price: car.price, type: car.type, source: car.source,
          ...(car.source === 'archived' && !isAircraft(car) ?
            {dealers: car.dealers.filter(key => GROUND_DEALERS.some(dealer => dealer.id === key))} : {}),
          ...(isAircraft(car) ? {airports: AIRPORTS.filter(airport =>
            car.dealers?.includes(airport.dealer)).map(airport => airport.id)} : {})})),
        homes: HOME_CATALOG.map(({id, name, price, city, tier, source}) =>
          ({id, name, price, city, tier, source}))}};
  }

  note(player, text) {
    for (const peer of this.peers) if (peer.player === player && peer.ready)
      peer.send({t: 'note', text});
  }

  owned(player) {
    const cars = player.cars.map(model => CAR_CATALOG.find(car => car.model === model));
    return {t: 'owned', cars: cars.map((_, slot) => this.vehicleCode(player, slot)), out: [], login: true,
      worth: cars.map(car => car.price), stored: [], locked: [],
      rep: {level: 1 + Math.floor(player.xp / 1000)}, licence: true};
  }

  vehicleCode(player, slot) {
    const car = CAR_CATALOG.find(item => item.model === player.cars[slot]);
    const paint = player.garage[slot]?.paint;
    return paint ? `${car.model}.${paint[0]}.${paint[1]}.0.` : car.car;
  }

  homeStatus(player) {
    const originalHomes = player.homes.filter(id => HOME_CATALOG.some(home =>
      home.id === id && home.source === 'archived'));
    return {t: 'home', own: originalHomes, home: originalHomes[0] || null,
      spawn: false, most: 32, cars: {}, skins: [], stash: {}, friends: [], open: [],
      login: true, cash: player.cash};
  }

  updatePlayer(player) {
    this.save();
    for (const peer of this.peers) if (peer.player === player && peer.ready) {
      peer.send({t: 'cash', cash: player.cash});
      peer.send(this.owned(player));
      peer.send(this.homeStatus(player));
    }
  }

  addMissionVehicle(player) {
    const job = player.job;
    if (!job?.vehicleId) return;
    const mechanic = job.id === 'mechanic';
    const taxi = job.id === 'taxi';
    const thief = job.id === 'carthief';
    const trucker = job.id === 'trucker';
    const pilot = job.id === 'pilot';
    const pilotCode = pilot && job.model !== 593 ?
      CAR_CATALOG.find(item => item.model === job.model)?.car : '593.1.1.0.';
    const fire = job.id === 'fire';
    const heist = job.id === 'heist';
    const patrol = job.id === 'patrol';
    const pizza = job.id === 'pizza';
    const point = mechanic ? homeAt(job.targetHome)?.out :
      thief ? homeAt(job.pickupHome)?.out : pilot ? airportAt(job.from)?.runway : job.station;
    if (!point) return;
    const id = job.vehicleId;
    const row = [id, mechanic ? 'Roadside call' : thief ? 'Getaway car' : player.name,
      mechanic ? '410.52.39.0.' : thief ? '560.52.39.0.' :
        taxi ? taxiCab(job.model)?.car || '420.6.1.0.' :
        patrol ? '596.0.1.0.' : pizza ? '448.1.1.0.' :
          trucker ? '414.25.1.0.' : pilot ? pilotCode :
            fire ? '407.3.1.0.' : heist ? '560.52.39.0.' : '416.1.1.0.',
      rounded(point[0] + (pilot ? 0 : 4)), rounded(point[1] + (pilot ? 0 : 3)),
      rounded(point[2] + 1.1), pilot ? rounded(point[3]) : 0,
      0, 0, mechanic ? 350 : thief ? 800 : 1000, '', null];
    const restored=savedMissionVehicle(player.missionVehicle,job,row[2]);
    if(restored) {
      // Saved poses are already admitted body origins. Never apply the initial
      // task-anchor offsets or a guessed ground/suspension correction again.
      row.splice(3,6,...restored.pose);row[9]=restored.health;row[10]=restored.damage;
      while(row.length<17)row.push(null);row[16]=restored.work;
    }
    this.vehicles.set(id, {id, owner: null, missionOwner: player, row});
    player.missionVehicle=this.missionVehicleSnapshot(player);
    for (const peer of this.peers) if (peer.ready) peer.send({t: 'spawned', v: row});
  }

  missionVehicleSnapshot(player) {
    const vehicle=this.vehicles.get(player.job?.vehicleId);
    if(!vehicle||vehicle.missionOwner!==player||vehicle.id!==player.job?.vehicleId)return null;
    return savedMissionVehicle({version:1,job:player.job.id,id:vehicle.id,code:vehicle.row[2],
      pose:vehicle.row.slice(3,9),health:vehicle.row[9],damage:vehicle.row[10],work:vehicle.row[16]??0},
      player.job,vehicle.row[2]);
  }

  saveMissionVehicle(vehicle,force=false) {
    const player=vehicle.missionOwner;
    if(!player||this.vehicles.get(vehicle.id)!==vehicle||player.job?.vehicleId!==vehicle.id)return;
    const snapshot=this.missionVehicleSnapshot(player);
    if(!snapshot)return;
    player.missionVehicle=snapshot;
    if(force||Date.now()-(vehicle.lastMissionSave||0)>=5000) {
      vehicle.lastMissionSave=Date.now();this.save();
    }
  }

  removeMissionVehicle(player) {
    const id = player.job?.vehicleId;
    if (!id || !this.deleteVehicle(id)) return;
    for (const peer of this.peers) if (peer.ready) peer.send({t: 'vgone', id});
  }

  abortHeist(player, reason) {
    if (player.job?.id !== 'heist' || player.job.stage !== 'escape') return false;
    this.removeMissionVehicle(player);
    player.job = null;
    this.save();
    this.note(player, `Heist failed: ${reason}. The bag was lost.`);
    return true;
  }

  discordStart(req, res) {
    if (!this.discord.enabled) return json(res, 404, {error: 'Discord linking is not configured.'});
    const id = cookieId(req);
    if (!id || !this.players.has(id)) return json(res, 401, {error: 'Enter the game first.'});
    if (req.headers.host !== this.discord.redirectHost)
      return json(res, 400, {error: 'Open the game at its configured Discord sign-in address.'});
    res.writeHead(302, {Location: this.discord.start(id), 'Cache-Control': 'no-store'});
    res.end();
  }

  async discordCallback(req, res) {
    if (!this.discord.enabled || req.headers.host !== this.discord.redirectHost)
      return json(res, 400, {error: 'Discord callback is unavailable here.'});
    const id = cookieId(req);
    if (!id || !this.players.has(id))
      return json(res, 400, {error: 'The game account cookie is missing. Start Discord linking again.'});
    try {
      const url = new URL(req.url, this.discord.redirectUri);
      const identity = await this.discord.finish({state: url.searchParams.get('state'),
        code: url.searchParams.get('code'), iss: url.searchParams.get('iss'), playerId: id});
      const current = this.players.get(id);
      const existing = [...this.players].find(([, player]) => player.discord?.id === identity.id);
      let accountId = id;
      if (existing && existing[0] !== id) accountId = existing[0];
      else {
        if (current.discord && current.discord.id !== identity.id)
          throw new Error('This game account is already linked to another Discord account.');
        const bonusClaimed = current.discord?.bonusClaimed === true;
        current.discord = {id: identity.id, name: safeName(identity.name) || 'Discord player',
          bonusClaimed: true};
        if (!bonusClaimed) current.cash = money(current.cash + DISCORD_BONUS);
        this.updatePlayer(current);
        this.flushSync();
      }
      const secure = new URL(this.discord.redirectUri).protocol === 'https:' ? '; Secure' : '';
      res.writeHead(302, {Location: '/', 'Cache-Control': 'no-store',
        'Set-Cookie': `${COOKIE}=${accountId}; Path=/; HttpOnly; SameSite=Lax${secure}`});
      res.end();
    } catch (error) {
      // OAuth codes, tokens, and secrets are intentionally absent from the response.
      const html = '<!doctype html><html lang="en"><meta charset="utf-8"><title>Discord sign-in failed</title>' +
        '<body style="font:16px system-ui;padding:2rem"><h1>Discord sign-in failed</h1>' +
        '<p>Return to the game and try again. Guest play is still available.</p><a href="/">Return to game</a></body></html>';
      res.writeHead(400, {'Content-Type': 'text/html; charset=utf-8',
        'Content-Length': Buffer.byteLength(html), 'Cache-Control': 'no-store'});
      res.end(html);
    }
  }

  ownedVehicle(player, slot) {
    return [...this.vehicles.values()].find(vehicle => vehicle.owner === player && vehicle.slot === slot);
  }

  vehicleClaim(vehicle) {
    const claim = vehicle && this.vehicleClaims.get(vehicle.id);
    return claim?.vehicle === vehicle ? claim : null;
  }

  passengerClaim(peer) {
    const claim=this.passengerClaims.get(peer);
    return claim && this.vehicles.get(claim.vehicle.id)===claim.vehicle ? claim : null;
  }

  validPassengerSeat(vehicle,seat) {
    const model=Number(vehicle?.row[2]?.split('.')[0]);
    return Number.isInteger(seat)&&seat>0&&seat<(passengerSeats.get(model) || 0);
  }

  passengerPose(claim,state=claim.peer.state) {
    const vehicle=claim.vehicle,driver=this.vehicleDriver(vehicle)?.state;
    return {...state,walking:true,driving:false,passenger:true,riding:vehicle.id,seat:claim.seat,
      // Internal occupied-body membership also protects coupling/garage rules.
      // row35 remains absent for passengers; only row34 carries that attachment.
      vehicle:vehicle.id,parked:undefined,x:vehicle.row[3],y:vehicle.row[4],z:vehicle.row[5],
      // An aimed passenger's world-space gun heading remains actor input;
      // the row34 seat attachment still owns their body transformation.
      heading:Number.isFinite(state?.aim)&&Number.isFinite(state.heading)?state.heading:vehicle.row[6],
      pitch:vehicle.row[7],roll:vehicle.row[8],move:0,air:false,
      vx:driver?.vx || 0,vy:driver?.vy || 0,vz:driver?.vz || 0,
      speed:driver?.speed || 0};
  }

  releasePassengerClaim(claim,{correct=false,publish=false}={}) {
    if(this.passengerClaims.get(claim.peer)!==claim)return;
    this.passengerClaims.delete(claim.peer);
    const peer=claim.peer;
    if(claim.active && peer.state) {
      peer.state={...peer.state,riding:undefined,seat:undefined,passenger:false,
        vehicle:undefined,parked:undefined,driving:false,walking:true,move:0,air:false};
    }
    if(correct && !peer.closed && this.peers.has(peer)) {
      peer.send({t:'enter',v:claim.vehicle.id,seat:claim.seat,ok:false});
      if(peer.player.health>0 && !peer.player.insideHome && claim.active) {
        const row=claim.vehicle.row;
        this.sendTeleport(peer,{t:'tp',x:row[3],y:row[4],z:row[5],h:tpHeadingFromRadians(finite(row[6])),g:1},
          {source:'passenger'});
      }
    }
    if(publish)this.publishPlayerRows();
  }

  prunePassengerClaims() {
    const now=Date.now();
    for(const claim of this.passengerClaims.values()) {
      const peer=claim.peer;
      if(this.vehicles.get(claim.vehicle.id)!==claim.vehicle || !this.peers.has(peer) || peer.closed ||
         !peer.ready || peer.player.health<=0 || peer.player.insideHome || claim.vehicle.row[9]<=0 ||
         !this.validPassengerSeat(claim.vehicle,claim.seat) ||
         (claim.active ? now-peer.lastSeen>10000 : now>=claim.until))
        this.releasePassengerClaim(claim,{correct:true});
    }
  }

  requestPassengerEntry(peer,id,seat) {
    this.prunePassengerClaims();
    const vehicle=typeof id==='string'&&id.length>0&&id.length<=64 ? this.vehicles.get(id) : null;
    if(!vehicle || !this.validPassengerSeat(vehicle,seat) || !this.peers.has(peer) || peer.closed ||
       !peer.ready || peer.player.health<=0 || peer.player.insideHome || vehicle.row[9]<=0 ||
       !this.validVehiclePose(peer.state) || Date.now()-peer.lastSeen>10000 ||
       [...this.vehicleClaims.values()].some(claim=>claim.peer===peer))return false;
    const current=this.passengerClaim(peer);
    if(current)return current.vehicle===vehicle&&current.seat===seat;
    if([...this.passengerClaims.values()].some(claim=>claim.vehicle===vehicle&&claim.seat===seat) ||
       Math.hypot(peer.state.x-vehicle.row[3],peer.state.y-vehicle.row[4],peer.state.z-vehicle.row[5])>8)
      return false;
    this.invalidateTerminalVehicleReports(vehicle);
    this.passengerClaims.set(peer,{vehicle,peer,seat,until:Date.now()+12000,active:false});
    return true;
  }

  preparePassengerReport(peer,message) {
    const current=this.passengerClaim(peer);
    const riding=typeof message.riding==='string' ? message.riding : null;
    if(!riding) {
      // Foot frames during get-in do not cancel a pending seat reservation.
      if(current?.active)this.releasePassengerClaim(current);
      return message;
    }
    if(message.driving===true || message.walking!==true || !Number.isInteger(message.skin) ||
       message.skin<0 || message.skin>20000 || !this.validVehiclePose(message) ||
       !this.requestPassengerEntry(peer,riding,message.seat)) {
      if(!current && Date.now()>=(peer.lastSeatRejection || 0)+1000) {
        peer.lastSeatRejection=Date.now();
        peer.send({t:'enter',v:riding,seat:Number.isInteger(message.seat)?message.seat:-1,ok:false});
        const at=peer.state;
        // The archive has no passenger reservation RPC. Its normal tp handler
        // cancels ub and restores foot ownership after a rejected implicit seat.
        if(this.validVehiclePose(at))this.sendTeleport(peer,{t:'tp',x:at.x,y:at.y,z:at.z,h:tpHeadingFromRadians(finite(at.heading)),g:1},
          {source:'passenger'});
      }
      return null;
    }
    const claim=this.passengerClaim(peer);
    claim.active=true;
    return this.passengerPose(claim,message);
  }

  validVehiclePose(value) {
    return value && typeof value === 'object' &&
      [value.x,value.y,value.z].every(Number.isFinite) &&
      Math.abs(value.x)<=6000 && Math.abs(value.y)<=6000 && value.z>=-200 && value.z<=1000 &&
      ['heading','pitch','roll'].every(key => value[key]===undefined || Number.isFinite(value[key])) &&
      (value.health===undefined || Number.isFinite(value.health) && value.health>=0 && value.health<=1000) &&
      (value.damage===undefined || typeof value.damage==='string' && value.damage.length<=512) &&
      (value.w===undefined || Number.isFinite(value.w));
  }

  vehicleDriver(vehicle) {
    const claim=this.vehicleClaim(vehicle),peer=claim?.peer;
    return claim?.driving && this.peers.has(peer) && !peer.closed && peer.ready &&
      peer.player.health>0 && !peer.player.insideHome && peer.state?.driving===true &&
      peer.state.vehicle===vehicle.id && peer.state.car===vehicle.row[2] ? peer : null;
  }

  publishVehicle(vehicle) {
    if(this.vehicles.get(vehicle.id)!==vehicle)return;
    for(const peer of this.peers)if(peer.ready&&!peer.player.insideHome)
      peer.send({t:'veh',v:vehicle.row.slice()});
  }

  trafficDoorPosition(peer,now) {
    const state=peer.state;
    if(!peer.trafficEnabled||!this.peers.has(peer)||peer.closed||!peer.ready||peer.player.health<=0||
       peer.player.insideHome||this.passengerClaim(peer)||!this.onFoot(peer)||state.driving===true||!this.validVehiclePose(state)||
       now-peer.lastSeen>10000||peer.positionAckEnabled&&!this.placement.matches(peer,state.placement))return null;
    return [state.x,state.y,state.z];
  }

  materializeTraffic(peer,id,why) {
    const now=Date.now(),position=this.trafficDoorPosition(peer,now);
    if(!this.traffic||!position||why!=='door'||!Number.isInteger(id)||id<0||id>65534)return false;
    const previous=[...this.vehicles.values()].find(v=>v.trafficOrigin?.id===id);
    if(previous){
      if(Math.hypot(...position.map((v,i)=>v-previous.row[3+i]))>8)return false;
      this.publishVehicle(previous);return true;
    }
    if([...this.vehicles.values()].filter(v=>v.trafficOrigin).length>=64)return false;
    const door=this.traffic.nearbyDoor(peer,id,position,now);
    if(!door)return false;
    const {actor,pose}=door;
    const pending=this.trafficDoorRequests.get(peer);
    if(pending)return pending.actor===actor && now<pending.until;
    for(const request of this.trafficDoorRequests.values())if(request.actor===actor)return false;
    if(pose.speed>0){
      // Keep the compact driver and the actual lane clock until braking finishes.
      // A player cannot stop a passing car whose normal stopping distance puts it out of reach.
      const travel=this.traffic.stoppingDistance(pose.speed);
      if(Math.hypot(pose.position[0]+pose.direction[0]*travel-position[0],
                    pose.position[1]+pose.direction[1]*travel-position[1],pose.position[2]-position[2])>8)return false;
      this.trafficDoorRequests.set(peer,{actor,requestedAt:now,until:now+2500,placement:peer.positionAckEnabled ? peer.state.placement : null});
      return true;
    }
    if(!this.registerTrafficVehicle(actor,pose,now))return false;
    this.publishTraffic(now,false);
    return true;
  }

  registerTrafficVehicle(actor,pose,now) {
    if([...this.vehicles.values()].filter(v=>v.trafficOrigin).length>=64)return false;
    const id=actor.id;
    const registered='traffic-'+id+'-'+actor.generation;
    if(this.vehicles.has(registered))return false;
    // Compact body translation and registered wire rows both use the model's
    // ground anchor. Mesh/model origin is added by the native car owner once.
    const row=[registered,'Traffic',`${actor.model.id}.${actor.colors[0]}.${actor.colors[1]}.0.`,
      ...pose.position.map(value=>rounded(value)),rounded(-pose.heading),0,0,actor.health,'',null,null,this.traffic.registeredDriver(actor),id,null,0];
    const vehicle={id:registered,row,trafficOrigin:{id,generation:actor.generation,exit:actor.model.driverExit},lastTrafficObserved:now};
    if(!this.traffic.retire(id,actor.generation))return false;
    this.vehicles.set(registered,vehicle);
    // The registry identity reaches each socket before compact removal. No
    // enter ACK or local driving permission is fabricated by this transfer.
    this.publishVehicle(vehicle);return true;
  }

  pendingTrafficStops(now,registerStopped) {
    const braking=new Map();
    for(const [peer,request] of this.trafficDoorRequests){
      const actor=request.actor,position=this.trafficDoorPosition(peer,now);
      if(now>=request.until||!position||(request.placement && !this.placement.matches(peer,request.placement))||
         this.traffic.actors.get(actor.id)!==actor||!this.traffic.interest.get(peer)?.has(actor.id)||
         Math.hypot(...actor.pose.position.map((value,i)=>value-position[i]))>8){
        this.trafficDoorRequests.delete(peer);
        continue;
      }
      if(registerStopped&&actor.state.speed===0&&actor.state.wanted===0){
        const pose=this.traffic.poseAt(actor,now);
        this.trafficDoorRequests.delete(peer);
        if(pose&&pose.speed===0)this.registerTrafficVehicle(actor,pose,now);
      }else braking.set(actor,request.requestedAt);
    }
    return braking;
  }

  releaseVehicleClaim(claim,{publish=true,removeActor=false,driverDisconnected=false}={}) {
    if(this.vehicleClaims.get(claim.vehicle.id)!==claim)return;
    this.vehicleClaims.delete(claim.vehicle.id);
    if(this.vehicles.get(claim.vehicle.id)!==claim.vehicle)return;
    claim.vehicle.row[11]=null;
    // The browser sends its parked body before its on-foot frame. If the
    // connection ends between the two, finish the accepted body update once.
    if(driverDisconnected && claim.driving && claim.exitPose && claim.peer.player.health>0 &&
       !claim.peer.player.insideHome && claim.vehicle.row[9]>0)
      this.writeVehiclePose(claim.vehicle,claim.exitPose);
    if(claim.driving && claim.vehicle.trafficOrigin)claim.vehicle.row[13]=null;
    if(claim.driving)this.saveVehicleGarage(claim.vehicle,true);
    if(!claim.driving || !publish)return;
    if(removeActor)for(const other of this.peers)if(other.ready&&other!==claim.peer)
      other.send({t:'gone',id:String(claim.peer.player.number)});
    // Replace the remote driving row before making its parked counterpart
    // visible. The logical vehicle and coupling ID never disappear.
    this.publishPlayerRows();
    this.publishVehicle(claim.vehicle);
  }

  terminalVehicleBody(vehicle) {
    return [2,3,4,5,6,7,8,9,10,16].map(index=>vehicle.row[index]);
  }

  invalidateTerminalVehicleReports(vehicle) {
    for(const [peer,record] of this.terminalVehicleReports)
      if(record.vehicle===vehicle)this.terminalVehicleReports.delete(peer);
  }

  rememberTerminalVehicleReport(claim,now) {
    const peer=claim.peer,vehicle=claim.vehicle;
    if(!claim.driving || !peer.healthAckEnabled || !peer.inventoryEnabled ||
       !peer.ready || peer.closed || !this.peers.has(peer) || peer.player.health!==0 ||
       typeof peer.inventoryConnection!=='string' || !peer.inventoryConnection ||
       !Number.isFinite(peer.lastSeen) || now>=peer.lastSeen+10000 ||
       peer.state?.driving!==true || peer.state.vehicle!==vehicle.id ||
       peer.state.car!==vehicle.row[2] || this.vehicles.get(vehicle.id)!==vehicle)return;
    this.terminalVehicleReports.set(peer,{vehicle,owner:vehicle.owner,slot:vehicle.slot,
      connection:peer.inventoryConnection,until:peer.lastSeen+10000,
      body:this.terminalVehicleBody(vehicle)});
  }

  pruneTerminalVehicleReports(now=Date.now()) {
    for(const [peer,record] of this.terminalVehicleReports) {
      const vehicle=record.vehicle;
      if(now>=record.until || !this.peers.has(peer) || peer.closed || !peer.ready ||
         peer.player.health!==0 || peer.inventoryConnection!==record.connection ||
         this.vehicles.get(vehicle.id)!==vehicle || vehicle.owner!==record.owner ||
         vehicle.slot!==record.slot || this.vehicleClaim(vehicle) ||
         !this.terminalVehicleBody(vehicle).every((value,index)=>Object.is(value,record.body[index])))
        this.terminalVehicleReports.delete(peer);
    }
  }

  completeTerminalVehicleReport(peer,message) {
    const record=this.terminalVehicleReports.get(peer);
    // A queued driver frame cannot reclaim its dead actor's seat. Only the
    // next on-foot release can consume this one-shot completion record.
    if(!record || message.walking!==true || message.driving===true)return;
    this.terminalVehicleReports.delete(peer);
    const vehicle=record.vehicle,parked=message.parked;
    if(message.health!==0 || message.vehicle!==vehicle.id || message.car!==vehicle.row[2] ||
       !this.validVehiclePose(parked) || !Number.isInteger(parked.health) ||
       parked.health<0 || parked.health>vehicle.row[9] ||
       Math.hypot(parked.x-vehicle.row[3],parked.y-vehicle.row[4],parked.z-vehicle.row[5])>16)return;
    // Reuse the existing16-unit first-driver handoff envelope. The deadline
    // remains the old driver's lastSeen+10s; retries never extend it.
    this.writeVehiclePose(vehicle,parked);
    this.reconcileParkedVehicleCondition(message,vehicle);
    this.publishVehicle(vehicle);
    return true;
  }

  pruneVehicleClaims() {
    const now=Date.now();
    this.pruneTerminalVehicleReports(now);
    for(const claim of this.vehicleClaims.values()) {
      const peer=claim.peer,vehicle=claim.vehicle;
      const driverDisconnected=!this.peers.has(peer) || peer.closed || (claim.driving && now-peer.lastSeen>10000);
      if(this.vehicles.get(vehicle.id)!==vehicle || driverDisconnected ||
         !peer.ready || peer.player.health<=0 || peer.player.insideHome ||
         vehicle.row[9]<=0 || (!claim.driving && now>=claim.until)) {
        this.rememberTerminalVehicleReport(claim,now);
        this.releaseVehicleClaim(claim,{removeActor:claim.driving,driverDisconnected});
      }
    }
    this.prunePassengerClaims();
  }

  requestVehicleEntry(peer,id) {
    this.pruneVehicleClaims();
    const vehicle=typeof id==='string'&&id.length>0&&id.length<=64 ? this.vehicles.get(id) : null;
    if(!vehicle || this.passengerClaim(peer) || !this.peers.has(peer) || peer.closed || !peer.ready || peer.player.health<=0 ||
       peer.player.insideHome || vehicle.row[9]<=0 ||
       vehicle.missionOwner && vehicle.missionOwner!==peer.player ||
       !this.validVehiclePose(peer.state) || Date.now()-peer.lastSeen>10000 ||
       Math.hypot(peer.state.x-vehicle.row[3],peer.state.y-vehicle.row[4],peer.state.z-vehicle.row[5])>8)
      return false;
    const existing=this.vehicleClaim(vehicle);
    if(existing)return existing.peer===peer;
    if([...this.vehicleClaims.values()].some(claim=>claim.peer===peer))return false;
    // The public enter promise times out after four seconds. Allow its asset
    // and get-in transition to finish, but do not let repeated requests extend
    // a reservation forever. An acknowledgement alone changes no appearance.
    this.invalidateTerminalVehicleReports(vehicle);
    this.vehicleClaims.set(id,{vehicle,peer,until:Date.now()+12000,driving:false,exitPose:null});
    return true;
  }

  prepareVehicleReport(peer,message) {
    const current=[...this.vehicleClaims.values()].find(claim=>claim.peer===peer&&claim.driving);
    if(message.driving!==true) {
      // The browser's stand/get-in controller is itself parked until resume(),
      // so its ordinary foot reports include a parked snapshot after entry ACK.
      // That is not a cancellation. Native peers explicitly report their final
      // parked state when cancelling; either client may also send t:exit.
      const pending=[...this.vehicleClaims.values()].find(claim=>claim.peer===peer&&
        message.vehicle===claim.vehicle.id&&message.car===claim.vehicle.row[2]&&
        this.validVehiclePose(message.parked));
      return {release:current || (peer.inventoryEnabled ? pending : null),parked:pending?.vehicle};
    }
    // The original serializer deliberately omits vehicle for cG.local free-play
    // cars. Such an actor owns no server vehicle and cannot hide/update one.
    if(this.unboundVehicleReport(message))return {release:current};
    const vehicle=typeof message.vehicle==='string' ? this.vehicles.get(message.vehicle) : null;
    const claim=this.vehicleClaim(vehicle);
    if(!claim || claim.peer!==peer || current && current!==claim ||
       !this.peers.has(peer) || peer.closed || peer.player.health<=0 || peer.player.insideHome ||
       vehicle.row[9]<=0 || vehicle.missionOwner && vehicle.missionOwner!==peer.player ||
       message.car!==vehicle.row[2] || !this.validVehiclePose(message) ||
       !claim.driving && (Date.now()>=claim.until ||
         Math.hypot(message.x-vehicle.row[3],message.y-vehicle.row[4],message.z-vehicle.row[5])>16))
      return null;
    return {claim,start:!claim.driving};
  }

  unboundVehicleReport(message) {
    if(message.vehicle!==undefined&&message.vehicle!==null)return false;
    if(typeof message.car!=='string'||message.car.length>64||!this.validVehiclePose(message))return false;
    const model=Number(message.car.split('.')[0]);
    return Number.isInteger(model)&&model>=400&&model<=611;
  }

  writeVehiclePose(vehicle,report) {
    if(!this.validVehiclePose(report))return false;
    const condition=`${vehicle.row[9]}:${vehicle.row[10]}`;
    for(const [index,key] of [[3,'x'],[4,'y'],[5,'z'],[6,'heading'],[7,'pitch'],[8,'roll']])
      if(report[key]!==undefined)vehicle.row[index]=rounded(report[key]);
    if(Number.isFinite(report.health))vehicle.row[9]=Math.min(vehicle.row[9],Math.round(report.health));
    if(typeof report.damage==='string'&&report.damage)vehicle.row[10]=report.damage;
    if(Number.isFinite(report.w)) {
      while(vehicle.row.length<17)vehicle.row.push(null);
      vehicle.row[16]=Math.round(Math.max(0,Math.min(2500,report.w)));
    }
    this.saveVehicleGarage(vehicle,condition!==`${vehicle.row[9]}:${vehicle.row[10]}`);
    for(const passenger of this.passengerClaims.values())if(passenger.vehicle===vehicle&&passenger.active)
      passenger.peer.state=this.passengerPose(passenger);
    return true;
  }

  reconcileParkedVehicleCondition(message,vehicle) {
    if(message.vehicle!==vehicle.id || message.car!==vehicle.row[2] ||
       !this.validVehiclePose(message.parked))return;
    this.parkedVehicleReports.set(message,{vehicle,lifetime:vehicle.parkedPublicationLifetime});
    message.parked={...message.parked,health:vehicle.row[9],damage:vehicle.row[10]};
  }

  saveVehicleGarage(vehicle,force=false) {
    if(vehicle.missionOwner){this.saveMissionVehicle(vehicle,force);return;}
    const entry=vehicle.owner?.garage[vehicle.slot];
    if(!entry)return;
    entry.position=vehicle.row.slice(3,7);entry.pitch=vehicle.row[7];entry.roll=vehicle.row[8];
    entry.health=vehicle.row[9];entry.damage=vehicle.row[10];entry.work=vehicle.row[16] || 0;
    if(force || Date.now()-(vehicle.lastGarageSave || 0)>=5000) {
      vehicle.lastGarageSave=Date.now();this.save();
    }
  }

  finishVehicleReport(peer,message,change) {
    if(change.claim) {
      const claim=change.claim,vehicle=claim.vehicle;
      if(peer.player.health<=0) {this.releaseVehicleClaim(claim,{removeActor:claim.driving});return;}
      if(change.start)vehicle.parkedPublicationLifetime={};
      let sitterChanged=false;
      const sitter=vehicle.trafficOrigin && vehicle.row[13];
      if(sitter && change.start){
        const side=message.act===6 || claim.trafficSide===1 ? 1:-1;
        const profile=vehicle.trafficOrigin.exit;
        const exit=side===1 ? profile?.right ?? profile : profile;
        if(sitter[1]===0 && exit && this.population){
          // Use the stopped server body. A queued first driver report may
          // already have a different position; subsequent reports cannot move the victim.
          const [x,y]=exit.offset,heading=vehicle.row[6],pitch=vehicle.row[7],roll=-vehicle.row[8];
          const rx=x*Math.cos(roll),rz=-x*Math.sin(roll);
          const ry=y*Math.cos(pitch)-rz*Math.sin(pitch);
          const feet=[vehicle.row[3]+rx*Math.cos(heading)-ry*Math.sin(heading),
            vehicle.row[4]+rx*Math.sin(heading)+ry*Math.cos(heading),
            vehicle.row[5]+y*Math.sin(pitch)+rz*Math.cos(pitch)];
          vehicle.trafficOrigin.release={skin:sitter[0],feet,readyAt:Date.now()+1000*(exit.opening+exit.duration),recovery:exit.recovery};
        }
        vehicle.row[13]=[sitter[0],side===1?41:40];
        claim.trafficPullAt=Date.now();
      }
      if(sitter && (message.act===5 || message.act===6))claim.trafficPullSeen=true;
      if(sitter && !change.start && message.act!==5 && message.act!==6 &&
         (claim.trafficPullSeen || Date.now()-claim.trafficPullAt>=4000)){
        vehicle.row[13]=null;sitterChanged=true;
      }
      claim.driving=true;
      vehicle.row[11]=String(peer.player.number);
      // An explicit browser exit supplies the final body pose before the next
      // foot report. Do not overwrite that snapshot with a queued drive frame.
      if(!claim.exitPose)this.writeVehiclePose(vehicle,message);
      if(change.start) {
        // Original parked-row slot11 is the driver marker. Publish it before
        // the driving row; the real manager keeps a stand-in until handed(id)
        // confirms the driven body exists. vgone would create a60s tombstone.
        this.publishVehicle(vehicle);
        this.publishPlayerRows();
      }else if(sitterChanged)this.publishVehicle(vehicle);
    }
    if(change.release) {
      const claim=change.release,vehicle=claim.vehicle;
      const parked=message.vehicle===vehicle.id&&message.car===vehicle.row[2] ? message.parked : null;
      if(claim.driving)this.writeVehiclePose(vehicle,this.validVehiclePose(parked) ? parked : claim.exitPose);
      this.reconcileParkedVehicleCondition(message,vehicle);
      this.releaseVehicleClaim(claim);
    }else if(change.parked)this.reconcileParkedVehicleCondition(message,change.parked);
    this.prunePassengerClaims();
  }

  reportVehicleExit(peer,message) {
    const passenger=this.passengerClaim(peer);
    if(passenger && passenger.vehicle.id===message.v) {
      if(message.seat===undefined || message.seat===passenger.seat)
        this.releasePassengerClaim(passenger,{publish:passenger.active});
      return;
    }
    const vehicle=typeof message.v==='string' ? this.vehicles.get(message.v) : null;
    const claim=this.vehicleClaim(vehicle);
    if(!claim || claim.peer!==peer)return;
    if(!claim.driving) {this.releaseVehicleClaim(claim,{publish:false});return;}
    const report=message.parked || {x:message.x,y:message.y,z:message.z,
      heading:message.h,pitch:message.p,roll:message.r,health:message.hp,damage:message.d,w:message.w};
    if(this.validVehiclePose(report))claim.exitPose={...report};
    // Actual foot state, disconnect or death completes release. The request
    // itself is not proof that the actor/get-out animation has finished.
  }

  assertVehicleUnoccupied(vehicle) {
    if (vehicle && (this.vehicleClaim(vehicle) || [...this.passengerClaims.values()].some(claim=>claim.vehicle===vehicle) || [...this.peers].some(peer => peer.ready &&
        peer.state?.vehicle === vehicle.id &&
        peer.state.passenger === true)))
      throw new Error('Wait until everyone leaves this vehicle.');
  }

  removeOwnedVehicle(vehicle) {
    if (!vehicle || !this.deleteVehicle(vehicle.id)) return;
    for (const peer of this.peers) if (peer.ready) peer.send({t: 'vgone', id: vehicle.id});
  }

  deleteVehicle(id) {
    if(!this.vehicles.has(id))return false;
    this.invalidateTerminalVehicleReports(this.vehicles.get(id));
    const claim=this.vehicleClaim(this.vehicles.get(id));
    if(claim)this.releaseVehicleClaim(claim,{publish:false});
    for(const passenger of this.passengerClaims.values())if(passenger.vehicle.id===id)
      this.releasePassengerClaim(passenger,{correct:true});
    if(this.coupling?.removeVehicle(id))this.broadcastCouplings();
    return this.vehicles.delete(id);
  }

  broadcastCouplings(ackPeer=null,ack=null,onlyAck=false) {
    if(!this.coupling?.enabled)return;
    const state=this.coupling.snapshot();
    if(!onlyAck){
      const remaining=new Set(state.links.map(l=>l.trailer));
      for(const target of this.lastCouplingTargets || [])if(!remaining.has(target))
        for(const peer of this.peers)if(peer.ready&&!peer.couplingAckEnabled)peer.send({t:'unhitch',v:target});
      this.lastCouplingTargets=remaining;
    }
    for(const peer of this.peers)if(peer.ready&&peer.couplingAckEnabled&&(!onlyAck||peer===ackPeer))
      peer.send({t:'couplings',state,...(peer===ackPeer&&ack?{ack}:{})});
  }

  handleHitch(peer,message) {
    if(!this.coupling?.enabled||!peer.ready)return;
    let sequence=null;
    if(peer.inventoryEnabled){
      if(!peer.couplingAckEnabled||message.c!==peer.inventoryConnection||
         !Number.isSafeInteger(message.s)||message.s<1)return;
      sequence=message.s;peer.processedCouplingSequence ??=0;
      if(sequence<=peer.processedCouplingSequence){
        const accepted=peer.couplingResults?.get(sequence)===true;
        this.broadcastCouplings(peer,{connection:peer.inventoryConnection,sequence,processed:peer.processedCouplingSequence,accepted},true);
        return;
      }
      if(sequence!==peer.processedCouplingSequence+1)return;
    }
    const before=this.coupling.snapshot().revision;
    const result=this.coupling.request({peer,parent:message.v,trailer:message.tr,kind:message.kind,
      vehicles:this.vehicles,peers:this.peers,now:Date.now()});
    // The archived browser attaches locally before reporting hitch. Its real
    // unhitch handler releases by TARGET ID, so a rejected legacy report must
    // explicitly undo that prediction rather than leave an unconfirmed joint.
    if(!result.accepted&&!peer.inventoryEnabled&&typeof message.tr==='string')peer.send({t:'unhitch',v:message.tr});
    let ack=null;
    if(sequence!==null){
      peer.processedCouplingSequence=sequence;peer.couplingResults ||=new Map();
      peer.couplingResults.set(sequence,result.accepted);
      while(peer.couplingResults.size>32)peer.couplingResults.delete(peer.couplingResults.keys().next().value);
      ack={connection:peer.inventoryConnection,sequence,processed:sequence,accepted:result.accepted};
    }
    this.broadcastCouplings(peer,ack,before===this.coupling.snapshot().revision);
  }

  addOwnedVehicle(player, slot) {
    const car = CAR_CATALOG.find(item => item.model === player.cars[slot]);
    const entry = player.garage[slot];
    if (!car || !entry?.position) return null;
    const id = `local-${this.nextVehicle++}`;
    const [x, y, z, heading] = entry.position;
    const row = [id, player.name, this.vehicleCode(player, slot), x, y, z, heading,
      finite(entry.pitch),finite(entry.roll),entry.health,entry.damage,null,null,null,null,null,finite(entry.work)];
    const vehicle = {id, owner: player, slot, row, lastGarageSave: 0};
    this.vehicles.set(id, vehicle);
    for (const peer of this.peers) if (peer.ready) peer.send({t: 'spawned', v: row});
    return vehicle;
  }

  updateUnattendedVehicle(peer, message) {
    // The public client reports nearby unoccupied physics using eI/vmove.
    // These authority checks belong to this independent local server.
    if (!peer.ready || this.passengerClaim(peer) || peer.player.insideHome || typeof message.v !== 'string') return;
    const vehicle = this.vehicles.get(message.v), at = this.position(peer.player);
    const claim=this.vehicleClaim(vehicle);
    if(claim && (claim.driving || claim.peer!==peer))return;
    if (!vehicle || !at || [...this.passengerClaims.values()].some(claim=>claim.vehicle===vehicle&&claim.active) || this.coupling && !this.coupling.canMove(peer,vehicle.id) || vehicle.missionOwner && vehicle.missionOwner !== peer.player ||
        [...this.peers].some(other => other.ready && other.state?.vehicle === vehicle.id &&
          (other.state.driving === true || other.state.passenger === true))) return;
    if (![message.x,message.y,message.z,message.h,message.p,message.r].every(Number.isFinite) ||
        Math.abs(message.x)>6000 || Math.abs(message.y)>6000 || message.z< -200 || message.z>1000 ||
        Math.hypot(at.x-vehicle.row[3],at.y-vehicle.row[4],at.z-vehicle.row[5])>80 ||
        Math.hypot(at.x-message.x,at.y-message.y,at.z-message.z)>80) return;
    const condition=`${vehicle.row[9]}:${vehicle.row[10]}`;
    vehicle.row[3]=rounded(message.x);vehicle.row[4]=rounded(message.y);vehicle.row[5]=rounded(message.z);
    vehicle.row[6]=rounded(message.h);vehicle.row[7]=rounded(message.p);vehicle.row[8]=rounded(message.r);
    if (Number.isFinite(message.hp)) vehicle.row[9]=Math.min(vehicle.row[9],
      Math.max(0,Math.min(1000,Math.round(message.hp))));
    // As with an active driver's report, an empty prediction cannot repair
    // accepted damage. Actual workshop/repair actions own condition resets.
    if (typeof message.d==='string'&&message.d) vehicle.row[10]=message.d.slice(0,512);
    if (Number.isFinite(message.w)) {
      while (vehicle.row.length<17) vehicle.row.push(null);
      vehicle.row[16]=Math.round(Math.max(0,Math.min(2500,message.w)));
    }
    if (vehicle.owner) {
      const entry=vehicle.owner.garage[vehicle.slot];
      entry.position=vehicle.row.slice(3,7);entry.health=vehicle.row[9];entry.damage=vehicle.row[10];
      entry.pitch=vehicle.row[7];entry.roll=vehicle.row[8];entry.work=vehicle.row[16] || 0;
      if (Date.now()-vehicle.lastGarageSave>5000) {vehicle.lastGarageSave=Date.now();this.save();}
    }else if(vehicle.missionOwner)this.saveMissionVehicle(vehicle,condition!==`${vehicle.row[9]}:${vehicle.row[10]}`);
    for (const other of this.peers) if (other!==peer && other.ready && !other.player.insideHome)
      other.send({t:'veh',v:vehicle.row});
  }

  spawnOwnedCar(player, slot) {
    const pos = this.position(player);
    if (!pos) throw new Error('Enter the game before spawning a car.');
    const car = CAR_CATALOG.find(item => item.model === player.cars[slot]);
    if (!car) throw new Error('That car is not in your garage.');
    const entry = player.garage[slot];
    const parkedHome = homeAt(entry.parkedHome);
    if (parkedHome && (!player.homes.includes(parkedHome.id) ||
        Math.hypot(pos.x - parkedHome.out[0], pos.y - parkedHome.out[1]) > 25))
      throw new Error(`Go to ${parkedHome.name} to retrieve this parked vehicle.`);
    const hangar = isAircraft(car) ? hangarFor(pos, car) : null;
    if (isAircraft(car) && !hangar)
      throw new Error('Go to an airport hangar to spawn this aircraft.');
    const old = this.ownedVehicle(player, slot);
    this.assertVehicleUnoccupied(old);
    const remaining = [...this.vehicles.values()].filter(vehicle =>
      vehicle.owner === player && vehicle !== old);
    if (remaining.length >= 3) this.assertVehicleUnoccupied(remaining[0]);
    if (old) this.removeOwnedVehicle(old);
    const mine = [...this.vehicles.values()].filter(vehicle => vehicle.owner === player);
    if (mine.length >= 3) {
      const oldest = mine[0];
      player.garage[oldest.slot].active = false;
      this.removeOwnedVehicle(oldest);
    }
    // Vehicle origins sit above their tyres. Ground-height origins can embed
    // the body in the map and make the physics engine launch it on entry.
    entry.position = hangar ?
      [rounded(hangar.stand[0] + 4), rounded(hangar.stand[1] + 3),
        rounded(hangar.stand[2] + 1.1), 0] :
      [rounded(pos.x + 4), rounded(pos.y + 3), rounded(pos.z + 1.1), 0];
    entry.active = true;
    entry.pitch=0;entry.roll=0;
    entry.parkedHome = null;
    this.addOwnedVehicle(player, slot);
    this.save();
    return `${car.name} ${parkedHome ? 'retrieved' : old ? 'recalled' : 'spawned'} at ${hangar?.name || parkedHome?.name || 'your location'}.`;
  }

  action(player, action, input) {
    const pos = this.position(player);
    const relocates=['home.enter','home.exit','home.visit'].includes(action)||
      action==='job.start'&&input.job==='pilot';
    if(relocates&&pos?.peer.positionAckEnabled&&!this.placement.canIssue(pos.peer))
      throw new Error('Placement session expired. Reconnect before teleporting.');
    let message;
    this.expireRace();
    if (action === 'explore.track') {
      if (input.id === null) {
        player.trackedDiscovery = null;
        message = 'Exploration marker cleared.';
      } else {
        const home = DISCOVERY_IDS.includes(input.id) && homeAt(input.id);
        if (!home) throw new Error('Choose a listed discovery.');
        if (player.discoveries.includes(home.id)) throw new Error('You already found this location.');
        player.trackedDiscovery = home.id;
        message = `Tracking ${home.name}. Follow the objective box.`;
      }
      this.save();
    } else if (action === 'explore.claim') {
      const id = input.id || player.trackedDiscovery;
      const home = DISCOVERY_IDS.includes(id) && homeAt(id);
      if (!home) throw new Error('Choose a listed discovery to claim.');
      if (player.discoveries.includes(id)) throw new Error('You already found this location.');
      if (!pos || !this.onFoot(pos.peer) ||
          Math.hypot(pos.x - home.out[0], pos.y - home.out[1]) > MISSION_RADIUS)
        throw new Error('Stand on foot within 12 m of the marked location.');
      player.discoveries.push(id);
      if (player.trackedDiscovery === id) player.trackedDiscovery = null;
      player.cash = money(player.cash + DISCOVERY_PAY);
      player.xp = money(player.xp + DISCOVERY_XP);
      const finished = player.discoveries.length === DISCOVERY_IDS.length;
      if (finished) {
        player.cash = money(player.cash + DISCOVERY_FINISH_PAY);
        player.xp = money(player.xp + DISCOVERY_FINISH_XP);
      }
      this.updatePlayer(player);
      message = `${home.name} discovered: +$${DISCOVERY_PAY}, +${DISCOVERY_XP} XP.` +
        (finished ? ` Trail complete: +$${DISCOVERY_FINISH_PAY}, +${DISCOVERY_FINISH_XP} XP bonus.` : '');
    } else if (action === 'party.create') {
      if (this.partyOf(player)) throw new Error('You are already in a group.');
      const id = crypto.randomBytes(6).toString('hex');
      this.parties.set(id, {id, leader: player, members: new Set([player])});
      message = 'Private group created. Invite another online player from F6.';
    } else if (action === 'party.invite') {
      const target = [...this.peers].find(peer => peer.ready && peer.player !== player &&
        peer.player.number === Number(input.number));
      if (!target || this.partyOf(target.player))
        throw new Error('Choose an online player who is not already in a group.');
      if (Date.now() - (player.lastPartyInvite || 0) < 1500)
        throw new Error('Wait before sending another group invitation.');
      if (this.partyInvites.has(target.player) &&
          this.partyInvites.get(target.player).expires > Date.now())
        throw new Error('That player already has a pending invitation.');
      let party = this.partyOf(player);
      if (party && party.leader !== player) throw new Error('Only the group leader can invite players.');
      if (party && party.members.size >= PARTY_LIMIT) throw new Error('Your group is full.');
      if (!party) {
        const id = crypto.randomBytes(6).toString('hex');
        party = {id, leader: player, members: new Set([player])};
        this.parties.set(id, party);
      }
      player.lastPartyInvite = Date.now();
      this.partyInvites.set(target.player, {partyId: party.id, from: player,
        expires: Date.now() + PARTY_INVITE_MS});
      this.note(target.player, `${player.name} invited you to a private group. Open F6 or type /party accept.`);
      message = `Group invitation sent to ${target.player.name}.`;
    } else if (action === 'party.accept') {
      const invite = this.partyInvites.get(player);
      const party = invite && this.parties.get(invite.partyId);
      if (!invite || !party || !party.members.has(invite.from) ||
          Date.now() >= invite.expires)
        throw new Error('No active group invitation.');
      if (this.partyOf(player)) throw new Error('Leave your current group first.');
      if (party.members.size >= PARTY_LIMIT) throw new Error('The group is full.');
      this.partyInvites.delete(player);
      party.members.add(player);
      for (const member of party.members) this.note(member,
        `${player.name} joined the group (${party.members.size}/${PARTY_LIMIT}).`);
      message = `Joined ${party.leader.name}'s group.`;
    } else if (action === 'party.decline') {
      if (!this.partyInvites.delete(player)) throw new Error('No group invitation to decline.');
      message = 'Group invitation declined.';
    } else if (action === 'party.leave') {
      if (!this.leaveParty(player)) throw new Error('You are not in a group.');
      message = 'Left the group.';
    } else if (action === 'party.kick') {
      const party = this.partyOf(player);
      const member = party && [...party.members].find(item =>
        item !== player && item.number === Number(input.number));
      if (!party || party.leader !== player || !member)
        throw new Error('Only the leader can remove a member of this group.');
      party.members.delete(member);
      this.note(member, `${player.name} removed you from the group.`);
      for (const remaining of party.members) this.note(remaining, `${member.name} left the group.`);
      message = `${member.name} removed from the group.`;
    } else if (action === 'party.chat') {
      const party = this.partyOf(player);
      if (!party) throw new Error('Join a group to use private chat.');
      const line = String(input.text || '').trim().slice(0, 160);
      if (!line) throw new Error('Write a message first.');
      if (Date.now() - (player.lastPartyChat || 0) < 800)
        throw new Error('Wait a moment before sending another group message.');
      player.lastPartyChat = Date.now();
      for (const member of party.members) this.note(member, `[Group] ${player.name}: ${line}`);
      message = 'Group message sent.';
    } else if (action === 'money.transfer') {
      const amount = Number(input.amount);
      if (!Number.isSafeInteger(amount) || amount < 1 || amount > 1000000)
        throw new Error('Choose a whole-dollar amount from $1 to $1,000,000.');
      if (player.cash < amount) throw new Error('You do not have enough cash.');
      const target = [...this.peers].find(peer => peer.ready && peer.player !== player &&
        peer.player.number === Number(input.number));
      const at = target && this.position(target.player);
      if (!pos || !at || Math.hypot(pos.x - at.x, pos.y - at.y) > 8)
        throw new Error('The other player must be within 8 m.');
      if (target.player.cash > MAX_CASH - amount)
        throw new Error('The other player cannot receive that much cash.');
      player.cash -= amount;
      target.player.cash += amount;
      this.updatePlayer(player);
      this.updatePlayer(target.player);
      this.note(target.player, `${player.name} gave you $${amount}.`);
      message = `Gave $${amount} to ${target.player.name}.`;
    } else if (action === 'supply.buy') {
      const item = SUPPLIES.find(entry => entry.id === input.item);
      if (!item) throw new Error('Choose a listed workshop supply.');
      const dealer = nearestGroundDealer(pos);
      if (!dealer || !pos || !this.onFoot(pos.peer) ||
          Math.hypot(pos.x - dealer.stand[0], pos.y - dealer.stand[1]) > 100)
        throw new Error('Visit a ground dealership on foot to buy workshop supplies.');
      if (player.supplies[item.id] >= item.capacity)
        throw new Error(`You can carry only ${item.capacity} ${item.name.toLowerCase()}s.`);
      if (player.cash < item.price) throw new Error(`You need $${item.price}.`);
      player.cash -= item.price;
      player.supplies[item.id]++;
      message = `${item.name} bought at ${dealer.name} for $${item.price}.`;
      this.updatePlayer(player);
    } else if (action === 'supply.use') {
      const item = SUPPLIES.find(entry => entry.id === input.item);
      if (!item) throw new Error('Choose a listed workshop supply.');
      if (!player.supplies[item.id]) throw new Error(`You do not have a ${item.name.toLowerCase()}.`);
      const slot = Number(input.slot);
      if (!Number.isInteger(slot) || slot < 0 || slot >= player.cars.length)
        throw new Error('Choose one of your vehicles.');
      const vehicle = this.ownedVehicle(player, slot);
      if (!vehicle || !pos || !this.onFoot(pos.peer) ||
          Math.hypot(pos.x - vehicle.row[3], pos.y - vehicle.row[4]) > 18)
        throw new Error('Stand on foot within 18 m of your active vehicle.');
      this.assertVehicleUnoccupied(vehicle);
      const entry = player.garage[slot];
      const car = CAR_CATALOG.find(value => value.model === player.cars[slot]);
      if (item.id === 'repair_kit') {
        if (!repairCost(entry)) throw new Error('This vehicle does not need repairs.');
        entry.health = 1000;
        entry.damage = '';
      } else {
        const previous = this.vehicleCode(player, slot);
        do entry.paint = [crypto.randomInt(128), crypto.randomInt(128)];
        while (this.vehicleCode(player, slot) === previous);
      }
      player.supplies[item.id]--;
      this.removeOwnedVehicle(vehicle);
      this.addOwnedVehicle(player, slot);
      message = `${item.name} used on ${car.name}.`;
      this.updatePlayer(player);
    } else if (action === 'supply.give') {
      const item = SUPPLIES.find(entry => entry.id === input.item);
      if (!item) throw new Error('Choose a listed workshop supply.');
      if (!player.supplies[item.id]) throw new Error(`You do not have a ${item.name.toLowerCase()}.`);
      const target = [...this.peers].find(peer => peer.ready && peer.player !== player &&
        peer.player.number === Number(input.number));
      const at = target && this.position(target.player);
      if (!pos || !this.onFoot(pos.peer) || !at ||
          !this.onFoot(at.peer) ||
          Math.hypot(pos.x - at.x, pos.y - at.y) > 8)
        throw new Error('Both players must stand on foot within 8 m.');
      if (target.player.supplies[item.id] >= item.capacity)
        throw new Error(`${target.player.name} cannot carry another ${item.name.toLowerCase()}.`);
      player.supplies[item.id]--;
      target.player.supplies[item.id]++;
      this.updatePlayer(player);
      this.updatePlayer(target.player);
      this.note(target.player, `${player.name} gave you a ${item.name.toLowerCase()}.`);
      message = `Gave a ${item.name.toLowerCase()} to ${target.player.name}.`;
    } else if (action === 'gang.join') {
      const gang = GANGS.find(item => item.id === input.gang);
      if (!gang) throw new Error('Choose a listed crew.');
      if (player.gang === gang.id) throw new Error('You are already in that crew.');
      if (Date.now() < player.gangSwitchUntil)
        throw new Error(`Wait ${Math.ceil((player.gangSwitchUntil - Date.now()) / 1000)} s before changing crew.`);
      if ([...this.turfCaptures.values()].some(capture => capture.player === player))
        throw new Error('Finish or leave your capture before changing crew.');
      player.gang = gang.id;
      player.gangSwitchUntil = Date.now() + GANG_SWITCH_MS;
      this.save();
      message = `Joined ${gang.name}.`;
    } else if (action === 'turf.start') {
      const id = input.turf;
      const home = TURFS.includes(id) && homeAt(id);
      if (!home) throw new Error('Unknown territory.');
      if (!player.gang) throw new Error('Join a crew first.');
      if (!pos || !this.onFoot(pos.peer) || player.health <= 0 || player.passive ||
          Math.hypot(pos.x - home.out[0], pos.y - home.out[1]) > 20)
        throw new Error('Stand on foot within 20 m of the territory marker with passive mode off.');
      if (player.job || (this.race?.members.has(player) && this.race.stage !== 'finished'))
        throw new Error('Finish your job or race first.');
      if (this.territories[id] === player.gang) throw new Error('Your crew already controls this territory.');
      if (this.turfCaptures.has(id)) throw new Error('This territory is already being captured.');
      if ([...this.turfCaptures.values()].some(capture => capture.player === player))
        throw new Error('Finish your current capture first.');
      this.turfCaptures.set(id, {player, gang: player.gang, progress: 0,
        lastTick: Date.now(), contested: false});
      message = `Capturing ${home.name} for ${GANGS.find(gang => gang.id === player.gang).name}. Hold this position for 30 seconds.`;
    } else if (action === 'turf.leave') {
      const capture = [...this.turfCaptures].find(([, value]) => value.player === player);
      if (!capture) throw new Error('You are not capturing a territory.');
      this.turfCaptures.delete(capture[0]);
      message = 'Territory capture cancelled.';
    } else if (action === 'safety.passive') {
      if (!pos) throw new Error('Enter the world before changing passive mode.');
      if (player.passive) {
        player.passive = false;
        player.passiveWaitUntil = Date.now() + PASSIVE_WAIT_MS;
        message = 'Passive mode off. You can turn it on again in two minutes.';
      } else {
        if (player.wanted || player.policeDuty || ['carthief', 'heist'].includes(player.job?.id))
          throw new Error('Clear your wanted level, leave police duty, and finish the getaway first.');
        if (Date.now() < player.passiveWaitUntil)
          throw new Error(`Wait ${Math.ceil((player.passiveWaitUntil - Date.now()) / 1000)} s before enabling passive mode.`);
        player.passive = true;
        message = 'Passive mode on. You cannot hurt or be hurt by other players.';
      }
      for (const peer of this.peers) if (peer.ready && peer.player === player)
        peer.send({t: 'passive', on: player.passive,
          w: Math.max(0, Math.ceil((player.passiveWaitUntil - Date.now()) / 1000))});
      this.save();
    } else if (action === 'police.duty') {
      if (!pos) throw new Error('Enter the world before changing police duty.');
      if (player.policeDuty && player.job?.id === 'patrol')
        throw new Error('Finish or cancel your patrol before leaving police duty.');
      if (!player.policeDuty && (player.wanted || player.passive ||
          ['carthief', 'heist'].includes(player.job?.id)))
        throw new Error('Clear your wanted level, turn off passive mode, and finish the getaway first.');
      player.policeDuty = !player.policeDuty;
      message = player.policeDuty ? 'Police duty on. Arrest nearby wanted players from F6.' :
        'Police duty off.';
    } else if (action === 'police.arrest') {
      if (!player.policeDuty || !pos || !this.onFoot(pos.peer))
        throw new Error('Go on police duty and stand on foot to arrest someone.');
      const number = Number(input.number);
      const suspect = [...this.peers].find(peer => peer.ready &&
        peer.player !== player && peer.player.number === number);
      const at = suspect && this.position(suspect.player);
      if (!suspect || !at || suspect.player.wanted < 1 ||
          !this.onFoot(at.peer) ||
          Math.hypot(pos.x - at.x, pos.y - at.y) > 4)
        throw new Error('The wanted player must be on foot within 4 m.');
      const level = suspect.player.wanted;
      const fine = Math.min(suspect.player.cash, 100 * level);
      const pay = 50 * level;
      suspect.player.cash -= fine;
      player.cash = money(player.cash + pay);
      player.arrests = money(player.arrests + 1);
      this.abortHeist(suspect.player, 'you were arrested');
      this.setWanted(suspect.player, 0);
      this.updatePlayer(suspect.player);
      this.updatePlayer(player);
      this.note(suspect.player, `Arrested by ${player.name}. Fine: $${fine}. Wanted level cleared.`);
      message = `Arrested ${suspect.player.name}: +$${pay}.`;
    } else if (action === 'race.create') {
      if (this.race && this.race.stage !== 'finished') throw new Error('A race lobby already exists.');
      if (!pos || player.job) throw new Error('Enter the game and finish your job before creating a race.');
      const points = [];
      let from = pos;
      for (let i = 0; i < 3; i++) {
        const home = nearestHome(from, 120, points);
        if (!home) throw new Error('Race checkpoints are unavailable.');
        points.push(home.id);
        from = {x: home.out[0], y: home.out[1]};
      }
      this.race = {host: player, members: new Map([[player,
        {index: 0, carId: null, finishedAt: null, left: false, place: null}]]),
      points, start: [rounded(pos.x), rounded(pos.y)], created: Date.now(),
      started: null, stage: 'lobby', results: []};
      message = 'Race lobby opened. Other players can join near the starting line in F6.';
      for (const peer of this.peers) if (peer.ready && peer.player !== player)
        peer.send({t: 'note', text: `${player.name} opened a multiplayer race. Press F6 to join.`});
    } else if (action === 'race.join') {
      const race = this.race;
      if (!race || race.stage !== 'lobby') throw new Error('No race lobby is open.');
      if (player.job) throw new Error('Finish your current job before joining a race.');
      if (race.members.has(player)) throw new Error('You already joined this race.');
      if (race.members.size >= 8) throw new Error('This race is full.');
      if (!pos || Math.hypot(pos.x - race.start[0], pos.y - race.start[1]) > 25)
        throw new Error('Go within 25 m of the race starting line to join.');
      race.members.set(player, {index: 0, carId: null, finishedAt: null, left: false, place: null});
      message = `Joined ${race.host.name}'s race. Wait for the host to start.`;
      this.note(race.host, `${player.name} joined your race (${race.members.size} players).`);
    } else if (action === 'race.start') {
      const race = this.race;
      if (!race || race.stage !== 'lobby' || race.host !== player)
        throw new Error('Only the host can start an open race lobby.');
      if (race.members.size < 2) throw new Error('At least two players must join the race.');
      for (const racer of race.members.keys()) {
        const at = this.position(racer);
        if (!at || Math.hypot(at.x - race.start[0], at.y - race.start[1]) > 25)
          throw new Error(`${racer.name} must be near the starting line.`);
      }
      race.stage = 'running'; race.started = Date.now();
      let lane = 0;
      for (const [racer, member] of race.members) {
        const at = this.position(racer);
        const id = missionId();
        const row = [id, racer.name, '410.52.39.0.', rounded(at.x + 4 + 4 * lane++),
          rounded(at.y + 3), rounded(at.z + 1.1), 0, 0, 0, 1000, '', null];
        member.carId = id;
        this.vehicles.set(id, {id, owner: null, missionOwner: racer, row});
        for (const peer of this.peers) if (peer.ready) peer.send({t: 'spawned', v: row});
        this.note(racer, 'Your loaner Manana spawned nearby. Drive through the three race checkpoints.');
      }
      message = 'Race started. Drive through three checkpoints within five minutes.';
    } else if (action === 'race.checkpoint' || action === 'race.finish') {
      const race = this.race;
      const member = race?.members.get(player);
      if (!race || race.stage !== 'running' || !member || member.finishedAt || member.left)
        throw new Error('You are not in an active race.');
      if (Date.now() - race.started > MULTIPLAYER_RACE_MS)
        throw new Error('The race has expired.');
      const final = member.index === race.points.length - 1;
      if ((action === 'race.finish') !== final)
        throw new Error(final ? 'Finish at the final checkpoint.' : 'Pass the next checkpoint first.');
      const home = homeAt(race.points[member.index]);
      if (!pos || pos.peer.state.driving !== true ||
          this.vehicleDriver(this.vehicles.get(member.carId))!==pos.peer ||
          Math.hypot(pos.x - home.out[0], pos.y - home.out[1]) > MISSION_RADIUS)
        throw new Error('Drive your marked race loaner within 12 m of your active race checkpoint.');
      if (!final) {
        member.index++;
        message = `Checkpoint ${member.index} passed. Next: ${homeAt(race.points[member.index]).name}.`;
      } else {
        if (Date.now() - race.started < 3000) throw new Error('The race started too recently.');
        const place = race.results.length + 1;
        const pay = place === 1 ? 600 : place === 2 ? 400 : 250;
        member.finishedAt = Date.now(); member.place = place;
        race.results.push({name: player.name, place,
          seconds: Math.round((member.finishedAt - race.started) / 1000), pay});
        player.cash = money(player.cash + pay);
        player.xp = money(player.xp + Math.round(pay / 5));
        player.racesFinished = money((player.racesFinished || 0) + 1);
        if (place === 1) player.racesWon = money((player.racesWon || 0) + 1);
        this.removeRaceCar(member);
        this.updatePlayer(player);
        this.finishRaceIfDone();
        message = `Race finish #${place}: +$${pay}.`;
      }
    } else if (action === 'race.leave') {
      const race = this.race;
      const member = race?.members.get(player);
      if (!race || !member || race.stage === 'finished') throw new Error('You are not in an active race.');
      if (race.stage === 'lobby') {
        if (race.host === player) this.race = null;
        else race.members.delete(player);
      } else {
        member.left = true;
        this.removeRaceCar(member);
        this.finishRaceIfDone();
      }
      message = race.host === player && race.stage === 'lobby' ? 'Race lobby cancelled.' : 'Left the race.';
    } else if (action === 'job.start') {
      const job = JOBS.find(item => item.id === input.job);
      if (!job) throw new Error('Unknown job.');
      if (!pos) throw new Error('Enter the game before starting a job.');
      if (player.job) throw new Error('Finish or cancel your current job first.');
      if (this.race && ['lobby', 'running'].includes(this.race.stage) &&
          this.race.members.has(player)) throw new Error('Leave or finish your race first.');
      if (job.id === 'courier' || job.id === 'taxi') {
        const nearest = nearestHome(pos);
        if (!nearest) throw new Error('Job destinations are unavailable.');
        if (job.id === 'courier') {
          player.job = {id: job.id, mode: 'route', pickup: [rounded(pos.x), rounded(pos.y)],
            drop: nearest.id, stage: 'pickup', started: Date.now()};
          message = 'Courier started. Collect the package here, then follow the objective box to the delivery address.';
        } else {
          const cab = taxiCab(input.model === undefined ? 420 : Number(input.model));
          if (!cab) throw new Error('Unknown taxi cab.');
          if (taxiLevel(player) < cab.level)
            throw new Error(`${cab.name} unlocks at taxi level ${cab.level}.`);
          const drop = nearestHome({x: nearest.out[0], y: nearest.out[1]}, 150, [nearest.id]);
          if (!drop) throw new Error('Taxi drop-off locations are unavailable.');
          if (Date.now() - player.taxiLastFareAt > TAXI_STREAK_WINDOW_MS)
            player.taxiStreak = 0;
          player.job = {id: job.id, mode: 'route', pickupHome: nearest.id,
            drop: drop.id, model: cab.model,
            station: [rounded(pos.x), rounded(pos.y), rounded(pos.z)],
            vehicleId: missionId(), pickedUpAt: null,
            minHealth: 1000, reportedHealth: false,
            shiftFares: 0,
            stage: 'pickup', started: Date.now()};
          this.addMissionVehicle(player);
          message = `Taxi fare started. Take the nearby marked cab to ${nearest.name} for pickup.`;
        }
      } else if (job.id === 'trucker') {
        const pickup = nearestHome(pos);
        const drop = pickup && nearestHome({x: pickup.out[0], y: pickup.out[1]}, 180, [pickup.id]);
        if (!pickup || !drop) throw new Error('Freight stops are unavailable.');
        player.job = {id: job.id, mode: 'route', pickupHome: pickup.id,
          drop: drop.id, station: [rounded(pos.x), rounded(pos.y), rounded(pos.z)],
          vehicleId: missionId(), stage: 'pickup', bonusAwarded: false,
          started: Date.now()};
        this.addMissionVehicle(player);
        message = `Freight delivery started. Take the nearby Mule to ${pickup.name} for cargo, then deliver it to ${drop.name} within seven minutes.`;
      } else if (job.id === 'pilot') {
        if (AIRPORTS.length < 2) throw new Error('Airport locations are unavailable.');
        const aircraft = pilotAircraft(input.model === undefined ? 593 : Number(input.model));
        if (!aircraft) throw new Error('Choose a listed pilot aircraft.');
        if (pilotLevel(player) < aircraft.level)
          throw new Error(`${aircraft.name} unlocks at pilot level ${aircraft.level}.`);
        if (aircraft.model !== 593 && !CAR_CATALOG.some(car => car.model === aircraft.model))
          throw new Error('That aircraft is unavailable in the local archive.');
        const from = [...AIRPORTS].sort((a, b) =>
          Math.hypot(pos.x - a.stand[0], pos.y - a.stand[1]) -
          Math.hypot(pos.x - b.stand[0], pos.y - b.stand[1]))[0];
        const to = AIRPORTS[(AIRPORTS.indexOf(from) + 1) % AIRPORTS.length];
        player.job = {id: job.id, mode: 'flight', from: from.id, to: to.id,
          vehicleId: missionId(), model: aircraft.model,
          stage: 'takeoff', landingSince: null,
          minHealth: 1000, reportedHealth: false,
          started: Date.now()};
        this.addMissionVehicle(player);
        this.sendTeleport(pos.peer,{t: 'tp', x: rounded(from.runway[0] - Math.sin(from.runway[3]) * 7),
          y: rounded(from.runway[1] - Math.cos(from.runway[3]) * 7),
          z: from.runway[2] + 1, h: tpHeadingFromRadians(from.runway[3]), g: 1},
          {source:'pilot',context:from.id});
        message = `Pilot flight started on the ${from.name} runway. Board the marked ${aircraft.name}, climb 35 m, then land at ${to.name} within ten minutes.`;
      } else if (job.id === 'fire') {
        const home = nearestHome(pos, 180);
        if (!home) throw new Error('Fire call locations are unavailable.');
        player.job = {id: job.id, mode: 'fire', incidentHome: home.id,
          station: [rounded(pos.x), rounded(pos.y), rounded(pos.z)],
          vehicleId: missionId(), stage: 'respond', index: 0, started: Date.now()};
        this.addMissionVehicle(player);
        message = `Fire dispatch: take the marked fire truck to ${home.name} within eight minutes. Put out three fires and rescue the person on foot.`;
      } else if (job.id === 'heist') {
        if (player.passive || player.policeDuty || player.wanted)
          throw new Error('Leave passive mode and police duty, and clear your wanted level before a heist.');
        if (Date.now() < player.heistCooldownUntil)
          throw new Error(`Wait ${Math.ceil((player.heistCooldownUntil - Date.now()) / 1000)} s before another heist.`);
        const site = nearestHome(pos, 180);
        const drop = site && nearestHome({x: site.out[0], y: site.out[1]}, 300, [site.id]);
        if (!site || !drop) throw new Error('Heist route locations are unavailable.');
        player.job = {id: job.id, mode: 'heist', site: site.id, drop: drop.id,
          station: [rounded(pos.x), rounded(pos.y), rounded(pos.z)],
          vehicleId: missionId(), stage: 'plan', crewIds: [], started: Date.now()};
        this.addMissionVehicle(player);
        message = `Getaway heist started. Take the marked Sultan to the robbery site near ${site.name}, enter on foot, then escape to ${drop.name}.`;
      } else if (job.id === 'carthief') {
        if (player.passive || player.policeDuty)
          throw new Error('Turn off passive mode and leave police duty before starting a getaway.');
        const pickup = nearestHome(pos);
        const drop = pickup && nearestHome({x: pickup.out[0], y: pickup.out[1]}, 180, [pickup.id]);
        if (!pickup || !drop) throw new Error('Getaway locations are unavailable.');
        player.job = {id: job.id, mode: 'route', pickupHome: pickup.id,
          drop: drop.id, vehicleId: missionId(), stage: 'pickup', started: Date.now()};
        this.addMissionVehicle(player);
        message = `Getaway started. Steal the marked car at ${pickup.name} and deliver it to ${drop.name} within five minutes.`;
      } else if (job.id === 'mechanic') {
        const home = nearestHome(pos);
        if (!home) throw new Error('Roadside service locations are unavailable.');
        player.job = {id: job.id, mode: 'service', targetHome: home.id,
          vehicleId: missionId(), repairStep: 0, repairProgress: 0,
          repairTick: Date.now(), started: Date.now()};
        this.addMissionVehicle(player);
        message = `Roadside call started. Go to the broken-down car near ${home.name}; stand beside it on foot to fix its engine, tyres, and bodywork.`;
      } else if (job.id === 'medic') {
        const home = nearestHome(pos);
        if (!home) throw new Error('Patient locations are unavailable.');
        player.job = {id: job.id, mode: 'route', pickupHome: home.id,
          station: [rounded(pos.x), rounded(pos.y), rounded(pos.z)],
          vehicleId: missionId(), stage: 'pickup', started: Date.now()};
        this.addMissionVehicle(player);
        message = `Medical call started. An ambulance is nearby. Drive to the patient near ${home.name}.`;
      } else if (['trial', 'patrol', 'pizza'].includes(job.id)) {
        if (job.id === 'trial' && player.cars.length === 0)
          throw new Error('Own a car before entering the time trial.');
        if (job.id === 'patrol' && !player.policeDuty)
          throw new Error('Go on police duty before starting a patrol.');
        const points = [];
        let from = pos;
        for (let i = 0; i < 3; i++) {
          const home = nearestHome(from, 120, points);
          if (!home) throw new Error('Time trial checkpoints are unavailable.');
          points.push(home.id);
          from = {x: home.out[0], y: home.out[1]};
        }
        player.job = {id: job.id, mode: 'checkpoints', points,
          index: 0, started: Date.now(),
          ...(['patrol', 'pizza'].includes(job.id) ? {vehicleId: missionId(),
            station: [rounded(pos.x), rounded(pos.y), rounded(pos.z)]} : {})};
        if (job.id === 'patrol' || job.id === 'pizza') this.addMissionVehicle(player);
        message = job.id === 'patrol' ?
          `Patrol started. Take the nearby police car through three checkpoints within ${PATROL_MS / 60000} minutes.` :
          job.id === 'pizza' ?
            `Pizza delivery started. Take the nearby Pizzaboy scooter to three addresses within ${PIZZA_MS / 60000} minutes.` :
            `Street time trial started. Drive through three checkpoints within ${TIME_TRIAL_MS / 60000} minutes.`;
      } else {
        player.job = {id: job.id, goal: job.distance, progress: 0, started: Date.now()};
        message = `${job.name} started. Travel ${job.distance} m, then complete the task.`;
      }
      this.save();
    } else if (action === 'heist.rob') {
      const heist = player.job;
      if (heist?.mode !== 'heist' || heist.stage !== 'plan')
        throw new Error('No robbery is ready.');
      if (Date.now() - heist.started > HEIST_MS)
        throw new Error('The heist window closed. Cancel and start again.');
      const site = homeAt(heist.site);
      if (!pos || !site || !this.onFoot(pos.peer) || player.health <= 0 ||
          Math.hypot(pos.x - site.out[0], pos.y - site.out[1]) > MISSION_RADIUS)
        throw new Error('Enter the marked robbery site on foot.');
      heist.stage = 'escape';
      const party = this.partyOf(player);
      heist.crewIds = party ? [...party.members].filter(member => {
        if (member === player) return false;
        const at = this.position(member);
        return at && Math.hypot(at.x - pos.x, at.y - pos.y) <= 30;
      }).map(member => [...this.players].find(([, entry]) => entry === member)?.[0])
        .filter(Boolean).slice(0, 3) : [];
      player.heistCooldownUntil = Date.now() + HEIST_COOLDOWN_MS;
      this.setWanted(player, Math.max(2, player.wanted));
      message = `Bag collected. Lose the police, then deliver it in the marked Sultan to ${homeAt(heist.drop).name}.`;
      this.save();
    } else if (action === 'job.respond' || action === 'job.extinguish') {
      const fire = player.job;
      if (fire?.mode !== 'fire') throw new Error('No active fire call.');
      if (Date.now() - fire.started > FIRE_MS)
        throw new Error('The fire call expired. Cancel and start again.');
      const truck = this.vehicles.get(fire.vehicleId);
      const inTruck = pos?.peer.state.driving === true &&
        pos.peer.state.vehicle === fire.vehicleId &&
        pos.peer.state.car === truck?.row[2];
      if (action === 'job.respond') {
        if (fire.stage !== 'respond') throw new Error('The fire truck has already arrived.');
        const home = homeAt(fire.incidentHome);
        if (!pos || !home || Math.hypot(pos.x - home.out[0], pos.y - home.out[1]) > 25 ||
            !inTruck) throw new Error('Drive the marked fire truck to the active call.');
        fire.stage = 'extinguish';
        message = `Arrived at ${home.name}. Extinguish the three fire spots with the truck or on foot.`;
      } else {
        if (fire.stage !== 'extinguish') throw new Error('No fire spot is ready.');
        const target = fireSpot(fire);
        const distance = pos && target ? Math.hypot(pos.x - target[0], pos.y - target[1]) : Infinity;
        if (!(inTruck && distance <= 23) &&
            !(this.onFoot(pos?.peer) && distance <= 8))
          throw new Error('Get the marked fire truck within 23 m, or approach the fire on foot within 8 m.');
        message = advanceFireSpot(fire);
      }
      this.save();
    } else if (action === 'job.pickup') {
      if (!['courier', 'taxi', 'medic', 'carthief', 'trucker'].includes(player.job?.id) || player.job.mode !== 'route' ||
          player.job.stage !== 'pickup') throw new Error('No pickup is ready.');
      const pickup = player.job.id === 'courier' ? player.job.pickup :
        homeAt(player.job.pickupHome)?.out;
      if (!pos || !pickup || Math.hypot(pos.x - pickup[0], pos.y - pickup[1]) > MISSION_RADIUS)
        throw new Error('Travel to the pickup point.');
      if (player.job.id !== 'courier' && pos.peer.state.driving !== true)
        throw new Error('Drive the mission vehicle to the pickup point.');
      if (player.job.id === 'taxi' &&
          (pos.peer.state.vehicle !== player.job.vehicleId ||
            pos.peer.state.car !== this.vehicles.get(player.job.vehicleId)?.row[2]))
        throw new Error('Drive the marked cab to the passenger.');
      if (player.job.id === 'medic' &&
          (pos.peer.state.vehicle !== player.job.vehicleId ||
            pos.peer.state.car !== this.vehicles.get(player.job.vehicleId)?.row[2]))
        throw new Error('Drive the marked ambulance to the patient.');
      if (player.job.id === 'trucker') {
        if (Date.now() - player.job.started > TRUCKER_MS)
          throw new Error('The freight deadline passed. Cancel and start again.');
        if (pos.peer.state.vehicle !== player.job.vehicleId ||
            pos.peer.state.car !== this.vehicles.get(player.job.vehicleId)?.row[2])
          throw new Error('Drive the marked Mule to collect the cargo.');
      }
      if (player.job.id === 'carthief') {
        if (player.passive || player.policeDuty)
          throw new Error('Leave passive mode or police duty before taking the car.');
        if (Date.now() - player.job.started > CAR_THEFT_MS)
          throw new Error('The getaway expired. Cancel it and start again.');
        if (pos.peer.state.vehicle !== player.job.vehicleId ||
            pos.peer.state.car !== this.vehicles.get(player.job.vehicleId)?.row[2])
          throw new Error('Get in the marked getaway car.');
        this.setWanted(player, Math.max(2, player.wanted));
      }
      player.job.stage = 'delivery';
      if (player.job.id === 'taxi') player.job.pickedUpAt = Date.now();
      const home = homeAt(player.job.drop);
      message = player.job.id === 'courier' ? `Package collected. Deliver it to ${home.name}.` :
        player.job.id === 'taxi' ? `Passenger aboard. Drive to ${home.name}.` :
          player.job.id === 'trucker' ? `Cargo loaded. Deliver it to ${home.name} before time runs out.` :
          player.job.id === 'carthief' ? `Car taken. Drive to ${home.name} before time runs out.` :
            'Patient aboard. Return to the aid station.';
      this.save();
    } else if (action === 'job.checkpoint') {
      if (!['trial', 'patrol', 'pizza'].includes(player.job?.id) || player.job.mode !== 'checkpoints' ||
          player.job.index >= player.job.points.length - 1)
        throw new Error('No intermediate checkpoint is active.');
      if (Date.now() - player.job.started >
          (player.job.id === 'patrol' ? PATROL_MS :
            player.job.id === 'pizza' ? PIZZA_MS : TIME_TRIAL_MS))
        throw new Error('The route expired. Cancel it and start again.');
      const home = homeAt(player.job.points[player.job.index]);
      if (!pos || Math.hypot(pos.x - home.out[0], pos.y - home.out[1]) > MISSION_RADIUS ||
          pos.peer.state.driving !== true)
        throw new Error('Drive into the active checkpoint.');
      if (player.job.id === 'patrol' && (!player.policeDuty ||
          pos.peer.state.vehicle !== player.job.vehicleId ||
          pos.peer.state.car !== this.vehicles.get(player.job.vehicleId)?.row[2]))
        throw new Error('Drive the marked police car while on duty.');
      if (player.job.id === 'pizza' &&
          (pos.peer.state.vehicle !== player.job.vehicleId ||
            pos.peer.state.car !== this.vehicles.get(player.job.vehicleId)?.row[2]))
        throw new Error('Drive the marked Pizzaboy scooter.');
      player.job.index++;
      message = player.job.id === 'pizza' ?
        `Pizza ${player.job.index} delivered. Drive to ${homeAt(player.job.points[player.job.index]).name}.` :
        `Checkpoint ${player.job.index} passed. Drive to ${homeAt(player.job.points[player.job.index]).name}.`;
      this.save();
    } else if (action === 'job.complete') {
      if (!player.job) throw new Error('No active job.');
      if (!pos) throw new Error('Enter the game to complete this job.');
      if (Date.now() - player.job.started < 3000) throw new Error('The task started too recently.');
      if (player.job.mode === 'heist') {
        const drop = homeAt(player.job.drop);
        const car = this.vehicles.get(player.job.vehicleId);
        if (player.job.stage !== 'escape') throw new Error('Collect the bag first.');
        if (player.wanted > 0) throw new Error('Lose the police before delivering the bag.');
        if (!drop || Math.hypot(pos.x - drop.out[0], pos.y - drop.out[1]) > MISSION_RADIUS)
          throw new Error('Drive to the heist drop-off.');
        if (!car || pos.peer.state.driving !== true ||
            pos.peer.state.vehicle !== player.job.vehicleId ||
            pos.peer.state.car !== car.row[2])
          throw new Error('Deliver the bag in the marked Sultan.');
      } else if (player.job.mode === 'fire') {
        const home = homeAt(player.job.incidentHome);
        if (player.job.stage !== 'rescue') throw new Error('Put out all three fires first.');
        if (!home || Math.hypot(pos.x - home.out[0], pos.y - home.out[1]) > 10 ||
            !this.onFoot(pos.peer))
          throw new Error('Reach the rescue point on foot.');
      } else if (player.job.mode === 'route') {
        if (player.job.stage !== 'delivery') throw new Error('Complete the pickup first.');
        const home = homeAt(player.job.drop);
        const target = player.job.id === 'medic' ? player.job.station : home?.out;
        if (!target || Math.hypot(pos.x - target[0], pos.y - target[1]) > MISSION_RADIUS)
          throw new Error('Travel to the delivery destination.');
        if (player.job.id !== 'courier' && pos.peer.state.driving !== true)
          throw new Error('Finish the fare or medical call while driving.');
        if (player.job.id === 'taxi' &&
            (pos.peer.state.vehicle !== player.job.vehicleId ||
              pos.peer.state.car !== this.vehicles.get(player.job.vehicleId)?.row[2]))
          throw new Error('Drop off the passenger in the marked cab.');
        if (player.job.id === 'medic' &&
            (pos.peer.state.vehicle !== player.job.vehicleId ||
              pos.peer.state.car !== this.vehicles.get(player.job.vehicleId)?.row[2]))
          throw new Error('Return the patient in the marked ambulance.');
        if (player.job.id === 'carthief' &&
            (pos.peer.state.vehicle !== player.job.vehicleId ||
              pos.peer.state.car !== this.vehicles.get(player.job.vehicleId)?.row[2]))
          throw new Error('Deliver the marked getaway car.');
        if (player.job.id === 'trucker' &&
            (pos.peer.state.vehicle !== player.job.vehicleId ||
              pos.peer.state.car !== this.vehicles.get(player.job.vehicleId)?.row[2]))
          throw new Error('Deliver cargo in the marked Mule.');
      } else if (player.job.mode === 'flight') {
        const to = airportAt(player.job.to);
        const aircraft = pilotAircraft(player.job.model || 593);
        const plane = this.vehicles.get(player.job.vehicleId);
        if (player.job.stage !== 'landing')
          throw new Error('Take off in the marked plane before landing.');
        if (!to || !plane || pos.peer.state.driving !== true ||
            pos.peer.state.vehicle !== player.job.vehicleId ||
            pos.peer.state.car !== plane.row[2])
          throw new Error(`Land in the marked ${aircraft?.name || 'aircraft'}.`);
        if (Math.hypot(pos.x - to.runway[0], pos.y - to.runway[1]) > (aircraft?.radius || 70) ||
            Math.abs(pos.z - to.runway[2]) > 16 ||
            Math.abs(finite(pos.peer.state.speed)) > 1.5)
          throw new Error('Stop the plane on the destination apron.');
        if (!player.job.landingSince || Date.now() - player.job.landingSince < 2000)
          throw new Error('Hold the plane still for two seconds.');
      } else if (player.job.mode === 'service') {
        const vehicle = this.vehicles.get(player.job.vehicleId);
        if (!vehicle || Math.hypot(pos.x - vehicle.row[3], pos.y - vehicle.row[4]) > 8)
          throw new Error('Go to the stranded vehicle to repair it.');
        if (!this.onFoot(pos.peer))
          throw new Error('Get out and repair the vehicle on foot.');
        if ((player.job.repairStep || 0) < MECHANIC_STAGES.length)
          throw new Error('Keep working beside the vehicle until the engine, tyres, and bodywork are repaired.');
      } else if (player.job.mode === 'checkpoints') {
        const home = homeAt(player.job.points[player.job.index]);
        if (player.job.index !== player.job.points.length - 1 || !home ||
            Math.hypot(pos.x - home.out[0], pos.y - home.out[1]) > MISSION_RADIUS ||
            pos.peer.state.driving !== true)
          throw new Error('Drive through the final checkpoint.');
        if (player.job.id === 'patrol' && (!player.policeDuty ||
            pos.peer.state.vehicle !== player.job.vehicleId ||
            pos.peer.state.car !== this.vehicles.get(player.job.vehicleId)?.row[2]))
          throw new Error('Finish in the marked police car while on duty.');
        if (player.job.id === 'pizza' &&
            (pos.peer.state.vehicle !== player.job.vehicleId ||
              pos.peer.state.car !== this.vehicles.get(player.job.vehicleId)?.row[2]))
          throw new Error('Deliver the final pizza on the marked Pizzaboy scooter.');
      } else if (player.job.progress < player.job.goal)
        throw new Error(`Travel ${Math.ceil(player.job.goal - player.job.progress)} m more.`);
      const job = JOBS.find(item => item.id === player.job.id);
      if (job.id === 'trial' && Date.now() - player.job.started > TIME_TRIAL_MS)
        throw new Error('The time trial expired. Cancel it and start again.');
      if (job.id === 'patrol' && Date.now() - player.job.started > PATROL_MS)
        throw new Error('The patrol expired. Cancel it and start again.');
      if (job.id === 'pizza' && Date.now() - player.job.started > PIZZA_MS)
        throw new Error('The pizzas went cold. Cancel and start again.');
      if (job.id === 'carthief' && Date.now() - player.job.started > CAR_THEFT_MS)
        throw new Error('The getaway expired. Cancel it and start again.');
      if (job.id === 'trucker' && Date.now() - player.job.started > TRUCKER_MS)
        throw new Error('The freight deadline passed. Cancel and start again.');
      if (job.id === 'pilot' && Date.now() - player.job.started > PILOT_MS)
        throw new Error('The flight deadline passed. Cancel and start again.');
      if (job.id === 'fire' && Date.now() - player.job.started > FIRE_MS)
        throw new Error('The fire call expired. Cancel and start again.');
      if (job.id === 'heist' && Date.now() - player.job.started > HEIST_MS)
        throw new Error('The heist window closed. Cancel and start again.');
      let convoyBonus = 0;
      if (job.id === 'trucker' && !player.job.bonusAwarded) {
        const party = this.partyOf(player);
        const partners = party ? [...party.members].filter(other => {
          if (other === player || other.job?.id !== 'trucker' ||
              other.job.stage !== 'delivery' || other.job.bonusAwarded ||
              other.job.drop !== player.job.drop ||
              Date.now() - other.job.started > TRUCKER_MS) return false;
          const at = this.position(other);
          const vehicle = this.vehicles.get(other.job.vehicleId);
          return at && vehicle && at.peer.state.driving === true &&
            at.peer.state.vehicle === other.job.vehicleId &&
            at.peer.state.car === vehicle.row[2] &&
            Math.hypot(at.x - pos.x, at.y - pos.y) <= CONVOY_RADIUS;
        }) : [];
        if (partners.length) {
          convoyBonus = CONVOY_BONUS;
          player.job.bonusAwarded = true;
          for (const other of partners) {
            other.cash = money(other.cash + CONVOY_BONUS);
            other.xp = money(other.xp + CONVOY_BONUS / 5);
            other.job.bonusAwarded = true;
            this.updatePlayer(other);
            this.note(other, `Convoy bonus: +$${CONVOY_BONUS} for staying with the freight group.`);
          }
        }
      }
      let pilotBonus = 0;
      const pilotExtras = [];
      if (job.id === 'pilot') {
        const aircraft = pilotAircraft(player.job.model || 593);
        if (aircraft?.premium) {
          pilotBonus += aircraft.premium;
          pilotExtras.push(`${aircraft.name} aircraft`);
        }
        player.pilotFlights = money((player.pilotFlights || 0) + 1);
        player.pilotStreak = money((player.pilotStreak || 0) + 1);
        if (player.job.reportedHealth && player.job.minHealth >= 950) {
          pilotBonus += PILOT_SMOOTH_BONUS;
          pilotExtras.push('smooth flight');
        }
        if (PILOT_MS - (Date.now() - player.job.started) >= 120000) {
          pilotBonus += PILOT_EARLY_BONUS;
          pilotExtras.push('early landing');
        }
        if (player.pilotStreak % 5 === 0) {
          pilotBonus += PILOT_STREAK_BONUS;
          pilotExtras.push('fifth flight');
        }
      }
      let heistBonus = 0;
      if (job.id === 'heist') {
        const party = this.partyOf(player);
        const crew = party ? [...party.members].filter(member => {
          if (member === player || !player.job.crewIds.includes(
              [...this.players].find(([, entry]) => entry === member)?.[0])) return false;
          const at = this.position(member);
          return at && Math.hypot(at.x - pos.x, at.y - pos.y) <= 25;
        }) : [];
        if (crew.length) {
          heistBonus = HEIST_CREW_BONUS;
          for (const member of crew) {
            member.cash = money(member.cash + HEIST_CREW_BONUS);
            member.xp = money(member.xp + HEIST_CREW_BONUS / 5);
            this.updatePlayer(member);
            this.note(member, `Heist crew share: +$${HEIST_CREW_BONUS} for the nearby escape.`);
          }
        }
      }
      let taxiBonus = 0;
      const taxiExtras = [];
      if (job.id === 'taxi') {
        const cab = taxiCab(player.job.model) || TAXI_CABS[0];
        if (cab.premium) {
          taxiBonus += cab.premium;
          taxiExtras.push(`${cab.name} fare`);
        }
        const previousStreak = Date.now() - player.taxiLastFareAt <= TAXI_STREAK_WINDOW_MS ?
          player.taxiStreak : 0;
        if (player.job.reportedHealth && player.job.minHealth >= 950 && !player.wanted) {
          taxiBonus += TAXI_CLEAN_BONUS;
          taxiExtras.push('clean ride');
        }
        if (player.job.reportedHealth && player.job.pickedUpAt && !player.wanted &&
            Date.now() - player.job.pickedUpAt <= taxiQuickWindow(player.job)) {
          taxiBonus += TAXI_QUICK_BONUS;
          taxiExtras.push('quick ride');
        }
        if (previousStreak) {
          const streakPay = Math.min(5, previousStreak) * TAXI_STREAK_BONUS;
          taxiBonus += streakPay;
          taxiExtras.push(`${previousStreak + 1} fares in a row`);
        }
        player.taxiFares = money(player.taxiFares + 1);
        player.taxiStreak = Math.min(999, previousStreak + 1);
        player.taxiLastFareAt = Date.now();
      }
      player.cash = money(player.cash + job.pay + convoyBonus + pilotBonus + heistBonus + taxiBonus);
      player.xp = money(player.xp + Math.round(job.pay / 5) +
        (convoyBonus + pilotBonus + heistBonus + taxiBonus) / 5);
      player.jobsDone++;
      let nextTaxiPickup = null;
      if (job.id === 'taxi') {
        nextTaxiPickup = nearestHome(pos, 90, [player.job.drop]);
        const nextDrop = nextTaxiPickup && nearestHome(
          {x: nextTaxiPickup.out[0], y: nextTaxiPickup.out[1]}, 150,
          [nextTaxiPickup.id]);
        if (nextDrop) {
          player.job = {...player.job, pickupHome: nextTaxiPickup.id,
            drop: nextDrop.id, stage: 'pickup', started: Date.now(),
            pickedUpAt: null, minHealth: 1000, reportedHealth: false,
            shiftFares: Math.min(999, (player.job.shiftFares || 0) + 1)};
        } else nextTaxiPickup = null;
      }
      if (!nextTaxiPickup) {
        this.removeMissionVehicle(player);
        player.job = null;
      }
      message = `${job.name} complete: +$${job.pay}${convoyBonus ?
        ` and $${convoyBonus} convoy bonus` : ''}${pilotBonus ?
        ` and $${pilotBonus} pilot bonus (${pilotExtras.join(', ')})` : ''}${heistBonus ?
        ` and $${heistBonus} crew bonus` : ''}${taxiBonus ?
        ` and $${taxiBonus} taxi bonus (${taxiExtras.join(', ')})` : ''}. Balance: $${player.cash}.${nextTaxiPickup ?
        ` Next passenger near ${nextTaxiPickup.name}; keep driving the same cab, or cancel to end the shift.` : ''}`;
      this.updatePlayer(player);
    } else if (action === 'job.cancel') {
      if (!player.job) throw new Error('No active job.');
      if (player.job.id === 'taxi' && pos?.peer.state.driving === true &&
          pos.peer.state.vehicle === player.job.vehicleId)
        throw new Error('Get out of the marked cab before ending the shift.');
      if (player.job.id === 'pilot') player.pilotStreak = 0;
      if (player.job.id === 'taxi') player.taxiStreak = 0;
      this.removeMissionVehicle(player);
      player.job = null;
      message = 'Job cancelled.';
      this.save();
    } else if (action === 'car.buy') {
      const car = CAR_CATALOG.find(item => item.model === Number(input.model));
      if (!car) throw new Error('Unknown car.');
      if (isAircraft(car) && !hangarFor(pos, car))
        throw new Error('Go to an airport hangar that sells this aircraft to buy it.');
      if (car.source === 'archived' && !isAircraft(car) && !groundDealerFor(pos, car))
        throw new Error('Go to a dealership that sells this vehicle to buy it.');
      if (player.cars.length >= 12) throw new Error('Your garage is full.');
      if (player.cash < car.price) throw new Error(`You need $${car.price}.`);
      player.cash -= car.price;
      player.cars.push(car.model);
      player.garage.push({health: 1000, damage: '', active: false, position: null,
        paint: null, parkedHome: null});
      message = `${car.name} bought for $${car.price}. Open My Vehicles or spawn it here.`;
      this.updatePlayer(player);
    } else if (action === 'car.spawn') {
      const slot = Number(input.slot);
      if (!Number.isInteger(slot) || slot < 0 || slot >= player.cars.length)
        throw new Error('Choose a car in your garage.');
      message = this.spawnOwnedCar(player, slot);
    } else if (action === 'car.store' || action === 'car.repair' ||
        action === 'car.respray' || action === 'car.parkhome') {
      const slot = Number(input.slot);
      if (!Number.isInteger(slot) || slot < 0 || slot >= player.cars.length)
        throw new Error('Choose a car in your garage.');
      const vehicle = this.ownedVehicle(player, slot);
      if (!vehicle) throw new Error('Spawn this car first.');
      if (!pos || Math.hypot(pos.x - vehicle.row[3], pos.y - vehicle.row[4]) > 18)
        throw new Error('Stand near your car to manage it.');
      if (!this.onFoot(pos.peer))
        throw new Error('Get out of the car first.');
      this.assertVehicleUnoccupied(vehicle);
      const entry = player.garage[slot];
      const car = CAR_CATALOG.find(item => item.model === player.cars[slot]);
      if (action === 'car.parkhome') {
        if (isAircraft(car)) throw new Error('Aircraft must be stored at an airport hangar.');
        const home = player.homes.map(homeAt).filter(Boolean).find(item =>
          Math.hypot(pos.x - item.out[0], pos.y - item.out[1]) <= 25 &&
          Math.hypot(vehicle.row[3] - item.out[0], vehicle.row[4] - item.out[1]) <= 25);
        if (!home) throw new Error('Bring this car to the exterior of a home you own.');
        if (player.garage.filter(item => item.parkedHome === home.id).length >= 2)
          throw new Error('This property already has two parked vehicles.');
        entry.active = false;
        entry.parkedHome = home.id;
        entry.position = [rounded(vehicle.row[3]), rounded(vehicle.row[4]),
          rounded(vehicle.row[5]), rounded(vehicle.row[6])];
        this.removeOwnedVehicle(vehicle);
        message = `${car.name} parked at ${home.name}. Retrieve it from the property exterior.`;
        this.save();
      } else if (action === 'car.store') {
        entry.active = false;
        entry.parkedHome = null;
        this.removeOwnedVehicle(vehicle);
        message = `${car.name} stored. Its condition was saved.`;
        this.save();
      } else if (action === 'car.repair') {
        const cost = repairCost(entry);
        if (!cost) throw new Error('This car does not need repairs.');
        if (player.cash < cost) throw new Error(`You need $${cost} to repair it.`);
        player.cash -= cost;
        entry.health = 1000; entry.damage = '';
        this.removeOwnedVehicle(vehicle);
        this.addOwnedVehicle(player, slot);
        message = `${car.name} repaired for $${cost}.`;
        this.updatePlayer(player);
      } else {
        if (player.cash < RESPRAY_COST)
          throw new Error(`You need $${RESPRAY_COST} to respray it.`);
        const previous = this.vehicleCode(player, slot);
        do entry.paint = [crypto.randomInt(128), crypto.randomInt(128)];
        while (this.vehicleCode(player, slot) === previous);
        player.cash -= RESPRAY_COST;
        this.removeOwnedVehicle(vehicle);
        this.addOwnedVehicle(player, slot);
        message = `${car.name} resprayed for $${RESPRAY_COST}.`;
        this.updatePlayer(player);
      }
    } else if (typeof action === 'string' && action.startsWith('weapon.')) {
      const result = weaponInventory.action(player, action, input, pos);
      message = result.message;
      this.save(); this.updatePlayer(player);
      for (const peer of this.peers) if (peer.player===player && peer.ready && peer.inventoryEnabled)
        this.sendInventory(peer,result.inventory);
    } else if (action === 'home.buy') {
      const home = HOME_CATALOG.find(item => item.id === input.home);
      if (!home) throw new Error('Unknown home.');
      if (player.homes.includes(home.id)) throw new Error('You already own this home.');
      if (player.cash < home.price) throw new Error(`You need $${home.price}.`);
      player.cash -= home.price;
      player.homes.push(home.id);
      message = `${home.name} bought for $${home.price}.`;
      this.updatePlayer(player);
    } else if (action === 'home.enter') {
      const home = homeAt(input.home);
      if (!home || !player.homes.includes(home.id)) throw new Error('You do not own this home.');
      if (!pos || !this.onFoot(pos.peer)) throw new Error('Enter the house on foot.');
      if (player.insideHome) throw new Error('Leave your current house first.');
      if (Math.hypot(pos.x - home.out[0], pos.y - home.out[1], pos.z - home.out[2]) > 8)
        throw new Error('Stand within 8 m of your home entrance.');
      const entry = clientCatalog.interior_spawns?.[home.kind];
      if (!Array.isArray(entry) || entry.length !== 4 || !entry.every(Number.isFinite))
        throw new Error('This interior is unavailable.');
      if(!pos.peer.positionAckEnabled)player.insideHome = home.id;
      this.sendTeleport(pos.peer,{t: 'tp', x: entry[0], y: entry[1], z: entry[2], h: entry[3], g: 1},
        {source:'home.enter',home:home.id,context:home.id});
      message = `Entered ${home.name}. Use Exit Home to return outside.`;
    } else if (action === 'home.exit') {
      const home = homeAt(player.insideHome);
      if (!home || !pos) throw new Error('You are not inside a home.');
      const entry = clientCatalog.interior_spawns?.[home.kind];
      if (!entry || Math.hypot(pos.x-entry[0], pos.y-entry[1], pos.z-entry[2]) > 80)
        throw new Error('Return to your home interior before leaving.');
      if(!pos.peer.positionAckEnabled)player.insideHome = null;
      this.sendTeleport(pos.peer,{t: 'tp', x: home.out[0], y: home.out[1], z: home.out[2], h: home.out[3], g: 1},
        {source:'home.exit',context:home.id});
      message = `Left ${home.name}.`;
    } else if (action === 'home.visit') {
      const home = HOME_CATALOG.find(item => item.id === input.home);
      if (!home || !player.homes.includes(home.id)) throw new Error('You do not own this home.');
      if (!home.out) throw new Error('This starter home has no world entrance.');
      if (!pos) throw new Error('Enter the game before visiting your home.');
      if(!pos.peer.positionAckEnabled)player.insideHome = null;
      this.sendTeleport(pos.peer,{t: 'tp', x: home.out[0], y: home.out[1], z: home.out[2],
        h: home.out[3], g: 1},{source:'home.visit',context:home.id});
      message = `Travelling to ${home.name}.`;
    } else throw new Error('Unknown action.');
    // Reload progress already belongs to the inventory state and initiating
    // HTTP response. A timeless socket note survives the completed reload.
    if (action !== 'weapon.reload') this.note(player, message);
    return {ok: true, message, state: this.gameplayState(player)};
  }

  async join(req, res) {
    if (req.method === 'GET') {
      const content = Buffer.from(`<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Join ZGTA:SA</title><style>body{font:16px system-ui;background:#101114;color:white;max-width:28rem;margin:12vh auto;padding:1rem}input,button{font:inherit;padding:.7rem;border-radius:.4rem}input{width:100%;box-sizing:border-box}button{margin-top:1rem;cursor:pointer}p{line-height:1.5}</style><h1>Join ZGTA:SA</h1><p>Enter the access code from the person hosting this server.</p><form><input type="password" name="code" autocomplete="off" required><button>Join game</button></form><p id="message" role="status"></p><script>document.querySelector('form').onsubmit=async e=>{e.preventDefault();const r=await fetch('/api/local/join',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({code:e.target.code.value})});if(r.ok)location.href='/';else document.querySelector('#message').textContent='That code did not work.'}</script></html>`);
      res.writeHead(200, {'Content-Type': 'text/html; charset=utf-8', 'Content-Length': content.length,
        'Cache-Control': 'no-store'});
      return res.end(content);
    }
    if (req.method !== 'POST') return json(res, 405, {error: 'Method not allowed'});
    try {
      const body = await readBody(req, 2048);
      const proposed = crypto.createHmac('sha256', String(body.code || '')).update('ZGTA:SA local access v1').digest();
      if (!crypto.timingSafeEqual(proposed, Buffer.from(ACCESS_TOKEN, 'hex')))
        return json(res, 403, {error: 'Access code incorrect'});
      const secure = req.headers['x-forwarded-proto'] === 'https' ? '; Secure' : '';
      res.setHeader('Set-Cookie', `zgta_access=${ACCESS_TOKEN}; Path=/; HttpOnly; SameSite=Strict${secure}`);
      return json(res, 200, {joined: true});
    } catch (error) { return json(res, 400, {error: error.message}); }
  }

  trafficOccupantCatalog(req,res) {
    if(!this.authorized(req))return json(res,401,{error:'Join code required'});
    if(req.method!=='GET' && req.method!=='HEAD'){res.writeHead(405,{Allow:'GET, HEAD'});return res.end();}
    if(!this.traffic?.occupants)return json(res,404,{error:'Traffic occupant catalog unavailable'});
    return json(res,200,this.traffic.occupants);
  }

  async http(req, res) {
    const url = new URL(req.url, 'http://localhost');
    if (url.pathname === '/api/local/status' && req.method === 'GET')
      return json(res, 200, {selfhost: true, players: [...this.peers].filter(p => p.ready).length,
        discordLoginAvailable: this.discord.enabled,
        joinCodeRequired: !!JOIN_CODE, lanAccessible: process.env.BIND_HOST === '0.0.0.0',
        allowedHosts: (process.env.ZGTA_ALLOWED_HOSTS || '').split(',').filter(Boolean),
        features: ['local accounts', 'player positions', 'chat', 'local settings',
          'jobs and cash', 'garage ownership', 'home ownership', 'multiplayer races',
          'combat and passive mode', 'wanted levels and arrests', 'crews and territory',
          'cash transfers and leaderboard', 'private groups and group chat',
          'police patrol and pizza delivery missions',
          'saved exploration trail',
          'client catalogs']});
    if (url.pathname === '/api/local/diagnostics' && process.env.ZGTA_DEBUG_SELFHOST === '1') {
      const keys = ['x', 'y', 'z', 'at', 'position', 'car', 'walking', 'driving', 'heading',
        'pitch', 'roll', 'speed', 'steer', 'health', 'life', 'weapon', 'act', 'clock'];
      return json(res, 200, {peers: [...this.peers].map(p => ({ready: p.ready,
        stateKeys: Object.keys(p.state || {}),
        sample: Object.fromEntries(keys.filter(k => p.state && k in p.state).map(k => [k, p.state[k]]))}))});
    }
    const {id, player} = this.ensurePlayer(req, res);
    if (url.pathname === '/api/local/discord/start' && req.method === 'GET')
      return this.discordStart(req, res);
    if (url.pathname === '/api/local/state' && req.method === 'GET') {
      try {return json(res,200,this.gameplayState(player,this.requestInventoryPeer(req,player)));}
      catch (error) {return json(res,409,{error:error.message});}
    }
    if (url.pathname === '/api/local/action' && req.method === 'POST') {
      let browserPeer;
      try {this.requestInventoryPeer(req,player);browserPeer=this.requestBrowserActionPeer(req,player);}
      catch (error) {return json(res,409,{error:error.message});}
      try {
        const body = await readBody(req, 2048);
        // The peer can disconnect while the HTTP body is being received.
        // Validate again before mutating an account or inventory.
        let peer;
        try {peer=this.requestInventoryPeer(req,player);
          if(this.requestBrowserActionPeer(req,player)!==browserPeer)throw Error('Browser connection changed during this action.');}
        catch (error) {return json(res,409,{error:error.message});}
        const result=this.action(player,body.action,body);
        result.state.weaponInventory=this.inventoryState(player,peer);
        return json(res,200,result);
      } catch (error) { return json(res, 400, {error: error.message}); }
    }
    if (url.pathname === '/api/auth/me' && req.method === 'GET')
      return json(res, 200, {id, name: player.name, username: player.name,
        loggedIn: true, available: true, rank: 'player', admin: false, local: true});
    if (url.pathname === '/api/auth/discord/login')
      return json(res, 409, {error: 'Local accounts are active; Discord is not required.'});
    if (url.pathname === '/api/settings') {
      if (req.method === 'GET') return json(res, 200, {settings: player.settings});
    }
    if (url.pathname.startsWith('/api/settings/')) {
      let key;
      try { key = decodeURIComponent(url.pathname.slice('/api/settings/'.length)); }
      catch { return json(res, 400, {error: 'Invalid setting'}); }
      if (!/^[a-zA-Z0-9_.-]{1,80}$/.test(key)) return json(res, 400, {error: 'Invalid setting'});
      if (req.method === 'PUT') {
        try { player.settings[key] = await readBody(req); this.save(); return json(res, 200, {ok: true}); }
        catch (error) { return json(res, 400, {error: error.message}); }
      }
      if (req.method === 'DELETE') { delete player.settings[key]; this.save(); return json(res, 200, {ok: true}); }
    }
    if (url.pathname === '/api/garage' && req.method === 'GET')
      return json(res, 200, {cars: this.gameplayState(player).cars});
    if (url.pathname === '/api/world/cars' && req.method === 'GET')
      return json(res, 200, {cars: [...this.vehicles.values()].map(vehicle => vehicle.row)});
    if (url.pathname === '/api/local/profile') {
      if (req.method === 'GET') return json(res, 200, {name: player.name, number: player.number});
      if (req.method === 'PUT') {
        try {
          const body = await readBody(req);
          const name = safeName(body.name);
          if (!name) return json(res, 400, {error: 'Enter a name'});
          player.name = name;
          this.save();
          for (const peer of this.peers) if (peer.player === player) peer.send({t: 'note', text: `Your local name is ${name}.`});
          return json(res, 200, {name, number: player.number});
        } catch (error) { return json(res, 400, {error: error.message}); }
      }
    }
    return json(res, 501, {error: 'This original-server feature is not implemented in self-hosted mode.'});
  }

  upgrade(req, socket, head) {
    if (!this.authorized(req)) {
      socket.end('HTTP/1.1 401 Unauthorized\r\nConnection: close\r\n\r\n'); return;
    }
    if (new URL(req.url, 'http://localhost').pathname !== '/api/world/live' ||
        req.headers.upgrade?.toLowerCase() !== 'websocket' ||
        !/^[A-Za-z0-9+/]{22}==$/.test(req.headers['sec-websocket-key'] || '')) {
      socket.end('HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n'); return;
    }
    if (this.peers.size >= MAX_PEERS) {
      socket.end('HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\n\r\n'); return;
    }
    const {id, player} = this.ensurePlayer(req);
    for (const old of this.peers) if (old.player === player) old.close();
    const accept = crypto.createHash('sha1').update(req.headers['sec-websocket-key'] +
      '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
    const secure = req.headers['x-forwarded-proto'] === 'https' ? '; Secure' : '';
    socket.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n' +
      `Sec-WebSocket-Accept: ${accept}\r\n` +
      `Set-Cookie: ${COOKIE}=${id}; Path=/; HttpOnly; SameSite=Lax; Max-Age=${COOKIE_MAX_AGE}${secure}\r\n` + '\r\n');
    const peer = new Peer(socket, player, this);
    this.peers.add(peer);
    socket.on('data', bytes => peer.receive(bytes));
    socket.on('error', () => peer.close());
    socket.on('close', () => peer.close());
    if (head.length) peer.receive(head);
  }

  onMessage(peer, message) {
    if (!message || typeof message !== 'object') return;
    if(!this.peers.has(peer) || peer.closed)return;
    if(message.t==='me'&&peer.positionAckEnabled&&!this.placement.matches(peer,message.placement))return;
    if(peer.browserRecoveryEnabled&&message.t!=='hi'&&message.t!=='ping'){
      if(message.t==='browserPlacementRequest'){
        if(this.browserPlacement.matches(peer,message.browserPlacement)){
          const packet=this.browserPlacement.packet(peer);if(packet)peer.send(packet);
        }return;
      }
      const session=this.browserPlacement.state(peer);
      if(!session)return;
      if(!session.applied){
        if(message.t!=='me')return;
        if(!this.browserPlacement.canAdmit(peer,message)){
          if(this.browserPlacement.matches(peer,message.browserPlacement)&&message.walking===true&&
            message.driving!==true&&message.air!==true)peer.send({t:'browserPlacement',accepted:false,
              browserPlacement:this.browserPlacement.view(peer),
              ...(this.browserPlacement.retryArrival(peer,message)?{retry:true}:{})});
          return;
        }
      }else if(message.t==='me'&&!this.browserPlacement.matches(peer,message.browserPlacement))return;
    }
    this.pruneVehicleClaims();
    const terminalCompleted=message.t==='me' && this.completeTerminalVehicleReport(peer,message)===true;
    if(this.coupling?.prune(this.vehicles,this.peers))this.broadcastCouplings();
    if (peer.ready && peer.player.health<=0 && (peer.player.flightGear?.parachute || peer.player.flightGear?.jetpack)) {
      peer.player.flightGear={parachute:false,jetpack:false};
      peer.send({t:'flightgear',...peer.player.flightGear});this.save();
    }
    if (message.t==='usedParachute' && peer.ready) {
      if (peer.player.flightGear?.parachute) {
        peer.player.flightGear.parachute=false;peer.send({t:'flightgear',...peer.player.flightGear});this.save();
      }
      return;
    }
    if (message.t === 'vmove') {this.updateUnattendedVehicle(peer,message);return;}
    if (message.t === 'hitch') {this.handleHitch(peer,message);return;}
    if (message.t === 'selfHealth') {this.applySelfHealth(peer,message);return;}
    if (message.t === 'detonate' && peer.ready && peer.inventoryEnabled) {
      this.projectiles.detonate(String(peer.player.number)); return;
    }
    if (message.t === 'hi') {
      const wasReady=peer.ready;
      if(peer.browserRecoveryEnabled&&(message.nativeInventory===true||message.inventoryAck===1||
        message.healthAck===1||message.positionAck===1)){peer.close();return;}
      if(!wasReady&&message.browserRecovery===1&&message.nativeInventory!==true&&
        message.inventoryAck!==1&&message.healthAck!==1&&message.positionAck!==1){
        peer.browserRecoveryEnabled=true;
        peer.browserSwimRecovery=message.surfaceSwim===1;
      }
      if(!peer.positionAckEnabled&&!peer.browserRecoveryEnabled)peer.player.insideHome = null;
      peer.browserSceneryEnabled=peer.browserRecoveryEnabled&&message.sceneryVersion===1&&!!this.sceneryID;
      peer.inventoryEnabled = peer.inventoryEnabled || message.nativeInventory === true;
      peer.populationEnabled=!!this.population&&(!peer.inventoryEnabled||message.npcProtocol===38);
      peer.driverRecoveryEnabled=peer.inventoryEnabled && message.driverRecovery===1;
      peer.trafficEnabled=!!this.traffic&&(!peer.inventoryEnabled||message.trafficProtocol===38);
      if(!peer.trafficEnabled){this.traffic?.forget(peer);this.trafficDoorRequests.delete(peer);}
      if (peer.inventoryEnabled && message.inventoryAck===1) {
        peer.inventoryAckEnabled=true;
        peer.inventoryConnection ||= crypto.randomBytes(18).toString('base64url');
        peer.processedShotSequence ??= 0;
      }
      if (peer.inventoryAckEnabled && message.healthAck===1) {
        peer.healthAckEnabled=true;peer.processedHealthSequence ??= 0;
      }
      if(!wasReady&&peer.inventoryAckEnabled&&message.ordinaryShots===1)peer.ordinaryShotGroupsEnabled=true;
      if(peer.inventoryAckEnabled&&message.couplingAck===1&&this.coupling?.enabled){
        peer.couplingAckEnabled=true;peer.processedCouplingSequence ??=0;
      }
      if(!wasReady&&peer.inventoryAckEnabled&&peer.healthAckEnabled&&message.positionAck===1)
        peer.positionAckEnabled=true;
      peer.ready = true;
      const placement=peer.positionAckEnabled?this.placement.begin(peer):null;
      const browserPlacement=peer.browserRecoveryEnabled?this.browserPlacement.begin(peer):null;
      peer.send({t: 'hello', protocol: 38, time: Date.now(), day: {shift: 0, hold: null},
        weather: 0, account: true, admin: false, rank: 'player',
        spot: placement?.spot || (browserPlacement?this.browserPlacement.state(peer).target.spot:[...this.spawnSpot]),
        life: [peer.player.health, peer.player.armour],...this.healthState(peer), out: this.spawnSpot.slice(0,2),
        zombies: false, traffic: peer.trafficEnabled?1:0, peds: peer.populationEnabled?1:0, party: 0,
        ...(peer.populationEnabled?{paths:this.population.graph.crc32,npcProtocol:38}:{}),
        ...(peer.trafficEnabled?{roads:this.traffic.graph.crc32,trafficProtocol:38,trafficDoorBrake:1}:{}),
        ...(peer.inventoryAckEnabled ? {inventoryAck:1,inventoryConnection:peer.inventoryConnection}: {}),
        ...(peer.ordinaryShotGroupsEnabled?{ordinaryShots:1}:{}),
        ...(message.sceneryVersion === 1 && this.sceneryID ? {sceneryID: this.sceneryID} : {}),
        ...(placement?{positionAck:1,placement:placement.placement}:{}),
        ...(browserPlacement?{browserRecovery:1,browserPlacement}:{}),
        ...(peer.couplingAckEnabled?{couplingAck:1}:{})});
      if(peer.couplingAckEnabled)peer.send({t:'couplings',state:this.coupling.snapshot()});
      // The normal teleport must release the old registered controller before
      // the baseline reconciles parked vehicles. Otherwise the archive demotes
      // that still-active body to local freeplay, which ordinary rows retain.
      // Client admission still waits for a valid baseline and a genuine report.
      if(browserPlacement&&!wasReady){const packet=this.browserPlacement.packet(peer);if(packet)peer.send(packet);
        else peer.send({t:'note',text:'Reconnect placement refused: the server character is dead.'});}
      peer.send(this.fullState(peer));
      peer.send({t:'flightgear',...(peer.player.flightGear || {})});
      if (peer.player.flightGear?.parachute || peer.player.flightGear?.jetpack)
        peer.send({t:'staff',...(peer.player.flightGear.parachute ? {give:[46,1]}:{}),
          ...(peer.player.flightGear.jetpack ? {jetpack:true}:{})});
      if (peer.inventoryEnabled) this.sendInventory(peer);
      peer.send(this.owned(peer.player));
      peer.send(this.homeStatus(peer.player));
      peer.send({t: 'passive', on: peer.player.passive,
        w: Math.max(0, Math.ceil((peer.player.passiveWaitUntil - Date.now()) / 1000))});
      peer.send(this.wantedPacket(peer.player));
      return;
    }
    if (!peer.ready) return;
    if(message.t==='exit') {this.reportVehicleExit(peer,message);return;}
    if (message.t === 'ping') return peer.send({t: 'pong', c: message.c, s: Date.now()});
    if (message.t === 'shot') return this.handleShot(peer, message);
    if (message.t === 'hit') return this.handleHit(peer, message);
    if (message.t === 'me') {
      message=this.preparePassengerReport(peer,message);
      if(!message)return;
      // Driver reports may omit the actor skin while an animation/model is
      // loading. Keep the last accepted identity; never infer it from car ID.
      if(message.driving===true && !Number.isInteger(message.skin) && Number.isInteger(peer.lastSkin))
        message={...message,skin:peer.lastSkin};
      const vehicleChange=this.prepareVehicleReport(peer,message);
      if(!vehicleChange)return;
      if(message.walking===true && typeof message.vehicle==='string') {
        const vehicle=this.vehicles.get(message.vehicle),claim=this.vehicleClaim(vehicle);
        const matchingClaim=claim?.peer===peer && message.car===vehicle.row[2];
        const release=vehicleChange.release;
        const matchingRelease=release?.peer===peer && release.vehicle===vehicle && message.car===vehicle.row[2];
        if(!matchingClaim && !matchingRelease && !terminalCompleted) {
          // An explicit registry ID without current authority is not a local
          // free-play car. Do not leak it into parked row33/vehicle row35 after
          // rejecting its hull write. Valid passengers retain their internal
          // membership only; row34 is their sole public attachment.
          message={...message};delete message.parked;delete message.car;
          const passenger=this.passengerClaim(peer);
          if(!passenger?.active || passenger.vehicle!==vehicle)delete message.vehicle;
        }
      }
      const previous = peer.state;
      if (peer.player.job && !peer.player.job.mode && previous && Date.now() - peer.lastSeen < 5000 &&
          (message.walking === true || message.driving === true) &&
          Number.isFinite(message.x) && Number.isFinite(message.y) &&
          Number.isFinite(previous.x) && Number.isFinite(previous.y)) {
        const step = Math.hypot(message.x - previous.x, message.y - previous.y);
        if (step >= 0.2 && step <= 10) {
          peer.player.job.progress = Math.min(peer.player.job.goal,
            peer.player.job.progress + step);
          this.save();
        }
      }
      peer.state = message;
      peer.lastSeen = Date.now();
      if(Number.isInteger(message.skin)&&message.skin>=0&&message.skin<=20000)peer.lastSkin=message.skin;
      if(this.coupling?.prune(this.vehicles,this.peers))this.broadcastCouplings();
      const surface = this.movementWaterHeight(peer.player,message.x,message.y,message.z);
      if (peer.inventoryEnabled) {
        // The native public-client swim states use a 1,150-unit oxygen pool:
        // under consumes 100/s, glide 50/s, recovery 100/s, drowning 49.5/s.
        // Run the same fixed ticks; bound elapsed catch-up as a local policy.
        const now = Date.now(), elapsed = Math.min(0.5,Math.max(0,(now-(peer.nativeOxygenAt ?? now))/1000));
        peer.nativeOxygenAt = now;peer.nativeOxygen ??= 1150;
        peer.nativeOxygenTime = (peer.nativeOxygenTime || 0)+elapsed;
        const action = Number.isInteger(message.act) ? message.act & 63 : 0;
        const under = message.walking === true && surface !== null && message.z < surface-0.6 &&
          (action === 14 || action === 15) && peer.player.health > 0;
        let hurt = peer.nativeDrownFraction || 0;
        while (peer.nativeOxygenTime+1e-10 >= 1/60) {
          peer.nativeOxygenTime -= 1/60;
          if (under) {
            peer.nativeOxygen = Math.max(0,peer.nativeOxygen-(action === 14 ? 100 : 50)/60);
            if (peer.nativeOxygen <= 0) hurt += 49.5/60;
          } else peer.nativeOxygen = Math.min(1150,peer.nativeOxygen+100/60);
        }
        const damage = Math.floor(hurt+1e-9);peer.nativeDrownFraction = hurt-damage;
        if (damage > 0 && peer.player.health > 0) {
          peer.player.health = Math.max(0,peer.player.health-damage);
          if (peer.player.health === 0) {
            peer.player.deaths = money(peer.player.deaths+1);peer.player.lastDeath = now;
            this.abortHeist(peer.player,'you drowned');
          }
          peer.send({t:'vitals',health:peer.player.health,armour:peer.player.armour});this.save();
        }
      } else if (message.walking === true && surface !== null && message.z < surface-1.2 && peer.player.health > 0) {
        peer.submergedSince ||= Date.now();
        if (Date.now()-peer.submergedSince > 20000 && Date.now()-(peer.lastDrownDamageAt || 0) >= 1000) {
          peer.lastDrownDamageAt = Date.now();
          peer.player.health = Math.max(0, peer.player.health-5);
          if (peer.player.health === 0) {
            peer.player.deaths = money(peer.player.deaths+1);
            peer.player.lastDeath = Date.now();
            this.abortHeist(peer.player, 'you drowned');
          }
          peer.send({t: 'vitals', health: peer.player.health, armour: peer.player.armour});
          this.save();
        }
      } else { peer.submergedSince = null; peer.lastDrownDamageAt = 0; }
      const flight = peer.player.job;
      if (flight?.mode === 'flight') {
        const plane = this.vehicles.get(flight.vehicleId);
        const aboard = message.driving === true && message.vehicle === flight.vehicleId &&
          message.car === plane?.row[2];
        const from = airportAt(flight.from), to = airportAt(flight.to);
        if (aboard && Number.isFinite(message.health) && message.health >= 0 &&
            message.health <= 1000) {
          const firstReport = !flight.reportedHealth;
          flight.reportedHealth = true;
          const health = Math.round(message.health);
          const damaged = health < flight.minHealth;
          if (damaged) flight.minHealth = health;
          if (firstReport || damaged) this.save();
        }
        if (aboard && from && to && Number.isFinite(message.z) &&
            flight.stage === 'takeoff' && message.z >= from.runway[2] + 35) {
          flight.stage = 'landing';
          this.save();
          this.note(peer.player, `Airborne. Land the marked ${pilotAircraft(flight.model || 593)?.name || 'aircraft'} at ${to.name}.`);
        }
        if (flight.stage === 'landing') {
          const stopped = aboard && to && [message.x, message.y, message.z].every(Number.isFinite) &&
            Math.hypot(message.x - to.runway[0], message.y - to.runway[1]) <=
              (pilotAircraft(flight.model || 593)?.radius || 70) &&
            Math.abs(message.z - to.runway[2]) <= 16 &&
            Math.abs(finite(message.speed)) <= 1.5;
          if (stopped) flight.landingSince ||= Date.now();
          else flight.landingSince = null;
        }
      }
      const fare = peer.player.job;
      if (fare?.id === 'taxi' && fare.mode === 'route' &&
          message.driving === true && message.vehicle === fare.vehicleId &&
          message.car === this.vehicles.get(fare.vehicleId)?.row[2] &&
          Number.isFinite(message.health) && message.health >= 0 &&
          message.health <= 1000) {
        fare.reportedHealth = true;
        const health = Math.round(message.health);
        if (health < fare.minHealth) fare.minHealth = health;
        this.save();
      }
      // Legacy browser actors apply environmental armour loss locally. Accept
      // only a decrease; an older/stale frame cannot restore a consumed shield.
      // Acknowledged native peers keep their sequenced authoritative owner.
      if (!peer.healthAckEnabled && (message.walking===true || message.driving===true) &&
          Number.isFinite(message.armour) && message.armour>=0 && message.armour<=100) {
        const armour=Math.round(message.armour);
        if (armour<peer.player.armour){peer.player.armour=armour;this.save()}
      }
      const reportedHealth = message.walking === true ? message.health :
        message.driving === true ? message.life : null;
      if (!peer.healthAckEnabled && Number.isFinite(reportedHealth) && reportedHealth >= 0 && reportedHealth <= 100) {
        const health = Math.round(reportedHealth);
        if (health < peer.player.health) {
          peer.player.health = health;
          if (health === 0) {
            peer.player.deaths = money(peer.player.deaths + 1);
            peer.player.lastDeath = Date.now();
            this.abortHeist(peer.player, 'you were defeated');
          }
          this.save();
        } else if (peer.player.health === 0 && health > 0 &&
            Date.now() - (peer.player.lastDeath || 0) > 2000) {
          peer.player.health = health;
          peer.nativeOxygen = 1150;peer.nativeDrownFraction = 0;peer.nativeOxygenTime = 0;
          this.save();
        }
      }
      this.finishVehicleReport(peer,message,vehicleChange);
      if(peer.positionAckEnabled&&this.placement.observe(peer,message))this.save();
      if(peer.browserRecoveryEnabled){
        const pending=!this.browserPlacement.state(peer)?.applied;
        if(this.browserPlacement.observe(peer,message)){
          if(this.browserPlacement.state(peer).changed)this.save();
          if(pending)peer.send({t:'browserPlacement',accepted:true,
            ...(peer.browserSceneryEnabled?{sceneryExterior:!peer.player.insideHome}:{}),
            browserPlacement:this.browserPlacement.view(peer)});
        }else if(pending)peer.send({t:'browserPlacement',accepted:false,
          browserPlacement:this.browserPlacement.view(peer)});
      }
      if (typeof message.say === 'string' && message.say.trim()) this.say(peer, message.say);
      return;
    }
    if (message.t === 'centre') {
      return peer.send({t: 'centre', open: !!message.open, jobs: JOBS.map(job => ({
        job: job.id, name: job.name, start: `/job ${job.id}`,
        marked: false, starts: [], spots: []}))});
    }
    if (message.t === 'spawn') {
      try {
        if (!Number.isInteger(message.own) || message.own < 0 ||
            message.own >= peer.player.cars.length ||
            this.vehicleCode(peer.player, message.own) !== message.car)
          throw new Error('Buy this car before spawning it.');
        this.spawnOwnedCar(peer.player, message.own);
      } catch (error) { peer.send({t: 'note', text: error.message}); }
      return;
    }
    if (message.t === 'enter' || message.t === 'jack') {
      if(message.t==='enter' && (message.passenger===true || message.seat>0)) {
        const seat=message.seat;
        return peer.send({t:'enter',v:message.v,seat,
          ...(Number.isSafeInteger(message.request)&&message.request>0?{request:message.request}:{}),
          ok:this.requestPassengerEntry(peer,message.v,seat)});
      }
      const target=this.vehicles.get(message.v);
      const emptyTraffic=message.t==='jack' && target?.trafficOrigin && !target.row[13];
      const ok=!emptyTraffic && this.requestVehicleEntry(peer,message.v);
      if(ok && message.t==='jack'){
        const claim=this.vehicleClaims.get(message.v);
        if(!claim.driving && claim.vehicle.trafficOrigin && claim.vehicle.row[13] && claim.trafficSide===undefined)
          claim.trafficSide=message.s===1?1:-1;
      }
      return peer.send({t: message.t, v: message.v,
        ...(Number.isSafeInteger(message.request)&&message.request>0?{request:message.request}:{}),
        ok});
    }
    if(message.t==='tcar'){
      if(!this.materializeTraffic(peer,message.id,message.why))peer.send({t:'note',text:'This traffic vehicle is no longer available nearby.'});
      return;
    }
    if(message.t==='tcarCancel'){
      if(this.trafficDoorRequests.get(peer)?.actor.id===message.id)this.trafficDoorRequests.delete(peer);
      return;
    }
    if (message.t === 'who' && Array.isArray(message.ids))
      return peer.send({t: 'cars', c: [...this.peers].filter(p => p !== peer &&
        (p.player.insideHome || null) === (peer.player.insideHome || null) && message.ids.includes(String(p.player.number)))
        .map(p => this.row(p)).filter(Boolean)});
    if (message.t === 'board') return peer.send(this.board(peer));
    if (message.t === 'home') return peer.send(this.homeStatus(peer.player));
    if (message.t === 'tongue') return;
  }

  say(peer, raw) {
    const text = raw.trim().slice(0, 240);
    if (!text) return;
    // Self-only free-play equipment on the independent Mac server. The
    // browser consumes its original staff grant; native peers also retain it.
    if (text==='/dropjetpack') {
      const state=peer.state,action=Number.isInteger(state?.act) ? state.act&63:0;
      // Personal-flight and swim packets deliberately clear the generic air
      // flag, so their action code must also exclude an airborne/water drop.
      if (peer.player.health<=0 || !peer.ready || !state || !this.onFoot(peer) ||
          state.driving===true || !!state.air ||
          (action>=61 && action<=62) || (action>=50 && action<=58) || (action>=10 && action<=16) ||
          !Number.isFinite(peer.lastSeen) || Date.now()-peer.lastSeen>10000)
        return peer.send({t:'note',text:'Land on foot before removing the jetpack.'});
      peer.player.flightGear ||= {parachute:false,jetpack:false};
      peer.player.flightGear.jetpack=false;
      peer.send({t:'staff',jetpack:false});
      peer.send({t:'flightgear',...peer.player.flightGear});this.save();
      return peer.send({t:'note',text:'Jetpack removed.'});
    }
    if (text==='/parachute' || text==='/jetpack' || text==='/jp') {
      if (peer.player.health<=0 || peer.state?.driving===true)
        return peer.send({t:'note',text:'Stand on foot and respawn before equipping flight gear.'});
      peer.player.flightGear ||= {parachute:false,jetpack:false};
      const parachute=text==='/parachute';
      peer.player.flightGear[parachute ? 'parachute':'jetpack']=true;
      peer.send({t:'staff',...(parachute ? {give:[46,1]}:{jetpack:true})});
      peer.send({t:'flightgear',...peer.player.flightGear});this.save();
      return peer.send({t:'note',text:parachute ? 'Parachute equipped. Use fire to open it during a high fall.':'Jetpack equipped. Sprint or move forward to lift; jump descends and crouch brakes.'});
    }
    if (text.startsWith('/name ')) {
      const name = safeName(text.slice(6));
      if (name) { peer.player.name = name; this.save(); peer.send({t: 'note', text: `Your local name is ${name}.`}); }
      return;
    }
    if (text === '/players') {
      peer.send(this.board(peer));
      peer.send({t: 'note', text: `${[...this.peers].filter(p => p.ready).length} local player(s) online.`});
      return;
    }
    if (text === '/party')
      return peer.send({t: 'note', text: 'Group commands: /party create, invite NUMBER, accept, decline, leave, kick NUMBER. Type /p MESSAGE for private group chat.'});
    if (text.startsWith('/party ') || text.startsWith('/p ')) {
      try {
        if (text.startsWith('/p ')) this.action(peer.player, 'party.chat', {text: text.slice(3)});
        else {
          const [command, number] = text.slice(7).trim().split(/\s+/, 2);
          if (!['create', 'invite', 'accept', 'decline', 'leave', 'kick'].includes(command))
            throw new Error('Unknown group command. Type /party for help.');
          this.action(peer.player, `party.${command}`, {number: Number(number)});
        }
      } catch (error) { peer.send({t: 'note', text: error.message}); }
      return;
    }
    if (text === '/owned' || text === '/mycars' || text === '/garage')
      return peer.send(this.owned(peer.player)), peer.send(this.homeStatus(peer.player));
    if (text === '/home' || text === '/home doors')
      return peer.send(this.homeStatus(peer.player));
    if (text.startsWith('/home ')) {
      const [, command, home] = text.split(/\s+/, 3);
      try {
        if (!['enter', 'exit'].includes(command)) throw new Error('Use /home enter KEY or /home exit.');
        this.action(peer.player, `home.${command}`, {home});
      } catch (error) { peer.send({t: 'note', text: error.message}); }
      return;
    }
    if (text === '/balance' || text === '/money')
      return peer.send({t: 'note', text: `Balance: $${peer.player.cash}. Jobs completed: ${peer.player.jobsDone}.`});
    if (text === '/supplies')
      return peer.send({t: 'note', text: `Workshop supplies: ${SUPPLIES.map(item =>
        `${item.name} ${peer.player.supplies[item.id]}/${item.capacity}`).join(', ')}. Buy at a ground dealership; use F6 or /buykit, /usekit SLOT, /givekit PLAYER, /buypaint, /usepaint SLOT, /givepaint PLAYER.`});
    if (text === '/discord')
      return peer.send({t: 'note', text: 'ZGTA:SA community: https://discord.gg/Cg39cguVUa. Joining is optional.'});
    if (text === '/jobs')
      return peer.send({t: 'note', text: `Local jobs: ${JOBS.map(job => `${job.id} ($${job.pay})`).join(', ')}. Type /job <name>.`});
    if (text === '/explore')
      return peer.send({t: 'note', text: 'Exploration: /explore track LOCATION, /explore claim, /explore clear. F6 lists every location.'});
    if (text.startsWith('/explore ')) {
      try {
        const command = text.slice(9).trim();
        if (command === 'claim') this.action(peer.player, 'explore.claim', {});
        else if (command === 'clear') this.action(peer.player, 'explore.track', {id: null});
        else if (command.startsWith('track '))
          this.action(peer.player, 'explore.track', {id: command.slice(6).trim()});
        else throw new Error('Type /explore for commands.');
      } catch (error) { peer.send({t: 'note', text: error.message}); }
      return;
    }
    if (text === '/wanted')
      return peer.send({t: 'note', text: `Wanted level: ${peer.player.wanted}/6. Passive mode: ${peer.player.passive ? 'on' : 'off'}.`});
    if (text === '/passive' || text === '/police' || text.startsWith('/arrest ')) {
      try {
        const action = text === '/passive' ? 'safety.passive' :
          text === '/police' ? 'police.duty' : 'police.arrest';
        this.action(peer.player, action,
          action === 'police.arrest' ? {number: Number(text.slice(8))} : {});
      } catch (error) { peer.send({t: 'note', text: error.message}); }
      return;
    }
    if (text === '/race')
      return peer.send({t: 'note', text: 'Race commands: /race create, join, start, checkpoint, finish, leave. F6 shows the current lobby and objectives.'});
    if (text.startsWith('/race ')) {
      try {
        const command = text.slice(6).trim();
        if (!['create', 'join', 'start', 'checkpoint', 'finish', 'leave'].includes(command))
          throw new Error('Unknown race command. Type /race for help.');
        this.action(peer.player, `race.${command}`, {});
      } catch (error) { peer.send({t: 'note', text: error.message}); }
      return;
    }
    if (text.startsWith('/job ') || ['/pickup', '/checkpoint', '/repair', '/deliver', '/finish', '/canceljob',
        '/respond', '/extinguish', '/rescue', '/rob'].includes(text) ||
        text.startsWith('/buycar ') || text.startsWith('/spawncar ') || text.startsWith('/storecar ') ||
        text.startsWith('/repaircar ') || text.startsWith('/respraycar ') ||
        ['/buykit', '/buypaint'].includes(text) ||
        text.startsWith('/usekit ') || text.startsWith('/givekit ') ||
        text.startsWith('/usepaint ') || text.startsWith('/givepaint ') ||
        text.startsWith('/buyhome ')) {
      try {
        const [command, value, extra] = text.slice(1).trim().split(/\s+/, 3);
        const actions = {job: ['job.start', {job: value,
          ...(value === 'pilot' && extra ? {model: Number(extra)} : {})}],
          rob: ['heist.rob', {}], pickup: ['job.pickup', {}],
          checkpoint: ['job.checkpoint', {}], repair: ['job.complete', {}],
          respond: ['job.respond', {}], extinguish: ['job.extinguish', {}],
          rescue: ['job.complete', {}],
          deliver: [peer.player.job?.id === 'pizza' && peer.player.job.index < 2 ?
            'job.checkpoint' : 'job.complete', {}], finish: ['job.complete', {}],
          canceljob: ['job.cancel', {}], buycar: ['car.buy', {model: value}],
          spawncar: ['car.spawn', {slot: Number(value) - 1}],
          storecar: ['car.store', {slot: Number(value) - 1}],
          repaircar: ['car.repair', {slot: Number(value) - 1}],
          respraycar: ['car.respray', {slot: Number(value) - 1}],
          buykit: ['supply.buy', {item: 'repair_kit'}],
          usekit: ['supply.use', {item: 'repair_kit', slot: Number(value) - 1}],
          givekit: ['supply.give', {item: 'repair_kit', number: Number(value)}],
          buypaint: ['supply.buy', {item: 'paint_can'}],
          usepaint: ['supply.use', {item: 'paint_can', slot: Number(value) - 1}],
          givepaint: ['supply.give', {item: 'paint_can', number: Number(value)}],
          buyhome: ['home.buy', {home: value}]};
        const [action, input] = actions[command];
        this.action(peer.player, action, input);
      } catch (error) { peer.send({t: 'note', text: error.message}); }
      return;
    }
    const line = [++this.chatSequence, peer.player.name, text, peer.player.number, 0, '', 0, ''];
    this.chat.push(line);
    if (this.chat.length > 100) this.chat.shift();
    for (const p of this.peers) if (p.ready) p.send({t: 'chat', lines: [line]});
  }

  row(peer) {
    const passenger=this.passengerClaim(peer);
    const s = passenger?.active ? this.passengerPose(passenger) : peer.state;
    if (!s || Date.now() - peer.lastSeen > 10000) return null;
    const driving = s.driving === true && typeof s.car === 'string';
    const registered=driving&&!this.unboundVehicleReport(s) ? this.vehicles.get(s.vehicle):null;
    if(driving && !this.unboundVehicleReport(s) && this.vehicleDriver(registered)!==peer)return null;
    const walking = !driving && s.walking === true && Number.isInteger(s.skin);
    if (!driving && !walking) return null;
    const parkedReport=this.parkedVehicleReports.get(s),parkedOwner=parkedReport?.vehicle;
    const parkedCurrent=parkedOwner&&this.vehicles.get(parkedOwner.id)===parkedOwner&&
      parkedReport.lifetime===parkedOwner.parkedPublicationLifetime&&
      s.vehicle===parkedOwner.id&&s.car===parkedOwner.row[2];
    // The last accepted foot report may remain visible while another peer
    // bumps the parked body. Publish its current registry pose/condition, not
    // the old exit snapshot. A replacement car cannot borrow the old proof.
    const parked=parkedOwner ? parkedCurrent ? {x:parkedOwner.row[3],y:parkedOwner.row[4],z:parkedOwner.row[5],
      heading:parkedOwner.row[6],pitch:parkedOwner.row[7],roll:parkedOwner.row[8],
      health:parkedOwner.row[9],damage:parkedOwner.row[10]}:null:s.parked;
    const point = Array.isArray(s.at) ? s.at : Array.isArray(s.position) ? s.position : null;
    const x = finite(s.x, point ? finite(point[0]) : this.spawnSpot[0]);
    const y = finite(s.y, point ? finite(point[1]) : this.spawnSpot[1]);
    const z = finite(s.z, point ? finite(point[2]) : this.spawnSpot[2]);
    const row = Array(50).fill(null);
    row[0] = String(peer.player.number);
    row[1] = peer.player.name;
    row[2] = driving ? s.car.slice(0, 64) : `s${s.skin}`;
    row[3] = rounded(x); row[4] = rounded(y); row[5] = rounded(z);
    row[6] = rounded(s.heading); row[7] = rounded(s.pitch); row[8] = rounded(s.roll);
    row[9] = rounded(limited(s.speed, 150)); row[10] = rounded(limited(s.steer, 1));
    row[11] = s.boost ? 1 : 0;
    row[12] = s.lights ? 1 : 0;
    row[13] = rounded(limited(s.vx, 150)); row[14] = rounded(limited(s.vy, 150));
    row[15] = rounded(limited(s.vz, 150));
    row[16] = Math.round(finite(s.clock, Date.now()));
    row[17] = typeof s.horn === 'boolean' ? Number(s.horn) : Number.isInteger(s.horn) ? s.horn & 3 : 0;
    row[18] = walking ? peer.player.health :
      Math.round(Math.max(0, Math.min(1000, finite(registered?.row[9]??s.health, 1000))));
    const condition=registered ? registered.row[10]:s.damage;
    row[19] = typeof condition === 'string' ? condition.slice(0, 512) : '';
    row[20] = rounded(limited(s.wx, 30)); row[21] = rounded(limited(s.wy, 30));
    row[22] = rounded(limited(s.wz, 30));
    row[23] = Math.round(Math.max(0, limited(s.lag, 2000)));
    row[24] = walking ? rounded(Math.max(0, limited(s.move, 3))) : 0;
    row[25] = walking && s.air ? 1 : 0;
    row[26] = s.crouch ? 1 : 0;
    row[27] = walking || (driving && s.aim !== undefined) ?
      (Number.isInteger(s.weapon) ? s.weapon : 0) : 0;
    row[28] = (walking || (driving && s.aim !== undefined)) && Number.isFinite(s.aim) ?
      rounded(limited(s.aim, 1.6)) : null;
    row[29] = (walking || (driving && s.aim !== undefined)) && Number.isFinite(s.shots) ?
      Math.max(0, s.shots) : 0;
    row[30] = Math.round(Math.max(0, Math.min(100, finite(peer.player.armour))));
    row[31] = driving && Number.isInteger(s.skin) ? s.skin : 0;
    row[32] = Number.isInteger(s.act) ? s.act : 0;
    const riding = walking && passenger?.active ? [passenger.vehicle.id,passenger.seat] : null;
    row[33] = walking && !riding && typeof s.car === 'string' && parked &&
      typeof parked === 'object' ? [s.car.slice(0, 64),
        rounded(parked.x), rounded(parked.y), rounded(parked.z),
        rounded(parked.heading), rounded(parked.pitch), rounded(parked.roll),
        Math.round(finite(parked.health, 1000)),
        typeof parked.damage === 'string' ? parked.damage.slice(0, 512) : ''] : null;
    row[34] = riding;
    row[35] = !riding && (!parkedOwner||parkedCurrent) && typeof s.vehicle === 'string' ? s.vehicle.slice(0, 64) : null;
    row[36] = s.paused ? 1 : 0;
    row[37] = peer.player.number;
    row[38] = walking && !riding && Number.isInteger(s.down) ? s.down : 0;
    row[39] = walking && !riding && s.on && typeof s.on.v === 'string' ?
      [s.on.v.slice(0, 64), rounded(s.on.x), rounded(s.on.y), rounded(s.on.z)] : null;
    row[40] = driving && Number.isFinite(s.smoke) && s.smoke > 0 ? rounded(s.smoke) : null;
    row[41] = walking && !riding && typeof s.anim === 'string' ? s.anim.slice(0, 96) : null;
    row[42] = driving && Array.isArray(s.kit) ? s.kit.slice(0, 16).map(value => rounded(value)) : null;
    row[43] = driving ? peer.player.health : 0;
    row[48] = peer.player.passive === true ? 1 : 0;
    return row;
  }

  fullState(peer) {
    return {t: 'all', protocol: 38, number: peer.player.number, world: 1,
      id: String(peer.player.number), you: peer.player.name, out: this.spawnSpot.slice(0,2),
      time: Date.now(), cash: peer.player.cash, cars: [...this.peers].filter(p => p !== peer &&
        (p.player.insideHome || null) === (peer.player.insideHome || null)).map(p => this.row(p)).filter(Boolean),
      chat: this.chat.slice(-50), vehicles: [...this.vehicles.values()].map(vehicle => vehicle.row),
      objects: [], boomboxes: [], dots: [], vdots: [], orders: []};
  }

  board(peer) {
    const online = [...this.peers].filter(p => p.ready);
    return {t: 'board', you: String(peer.player.number), players: online.length,
      rows: online.map(p => [String(p.player.number), p.player.name, 0, 0, p.player.number])};
  }

  mechanicTick() {
    const now = Date.now();
    for (const player of this.players.values()) {
      const job = player.job;
      if (job?.id !== 'mechanic' || job.mode !== 'service') continue;
      const previous = job.repairTick;
      job.repairTick = now;
      if (!previous) continue;
      const vehicle = this.vehicles.get(job.vehicleId);
      const pos = this.position(player);
      const besideCar = vehicle && pos && this.onFoot(pos.peer) &&
        player.health > 0 && Math.hypot(pos.x - vehicle.row[3],
          pos.y - vehicle.row[4]) <= 8;
      if (!besideCar) {
        if (job.repairProgress) {job.repairProgress = 0; this.save();}
        continue;
      }
      if (job.repairStep >= MECHANIC_STAGES.length) {
        this.action(player, 'job.complete', {});
        continue;
      }
      job.repairProgress += Math.min(300, Math.max(0, now - previous));
      if (job.repairProgress >= MECHANIC_STAGE_MS) {
        const finished = MECHANIC_STAGES[job.repairStep];
        job.repairStep++;
        job.repairProgress = 0;
        this.note(player, `${finished[0].toUpperCase()}${finished.slice(1)} repaired${job.repairStep < MECHANIC_STAGES.length ?
          `. Now repair the ${MECHANIC_STAGES[job.repairStep]}.` : '. Roadside call complete.'}`);
      }
      this.save();
    }
  }

  broadcastPositions() {
    this.pruneVehicleClaims();
    this.expireRace();
    this.policeTick();
    this.turfTick();
    this.mechanicTick();
    this.publishPlayerRows();
    this.publishPopulation(Date.now(),true);
    this.publishTraffic(Date.now(),true);
  }

  publishTraffic(now,advance) {
    if(!this.traffic)return;
    const position=peer=>peer.ready&&!peer.closed&&peer.state&&now-peer.lastSeen<10000&&!peer.player.insideHome&&
      [peer.state.x,peer.state.y,peer.state.z].every(Number.isFinite)?[peer.state.x,peer.state.y,peer.state.z]:null;
    const observers=[...this.peers].map(position).filter(Boolean).slice(0,256);
    if(advance){
      const vehicleObstacle=(code,at,heading)=>({position:at,...(this.traffic.dimensionsFor(Number(String(code||'').split('.')[0]))||{length:5,width:2}),
        direction:[-Math.sin(finite(heading)),Math.cos(finite(heading))]});
      const obstacles=[...this.vehicles.values()].map(v=>vehicleObstacle(v.row[2],v.row.slice(3,6),v.row[6]));
      for(const peer of this.peers){const at=position(peer);if(at)obstacles.push(peer.state.driving?
        vehicleObstacle(peer.state.car,at,finite(peer.state.heading,finite(peer.state.h))):{position:at,length:1,width:0.7});}
      for(const actor of this.population?.actors.values()||[])if(actor.health>0)obstacles.push({position:actor.position,length:0.7,width:0.7});
      const braking=this.pendingTrafficStops(now,false);
      this.traffic.tick(now,observers,obstacles.slice(0,4096),braking);
      if(braking.size)this.pendingTrafficStops(now,true);
      for(const vehicle of this.vehicles.values())if(vehicle.trafficOrigin){
        if(observers.some(p=>Math.hypot(...p.map((v,i)=>v-vehicle.row[3+i]))<150))vehicle.lastTrafficObserved=now;
        if(now-vehicle.lastTrafficObserved>60000&&!this.vehicleClaim(vehicle)&&
           ![...this.passengerClaims.values()].some(c=>c.vehicle===vehicle)){
          this.deleteVehicle(vehicle.id);
          for(const peer of this.peers)if(peer.ready)peer.send({t:'vgone',id:vehicle.id});
        }
      }
    }
    for(const peer of this.peers)if(peer.ready&&peer.trafficEnabled&&typeof peer.sendBinary==='function'){
      for(const packet of this.traffic.packets(peer,position(peer),now))peer.sendBinary(packet);
    }
  }

  publishPopulation(now,advance) {
    if(!this.population)return;
    const arrivals=[];
    const position=peer=>peer.ready&&!peer.closed&&peer.state&&now-peer.lastSeen<10000&&!peer.player.insideHome?
      [peer.state.x,peer.state.y,peer.state.z]:null;
    if(advance){
      const observers=[...this.peers].map(position).filter(Boolean);
      for(const vehicle of this.vehicles.values()){
        const source=vehicle.trafficOrigin,pending=source?.release;
        if(!pending||now<pending.readyAt)continue;
        if(now>pending.readyAt+4000){delete source.release;continue;}
        if(!observers.some(p=>Math.hypot(...p.map((n,i)=>n-pending.feet[i]))<110))continue;
        const actor=this.population.releaseDriver(pending.skin,pending.feet,now,pending.recovery);
        if(actor){
          // One outgoing driver can be visible in only one place. A client's
          // final boarding report can arrive after the pedestrian is ready.
          const occupant=vehicle.row[13];
          if(occupant?.[0]===pending.skin && (occupant[1]===40 || occupant[1]===41)){
            vehicle.row[13]=null;
            this.publishVehicle(vehicle);
          }
          arrivals.push({t:'driverFoot',vehicle:vehicle.id,id:actor.id,skin:actor.skin,seed:actor.seed});
          delete source.release;
        }
      }
      this.population.tick(now,observers);
    }
    for(const peer of this.peers)if(peer.ready&&peer.populationEnabled&&typeof peer.sendBinary==='function'){
      const packets=this.population.packets(peer,position(peer),now);
      if(peer.driverRecoveryEnabled && peer.trafficEnabled){
        for(const arrival of arrivals)if(this.population.interest.get(peer)?.has(arrival.id))peer.send(arrival);
      }
      for(const packet of packets)peer.sendBinary(packet);
    }
  }

  publishPlayerRows() {
    for (const p of this.peers) {
      if (!p.ready) continue;
      const rows = [...this.peers].filter(other => other !== p &&
        (other.player.insideHome || null) === (p.player.insideHome || null)).map(other => this.row(other)).filter(Boolean);
      p.send({t: 'cars', c: rows});
    }
  }

  remove(peer) {
    this.trafficDoorRequests.delete(peer);
    this.population?.forget(peer);
    this.traffic?.forget(peer);
    this.terminalVehicleReports.delete(peer);
    if (!this.peers.delete(peer)) return;
    for (const p of this.peers) if (p.ready) p.send({t: 'gone', id: String(peer.player.number)});
    for(const claim of this.vehicleClaims.values())if(claim.peer===peer)this.releaseVehicleClaim(claim,{driverDisconnected:true});
    const passenger=this.passengerClaims.get(peer);
    if(passenger)this.releasePassengerClaim(passenger);
    if(this.coupling?.releasePeer(peer))this.broadcastCouplings();
    if (![...this.peers].some(other => other.player === peer.player)) {
      this.partyInvites.delete(peer.player);
      this.leaveParty(peer.player);
    }
  }
}

class Peer {
  constructor(socket, player, game) {
    this.socket = socket;
    this.player = player;
    this.game = game;
    this.buffer = Buffer.alloc(0);
    this.fragments = [];
    this.fragmentBytes = 0;
    this.ready = false;
    this.state = null;
    this.lastSeen = 0;
    this.closed = false;
    this.messages = 0;
    this.window = Date.now();
  }

  send(message) {
    if (this.closed) return;
    if (this.healthAckEnabled && (message.t==='vitals' || message.t==='hit'))
      message={...message,...this.game.healthState(this)};
    const data = Buffer.from(JSON.stringify(message));
    let header;
    if (data.length < 126) header = Buffer.from([0x81, data.length]);
    else if (data.length < 65536) header = Buffer.from([0x81, 126, data.length >> 8, data.length & 255]);
    else { header = Buffer.alloc(10); header[0] = 0x81; header[1] = 127; header.writeBigUInt64BE(BigInt(data.length), 2); }
    if (this.socket.writable && this.socket.writableLength < 1024 * 1024)
      this.socket.write(Buffer.concat([header, data]));
  }

  sendBinary(data) {
    if(this.closed||(!this.populationEnabled&&!this.trafficEnabled)||!Buffer.isBuffer(data)||data.length>65535)return;
    const header=data.length<126?Buffer.from([0x82,data.length]):Buffer.from([0x82,126,data.length>>8,data.length&255]);
    if(this.socket.writable&&this.socket.writableLength<1024*1024)this.socket.write(Buffer.concat([header,data]));
  }

  receive(bytes) {
    this.buffer = Buffer.concat([this.buffer, bytes]);
    if (this.buffer.length > MAX_FRAME * 2) return this.close();
    while (this.buffer.length >= 2) {
      const first = this.buffer[0], second = this.buffer[1];
      const masked = !!(second & 0x80);
      let length = second & 0x7f, offset = 2;
      if (!masked) return this.close();
      if (length === 126) { if (this.buffer.length < 4) return; length = this.buffer.readUInt16BE(2); offset = 4; }
      else if (length === 127) return this.close();
      if (length > MAX_FRAME || this.buffer.length < offset + 4 + length) return length > MAX_FRAME ? this.close() : undefined;
      const mask = this.buffer.subarray(offset, offset + 4);
      const payload = Buffer.from(this.buffer.subarray(offset + 4, offset + 4 + length));
      this.buffer = this.buffer.subarray(offset + 4 + length);
      for (let i = 0; i < payload.length; i++) payload[i] ^= mask[i & 3];
      const opcode = first & 15;
      if (opcode === 8) return this.close(payload);
      if (opcode === 9) {
        if (payload.length > 125) return this.close();
        this.socket.write(Buffer.from([0x8a, payload.length, ...payload])); continue;
      }
      if (opcode !== 1 && opcode !== 0) continue;
      if (opcode === 1 && this.fragments.length) return this.close();
      if (opcode === 0 && !this.fragments.length) return this.close();
      this.fragments.push(payload);
      this.fragmentBytes += payload.length;
      if (this.fragmentBytes > MAX_FRAME) return this.close();
      if (!(first & 0x80)) continue;
      const text = Buffer.concat(this.fragments).toString('utf8');
      this.fragments = [];
      this.fragmentBytes = 0;
      if (Date.now() - this.window > 1000) { this.window = Date.now(); this.messages = 0; }
      if (++this.messages > 120) return this.close();
      try { this.game.onMessage(this, JSON.parse(text)); } catch (error) { console.error('Local message error:', error.message); }
    }
  }

  close(payload = Buffer.from([3, 232])) {
    if (this.closed) return;
    this.closed = true;
    this.game.remove(this);
    if (this.socket.writable) {
      const reply = payload.length <= 125 ? payload : Buffer.from([3, 232]);
      this.socket.write(Buffer.concat([Buffer.from([0x88, reply.length]), reply]));
      this.socket.end();
    } else this.socket.destroy();
  }
}

// Both localhost and LAN can use one listener. A second process with the same
// save directory would otherwise overwrite newer players when either exits.
const STATE_LOCK = STATE_FILE + '.lock';
function acquireStateLock() {
  fs.mkdirSync(path.dirname(STATE_FILE), {recursive: true});
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const fd = fs.openSync(STATE_LOCK, 'wx', 0o600);
      let written = false;
      try {fs.writeFileSync(fd, String(process.pid)); written = true;}
      finally {
        fs.closeSync(fd);
        if (!written) fs.unlinkSync(STATE_LOCK);
      }
      return;
    } catch (error) {
      if (error.code !== 'EEXIST') throw error;
      const holder = Number(fs.readFileSync(STATE_LOCK, 'utf8').trim());
      if (!Number.isSafeInteger(holder) || holder <= 0)
        throw new Error(`Local player state lock is invalid: ${STATE_LOCK}`);
      let alive = true;
      try {process.kill(holder, 0);}
      catch (problem) {if (problem.code === 'ESRCH') alive = false;}
      if (alive) throw new Error(`Local player state is already in use by PID ${holder}. Use one server for localhost and LAN.`);
      fs.unlinkSync(STATE_LOCK);
    }
  }
  throw new Error(`Could not claim local player state lock: ${STATE_LOCK}`);
}
acquireStateLock();
process.on('exit', () => {
  try {
    if (fs.readFileSync(STATE_LOCK, 'utf8').trim() === String(process.pid))
      fs.unlinkSync(STATE_LOCK);
  } catch (error) {if (error.code !== 'ENOENT') console.error('Could not release local player state lock:', error.message);}
});
const game = new LocalGame();
for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => {
  try {game.flushSync();} catch (error) {console.error('Could not save local players:', error.message);}
  process.exit(signal === 'SIGINT' ? 130 : 143);
});
module.exports = game;
