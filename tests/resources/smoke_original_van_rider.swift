// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CryptoKit
import Metal
import simd

/// Owner-supplied PC archives only. This gate does not run the retail executable.
@main enum OriginalVanRider {
    enum Failure:Error {case missing(String),mismatch(String)}
    static var checks=0
    static func check(_ value:Bool,_ label:String)throws {checks+=1;if !value{throw Failure.mismatch(label)}}
    static func sha(_ bytes:Data)->String {SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined()}
    static func vector(_ value:SIMD3<Float>)->[Float] {[value.x,value.y,value.z]}
    final class Archive {
        let file:FileHandle,entries:[NativeVER2Archive.Entry]
        init(_ url:URL)throws {
            file=try FileHandle(forReadingFrom:url);let size=try file.seekToEnd();let f=file
            entries=try NativeVER2Archive.scan(byteCount:Int64(size)){at,count in
                try f.seek(toOffset:UInt64(at));return try f.read(upToCount:count) ?? Data()
            }
        }
        deinit{try?file.close()}
        func member(_ name:String)throws->Data {
            let matches=entries.filter{$0.name.lowercased()==name};guard matches.count==1 else{throw Failure.missing(name)}
            let row=matches[0];try file.seek(toOffset:UInt64(row.offset));let head=try file.read(upToCount:12) ?? Data()
            guard head.count==12 else{throw Failure.missing(name+" header")}
            let prefix=head.prefix(4),header=prefix==Data("ANP3".utf8) ? 8:12
            let count=head.withUnsafeBytes{Int(UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:4,as:UInt32.self)))}+header
            guard (12...32<<20).contains(count),count<=row.allocatedBytes else{throw Failure.missing(name+" length")}
            try file.seek(toOffset:UInt64(row.offset));let data=try file.read(upToCount:count) ?? Data()
            guard data.count==count else{throw Failure.missing(name+" bytes")};return data
        }
    }
    static func main()throws {
        guard CommandLine.arguments.count==3 else{throw Failure.missing("PC installation and private report path")}
        let game=URL(fileURLWithPath:CommandLine.arguments[1]),out=URL(fileURLWithPath:CommandLine.arguments[2])
        let models=try Archive(game.appendingPathComponent("models/gta3.img")),animations=try Archive(game.appendingPathComponent("anim/anim.img"))
        let ped=try Data(contentsOf:game.appendingPathComponent("anim/ped.ifp")),van=try animations.member("van.ifp")
        let converted=try NativeIFPAnimation.library(ped:ped,aliases:[],activityBlocks:["van":van],maximumBytes:32<<20,cancellation:nil)
        guard let library=NativeSkeletalAnimationLibrary(data:converted),let device=MTLCreateSystemDefaultDevice() else{throw Failure.missing("original animation library/Metal device")}
        let dff=try models.member("male01.dff"),txd=try models.member("male01.txd")
        let plan=try NativeRenderWarePedModel.prepare(dff:NativeRenderWareDFF.decode(dff),txd:NativeRenderWareTXD.decode(txd))
        let uploaded=try NativeRenderWarePedModel.Uploaded(plan:plan,device:device),actor=uploaded.actor
        let ide=try Data(contentsOf:game.appendingPathComponent("data/vehicles.ide")),handlingData=try Data(contentsOf:game.appendingPathComponent("data/handling.cfg"))
        var rows:[[String:Any]]=[],hashes=["male01.dff":sha(dff),"male01.txd":sha(txd),"ped.ifp":sha(ped),"van.ifp":sha(van)]
        for (id,name) in [(413,"pony"),(440,"rumpo"),(482,"burrito"),(411,"infernus")] {
            let raw=try models.member(name+".dff"),handling=try NativeOriginalVehicleHandling(table:handlingData,identifier:name)
            let row=try NativeOriginalCarPhysics.make(ide:ide,dff:raw,handling:handling,modelID:id)
            guard let seats=row["seatPositions"]as?[SIMD3<Float>],let doors=row["doorPositions"]as?[SIMD3<Float>],let origin=row["origin"]as?Double,
                  let flags=handling.values["modelFlags"]as?Int,
                  let definition=NativeInstalledCarRider.definition(seats:seats,doors:doors,origin:Float(origin),modelFlags:flags,library:library,modelName:name,animationGroup:handling.animationGroup)
            else{throw Failure.missing(name+" actual rider definition")}
            try check(id==411 || handling.animationGroup==13,name+" van handling group")
            try check(seats.count==(id==411 ? 2:4),name+" original seat count")
            if id != 411 {try check(definition.group?.getInRear==["van/van_getin_back_lhs","van/van_getin_back_rhs"],name+" original van entry clips")}
            var seatsReport:[[String:Any]]=[]
            for index in seats.indices {
                let rear=id != 411 && index>=2,shift:SIMD3<Float>=rear && index==2 ? SIMD3(0,0.6,0):.zero
                let turn:Float=rear ? (index==2 ? -.pi/2:.pi/2):0,expected=seats[index]+shift
                guard let at=definition.seats[index].position,let configuration=NativeRiderPlayback.configuration(definition,seat:index),
                      let playback=NativeRiderPlayback(definition:definition,seat:index,library:library) else{throw Failure.missing(name+" seat playback")}
                try check(simd_distance(at,expected)<1e-6,name+" seated offset")
                try check(abs(Float(definition.seats[index].turn ?? 0)-turn)<1e-6,name+" seated rotation")
                try check(configuration.seats[index].at==SIMD3<Double>(seats[index]),name+" entry anchor must stay at raw dummy")
                playback.sit();guard let frame=playback.update(delta:1/60,input:.init()) else{throw Failure.missing("inside pose")}
                try check(simd_distance(frame.sample.anchor,SIMD3<Double>(expected))<1e-6 && abs(Float(frame.turn)-turn)<1e-6,name+" committed pose transform")
                let base=actor.riderPose(frame:frame.sample.pose,library:library,figurePosition:.zero)
                let placed=actor.riderPose(frame:frame.sample.pose,library:library,figurePosition:at,figureTurn:Float(frame.turn))
                let rotation=simd_quatf(angle:turn,axis:SIMD3<Float>(0,0,1)),originalVertices=actor.positions(pose:base),vertices=actor.positions(pose:placed)
                var maximum:Float=0
                for (a,b) in zip(originalVertices,vertices){maximum=max(maximum,simd_distance(at+rotation.act(a),b))}
                try check(maximum<0.00001,name+" original skinned vertex placement")
                let paused=playback.update(delta:.nan,input:.init())!
                try check(paused.sample.anchor==frame.sample.anchor && paused.turn==frame.turn,name+" invalid interval moved seat")
                var states:[[String:Any]]=[]
                for hz in [30,60,120] {
                    let p=NativeRiderPlayback(definition:definition,seat:index,library:library)!;let side=definition.seats[index].side
                    p.enter(side:side);var inside=false,stood=false,last=p.update(delta:0,input:.init())!
                    for _ in 0..<hz*12 {last=p.update(delta:1/Double(hz),input:.init())!;if last.state == .inside && !last.transitioning{inside=true}}
                    try check(inside && simd_distance(last.sample.anchor,SIMD3<Double>(expected))<1e-6 && abs(Float(last.turn)-turn)<1e-5,name+" entry settles consistently")
                    p.leave(side:side)
                    for _ in 0..<hz*12 {if let f=p.update(delta:1/Double(hz),input:.init()){last=f;if f.state == .stood{stood=true;break}}}
                    try check(stood && abs(last.turn)<0.02,name+" exit releases sideways turn")
                    states.append(["fps":hz,"entered":inside,"stood":stood])
                }
                seatsReport.append(["index":index,"raw":vector(seats[index]),"root":vector(at),"turn":frame.turn,"clip":frame.sample.pose.base ?? "","maximumVertexError":maximum,"transitions":states])
            }
            hashes[name+".dff"]=sha(raw)
            rows.append(["model":id,"name":name,"animationGroup":handling.animationGroup as Any,"seats":seatsReport])
        }
        let report:[String:Any]=["status":"PASS_ORIGINAL_RESOURCES","checks":checks,"models":rows,"resourceSHA256":hashes,
            "scope":"Real owner PC DFF/PED.IFP/VAN.IFP, production converters, Metal-backed original rig, all skinned vertices and actual rider playback at30/60/120Hz. No retail executable, full renderer or multiplayer acceptance inferred."]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out)
        print("PASS original van rider: \(checks) assertions,3 original vans and ordinary-car control, actual entry/sit/exit at30/60/120Hz")
    }
}
