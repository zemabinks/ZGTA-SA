// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

var checks = 0
func require(_ value: @autoclosure () -> Bool, _ why: String) {
    checks += 1; precondition(value(), why)
}
func info(_ mode: Int, _ value: Int) -> String { """
FX_INFO_EMSPEED_DATA:
TIMEMODEPRT: \(mode)
SPEED:
FX_INTERP_DATA:
LOOPED: 1
NUM_KEYS: 2
FX_KEYFLOAT_DATA:
TIME: 0.000
VAL: \(value)
FX_KEYFLOAT_DATA:
TIME: 1.000
VAL: \(value + 1)

""" }
// Independently authored tuning and names, with both same-labelled header
// roles and ordered repeated info blocks. No original resource is embedded.
let system = """
FX_SYSTEM_DATA:
109
FILENAME: /not-a-resource-to-open/example.fxs
NAME: authored_effect
LENGTH: 3.000
LOOPINTERVALMIN: 0.250
LENGTH: 0.750
PLAYMODE: 2
CULLDIST: 42.000
BOUNDINGSPHERE: 1 2 3 4
NUM_PRIMS: 1
FX_PRIM_EMITTER_DATA:
FX_PRIM_BASE_DATA:
NAME: authored_emitter
MATRIX: 1 0 0 0 1 0 0 0 1 7 8 9
TEXTURE: authored_sprite
TEXTURE2: NULL
TEXTURE3: NULL
TEXTURE4: NULL
ALPHAON: 1
SRCBLENDID: 4
DSTBLENDID: 5
NUM_INFOS: 2

""" + info(1, 7) + info(0, 11) + """
LODSTART: 10
LODEND: 20
OMITTEXTURES: 0
TXDNAME: authored_dictionary

"""
let text = "FX_PROJECT_DATA:\n" + system + "FX_PROJECT_DATA_END:\n"
let decoded = try NativeFXP.decode(Data(text.utf8))
let entry = decoded.systems["authored_effect"]!, emitter = entry.emitters[0]
require(entry.length == 3 && entry.loopMinimum == 0.25 && entry.loopMaximum == 0.75,
        "The duplicate LENGTH header cannot overwrite the system duration")
require(entry.playMode == 2 && entry.cullDistance == 42 && entry.boundingSphere == [1,2,3,4], "System metadata")
require(emitter.matrix.suffix(3) == [7,8,9] && emitter.blend == [4,5] && emitter.alpha, "Original-space emitter metadata")
require(emitter.textures == ["authored_sprite","null","null","null"], "All texture slots retained")
require(emitter.infos.count == 2 && emitter.infos.map(\.name) == ["emspeed","emspeed"], "Repeated blocks retain source order")
require(emitter.infos[0].value.timeMode == 1 && emitter.infos[1].value.timeMode == 0, "Per-block time modes retained")
require(emitter.infos[0].value.curves["speed"]!.keys == [[0,7],[1,8]], "Float curve keys retained")
require(emitter.infos[0].value.curves["speed"]!.looped, "Loop mode is not silently discarded")
let roundTrip = try JSONDecoder().decode(NativeFXP.Document.self, from: JSONEncoder().encode(decoded))
require(roundTrip.systems["authored_effect"]!.emitters[0].infos.count == 2, "Ordered data survives native resource serialization")

var malformed = [Data(), Data(repeating: 1, count: (4 << 20) + 1), Data((text + "unexpected").utf8)]
for (a,b) in [("\n109\n","\n110\n"),("NUM_PRIMS: 1","NUM_PRIMS: 129"),
              ("NUM_KEYS: 2","NUM_KEYS: 4097"),("NUM_KEYS: 2","NUM_KEYS: 0"),
              ("VAL: 7","VAL: nan"),("TIME: 1.000","TIME: -1"),
              ("LOOPED: 1","LOOPED: 2"),("TIMEMODEPRT: 1","TIMEMODEPRT: 2"),
              ("LODEND: 20","LODEND: 9"),("BOUNDINGSPHERE: 1 2 3 4","BOUNDINGSPHERE: 1 2 3 -4"),
              ("BOUNDINGSPHERE: 1 2 3 4","BOUNDINGSPHERE: 1 bad 2 3 4"),
              ("LENGTH: 0.750","LENGTH: 0.125"),("VAL: 7","VAL: 1e309")] {
    malformed.append(Data(text.replacingOccurrences(of:a,with:b).utf8))
}
malformed.append(Data(("FX_PROJECT_DATA:\n" + system + system + "FX_PROJECT_DATA_END:\n").utf8))
malformed.append(Data(text.replacingOccurrences(of:"authored_emitter",with:String(repeating:"a",count:4097)).utf8))
for data in malformed {
    do { _ = try NativeFXP.decode(data); preconditionFailure("Malformed original effects accepted") }
    catch is NativeFXP.Failure { checks += 1 }
}
let requiredEnd = text.range(of:"FX_PROJECT_DATA_END:")!.lowerBound
let bytes = Array(text[..<requiredEnd].utf8)
for count in stride(from:0,to:bytes.count,by:17) {
    do { _ = try NativeFXP.decode(Data(bytes.prefix(count))); preconditionFailure("Truncated original effects accepted") }
    catch is NativeFXP.Failure { checks += 1 }
}
if CommandLine.arguments.count > 1 {
    let owner = try NativeFXP.decode(Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))
    for name in ["flamethrower","spraycan","extinguisher"] {
        require(owner.systems[name]?.emitters.isEmpty == false,"Actual owner stream effect parsed")
    }
    print("PASS actual original FXP",owner.systems.count,"systems",owner.systems.values.reduce(0,{$0+$1.emitters.count}),"ordered emitters")
}
print("PASS native FXP metadata/bounds",checks,"checks; resource installation and rendering are separate gates")
