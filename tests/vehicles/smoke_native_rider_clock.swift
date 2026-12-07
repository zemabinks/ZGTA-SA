// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
import Darwin

/// Authored clock/door/capture fixtures on the actual native planner/playback
/// and CLP1 reader. All generated tracks/geometry are invented. An optional
/// generic duration fixture tests externally supplied metadata, not its poses.
@main enum RiderClockSmoke {
    struct Failure:Error {let message:String}
    static var checks=0
    static func check(_ value:Bool,_ message:String)throws {
        checks+=1;if !value{throw Failure(message:message)}
    }
    static func near(_ a:Double,_ b:Double,_ message:String,_ tolerance:Double=1e-9)throws {
        try check(a.isFinite && b.isFinite && abs(a-b)<=tolerance,message)
    }
    static func word(_ value:UInt32,_ data:inout Data) {
        var v=value.littleEndian;withUnsafeBytes(of:&v){data.append(contentsOf:$0)}
    }
    static func number(_ value:Float,_ data:inout Data){word(value.bitPattern,&data)}
    static func string(_ value:String,_ data:inout Data) {
        let bytes=Array(value.utf8);var count=UInt16(bytes.count).littleEndian
        withUnsafeBytes(of:&count){data.append(contentsOf:$0)};data.append(contentsOf:bytes)
    }
    static let authored:[String:Double] = ["open":0.713,"getIn":0.947,"closeIn":0.283,
        "getOut":0.617,"closeOut":0.389,"pullOut":0.137,"shuffle":0.193]
    static func fixture(_ roles:[String:Double], crawl: Bool = false)throws->(NativeRiderDefinitions.Definition,NativeSkeletalAnimationLibrary,[String:Double]) {
        var clips=roles.map{("invented/"+$0.key.lowercased(),Float($0.value))}
        clips += [("ped/idle_stance",Float(1)),("invented/sit",Float(1))]
        if crawl { clips.append(("ped/car_crawloutrhs", 2)) }
        clips.sort{$0.0<$1.0}
        var data=Data();[UInt32(0x31504c43),UInt32(clips.count),0,1].forEach{word($0,&data)}
        for (name,length) in clips {
            try check(length.isFinite && length>=0 && length<3600,"duration fixture bound")
            string(name,&data);number(length,&data);word(1,&data)
            word(0,&data);word(2,&data);word(1,&data)
            let first: Float = name == "ped/car_crawloutrhs" ? -1 : 0
            for (time,offset) in [(Float(0),first),(length,Float(0.1))] {
                number(time,&data);[Float(0),0,0,1,offset,0,0].forEach{number($0,&data)}
            }
        }
        guard let library=NativeSkeletalAnimationLibrary(data:data)else{throw Failure(message:"actual CLP1 decoder rejected authored fixture")}
        func pair(_ role:String)->[String]{["invented:"+role.lowercased(),"invented:"+role.lowercased()]}
        let group=NativeRiderDefinitions.Group(open:pair("open"),openRear:pair("open"),
            getIn:pair("getIn"),getInRear:pair("getIn"),pullOut:pair("pullOut"),
            closeIn:pair("closeIn"),closeInRear:pair("closeIn"),getOut:pair("getOut"),getOutRear:pair("getOut"),
            closeOut:pair("closeOut"),closeOutRear:pair("closeOut"),getInTime:0.2,getOutTime:0.2,
            doorOpenOut:[0.1,0.3],doorCloseIn:[0.1,0.2],doorOpenIn:[0.05,0.2],doorCloseOut:[0.1,0.2],
            special:0,shuffle:"invented:shuffle")
        let seats=[NativeRiderDefinitions.Seat(at:[-0.4,0,0],side:-1,rear:false,opens:true,door:2,via:nil,shift:nil,turn:0),
                   NativeRiderDefinitions.Seat(at:[0.4,0,0],side:1,rear:false,opens:true,door:3,via:nil,shift:nil,turn:0)]
        let definition=NativeRiderDefinitions.Definition(model:"invented",astride:false,clips:["sit":"invented/sit","passenger":"invented/sit"],
            seats:seats,origin:0.8,bike:nil,afloat:false,group:group)
        return (definition,library,roles.mapValues{Double(Float($0))})
    }
    static func playback(_ fixture:(NativeRiderDefinitions.Definition,NativeSkeletalAnimationLibrary,[String:Double]))throws->NativeRiderPlayback {
        guard let value=NativeRiderPlayback(definition:fixture.0,library:fixture.1)else{throw Failure(message:"actual playback configuration")}
        return value
    }
    static let schedules:[[Double]] = [[1.0/15],[1.0/30],[1.0/60],[1.0/120],
                                       [1.0/120,1.0/20,1.0/75,1.0/30,1.0/144]]
    static func advance(_ value:NativeRiderPlayback,to total:Double,schedule:[Double])throws->NativeRiderPlayback.Frame {
        var wall=0.0,index=0,last=value.update(delta:0,input:.init())!
        while wall<total-1e-12 {
            let step=min(schedule[index%schedule.count],total-wall)
            guard step>0,index<100000 else{throw Failure(message:"authored schedule bound")}
            last=value.update(delta:step,input:.init())!;wall+=step;index+=1
        }
        return last
    }
    static func compare(_ a:NativeRiderPlayback.Frame,_ b:NativeRiderPlayback.Frame)throws {
        try check(a.state==b.state,"phase clock schedule dependence")
        try check(a.sample.pose.base==b.sample.pose.base,"phase sample schedule dependence")
        try near(a.sample.pose.time,b.sample.pose.time,"phase sample elapsed lost")
        try check(simd_distance(a.sample.anchor,b.sample.anchor)<1e-9,"phase anchor schedule dependence")
        try check(a.captureSerial==b.captureSerial,"phase serial schedule dependence")
        try check(a.doorPart==b.doorPart,"door owner schedule dependence")
        try near(a.doorOpen,b.doorOpen,"door elapsed schedule dependence")
        try near(a.transition,b.transition,"transition elapsed schedule dependence")
    }
    static func scheduleChecks(_ f:(NativeRiderDefinitions.Definition,NativeSkeletalAnimationLibrary,[String:Double]))throws {
        let roles=f.2
        let enter=(roles["open"] ?? 0)+(roles["getIn"] ?? 0)+(roles["closeIn"] ?? 0)
        let leave=(roles["getOut"] ?? 0)+(roles["closeOut"] ?? 0)
        for jack in [false,true] {
            let total=enter+(jack ? roles["pullOut"] ?? 0:0)
            let times=[0.031,total*0.2,total*0.7,total-1e-8,total+1e-8,total+0.07]
            for time in times where time>=0 {
                var baseline:NativeRiderPlayback.Frame?
                for schedule in schedules {
                    let value=try playback(f);value.enter(side:-1,jack:jack)
                    let frame=try advance(value,to:time,schedule:schedule)
                    if let baseline{try compare(baseline,frame)}else{baseline=frame}
                    if time>=total+1e-8{try check(frame.state == .inside,"entry not completed at actual clip sum")}
                    if time<total-1e-9{try check(frame.state == .entering,"entry completed before actual clip sum")}
                }
            }
        }
        for time in [0.031,leave*0.3,leave-1e-8,leave+1e-8,leave+0.07] where time>=0 {
            var baseline:NativeRiderPlayback.Frame?
            for schedule in schedules {
                let value=try playback(f);value.sit();value.leave(side:-1)
                let frame=try advance(value,to:time,schedule:schedule)
                if let baseline{try compare(baseline,frame)}else{baseline=frame}
                try check(frame.state == (time>=leave ? .stood:.leaving),"exit clip-sum boundary")
            }
        }
    }
    /// Initial opening state and the decision to close afterward are separate.
    /// A fully open physical/server door must never snap closed on exit start.
    static func openDoorExitChecks()throws {
        let f=try fixture(authored)
        for seat in [0,1] { for alreadyOpen in [false,true] { for leaveOpen in [false,true] {
            for rate in [15.0,30,60,120,144] {
                guard let value=NativeRiderPlayback(definition:f.0,seat:seat,library:f.1) else {
                    throw Failure(message:"open-door seat configuration")
                }
                value.sit(at:0)
                value.leave(at:0,side:seat==0 ? -1:1,leaveOpen:leaveOpen,doorOpen:alreadyOpen ? 1:0)
                let initial=value.update(interval:.init(start:0,end:0,rejection:nil),input:.init())!
                try check(initial.state == .leaving,"open door skipped player exit")
                try check(initial.doorPart == seat+2,"open exit changed occupied door")
                try near(initial.doorOpen,alreadyOpen ? 1:0,"already-open exit snapped door closed")
                var age=0.0,last=initial
                let getOut=f.2["getOut"]!
                while age<getOut-1e-10 {
                    let next=min(getOut-1e-10,age+1/rate)
                    last=value.update(interval:.init(start:age,end:next,rejection:nil),input:.init())!
                    try check(last.state == .leaving,"door state prematurely released occupant")
                    if alreadyOpen {try near(last.doorOpen,1,"open exit reanimated closed door")}
                    else {try check(last.doorOpen>=initial.doorOpen && last.doorOpen<=1,"closed exit opening range")}
                    age=next
                }
                let total=getOut+(leaveOpen ? 0:f.2["closeOut"]!)+0.01
                while age<total {
                    let next=min(total,age+1/rate)
                    last=value.update(interval:.init(start:age,end:next,rejection:nil),input:.init())!
                    age=next
                }
                try check(last.state == .stood && !value.inside,"open exit never returned to foot")
                try near(last.doorOpen,leaveOpen ? 1:0,"leave-open policy confused with initial opening")
            }
        } } }
    }
    static func boundedDoorOpeningChecks()throws {
        let f=try fixture(authored)
        for (opening,wanted) in [(0.25,0.25),(-0.2,0),(1.2,1),(Double.nan,0),(Double.infinity,0)] {
            let value=try playback(f);value.sit();value.leave(leaveOpen:true,doorOpen:opening)
            let initial=value.update(delta:0,input:.init())!
            try near(initial.doorOpen,wanted,"exit opening bound/nonfinite handling")
        }
    }
    static func entryDoorSelectionChecks()throws {
        let f=try fixture(authored)
        for seat in [0,1] {for side in [-1,1] {for jack in [false,true] {
            let value=NativeRiderPlayback(definition:f.0,seat:seat,library:f.1)!
            let wanted=seat==0 && side>0 && !jack ? 3:seat+2
            try check(value.entryDoorPart(side:side,jack:jack)==wanted,"entry door does not follow selected boarding seat")
            value.enter(side:side,jack:jack)
            let first=value.update(delta:0,input:.init())!
            try check(first.doorPart==wanted,"entry door query differs from actual first door phase")
        }}}
    }
    static func captureChecks()throws {
        let f=try fixture(["open":0.0625,"getIn":0.125,"closeIn":0.0625,"getOut":0.125,"closeOut":0.0625,"pullOut":0.0625])
        let value=try playback(f);value.enter(side:-1)
        let initial=value.update(delta:0,input:.init())!
        try check(initial.captureSerial==1 && initial.capture != nil,"initial capture absent")
        let before=value.update(delta:0.0625-1e-8,input:.init())!
        try check(before.captureSerial==1 && before.doorPart==2,"early phase transition")
        let boundary=value.update(delta:1e-8,input:.init())!
        try check(boundary.captureSerial==2,"exact representable boundary missing")
        if case .sample(let pose)?=boundary.capture {
            try check(pose.pose.base=="invented/open","capture is not outgoing phase")
            try near(pose.pose.time,0.0625,"capture is not exact phase end")
        }else{throw Failure(message:"exact outgoing capture absent")}
        let crossed=value.update(delta:0.25,input:.init())!
        try check(crossed.state == .inside && crossed.captureSerial==4,"multiple phase consumption")
        if case .sample(let pose)?=crossed.capture {
            try check(pose.pose.base=="invented/closein","latest crossed capture was lost")
            try near(pose.pose.time,0.0625,"last exact phase capture")
        }else{throw Failure(message:"latest crossed capture absent")}
        try check(crossed.doorPart==nil && crossed.releasedDoor?.0==2,"terminal door release absent")
        try near(crossed.releasedDoor!.1,0,"terminal door opening")
        try near(crossed.transition,0.15625,"transition consumed preceding phase time")
        let next=value.update(delta:0,input:.init())!
        try check(next.capture==nil && next.releasedDoor==nil && next.captureSerial==4,"capture/release replayed")
        value.leave(side:-1)
        let leaving=value.update(delta:0,input:.init())!
        if case .current?=leaving.capture{}else{throw Failure(message:"exit current-pose capture changed")}
        let exited=value.update(delta:0.1875,input:.init())!
        try check(exited.state == .stood && exited.doorPart==nil && exited.releasedDoor?.0==2,"exit release/clock completion")
    }
    static func outsideCloseIntentChecks()throws {
        // Binary-exact boundaries expose the decision on either side of the
        // close task start, including a coarse frame that crosses both phases.
        let f=try fixture(["open":0.125,"getIn":0.125,"closeIn":0.25,"getOut":0.375,"closeOut":0.25])
        for seat in [0,1] {for rate in [15.0,30,50,60,120,144] {
            let value=NativeRiderPlayback(definition:f.0,seat:seat,library:f.1)!
            value.sit();value.leave(side:seat==0 ? -1:1)
            var elapsed=0.0,last=value.update(delta:0,input:.init())!
            while elapsed<0.375 {
                let delta=min(1/rate,0.375-elapsed)
                last=value.update(delta:delta,input:.init(skipOutsideClose:true))!;elapsed+=delta
            }
            try check(last.state == .stood,"outside door close ignored movement intent")
            try check(last.doorPart==nil && last.releasedDoor?.0==seat+2,"skipped close lost door release")
            try near(last.releasedDoor!.1,1,"skipped close did not leave door open")
            try check(last.captureSerial==2,"unplayed outside close generated capture")
        }}
        let skipped=try playback(f);skipped.sit();skipped.leave()
        let a=skipped.update(delta:0.5,input:.init(skipOutsideClose:true))!
        let open=try playback(f);open.sit();open.leave(leaveOpen:true)
        let b=open.update(delta:0.5,input:.init())!
        try compare(a,b)
        let released=try playback(f);released.sit();released.leave()
        _=released.update(delta:0.25,input:.init(skipOutsideClose:true))
        let closes=released.update(delta:0.125,input:.init())!
        try check(closes.state == .leaving && closes.sample.pose.base=="invented/closeout","released intent latched through task start")
        let closing=released.update(delta:0.125,input:.init(skipOutsideClose:true))!
        try check(closing.state == .leaving && closing.sample.pose.base=="invented/closeout","late movement aborted an already playing close")
        let done=released.update(delta:0.125,input:.init(skipOutsideClose:true))!
        try check(done.state == .stood,"already playing close failed to finish")
        try near(done.doorOpen,0,"late movement reopened closed door")
        let invalid=try playback(f);invalid.sit();invalid.leave()
        _=invalid.update(delta:0.25,input:.init())
        let rejected=invalid.update(delta:.nan,input:.init(skipOutsideClose:true))!
        try check(rejected.state == .leaving && rejected.sample.pose.base=="invented/getout","invalid step consumed exit queue")
        try check(invalid.update(delta:0.125,input:.init())!.sample.pose.base=="invented/closeout","invalid step latched movement intent")
        let entry=try playback(f);entry.enter()
        try check(entry.update(delta:0.375,input:.init(skipOutsideClose:true))!.state == .entering,"outside intent skipped inside close")
        try check(entry.update(delta:0.125,input:.init(skipOutsideClose:true))!.state == .inside,"entry close did not complete")
    }
    static func interruptionChecks()throws {
        let f=try fixture(authored),value=try playback(f)
        value.enter(side:-1,jack:true);_=value.update(delta:0.13,input:.init())
        value.leave(side:-1);let leaving=value.update(delta:0,input:.init())!
        try check(leaving.state == .leaving,"leave did not cancel jack entry")
        if case .current?=leaving.capture{}else{throw Failure(message:"interrupted exit capture")}
        value.sit();let seated=value.update(delta:0.5,input:.init())!
        try check(seated.state == .inside && seated.capture==nil && seated.doorPart==nil,"sit retained old queue/door")
        value.enter(side:-1);_=value.update(delta:0.1,input:.init())
        value.leave(side:-1);_=value.update(delta:0.1,input:.init())
        value.enter(side:-1,jack:true)
        let reentered=try advance(value,to:f.2["open"]!+f.2["getIn"]!+f.2["closeIn"]!+f.2["pullOut"]!+0.01,schedule:[0.1])
        try check(reentered.state == .inside,"new entry resumed obsolete leave")
        let held=reentered
        for bad in [-0.01,Double.nan,Double.infinity,0.500001,2] {
            let frame=value.update(delta:bad,input:.init())!
            try compare(held,frame);try check(frame.capture==nil && frame.releasedDoor==nil,"discontinuity generated phase event")
        }
        value.leave(side:-1);_=value.update(delta:0.1,input:.init())
        let phase=value.update(delta:0,input:.init())!
        for bad in [-1,Double.nan,Double.infinity,0.500001,5] {
            let frame=value.update(delta:bad,input:.init())!
            try compare(phase,frame);try check(frame.capture==nil,"invalid clock crossed phase")
        }
        let final=try advance(value,to:f.2["getOut"]!+f.2["closeOut"]!,schedule:[0.1])
        try check(final.state == .stood,"discontinuity became queued backlog")
    }
    static func seatTurnBoundaryChecks()throws {
        var f=try fixture(["open":0.0625,"getIn":0.125,"closeIn":0.0625])
        f.0.seats[0].turn=0.6
        let value=try playback(f);value.enter(side:-1)
        let frame=value.update(delta:0.3125,input:.init())!
        try check(frame.state == .inside,"seat turn boundary did not finish entry")
        // Only .0625s belongs to the seated target; the preceding .25s was
        // spent boarding. Keep the existing linear seat-turn response curve.
        try near(frame.turn,0.3,"seat target consumed earlier boarding time")
        let seated=value.update(delta:0.0625,input:.init())!
        try near(seated.turn,0.45,"ordinary seated turn curve changed")
    }
    static func emptyChecks()throws {
        let zero=try fixture(["open":0,"getIn":0,"closeIn":0,"getOut":0,"closeOut":0,"pullOut":0])
        let value=try playback(zero);value.enter(side:-1,jack:true)
        let frame=value.update(delta:0,input:.init())!
        try check(frame.state == .inside && frame.captureSerial==5,"zero phases stalled or looped")
        try check(frame.doorPart==nil && frame.releasedDoor?.0==2,"zero-phase door release")
        value.leave(side:-1);let exit=value.update(delta:0,input:.init())!
        try check(exit.state == .stood && exit.captureSerial==8,"zero exit clock/serial")
        let missing=try playback(fixture([:]));missing.enter(side:-1)
        try check(missing.update(delta:0,input:.init())!.state == .inside,"missing entry clips stalled")
        missing.leave(side:-1);try check(missing.update(delta:0,input:.init())!.state == .stood,"missing exit clips stalled")
    }
    static func crawlChecks() throws {
        let f = try fixture(authored, crawl: true)
        var overturned = simd_float4x4(simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 1, 0)))
        overturned.columns.3 = SIMD4(6, 3, 8, 1)
        let landing = SIMD3<Float>(8, 3, 7)
        let absent = try playback(fixture(authored))
        try check(!absent.needsGroundedCrawl(vehicle: overturned, side: -1), "An older clip pack lost its fallback exit")
        for schedule in schedules {
            let value = try playback(f)
            value.sit()
            try check(!value.needsGroundedCrawl(vehicle: matrix_identity_float4x4, side: -1), "An upright door was classified as a crawl")
            try check(!value.crawlOut(vehicle: overturned, side: -1, landing: landing, clear: { _, _ in false })
                      && value.inside, "The blocked crawl released the seat")
            try check(value.crawlOut(vehicle: overturned, side: -1, landing: landing, clear: { start, end in
                start.x < end.x && abs(start.y - end.y) < 0.0001 && start.z == end.z
            }), "The original root must advance out of the selected side along the ground")
            let start = value.update(delta: 0, input: .init())!
            try check(start.sample.pose.base == "ped/car_crawloutrhs" && start.doorPart == nil, "Crawl acquired an upright door phase")
            try check(simd_distance(value.riderModel(overturned, frame: start).columns.3, overturned.columns.3) < 0.0001,
                      "Crawl detached abruptly at its first frame")
            let crawling = try advance(value, to: 0.5, schedule: schedule)
            var moved = overturned
            moved.columns.3.x += 7
            let world = value.riderModel(moved, frame: crawling)
            try near(Double(world.columns.2.z), 1, "The crawling pose remained inverted")
            try near(Double(world.columns.3.z), Double(landing.z), "Crawl followed the moving car")
            let stood = try advance(value, to: 1.6, schedule: schedule)
            let at = value.riderModel(moved, frame: stood) * SIMD4(Float(stood.sample.anchor.x), Float(stood.sample.anchor.y), 0, 1)
            try check(stood.state == .stood && !value.inside && value.crawlLanding == landing
                      && simd_distance(SIMD3(at.x, at.y, at.z), landing) < 0.0001, "Crawl missed its collision-checked feet at completion")
            value.sit()
            try check(value.crawlLanding == nil && value.inside, "Seat reuse retained a previous crawl")
        }
    }

    static func driverPulloutChecks() throws {
        var roles = authored
        roles["jacked"] = 1.65
        var fixture = try fixture(roles)
        fixture.0.group?.jacked = ["invented/jacked", nil]
        guard let ejection = NativeRiderDefinitions.DriverEjection(definition: fixture.0, side: -1, doorOpen: false,
                duration: fixture.1.duration(of:), root: fixture.1.rootPosition(_:at:)) else {
            throw Failure(message: "Driver pullout association missing")
        }
        try near(ejection.opening, fixture.2["open"]!, "Closed door should open before the victim moves")
        let landing = SIMD3<Double>(-1.6, 0.1, ejection.ground)
        for schedule in schedules {
            let value = try playback(fixture)
            try check(!value.beginDriverPullout(ejection, landing: landing), "An unoccupied seat started a pullout")
            try check(value.driverArrestAccess(model: matrix_identity_float4x4) == nil,
                      "An unoccupied driver's seat exposed a custody target")
            value.enter(side: 1)
            _ = try advance(value, to: 5, schedule: schedule)
            let access = value.driverArrestAccess(model: matrix_identity_float4x4)
            let entryDoor = value.beside(side: 1, model: matrix_identity_float4x4)
            try check(access?.side == -1 && (access?.feet.x ?? 0) < 0 && (entryDoor?.x ?? 0) > 0,
                      "The custody approach followed the passenger-side entry instead of the occupied seat")
            try check(value.beginDriverPullout(ejection, landing: landing), "The seated player could not be pulled out")
            let start = value.update(delta: 0, input: .init())!
            try check(start.state == .leaving && start.sample.pose.base == "invented/jacked" && start.doorPart == 2,
                      "The forced exit selected a voluntary exit or the wrong door")
            let held = try advance(value, to: ejection.length - 0.01, schedule: schedule)
            try check(held.state == .leaving && held.doorOpen == 1, "The door released before the victim left the seat")
            let end = value.update(delta: 0.011, input: .init())!
            try check(end.state == .stood && end.sample.anchor == landing && end.releasedDoor?.0 == 2 && end.releasedDoor?.1 == 1,
                      "Pullout did not release its own door at the checked landing")
        }
        if let passenger = NativeRiderPlayback(definition: fixture.0, seat: 1, library: fixture.1) {
            passenger.sit()
            try check(passenger.driverArrestAccess(model: matrix_identity_float4x4) == nil,
                      "A passenger seat exposed a driver custody target")
        } else {
            throw Failure(message: "Passenger seat fixture unavailable")
        }
    }

    static func main() {
        do {
            try outsideCloseIntentChecks();try scheduleChecks(fixture(authored));try captureChecks();try openDoorExitChecks();try boundedDoorOpeningChecks();try entryDoorSelectionChecks();try interruptionChecks();try seatTurnBoundaryChecks();try emptyChecks();try crawlChecks()
            try driverPulloutChecks()
            var metadata=false
            if CommandLine.arguments.count>1 {
                let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
                guard data.count<=16384,let doc=try JSONSerialization.jsonObject(with:data) as? [String:Any],
                      let roles=doc["roles"] as? [String:Double],roles.count<=16 else{throw Failure(message:"duration metadata fixture schema")}
                for role in ["open","getIn","closeIn","getOut","closeOut"]{try check(roles[role] != nil,"duration metadata role missing")}
                try scheduleChecks(fixture(roles));metadata=true
            }
            let result:[String:Any] = ["status":"PASS","checks":checks,"actualNativeClock":true,
                "actualCLP1Reader":true,"syntheticTracks":true,"externalDurationMetadata":metadata,
                "renderedOrRetailAcceptance":false]
            print(String(data:try JSONSerialization.data(withJSONObject:result,options:[.sortedKeys]),encoding:.utf8)!)
        } catch {
            let result:[String:Any] = ["status":"FAIL","checks":checks,"failure":(error as? Failure)?.message ?? String(describing:error)]
            print(String(data:try! JSONSerialization.data(withJSONObject:result,options:[.sortedKeys]),encoding:.utf8)!)
            exit(1)
        }
    }
}
