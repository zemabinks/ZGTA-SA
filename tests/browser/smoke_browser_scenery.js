// SPDX-License-Identifier: AGPL-3.0-only
'use strict';
const assert = require('node:assert/strict');
const {createHash, webcrypto} = require('node:crypto');
const {execFileSync} = require('node:child_process');
const {resolve} = require('node:path');
const test = require('node:test');
const {create, digest} = require('../../browser_scenery');
const format = require('../../browser_scenery_format');
const {install, TOKEN} = require('../../browser_recovery');

const [dff, txd] = JSON.parse(execFileSync('python3', ['-B', '-c', [
  'from tests.artwork_session.fixtures import assets',
  'import json',
  'print(json.dumps([data.hex() for data in assets()]))'
].join('\n')], {cwd: resolve(__dirname, '../..'), encoding: 'utf8'})).map(hex => Uint8Array.from(Buffer.from(hex, 'hex')));
const checksum = bytes => createHash('sha256').update(bytes).digest('hex');
const ref = bytes => ({sha256: checksum(bytes), bytes: bytes.length});
const files = new Map([[checksum(dff), dff], [checksum(txd), txd]]);
const model = {id: 'room-sign', dff: ref(dff), txd: ref(txd)};
const catalogue = {
  schema: 1, models: [model],
  placements: [{model: model.id, position: [10, 20, 2], heading: 90},
               {model: model.id, position: [410, 20, 3], heading: 0}]
};
const encoded = Buffer.from(JSON.stringify(catalogue));
const revision = checksum(encoded), route = '/api/local/scenery/' + revision;
const range = bytes => Uint8Array.from(bytes).buffer;
const point = (x, y, z) => ({x, y, z});

test('Web Crypto and plain LAN digests agree over complete and partial SHA-256 blocks', async () => {
  for (const size of [0, 3, 55, 56, 63, 64, 65, 4099, 65536]) {
    const bytes = Uint8Array.from({length: size}, (_, i) => (i * 13 + 251) & 255);
    assert.equal(await digest(bytes.buffer), checksum(bytes));
    assert.equal(await digest(bytes.buffer, webcrypto.subtle), checksum(bytes));
  }
});

test('preflight admits the authored pair and rejects unsupported or inconsistent resources', () => {
  format.validateModels(format.manifest(catalogue), new Map([...files].map(([key, bytes]) => [key, range(bytes)])));
  assert.throws(() => format.manifest({...catalogue, models: [model, model]}), /duplicate/);
  assert.throws(() => format.manifest({...catalogue, models: [{...model, txd: {sha256: model.dff.sha256, bytes: 2}}]}), /Conflicting/);
  assert.throws(() => format.manifest({...catalogue, placements: [{...catalogue.placements[0], position: [10, 20, Infinity]}]}), /placement/);
  assert.throws(() => format.manifest({...catalogue, models: [{...model, txd: {...model.txd, bytes: 10**8}}]}), /file reference/);
  const production = format.manifest(catalogue);
  for (const [member, original] of [[model.dff, dff], [model.txd, txd]]) {
    const data = new Map([...files].map(([key, bytes]) => [key, range(bytes)]));
    data.set(member.sha256, range(original.slice(0, -1)));
    assert.throws(() => format.validateModels(production, data), /exceeds its chunk/);
  }
  const invalid = Uint8Array.from(dff);
  // Locate the fixture's single texture name string without relying on chunk offsets.
  const at = Buffer.from(invalid).indexOf('session_texture');
  assert(at > 0);
  invalid[at] = 'z'.charCodeAt(0);
  const wrong = new Map([...files].map(([key, bytes]) => [key, range(bytes)]));
  wrong.set(model.dff.sha256, invalid.buffer);
  assert.throws(() => format.validateModels(production, wrong), /Missing scenery material texture/);
});

function graph() {
  const calls = [];
  class Node {
    constructor(resources) {
      this.children = [];
      this.resources = resources;
      this.position = {set: (...p) => {this.point = p;}};
      if (resources) Object.assign(this, resources);
    }
    rotateX(value) { this.pitch = value; }
    rotateZ(value) { this.heading = value; }
    add(child) { this.children.push(child); child.parent = this; }
    removeFromParent() {
      if (this.parent) this.parent.children = this.parent.children.filter(item => item !== this);
      this.parent = null;
    }
    traverse(read) { read(this); for (const child of this.children) child.traverse(read); }
    clone() { return new Node(this.resources); }
  }
  const scene = new Node();
  const resource = name => ({dispose: () => calls.push(name)});
  const template = () => new Node({isMesh:true, geometry:resource('geometry'), material:{...resource('material'), map:resource('texture')}});
  return {scene, makeGroup:()=>new Node(), template, calls};
}
function response(data, size = data.byteLength) {
  return new Response(Uint8Array.from(data), {headers:{'Content-Length':String(size)}});
}
async function waitFor(condition) {
  for (let i = 0; i < 80; i++) {
    if (condition()) return;
    await new Promise(resolve => setTimeout(resolve, 5));
  }
  assert.fail('Timed out waiting for scenery owner');
}

