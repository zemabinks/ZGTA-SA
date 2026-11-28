// SPDX-License-Identifier: AGPL-3.0-only
// Local PC water.dat reader for the independent server. Returns exterior polygons
// in the coordinate order used by the browser index and the native ISO installer.
'use strict';
const fs = require('node:fs');

function exteriorRows(bytes, {withFlags = false} = {}) {
  if (!Buffer.isBuffer(bytes) || bytes.length === 0 || bytes.length > 262144 ||
      bytes.some(value => value > 127)) throw Error('Expected a bounded ASCII water.dat');
  const rows = [];
  let count = 0, header = false;
  const numeric = /^[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?$/i;
  for (const [index,line] of bytes.toString('ascii').split(/\r\n?|\n/).entries()) {
    const source = line.split(/[#;]/,1)[0].trim();
    if (!source) continue;
    if (!count && !header && source === 'processed') { header = true; continue; }
    const fail = () => { throw Error('Invalid water.dat polygon on line ' + (index+1)); };
    const fields = source.split(/\s+/);
    const size = Math.floor(fields.length/7), hasMode = fields.length%7;
    if (++count>4096 || (size!==3 && size!==4) || hasMode>1) fail();
    const mode = hasMode ? fields.pop() : '0';
    if (!/^\+?0*[0-3]$/.test(mode) || !fields.every(value => numeric.test(value))) fail();
    const values = fields.map(value => Math.fround(Number(value)));
    if (!values.every(Number.isFinite)) fail();
    const points = [];
    for (let i=0; i<values.length; i+=7) {
      const x=Math.trunc(values[i]), y=Math.trunc(values[i+1]), z=values[i+2];
      if (Math.max(Math.abs(x),Math.abs(y),Math.abs(z))>32767 ||
          values[i+5]<0 || values[i+5]>8 || values[i+6]<0 || values[i+6]>8) fail();
      points.push([x,y,z]);
    }
    if (size===4) {
      points.sort((a,b) => a[1]-b[1] || a[0]-b[0]);
      const [a,b,c,d] = points;
      if (!(a[0]<b[0] && a[1]<c[1] && a[1]===b[1] && c[1]===d[1] &&
            a[0]===c[0] && b[0]===d[0])) fail();
    } else {
      const [a,b,c] = points;
      if ((b[0]-a[0])*(c[1]-a[1]) === (b[1]-a[1])*(c[0]-a[0])) fail();
    }
    if ((Number(mode)&1) && points[0][2]<=950) {
      const vertices = points.flat();
      rows.push(withFlags ? {vertices, shallow: (Number(mode)&2)!==0} : vertices);
    }
  }
  if (!count) throw Error('The water table contains no polygons');
  return rows;
}

// The native installer seals the JSON header independently of the potentially
// large geometry that follows. Only the header is needed for the water table.
function loadExteriorRows(file, options) {
  const fd = fs.openSync(file,'r');
  try {
    const stat=fs.fstatSync(fd);
    if (!stat.isFile() || stat.size<1) throw Error('Expected an original water.dat or installed world receipt');
    function readAt(offset,length) {
      const bytes=Buffer.alloc(length);
      let used=0;
      while(used<length) {
        const n=fs.readSync(fd,bytes,used,length-used,offset+used);
        if(!n)throw Error('Incomplete water source');
        used+=n;
      }
      return bytes;
    }
    const prefix=readAt(0,Math.min(44,stat.size));
    if(prefix.subarray(0,8).toString('latin1')==='ZGTA-LA4') {
      if(prefix.length!==44)throw Error('Truncated native world receipt header');
      const size=prefix.readUInt32LE(8);
      if(!size || size>4*1024*1024 || 44+size>stat.size)throw Error('Invalid native world receipt header size');
      const header=readAt(44,size);
      if(!require('node:crypto').createHash('sha256').update(header).digest().equals(prefix.subarray(12)))
        throw Error('Native world receipt header checksum mismatch');
      const encoded=JSON.parse(header.toString('utf8')).waterData;
      if(typeof encoded!=='string' || !encoded.length || encoded.length>4*Math.ceil(262144/3))
        throw Error('Native world receipt has no compatible water data');
      const raw=Buffer.from(encoded,'base64');
      if(raw.toString('base64')!==encoded)throw Error('Invalid original water encoding');
      return exteriorRows(raw, options);
    }
    if (stat.size>262144)throw Error('Expected a water.dat file of at most 256 KiB');
    return exteriorRows(readAt(0,stat.size), options);
  } finally { fs.closeSync(fd); }
}
module.exports = {exteriorRows,loadExteriorRows};
