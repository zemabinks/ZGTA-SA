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
        func step(_ pop:NativeInstalledCivilianPopulation,time:Double=0,area:Int,active:Bool=true,
                  running:Bool=true, floor: (SIMD3<Double>) -> SIMD3<Double>? = { $0 }) {
            pop.step(time:time,focus:SIMD3(0,0,1000),hour:23,weekend:false,area:area,active:active,
                     ground:floor,walkSpeed:{_ in 1},runSpeed:{_ in running ? 3 : nil},lookDuration:{_ in 0})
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
        for hz in [15,30,60,120] {
            let rate=Double(hz), pop=try population("civmale")
            step(pop,area:0)
            let before=pop.walkers[0]
            pop.hearGunfire(from:before.feet+SIMD3(36,0,0),at:0)
            pop.hearGunfire(from:before.feet+SIMD3(0,0,9),at:0)
            pop.hearGunfire(from:SIMD3(.infinity,0,1000),at:0)
            precondition(pop.walkers[0].threat==nil,"Distant, different-floor or invalid shot alerted the actor")
            let shot=before.feet+SIMD3(8,0,0)
            pop.hearGunfire(from:shot,at:0)
            step(pop,time:1/rate,area:0)
            let turning=pop.walkers[0]
            precondition(turning.link.to==before.link.from && turning.feet==before.feet,
                         "The actor must turn without teleporting when a shot comes from ahead")
            precondition(abs(turning.heading-before.heading)<=4/rate+1e-8,"The heading changed instantaneously")
            for frame in 2...(hz*2) { step(pop,time:Double(frame)/rate,area:0) }
            let running=pop.walkers[0]
            precondition(running.feet.x<before.feet.x-3 && running.runBlend>0.9,
                         "A nearby shot must cause a sustained run away along the loaded path")
            let beforeBlocked=running.feet
            step(pop,time:2+1/rate,area:0,floor:{_ in nil})
            precondition(pop.walkers[0].feet==beforeBlocked,"Fleeing crossed an unavailable floor")
            pop.hearGunfire(from:shot,at:2.1)
            step(pop,time:5.2,area:0)
            precondition(pop.walkers[0].threat != nil,"A later accepted shot did not refresh the reaction")
            step(pop,time:7.2,area:0)
            precondition(pop.walkers[0].threat==nil,"The civilian did not return to ordinary routing")
            precondition(pop.receiveDamage(id:before.id,from:shot,damage:30,at:7.2,duration:{_ in nil}),
                         "An unavailable clip suppressed a confirmed civilian hit")
            precondition(pop.walkers[0].health==70 && pop.walkers[0].threat != nil)
            precondition(pop.receiveDamage(id:before.id,from:shot,damage:70,at:7.3,duration:{_ in nil}))
            precondition(pop.walkers[0].health==0 && pop.walkers[0].threat==nil)
            let corpse=pop.walkers[0].feet
            step(pop,time:8,area:0)
            precondition(pop.walkers.first { $0.id==before.id }?.feet==corpse,"A civilian without a death clip kept walking")
            step(pop,time:20,area:0)
            precondition(!pop.walkers.contains { $0.id==before.id },"An unavailable clip prevented timely body retirement")
        }
        let fallback=try population("civmale");step(fallback,area:0)
        let seed=fallback.walkers[0].feet
        fallback.hearGunfire(from:seed+SIMD3(8,0,0),at:0)
        for frame in 1...120 {
            step(fallback,time:Double(frame)/60,area:0,running:false)
        }
        precondition(fallback.walkers[0].feet.x<seed.x-1 && fallback.walkers[0].runBlend==0,
                     "A missing run clip should preserve safe movement with the actor's walking gait")
        print("PASS indoor admission, area lifetime, and civilian gunfire reactions at 15/30/60/120 Hz")
    }
}