test('scene lifetime follows the current authenticated socket, with bounded reconnect reuse', async () => {
  const events = [], requests = [], {scene, makeGroup, template, calls} = graph();
  const old = {}, fresh = {}, changed = {};
  const onBeforeRender = () => {};
  const owner = create({
    fetch: async (target, options) => {
      assert.equal(options.credentials, 'same-origin');
      assert.equal(options.redirect, 'error');
      requests.push(target);
      if (target === route) return new Response(encoded, {headers:{'Content-Encoding':'gzip','Content-Length':'2'}});
      return new Response(files.get(target.split('/').pop()));
    },
    report: text => events.push(text)
  });
  const decode = async (mesh, texture) => {
    assert.equal(checksum(new Uint8Array(mesh)), model.dff.sha256);
    assert.equal(checksum(new Uint8Array(texture)), model.txd.sha256);
    const item = template();
    item.onBeforeRender = onBeforeRender;
    return item;
  };
  owner.attach(scene, makeGroup, decode);
  owner.connect(old);
  owner.catalogue(fresh, revision);
  assert.deepEqual(requests, [], 'Inactive socket must not load a pack');
  owner.catalogue(old, revision);
  assert.deepEqual(requests, [], 'Base-map loading must not compete with scenery downloads');
  owner.show(old, true);
  await waitFor(() => scene.children.length === 1);
  const group = scene.children[0];
  assert.equal(group.pitch, -Math.PI / 2);
  assert.deepEqual(group.children[0].point, [10, 20, 2]);
  assert.equal(group.children[0].heading, Math.PI / 2);
  const firstModel = group.children[0].children[0], secondModel = group.children[1].children[0];
  assert.notEqual(firstModel, secondModel, 'Placements need independent scene ownership');
  assert.equal(firstModel.geometry, secondModel.geometry, 'Placements share the model geometry');
  assert.equal(secondModel.onBeforeRender, onBeforeRender, 'Placement clones preserve renderer callbacks');
  assert.equal(group.visible, false, 'First-time placement must wait for the renderer frame');
  owner.frame(scene, point(10, 2, -20));
  assert.equal(group.visible, true);
  assert.deepEqual(group.children.map(item => item.visible), [true, false]);
  owner.show(old, false);
  assert.equal(group.visible, false);
  assert.deepEqual(new Set(requests), new Set([route, route + '/' + model.dff.sha256, route + '/' + model.txd.sha256]));
  owner.connect(fresh);
  assert.equal(scene.children.length, 0);
  assert.deepEqual(calls, ['geometry', 'texture', 'material']);
  owner.catalogue(fresh, revision);
  owner.show(fresh,true);
  await waitFor(() => scene.children.length === 1);
  assert.equal(requests.length, 4, 'Reconnect needs a current catalogue and no repeated model or texture downloads');
  owner.disconnect(old);
  assert.equal(scene.children.length, 1, 'Closing a superseded socket must preserve the new scene');
  owner.connect(changed);
  owner.disconnect(changed);
  assert.equal(scene.children.length, 0);
  assert(events.every(text => !text));
});

test('an in-flight decode cannot republish scenery after disconnect', async () => {
  const {scene, makeGroup, template, calls} = graph();
  let resolveDecode;
  const owner = create({fetch: async target => response(target === route ? encoded : files.get(target.split('/').pop()))});
  const socket = {};
  owner.attach(scene, makeGroup, () => new Promise(resolve => {resolveDecode=resolve;}));
  owner.connect(socket);
  owner.catalogue(socket, revision);
  owner.show(socket, true);
  await waitFor(() => resolveDecode);
  owner.disconnect(socket);
  resolveDecode(template());
  await waitFor(() => calls.length === 3);
  assert.deepEqual(calls, ['geometry','texture','material']);
  assert.equal(scene.children.length, 0);
});

