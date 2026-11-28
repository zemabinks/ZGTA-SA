// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

@main enum OriginalTrafficEjectionRegression {
    struct Source: Decodable { let duration: Double, root: [Double] }
    struct Failure: Error { let reason: String; init(_ reason: String) { self.reason = reason } }

    static func main() throws {
        let inputs = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
        guard inputs.count == 2 else { throw Failure("Expected prepared rider definitions and original clip measurements") }
        let definitions = try JSONDecoder().decode(NativeRiderDefinitions.self, from: Data(contentsOf: inputs[0]))
        let source = try JSONDecoder().decode([String:Source].self, from: Data(contentsOf: inputs[1]))
        func duration(_ name: String) -> Double? { source[name]?.duration }
        func root(_ name: String, _ time: Double) -> SIMD3<Double> {
            let p=source[name]!.root; return SIMD3(p[0],p[1],p[2])
        }
        for (model, expected) in [("420","ped/car_jackedlhs"),("411","ped/car_ljackedlhs")] {
            guard let car=definitions.models[model], let at=car.seats.first?.position,
                  let clip=source[expected], let door=source["ped/car_open_lhs"] else { throw Failure(model) }
            for opened in [false,true] {
                guard let plan=NativeRiderDefinitions.DriverEjection(definition:car,side:1,doorOpen:opened,
                    duration:duration,root:root), plan.clip==expected, plan.length==clip.duration,
                    plan.opening==(opened ? 0:door.duration), plan.sample(at:plan.opening-0.001)==nil,
                    let first=plan.sample(at:plan.opening),
                    simd_distance(SIMD3<Double>(first.anchor)+root(expected,0),SIMD3<Double>(at))<0.000001
                else { throw Failure("Driver door, opening delay or first root alignment: "+model) }
                for hz in [30,60,120] {
                    var previous=0.0
                    for tick in 0...Int(ceil((plan.opening+plan.length)*Double(hz))) {
                        let elapsed=Double(tick)/Double(hz)
                        guard let sample=plan.sample(at:elapsed) else {
                            guard elapsed<plan.opening else { throw Failure("Dropped clip") }
                            continue
                        }
                        guard previous<=sample.time, sample.time<=plan.length, (0...1).contains(sample.blend)
                        else { throw Failure("Discontinuous animation at "+String(hz)+" Hz") }
                        previous=sample.time
                    }
                    guard abs(previous-clip.duration)<0.000001,
                          let last=plan.sample(at:plan.opening+plan.length+1),
                          abs(Double(last.anchor.z)-(1-car.origin))<0.000001
                    else { throw Failure("Last source frame or floor anchoring") }
                }
            }
            guard NativeRiderDefinitions.DriverEjection(definition:car,side:-1,doorOpen:false,
                duration:{ $0.contains("jacked") ? nil:duration($0) },root:root)==nil
            else { throw Failure("Missing victim clips admitted") }
            print("PASS",car.model,expected,"source duration",clip.duration,"seconds; original opening",door.duration,"seconds; 30/60/120 Hz")
        }
    }
}
