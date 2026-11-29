// SPDX-License-Identifier: AGPL-3.0-only
// Authored routing/density fixtures; no original resource bytes.
import Foundation
import simd

@main enum IndoorPopulationRegression {
    static func put16(_ data: inout Data, _ at: Int, _ value: UInt16) {
        data[at] = UInt8(truncatingIfNeeded:value); data[at+1] = UInt8(truncatingIfNeeded:value >> 8)
    }
    static func put32(_ data: inout Data, _ at: Int, _ value: UInt32) {
        for i in 0..<4 { data[at+i] = UInt8(truncatingIfNeeded:value >> (i*8)) }
    }
    static func graph() throws -> NativeOriginalPathGraph {
        var data = Data(count:1244)
        for (i,value) in [UInt32(2),0,2,0,2].enumerated() { put32(&data,i*4,value) }
        for i in 0..<2 {
            let at=20+i*28
            put16(&data,at+8,UInt16((30+i*10)*8)); put16(&data,at+12,8000)
            put16(&data,at+16,UInt16(i));put16(&data,at+18,36);put16(&data,at+20,UInt16(i))
            data[at+22]=8;put32(&data,at+24,1)
            put16(&data,76+i*4,36);put16(&data,78+i*4,UInt16(1-i))
            put16(&data,852+i*2,36 << 10);data[856+i]=10
        }
        return try NativeOriginalPathGraph(areas:[.init(data:data,expectedArea:36)])
    }
    static func tables(model: String) throws -> NativeOriginalPopulationTables {
        let world: [String:Any] = ["key":"SAN_AND","minimum":[-3000,-3000,-2000],"maximum":[3000,3000,2000],"populationType":0,"level":0]
        let room: [String:Any] = ["key":"ROOM","minimum":[-100,-100,900],"maximum":[100,100,1100],"populationType":0,"level":0]
        let city: [String:Any] = ["key":"LA","minimum":[-3000,-3000,-2000],"maximum":[3000,3000,2000],"populationType":0,"level":1]
        var row=[Int](repeating:0,count:24);row[0]=5;row[5]=100;row[6]=100
        let value:[String:Any] = ["pedestrianGroups":Array(repeating:[model],count:57),
            "vehicleGroups":Array(repeating:["fixture"],count:34),"cycleRows":Array(repeating:row,count:480),
            "zones":[world,room],"mapZones":[city]]
        let result=try JSONDecoder().decode(NativeOriginalPopulationTables.self,from:JSONSerialization.data(withJSONObject:value))
        try result.validate();return result
    }
    static func main() throws {
        // Population.cpp at community reference353a8eee: interior eligibility,
        // not retail execution, shop staffing or the complete population AI.
        let denied=["cop","gang1","gang2","gang3","gang4","gang5","gang6","gang7","gang8","gang9","gang10","dealer","medic","fireman","criminal","bum","prostitute"]
        func population(_ type:String?) throws -> NativeInstalledCivilianPopulation {
            try .init(graph:graph(),tables:tables(model:"fixture"),models:["fixture":7],pedestrianTypes:type.map{[7:$0]} ?? [:])
        }
        func step(_ pop:NativeInstalledCivilianPopulation,time:Double=0,area:Int,active:Bool=true) {
            pop.step(time:time,focus:SIMD3(0,0,1000),hour:23,weekend:false,area:area,active:active,
                     ground:{$0},walkSpeed:{_ in 1},lookDuration:{_ in 0})
        }
        for type in denied {
            let inside=try population(type);step(inside,area:18)
            precondition(inside.walkers.isEmpty,"Denied type admitted indoors: \(type)")
            let outside=try population(type);step(outside,area:0)
            precondition(outside.walkers.count==1,"Indoor policy incorrectly changed outdoor admission: \(type)")
        }
        let unknown=try population(nil);step(unknown,area:18);precondition(unknown.walkers.isEmpty)
        step(unknown,time:1,area:0);precondition(unknown.walkers.count==1)
        for hz in [15,30,60,120] {
            let pop=try population("civmale");step(pop,area:18)
            precondition(pop.walkers.count==1);let first=pop.walkers[0].id
            // No simulation step: this is the renderer's area-change notification.
            pop.enterArea(15,at:1/Double(hz));precondition(pop.walkers.isEmpty)
            step(pop,time:2/Double(hz),area:15);precondition(pop.walkers.count==1 && pop.walkers[0].id>first)
            let second=pop.walkers[0].id
            step(pop,time:3/Double(hz),area:15,active:false);precondition(pop.walkers.count==1)
            pop.enterArea(15,at:4/Double(hz));precondition(pop.walkers[0].id==second)
            step(pop,time:5/Double(hz),area:18,active:false);precondition(pop.walkers.isEmpty)
            step(pop,time:6/Double(hz),area:18);precondition(pop.walkers.count==1 && pop.walkers[0].id>second)
        }
        let invalid=try population("civmale");step(invalid,time:.nan,area:18);step(invalid,area:18)
        precondition(invalid.walkers.count==1)
        print("PASS17 indoor exclusions with unchanged outdoor controls, unknown metadata, immediate/paused area changes15/30/60/120Hz, same-area retention, unique actor IDs and invalid-clock recovery")
    }
}
