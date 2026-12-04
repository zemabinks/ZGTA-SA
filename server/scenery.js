// SPDX-License-Identifier: AGPL-3.0-only
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const {createHash} = require('node:crypto');

const route = '/api/local/scenery';
const identity = /^[a-f0-9]{64}$/;
const modelID = /^[a-z][a-z0-9_-]{0,31}$/;
const digest = data => createHash('sha256').update(data).digest('hex');
const maxMember = 8 * 1024 * 1024;
const maxPack = 24 * 1024 * 1024;
const maxConfig = 64 * 1024;

function readMember(directory, name, maximum) {
  const filename = path.join(directory, name);
  const fd = fs.openSync(filename, fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | fs.constants.O_NONBLOCK);
  try {
    const before = fs.fstatSync(fd, {bigint: true});
    if (!before.isFile() || before.size <= 0 || before.size > BigInt(maximum)) throw Error('Scenery file size');
    const bytes = Buffer.alloc(Number(before.size));
    for (let offset = 0; offset < bytes.length;) {
      const read = fs.readSync(fd, bytes, offset, bytes.length - offset, offset);
      if (read === 0) throw Error('Scenery file changed');
      offset += read;
    }
    const after = fs.fstatSync(fd, {bigint: true});
    if (after.size !== before.size || after.mtimeNs !== before.mtimeNs || after.ctimeNs !== before.ctimeNs)
      throw Error('Scenery file changed');
    return bytes;
  } finally { fs.closeSync(fd); }
}

function load(localOnly) {
  const directory = path.join(fs.realpathSync(localOnly), 'server-scenery');
  if (fs.realpathSync(directory) !== directory) throw Error('Scenery directory must be local and may not be a symlink');
  const config = JSON.parse(readMember(directory, 'manifest.json', maxConfig));
  if (config?.schema !== 1 || !Array.isArray(config.models) || config.models.length < 1 || config.models.length > 16 ||
      !Array.isArray(config.placements) || config.placements.length < 1 || config.placements.length > 128)
    throw Error('Invalid scenery catalogue');
  const blobs = new Map(), references = new Map(), ids = new Set();
  let bytesUsed = 0;
  const member = (name, extension, kind) => {
    if (typeof name !== 'string' || !/^[a-zA-Z0-9_-]{1,60}\.(dff|txd)$/.test(name) || !name.endsWith(extension))
      throw Error('Scenery file names must be simple DFF/TXD names');
    if (references.has(name)) return references.get(name);
    const data = readMember(directory, name, maxMember);
    if (data.length < 12 || data.readUInt32LE(0) !== kind || data.readUInt32LE(4) !== data.length - 12)
      throw Error('Expected a complete RenderWare model or texture dictionary');
    const sha256 = digest(data);
    if (!blobs.has(sha256)) {
      bytesUsed += data.length;
      if (bytesUsed > maxPack) throw Error('Scenery catalogue exceeds 24 MiB');
      blobs.set(sha256, data);
    }
    const reference = {sha256, bytes: data.length};
    references.set(name, reference);
    return reference;
  };
  const models = config.models.map(row => {
    if (!row || typeof row.id !== 'string' || !modelID.test(row.id) || ids.has(row.id)) throw Error('Invalid scenery model ID');
    ids.add(row.id);
    return {id: row.id, dff: member(row.dff, '.dff', 16), txd: member(row.txd, '.txd', 22)};
  });
  const placements = config.placements.map(row => {
    if (!row || !ids.has(row.model) || !Array.isArray(row.position) || row.position.length !== 3 ||
        !row.position.every(n => Number.isFinite(n) && Math.abs(n) <= 6000) ||
        !Number.isFinite(row.heading) || Math.abs(row.heading) > 360) throw Error('Invalid scenery placement');
    return {model: row.model, position: row.position, heading: row.heading};
  });
  const manifest = Buffer.from(JSON.stringify({schema: 1, models, placements}));
  return {id: digest(manifest), manifest, blobs};
}

function create({localOnly, enabled}) {
  const pack = enabled ? load(localOnly) : null;
  return {
    id: pack?.id ?? null,
    matches(pathname) { return pathname === route || pathname.startsWith(route + '/'); },
    handle(req, res, pathname) {
      if (!['GET', 'HEAD'].includes(req.method)) { res.writeHead(405, {Allow: 'GET, HEAD'}); return res.end(); }
      const current = pack && route + '/' + pack.id;
      let data, json = false;
      if (pack && (pathname === route || pathname === current)) { data = pack.manifest; json = true; }
      else if (current && pathname.startsWith(current + '/')) {
        const key = pathname.slice(current.length + 1);
        if (identity.test(key)) data = pack.blobs.get(key);
      }
      if (!data) { res.writeHead(404); return res.end(); }
      res.writeHead(200, {
        'Content-Type': json ? 'application/json' : 'application/octet-stream',
        'Content-Length': data.length, 'Cache-Control': 'private, no-store', 'X-Content-Type-Options': 'nosniff'
      });
      return res.end(req.method === 'HEAD' ? undefined : data);
    }
  };
}
module.exports = {create};
