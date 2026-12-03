// SPDX-License-Identifier: AGPL-3.0-only
// Supply the path to an owner-generated vehicles.physics.json.
import Foundation
import simd
@main enum TestPilotTransfer {
    static func main() throws {
        let args = CommandLine.arguments
        let metadata = try Data(contentsOf: URL(fileURLWithPath: args[1]))
        guard let manager = NativeGroundVehicle() else { fatalError("Rapier") }
        precondition(manager.loadDefinitions(metadata)>0)
        var floor=Data()
        func word(_ value:UInt32){var le=value.littleEndian;withUnsafeBytes(of:&le){floor.append(contentsOf:$0)}}
        [UInt32(0x324c4353),4,2,1].forEach(word)
        for x:Float in [-1000,-1000,0,1000,-1000,0,1000,1000,0,-1000,1000,0]{word(x.bitPattern)}
        [UInt32(0),1,2,0,2,3].forEach(word);floor.append(contentsOf:[2,2,0,0,1,1,0,0])
        manager.installCell("floor",data:floor)
        for (model,jets,retractable) in [("520",true,true),("519",false,true),("460",false,false),("400",false,false)] {
            precondition(manager.enter(model:model,modelPosition:SIMD3(0,0,6),heading:0))
            precondition(!manager.landingGearUp && manager.aircraftNozzle == (jets ? 5000:nil))
            manager.restoreStreamedFlightKit([0,0,0,0,0,0.25,1])
            precondition(manager.landingGearUp==retractable && manager.aircraftNozzle == (jets ? 1250:nil))
            if jets {
                precondition(manager.wireKit(tuck:0)?[5] == 0.25)
                manager.restoreStreamedFlightKit([0,0,0,0,0,Float(1234)/5000,1])
                let precise = manager.wireKit(tuck:0, preciseAircraftNozzle:true)![5]
                precondition(Int((precise*5000).rounded())==1234 && manager.wireKit(tuck:0)?[5]==0.25)
                manager.restoreStreamedFlightKit([0,0,0,0,0,.nan,4])
                precondition(manager.landingGearUp && manager.aircraftNozzle==1234)
            }
            manager.restoreStreamedFlightKit([0,0,0,0,0,0,0])
            precondition(!manager.landingGearUp && manager.aircraftNozzle == (jets ? 0:nil))
            manager.exit()
            precondition(manager.enter(model:model,modelPosition:SIMD3(0,0,6),heading:0))
            manager.restoreStreamedFlightKit(nil)
            precondition(!manager.landingGearUp && manager.aircraftNozzle == (jets ? 5000:nil))
            manager.exit()
            print("PASS original model",model,"received equipment, fresh-entry default and emitted pilot state")
        }
    }
}