test('streamed overrun and wrong checksum never reach the renderer', async () => {
  for (const problem of ['wrong length', 'checksum']) {
    const alerts = [];
    const {scene, makeGroup} = graph();
    const socket = {};
    let decoded = 0;
    const owner = create({report:text=>{if(text)alerts.push(text);}, fetch:async target => {
      if (target === route) return response(encoded);
      if (target.endsWith(model.dff.sha256)) {
        const padded = new Uint8Array(dff.length + 1);
        padded.set(dff);
        const bad = Uint8Array.from(dff);
        bad[bad.length - 1] ^= 128;
        return response(problem === 'wrong length' ? padded : bad, dff.length);
      }
      return response(txd);
    }});
    owner.attach(scene, makeGroup, async () => {decoded++;});
    owner.connect(socket);
    owner.catalogue(socket, revision);
    owner.show(socket,true);
    await waitFor(() => alerts.length);
    assert.match(alerts[0], problem === 'wrong length' ? /exceeded/ : /checksum/);
    assert.equal(decoded, 0);
    assert.equal(scene.children.length, 0);
    owner.disconnect(socket);
  }
});

test('the browser wire advertises scenery only from its verified game socket', () => {
  const history = [];
  class Socket {
    static OPEN = 1;
    readyState = 1;
    sent = [];
    listeners = {};
    addEventListener(name, fn) { this.listeners[name] = fn; }
    send(data) { this.sent.push(JSON.parse(data)); }
    frame(value) { this.listeners.message({data:JSON.stringify(value)}); }
    close() { this.listeners.close(); }
  }
  const root = {WebSocket:Socket, location:{href:'http://localhost:8766/',host:'localhost:8766',protocol:'http:'},
    ZGTABrowserScenery:{
      supported:()=>true, connect:owner=>history.push(['connect',owner]),
      catalogue:(owner,id)=>history.push(['catalogue',owner,id]),
      show:(owner,visible)=>history.push(['show',owner,visible]),
      disconnect:owner=>history.push(['disconnect',owner])
    }};
  install(root);
  root.ZGTABrowserRecovery.registerHook(TOKEN);
  const foreign = new root.WebSocket('ws://other:8766/api/world/live');
  foreign.send(JSON.stringify({t:'hi'}));
  assert.deepEqual(foreign.sent,[{t:'hi'}]);
  assert.deepEqual(history,[]);
  const web = new root.WebSocket('ws://localhost:8766/api/world/live');
  web.send(JSON.stringify({t:'hi'}));
  assert.deepEqual(web.sent,[{t:'hi',browserRecovery:1,surfaceSwim:1,sceneryVersion:1}]);
  const scope={connection:'a'.repeat(24),revision:0};
  web.onmessage = event => {
    const packet=JSON.parse(event.data);
    if(packet.t==='tp') root.ZGTABrowserRecovery.didApplyTeleport({x:packet.x,y:packet.y,z:packet.z,heading:packet.h,ground:true});
  };
  web.frame({t:'hello',browserRecovery:1,browserPlacement:scope,life:[100,0],sceneryID:revision});
  assert.equal(history.find(row=>row[0]==='catalogue')[2],revision);
  const admit = (placement, exterior) => {
    web.frame({t:'tp',x:10,y:20,z:2,h:0,g:1,browserPlacement:placement});
    web.send(JSON.stringify({t:'me',walking:true,x:10,y:20,z:2,heading:0,health:100}));
    web.frame({t:'browserPlacement',accepted:true,browserPlacement:placement,sceneryExterior:exterior});
  };
  web.frame({t:'browserPlacement',accepted:true,browserPlacement:scope,sceneryExterior:true});
  assert(!history.some(row=>row[0]==='show'&&row[2]),'Unproven placement cannot expose objects');
  web.frame({t:'all',protocol:38,number:1,id:'1',cars:[],vehicles:[]});
  admit(scope,true);
  assert.equal(history.at(-1)[2],true);
  admit({...scope,revision:1},false);
  assert.equal(history.at(-1)[2],false,'Exterior objects are hidden on interior admission');
  web.frame({t:'browserPlacement',accepted:true,browserPlacement:scope,sceneryExterior:true});
  assert.equal(history.at(-1)[2],false,'An old exterior acknowledgement cannot show the pack inside');
  const next = new root.WebSocket('ws://localhost:8766/api/world/live');
  const current = history.at(-1)[1];
  web.close();
  assert.equal(history.at(-1)[1],current);
  next.close();
  assert.deepEqual(history.at(-1),['disconnect',current]);
});
