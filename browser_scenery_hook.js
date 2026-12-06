// SPDX-License-Identifier: AGPL-3.0-only
'use strict';
const {createHash} = require('node:crypto');

// The owner-local browser bundle supplies its own scene and rendering classes.
// The binding is optional and only applies to the validated source identity.
const archiveSHA256 = '65ced5ef7706b4d682e7bbb6ae197eeecf6a38137a30f275189e471693ca0d2d';
const attachment = 'let eV=new d.Z58,e$=(0,fy.Iz)();eV.add(e$);';
const frame = 'eh.draw&&B.render(eV,tN)';
const teardown = 'B.setAnimationLoop(null)';

function instrument(source) {
  if (createHash('sha256').update(source).digest('hex') !== archiveSHA256 ||
      [attachment, frame, teardown].some(site => source.split(site).length !== 2)) return source;
  return 'globalThis.ZGTABrowserScenery?.register();\n' + source
    .replace(attachment, () => attachment +
      'globalThis.ZGTABrowserScenery?.attach(eV,()=>new d.YJl,async(dff,txd)=>(0,uK.yK)(await (0,I.A)(dff),(0,uK.XC)([await (0,O.nk)(txd)]),{kind:"object"}).userData.model);')
    .replace(frame, () => 'eh.draw&&(globalThis.ZGTABrowserScenery?.frame(eV,tN.position),B.render(eV,tN))')
    .replace(teardown, () => teardown + ',globalThis.ZGTABrowserScenery?.detach(eV)');
}

module.exports = {instrument};
