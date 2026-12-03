// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main enum OriginalFootSoundCheck {
    struct Failure:Error {let detail:String;init(_ note:String){detail=note}}
    static func main() throws {
        let args=CommandLine.arguments
        guard args.count==5 else {throw Failure("vehicle audio folder, foot source root, comparison manifest and wave folder required")}
        let a=URL(fileURLWithPath:args[1]),b=URL(fileURLWithPath:args[2]),wav=URL(fileURLWithPath:args[4])
        let original=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:args[3]))) as! [String:Any]
        let document=original["footsteps"] as! [String:Any]
        let metadata=original["samples"] as! [String:[String:Any]]
        let data=try NativeOriginalFootSFX.prepare(packNames:Data(contentsOf:a.appendingPathComponent("CONFIG/PakFiles.dat")),bankLookup:Data(contentsOf:a.appendingPathComponent("CONFIG/BankLkup.dat")),feet:b.appendingPathComponent("audio/SFX/FEET"),general:a.appendingPathComponent("SFX/GENRL"),surfaceAudio:Data(contentsOf:b.appendingPathComponent("data/surfaud.dat")),surfaceInfo:Data(contentsOf:b.appendingPathComponent("data/surfinfo.dat")))
        let restored=try NativeOriginalFootSFX.decode(data)
        guard let materials=document["materials"] as? [Int],restored.materials==materials,materials.count==179,restored.samples.count==43 else {throw Failure("surface routing")}
        var frames=0
        for (name,sample) in restored.samples {
            let compared=try Data(contentsOf:wav.appendingPathComponent("b"+name+".wav"))
            guard compared==sample.wav,let fields=metadata[name],fields["rate"] as? Int==sample.rate,
                  fields["loop"] as? Int==sample.loop,fields["frames"] as? Int==sample.frames else {throw Failure("wave or loop "+name)}
            frames+=sample.frames
        }
        let config=try JSONDecoder().decode(NativeFootstepAudio.Configuration.self,from:JSONSerialization.data(withJSONObject:document))
        let planner=NativeFootstepAudio(configuration:config)
        var plans=0
        for material in materials.indices {
            for kind in ["walk","run","sprint","crouch","sneak"] {
                guard let event=planner.step(kind,material:material,random:{0.42}),restored.samples[event.sample] != nil else {throw Failure("walk sound")}
                plans+=1
            }
        }
        for kind in ["land","collapse"] {
            for wet in [false,true] {
                let event=planner.land(kind,water:wet,random:{0.74})
                guard restored.samples[event.sample] != nil else {throw Failure("landing sound")}
                plans+=1
            }
        }
        print("PASS Original ISO footsteps: \(materials.count) exact surface classes, \(restored.samples.count) byte-identical WAVs (\(frames) PCM frames), \(plans) resolved live controller/landing sound plans, \(data.count) retained bytes.")
    }
}
