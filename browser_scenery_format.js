// SPDX-License-Identifier: AGPL-3.0-only
// Static PC RenderWare subset admitted to the browser's scenery renderer.
(function(root, factory) {
  const format = factory();
  if (typeof module === 'object' && module.exports) module.exports = format;
  else root.ZGTASceneryFormat = format;
})(globalThis, function() {
  'use strict';
  const MiB = 1024 * 1024;
  const maxFile = 8 * MiB;
  const maxPack = 24 * MiB;
  const maxManifest = 64 * 1024;
  const identity = value => typeof value === 'string' && /^[a-f0-9]{64}$/.test(value);
  const modelID = value => typeof value === 'string' && /^[a-z][a-z0-9_-]{0,31}$/.test(value);
  const inRange = (value, limit) => Number.isFinite(value) && Math.abs(value) <= limit;
  function expect(condition, message) {
    if (!condition) throw Error(message);
  }

  function manifest(value) {
    expect(value?.schema === 1 && Array.isArray(value.models) && value.models.length >= 1 && value.models.length <= 16 &&
      Array.isArray(value.placements) && value.placements.length >= 1 && value.placements.length <= 128,
    'Invalid scenery catalogue');
    const files = new Map(), ids = new Set();
    function file(ref, kind) {
      expect(identity(ref?.sha256) && Number.isSafeInteger(ref.bytes) && ref.bytes > 0 && ref.bytes <= maxFile,
        'Invalid scenery file reference');
      const old = files.get(ref.sha256);
      expect(!old || (old.bytes === ref.bytes && old.kind === kind), 'Conflicting scenery file reference');
      if (old) return old;
      const item = {sha256: ref.sha256, bytes: ref.bytes, kind};
      files.set(item.sha256, item);
      return item;
    }
    const models = value.models.map(row => {
      expect(modelID(row?.id) && !ids.has(row.id), 'Invalid or duplicate scenery model');
      ids.add(row.id);
      return {id: row.id, dff: file(row.dff, 'dff'), txd: file(row.txd, 'txd')};
    });
    const placements = value.placements.map(row => {
      expect(ids.has(row?.model) && Array.isArray(row.position) && row.position.length === 3 &&
        row.position.every(n => inRange(n, 6000)) && inRange(row.heading, 360), 'Invalid scenery placement');
      return {model: row.model, position: row.position.slice(), heading: row.heading};
    });
    expect([...files.values()].reduce((total, item) => total + item.bytes, 0) <= maxPack, 'Scenery pack exceeds 24 MiB');
    return {models, placements, files};
  }

  class Reader {
    constructor(view, start, end) {
      this.view = view;
      this.at = start;
      this.end = end;
    }
    skip(length) {
      expect(length <= this.end - this.at, 'RenderWare field exceeds its chunk');
      const offset = this.at;
      this.at += length;
      return offset;
    }
    u8() { return this.view.getUint8(this.skip(1)); }
    u16() { return this.view.getUint16(this.skip(2), true); }
    u32() { return this.view.getUint32(this.skip(4), true); }
    i32() { return this.view.getInt32(this.skip(4), true); }
    floats(count, limit = 10000) {
      for (let i = 0; i < count; i++)
        expect(inRange(this.view.getFloat32(this.skip(4), true), limit), 'Invalid RenderWare numeric value');
    }
    name(length, empty = false) {
      const start = this.skip(length);
      let value = '';
      for (let i = start; i < start + length; i++) {
        const byte = this.view.getUint8(i);
        if (!byte) break;
        value += String.fromCharCode(byte);
      }
      value = value.toLowerCase();
      expect((empty && !value) || (/^[a-z0-9][a-z0-9_. -]{0,62}$/.test(value) &&
        !Object.getOwnPropertyNames(Object.prototype).some(name => name.toLowerCase() === value)),
      'Unsupported RenderWare name');
      return value;
    }
    finish() { expect(this.at === this.end, 'Unexpected RenderWare trailing bytes'); }
  }

  function stream(bytes, rootKind) {
    expect(bytes.byteLength <= maxFile, 'RenderWare file exceeds 8 MiB');
    const view = new DataView(bytes);
    let count = 0;
    function chunks(start, end) {
      const reader = new Reader(view, start, end), parts = [];
      while (reader.at < end) {
        expect(++count <= 2048, 'Too many RenderWare chunks');
        const kind = reader.u32(), size = reader.u32(), library = reader.u32();
        const version = library & 0xffff0000 ? (((library >>> 14) & 0x3ff00) + 0x30000) | ((library >>> 16) & 0x3f) : library << 8;
        expect(version >= 0x34000 && version < 0x40000, 'Unsupported RenderWare stream version');
        const start = reader.skip(size);
        parts.push({kind, start, end: start + size, size});
      }
      return parts;
    }
    const roots = chunks(0, view.byteLength);
    expect(roots.length === 1 && roots[0].kind === rootKind, 'Unexpected RenderWare file type');
    return {
      root: roots[0],
      parts: (part, ...kinds) => {
        const items = chunks(part.start, part.end);
        if (kinds.length) expect(items.every(item => kinds.includes(item.kind)), 'Unsupported RenderWare chunk');
        return items;
      },
      read: part => new Reader(view, part.start, part.end)
    };
  }
  function only(parts, kind, optional = false) {
    const matches = parts.filter(item => item.kind === kind);
    expect(matches.length === 1 || (optional && !matches.length), 'Missing or duplicate RenderWare chunk');
    return matches[0];
  }
  function plugins(file, chunk, read) {
    if (!chunk) return;
    const kinds = new Set();
    for (const part of file.parts(chunk)) {
      expect(!kinds.has(part.kind), 'Duplicate RenderWare extension');
      kinds.add(part.kind);
      const data = file.read(part);
      read(part, data);
      data.finish();
    }
  }
  const emptyPlugins = (file, chunk) => plugins(file, chunk, () => { throw Error('Unsupported static scenery extension'); });

  function validateDFF(bytes) {
    const file = stream(bytes, 16);
    const parts = file.parts(file.root, 1, 14, 26, 20, 3);
    const header = file.read(only(parts, 1));
    const atomicCount = header.u32();
    expect(atomicCount > 0 && atomicCount <= 64 && header.u32() === 0 && header.u32() === 0,
      'Unsupported scenery clump count or attachments');
    header.finish();
    emptyPlugins(file, only(parts, 3, true));

    const frames = file.parts(only(parts, 14), 1, 3);
    const frameData = file.read(only(frames, 1)), count = frameData.u32();
    expect(count > 0 && count <= 64 && frames.length === count + 1, 'Invalid scenery frame count');
    const parents = [];
    for (let frame = 0; frame < count; frame++) {
      frameData.floats(9, 8);
      frameData.floats(3);
      const parent = frameData.i32();
      expect(parent >= -1 && parent < count, 'Invalid scenery frame parent');
      parents.push(parent);
      frameData.skip(4);
    }
    frameData.finish();
    for (let at = 0; at < count; at++) {
      let depth = 0;
      for (let parent = parents[at]; parent !== -1; parent = parents[parent])
        expect(++depth <= 16, 'Scenery frame cycle or excessive depth');
    }
    for (const item of frames.filter(part => part.kind === 3)) {
      plugins(file, item, (part, data) => {
        expect(part.kind === 0x253f2fe && part.size > 0 && part.size <= 64, 'Unsupported scenery frame extension');
        data.name(part.size, true);
      });
    }

    const list = file.parts(only(parts, 26), 1, 15);
    const listData = file.read(only(list, 1));
    const geometryCount = listData.u32();
    listData.finish();
    expect(geometryCount > 0 && geometryCount <= 64 && list.length === geometryCount + 1, 'Invalid scenery geometry count');
    const textures = new Set();
    const geometries = list.filter(part => part.kind === 15).map(geometry => {
      const children = file.parts(geometry, 1, 8, 3);
      const data = file.read(only(children, 1));
      const flags = data.u16(), declaredUV = data.u8(), native = data.u8();
      const triangles = data.u32(), vertices = data.u32(), morphs = data.u32();
      const uv = declaredUV || (flags & 0x80 ? 2 : flags & 4 ? 1 : 0);
      expect(native === 0 && !(flags & ~0xff) && uv <= 2 && triangles > 0 && triangles <= 50000 &&
        vertices > 0 && vertices <= 30000 && morphs === 1, 'Unsupported static scenery geometry');
      if (flags & 8) data.skip(vertices * 4);
      data.floats(vertices * uv * 2);
      let largestMaterial = 0;
      for (let i = 0; i < triangles; i++) {
        const b = data.u16(), a = data.u16();
        largestMaterial = Math.max(largestMaterial, data.u16());
        const c = data.u16();
        expect(a < vertices && b < vertices && c < vertices, 'Invalid scenery vertex index');
      }
      data.floats(3);
      const radius = data.view.getFloat32(data.skip(4), true);
      expect(inRange(radius, 10000) && radius >= 0, 'Invalid scenery bounding sphere');
      const hasPositions = data.u32(), hasNormals = data.u32();
      expect(hasPositions === 1 && hasNormals <= 1, 'Invalid scenery vertex channels');
      data.floats(vertices * 3);
      if (hasNormals) data.floats(vertices * 3, 8);
      data.finish();

      const materials = file.parts(only(children, 8), 1, 7);
      const materialList = file.read(only(materials, 1));
      const materialCount = materialList.u32();
      expect(materialCount > largestMaterial && materialCount <= 64, 'Invalid scenery material count');
      let own = 0;
      for (let slot = 0; slot < materialCount; slot++) {
        const reference = materialList.i32();
        expect(reference >= -1 && reference < slot, 'Invalid scenery material reference');
        if (reference === -1) own++;
      }
      materialList.finish();
      expect(own === materials.length - 1, 'Scenery material count disagrees with its chunks');
      for (const material of materials.filter(part => part.kind === 7)) {
        const parts = file.parts(material, 1, 3, 6);
        const info = file.read(only(parts, 1));
        info.skip(12);
        const textured = info.u32();
        info.floats(3, 16);
        info.finish();
        const texture = only(parts, 6, true);
        expect(textured === Number(!!texture), 'Invalid scenery texture flag');
        emptyPlugins(file, only(parts, 3, true));
        if (texture) {
          expect(uv > 0, 'Textured scenery has no texture coordinates');
          const fields = file.parts(texture, 1, 2, 3), names = fields.filter(part => part.kind === 2);
          expect(only(fields, 1).size === 4 && names.length === 2 &&
            names.every(part => part.size > 0 && part.size <= 64), 'Invalid scenery texture names');
          textures.add(file.read(names[0]).name(names[0].size));
          file.read(names[1]).name(names[1].size, true);
          emptyPlugins(file, only(fields, 3, true));
        }
      }
      let draws = materialCount;
      plugins(file, only(children, 3, true), (part, extension) => {
        if (part.kind === 0x50e) {
          const mode = extension.u32(), count = extension.u32(), total = extension.u32();
          expect(mode <= 1 && count > 0 && count <= 64 && total <= triangles * 3, 'Invalid scenery mesh split counts');
          let indices = 0;
          for (let group = 0; group < count; group++) {
            const size = extension.u32(), material = extension.u32();
            indices += size;
            expect(indices <= total && size >= 3 && (mode === 1 || size % 3 === 0) && material < materialCount,
              'Invalid scenery mesh split');
            for (let vertex = 0; vertex < size; vertex++) expect(extension.u32() < vertices, 'Invalid scenery mesh split index');
          }
          expect(indices === total, 'Scenery mesh split indices disagree');
          draws = Math.max(draws, count);
        } else if (part.kind === 0x253f2f9) {
          if (extension.u32() !== 0) extension.skip(vertices * 4);
        } else {
          throw Error('Unsupported scenery geometry extension');
        }
      });
      return {triangles, vertices, draws};
    });
    expect(geometries.reduce((sum, mesh) => sum + mesh.vertices, 0) <= 150000 &&
      geometries.reduce((sum, mesh) => sum + mesh.triangles, 0) <= 200000, 'Scenery geometry list exceeds renderer limits');
    const atomics = parts.filter(part => part.kind === 20);
    expect(atomics.length === atomicCount, 'Scenery atomic count disagrees with its chunks');
    const limits = {vertices: 0, triangles: 0, draws: 0, textures};
    for (const atomic of atomics) {
      const fields = file.parts(atomic, 1, 3), data = file.read(only(fields, 1));
      const frame = data.u32(), geometry = data.u32(), flags = data.u32();
      data.skip(4);
      data.finish();
      expect(frame < count && geometry < geometryCount && !(flags & ~5), 'Invalid scenery atomic');
      emptyPlugins(file, only(fields, 3, true));
      for (const cost of ['vertices', 'triangles', 'draws']) limits[cost] += geometries[geometry][cost];
    }
    expect(limits.vertices <= 150000 && limits.triangles <= 200000 && limits.draws <= 64, 'Scenery model exceeds renderer limits');
    return limits;
  }

  function validateTXD(bytes) {
    const file = stream(bytes, 22);
    const parts = file.parts(file.root, 1, 21, 3), header = file.read(only(parts, 1));
    const count = header.u16(), device = header.u16();
    header.finish();
    const textures = parts.filter(part => part.kind === 21), names = new Set();
    expect((device === 0 || device === 2) && count === textures.length && count <= 64, 'Unsupported scenery texture dictionary');
    emptyPlugins(file, only(parts, 3, true));
    let decoded = 0;
    for (const item of textures) {
      const fields = file.parts(item, 1, 3), data = file.read(only(fields, 1));
      expect(data.u32() === 9, 'Unsupported scenery texture platform');
      data.skip(4);
      const name = data.name(32);
      data.name(32, true);
      expect(!names.has(name), 'Duplicate scenery texture name');
      names.add(name);
      const raster = data.u32(), fourCC = data.u32(), width = data.u16(), height = data.u16();
      const depth = data.u8(), mips = data.u8(), rasterType = data.u8(), flags = data.u8();
      const block = fourCC === 0x31545844 ? 8 : [0x33545844, 0x35545844].includes(fourCC) ? 16 : 0;
      expect(!(raster & 0x6000) && !(flags & 0xf2) && rasterType === 4 && width > 0 && height > 0 &&
        width <= 4096 && height <= 4096 && mips > 0 && mips <= 1 + Math.floor(Math.log2(Math.max(width, height))) &&
        (!!block === !!(flags & 8)) && (block ? [16, 32].includes(depth) : depth === 32 && [21, 22].includes(fourCC)),
      'Unsupported scenery raster format, dimensions or mip count');
      let emptyTail = false;
      for (let level = 0; level < mips; level++) {
        const w = Math.max(1, width >> level), h = Math.max(1, height >> level), size = data.u32();
        if (!size) {
          expect(level > 0 && block && (w < 4 || h < 4), 'Invalid empty scenery texture mip');
          emptyTail = true;
        } else {
          expect(!emptyTail && size === (block ? Math.ceil(w / 4) * Math.ceil(h / 4) * block : w * h * 4),
            'Invalid scenery texture mip size');
          data.skip(size);
        }
        // Account for the entire decoded chain including any synthesized tail.
        decoded += w * h * 4;
        expect(decoded <= 24 * MiB, 'Scenery texture dictionary exceeds decoded memory limit');
      }
      data.finish();
      emptyPlugins(file, only(fields, 3, true));
    }
    return {names, decoded};
  }

  function validateModels(catalogue, bytes) {
    let gpuBytes = 0, draws = 0;
    const dictionaries = new Map(), geometry = new Map(), modelDraws = new Map();
    for (const model of catalogue.models) {
      if (!dictionaries.has(model.txd.sha256)) dictionaries.set(model.txd.sha256, validateTXD(bytes.get(model.txd.sha256)));
      if (!geometry.has(model.dff.sha256)) geometry.set(model.dff.sha256, validateDFF(bytes.get(model.dff.sha256)));
      const texture = dictionaries.get(model.txd.sha256), mesh = geometry.get(model.dff.sha256);
      expect([...mesh.textures].every(name => texture.names.has(name)), 'Missing scenery material texture');
      // The archive uses per-model texture dictionaries and may split or expand indexed triangles.
      gpuBytes += texture.decoded + (mesh.vertices + mesh.triangles * 3) * 64;
      expect(gpuBytes <= 48 * MiB, 'Scenery pack exceeds the decoded memory limit');
      modelDraws.set(model.id, mesh.draws);
    }
    for (const placement of catalogue.placements) draws += modelDraws.get(placement.model);
    expect(draws <= 1024, 'Scenery pack exceeds the placement draw limit');
  }

  return Object.freeze({identity, manifest, validateModels, maxFile, maxManifest});
});
