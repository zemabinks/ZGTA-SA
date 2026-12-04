// SPDX-License-Identifier: AGPL-3.0-only
(function(root, factory) {
  if (typeof module === 'object' && module.exports)
    module.exports = factory(require('./browser_scenery_format'));
  else root.ZGTABrowserScenery = factory(root.ZGTASceneryFormat).install(root);
})(globalThis, function(format) {
  'use strict';
  const route = '/api/local/scenery/';
  const drawDistanceSquared = 300 ** 2;
  const sha256Round = new Uint32Array([
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
  ]);
  const rotate = (value, by) => (value >>> by) | (value << (32 - by));
  async function digest(buffer, subtle) {
    if (subtle) {
      const result = await subtle.digest('SHA-256', buffer);
      return Array.from(new Uint8Array(result), byte => byte.toString(16).padStart(2, '0')).join('');
    }
    // The browser may expose no Web Crypto on a plain HTTP LAN origin. These
    // are content checksums from the current socket, not connection encryption.
    if (buffer.byteLength > format.maxFile) throw Error('Scenery checksum input exceeds the file limit');
    const size = Math.ceil((buffer.byteLength + 9) / 64) * 64;
    const padded = new Uint8Array(size);
    padded.set(new Uint8Array(buffer));
    padded[buffer.byteLength] = 128;
    const view = new DataView(padded.buffer);
    view.setUint32(size - 4, buffer.byteLength * 8);
    const hash = new Uint32Array([0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
      0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]);
    const words = new Uint32Array(64);
    for (let block = 0; block < padded.length; block += 64) {
      for (let i = 0; i < 16; i++) words[i] = view.getUint32(block + 4 * i);
      for (let i = 16; i < 64; i++) {
        const a = words[i - 15], b = words[i - 2];
        const first = rotate(a, 7) ^ rotate(a, 18) ^ (a >>> 3);
        const second = rotate(b, 17) ^ rotate(b, 19) ^ (b >>> 10);
        words[i] = words[i - 16] + first + words[i - 7] + second;
      }
      let [a, b, c, d, e, f, g, h] = hash;
      for (let i = 0; i < 64; i++) {
        const sigmaE = rotate(e, 6) ^ rotate(e, 11) ^ rotate(e, 25);
        const sigmaA = rotate(a, 2) ^ rotate(a, 13) ^ rotate(a, 22);
        const choose = (e & f) ^ (~e & g), majority = (a & b) ^ (a & c) ^ (b & c);
        const first = h + sigmaE + choose + sha256Round[i] + words[i];
        const second = sigmaA + majority;
        h = g; g = f; f = e; e = (d + first) | 0;
        d = c; c = b; b = a; a = (first + second) | 0;
      }
      hash[0] += a; hash[1] += b; hash[2] += c; hash[3] += d;
      hash[4] += e; hash[5] += f; hash[6] += g; hash[7] += h;
    }
    return Array.from(hash, value => value.toString(16).padStart(8, '0')).join('');
  }

  async function read(fetch, pathname, maximum, signal, exact) {
    const response = await fetch(pathname, {credentials: 'same-origin', cache: 'no-store', redirect: 'error', signal});
    const encoding = response.headers.get('Content-Encoding');
    const length = response.headers.get('Content-Length');
    // A proxy can compress or stream a response. Fetch supplies decoded bytes,
    // so only an identity Content-Length can constrain that stream.
    const identityLength = length !== null && (!encoding || encoding.trim().toLowerCase() === 'identity');
    const declared = identityLength ? Number(length) : undefined;
    if (!response.ok || !response.body || (identityLength && (!/^\d+$/.test(length) ||
        !Number.isSafeInteger(declared) || declared <= 0 || declared > maximum ||
        (exact !== undefined && declared !== exact)))) {
      await response.body?.cancel();
      throw Error('Unexpected scenery response or file size');
    }
    const expected = exact ?? declared;
    const reader = response.body.getReader(), data = new Uint8Array(expected ?? maximum);
    let at = 0;
    try {
      while (true) {
        const {done, value} = await reader.read();
        if (done) break;
        if (value.byteLength > data.length - at) throw Error('Scenery response exceeded its declared size');
        data.set(value, at);
        at += value.byteLength;
      }
      if (at === 0 || (expected !== undefined && at !== expected)) throw Error('Incomplete scenery response');
      return at === data.length ? data.buffer : data.buffer.slice(0, at);
    } catch (error) {
      await reader.cancel().catch(() => {});
      throw error;
    } finally { reader.releaseLock(); }
  }

  function cloneModel(source) {
    // The pinned browser decoder may set render callbacks on object instances.
    // Object3D.clone shares resources but leaves instance callbacks behind.
    const copy = source.clone(true);
    function transferCallbacks(from, to) {
      to.onBeforeRender = from.onBeforeRender;
      to.onAfterRender = from.onAfterRender;
      for (let i = 0; i < from.children.length; i++) transferCallbacks(from.children[i], to.children[i]);
    }
    transferCallbacks(source, copy);
    return copy;
  }

  function dispose(templates) {
    const resources = new Set();
    for (const template of templates) {
      template.traverse(item => {
        if (!item.isMesh) return;
        resources.add(item.geometry);
        for (const material of Array.isArray(item.material) ? item.material : [item.material]) {
          resources.add(material?.map);
          resources.add(material);
        }
      });
    }
    for (const resource of resources) resource?.dispose?.();
  }

  function create({fetch, subtle, report = () => {}}) {
    let binding = null, socket = null, revision = null, exterior = false;
    let active = null, staged = null, retained = new Map(), registered = false;

    function clear() {
      active?.abort();
      active = null;
      if (staged) {
        staged.group.removeFromParent();
        dispose(staged.templates);
        staged = null;
      }
    }

    async function prepare(scene, id, controller) {
      const {signal} = controller;
      const templates = new Map();
      try {
        const catalogueBytes = await read(fetch, route + id, format.maxManifest, signal);
        if (await digest(catalogueBytes, subtle) !== id) throw Error('Scenery catalogue checksum mismatch');
        const catalogue = format.manifest(JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(catalogueBytes)));
        const files = new Map();
        for (const ref of catalogue.files.values()) {
          signal.throwIfAborted();
          let bytes = retained.get(ref.sha256);
          if (bytes?.byteLength !== ref.bytes) bytes = await read(fetch, route + id + '/' + ref.sha256, ref.bytes, signal, ref.bytes);
          if (await digest(bytes, subtle) !== ref.sha256) throw Error('Scenery file checksum mismatch');
          files.set(ref.sha256, bytes);
        }
        format.validateModels(catalogue, files);
        const group = scene.makeGroup(), placements = [];
        group.rotateX(-Math.PI / 2);
        group.visible = false;
        for (const model of catalogue.models) {
          signal.throwIfAborted();
          // A decoder may hold or transform its input. Retain the verified
          // source bytes independently from the renderer and other models.
          const item = await scene.decode(files.get(model.dff.sha256).slice(0), files.get(model.txd.sha256).slice(0));
          templates.set(model.id, item);
          item.removeFromParent();
          signal.throwIfAborted();
        }
        const placed = new Set();
        for (const row of catalogue.placements) {
          const item = scene.makeGroup(), [x, y, z] = row.position;
          const model = templates.get(row.model);
          item.position.set(x, y, z);
          item.rotateZ(row.heading / 180 * Math.PI);
          item.add(placed.has(row.model) ? cloneModel(model) : model);
          placed.add(row.model);
          group.add(item);
          placements.push({item, x, y: z, z: -y});
        }
        signal.throwIfAborted();
        scene.scene.add(group);
        staged = {group, placements, templates: [...templates.values()]};
        retained = files;
        report('');
      } catch (error) {
        dispose(templates.values());
        if (active === controller && (!signal.aborted || signal.reason?.name === 'TimeoutError')) report('Server scenery unavailable. ' + error.message);
      }
    }

    function start() {
      // The base map and placement traffic have priority during entry.
      if (!socket || !binding || !revision || !exterior || active) return;
      const controller = new AbortController();
      const timeout = setTimeout(() => controller.abort(new DOMException('Scenery download timed out', 'TimeoutError')), 120000);
      active = controller;
      prepare(binding, revision, controller).finally(() => clearTimeout(timeout));
    }

    return Object.freeze({
      register() { registered = true; },
      supported() { return registered; },
      connect(owner) {
        if (socket === owner) return;
        clear();
        socket = owner; revision = null; exterior = false;
        report('');
      },
      catalogue(owner, value) {
        if (socket !== owner) return;
        const next = format.identity(value) ? value : null;
        if (next === revision) return;
        clear();
        revision = next;
        start();
      },
      show(owner, visible) {
        if (socket !== owner) return;
        exterior = visible === true;
        if (!exterior && staged) staged.group.visible = false;
        if (exterior) start();
      },
      disconnect(owner) {
        if (socket !== owner) return;
        clear();
        socket = null; revision = null; exterior = false;
        report('');
      },
      attach(scene, makeGroup, decode) {
        if (binding?.scene === scene) return;
        clear();
        binding = {scene, makeGroup, decode};
        start();
      },
      detach(scene) {
        if (binding?.scene !== scene) return;
        clear();
        binding = null;
      },
      frame(scene, eye) {
        if (binding?.scene !== scene || !staged) return;
        staged.group.visible = exterior;
        if (!exterior) return;
        for (const {item, x, y, z} of staged.placements)
          item.visible = (x - eye.x) ** 2 + (y - eye.y) ** 2 + (z - eye.z) ** 2 <= drawDistanceSquared;
      }
    });
  }

  function install(root) {
    return create({fetch: root.fetch.bind(root), subtle: root.crypto?.subtle, report(text) {
      const doc = root.document;
      if (!doc) return;
      let status = doc.getElementById('zgta-browser-scenery');
      if (!status && text) {
        status = doc.createElement('div');
        status.id = 'zgta-browser-scenery';
        status.setAttribute('role', 'status');
        status.style.cssText = 'position:fixed;bottom:52px;right:12px;max-width:320px;z-index:2147483645;padding:8px;background:#16202e;color:white;font:14px system-ui;pointer-events:none';
        (doc.body || doc.documentElement).appendChild(status);
      }
      if (status) { status.textContent = text; status.hidden = !text; }
    }});
  }

  return {create, digest, install};
});
