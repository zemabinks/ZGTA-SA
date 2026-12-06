// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CryptoKit
import Metal
import simd

// Real original actor/library/frame inputs. Only the enclosing app/resource
// admission and camera-visibility state are supplied by this host carrier.
private final class OwnTargetRenderer {
    struct Section {}
    var installedOffline=true,driving=false,health=100,localSkin=7,crouching=false
    var scopedCameraHidesPlayer=false
    var installedSection:Section?=Section()
    var installedWalkSafeFeet:SIMD3<Float>?=SIMD3(3,-2,7)
    var footPresentationPosition=SIMD3<Float>(3,-2,7),actorHeading:Float=0
    var footAnimationFrame:NativeFootAnimation.Frame?
    var pedModels:[String:String]=[:],skeletalActors:[String:NativeSkeletalActor]=[:]
    var skeletalLibrary:NativeSkeletalAnimationLibrary?
    // ACTUAL_POLICE_FOOT_TARGET
    // ACTUAL_OWN_SHOT_PERSON
    // ACTUAL_SHOT_SPHERES
    // ACTUAL_TRANSLATION
    // ACTUAL_ROTATION_Z
}

@main enum OriginalPedCollisionCheck {
    struct Node: Decodable {let bone:Int,piece:Int,centre:[Float],radius:Float}
    struct Reference: Decodable {let nodes:[Node]}
    enum Failure:Error {case check(String)}
    static var checks=0
    static func require(_ value:Bool,_ why:String)throws {
        checks += 1
        if !value {throw Failure.check(why)}
    }
    static func digest(_ data:Data)->String {SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()}
    static func main()throws {
        let args=CommandLine.arguments,game=URL(fileURLWithPath:args[1]),out=URL(fileURLWithPath:args[3])
        let reference=try JSONDecoder().decode(Reference.self,from:Data(contentsOf:URL(fileURLWithPath:args[2])))
        try require(reference.nodes.count==12,"complete original table")
        guard let device=MTLCreateSystemDefaultDevice() else{throw Failure.check("Metal resource device required")}
        let handle=try FileHandle(forReadingFrom:game.appendingPathComponent("models/gta3.img"));defer{try?handle.close()}
        let size=try handle.seekToEnd()
        let entries=try NativeVER2Archive.scan(byteCount:Int64(size)){at,count in
            try handle.seek(toOffset:UInt64(at));return try handle.read(upToCount:count) ?? Data()
        }
        func member(_ name:String)throws->Data {
            let rows=entries.filter{$0.name.lowercased()==name}
            try require(rows.count==1,"unique original member "+name)
            let row=rows[0];try handle.seek(toOffset:UInt64(row.offset))
            let head=try handle.read(upToCount:12) ?? Data()
            try require(head.count==12,"RW header")
            let count=head.withUnsafeBytes{Int(UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:4,as:UInt32.self)))}
            try require(count>0 && count<32<<20 && count+12<=row.allocatedBytes,"bounded original member")
            return head+(try handle.read(upToCount:count) ?? Data())
        }
        let ifp=try Data(contentsOf:game.appendingPathComponent("anim/ped.ifp"))
        let converted=try NativeIFPAnimation.convert(ifp,selecting:nil)
        guard let library=NativeSkeletalAnimationLibrary(data:converted.clp1) else{throw Failure.check("original animation conversion")}
        let requested=["ped/idle_stance","ped/walk_civi","ped/run_civi","ped/weapon_crouch","ped/car_sit","ped/floor_hit"]
        var samples:[String]=[],modelHashes:[String:String]=[:],changedPoses=0
        for model in ["male01","bfori"] {
            let dff=try member(model+".dff"),txd=try member(model+".txd")
            modelHashes[model+".dff"]=digest(dff);modelHashes[model+".txd"]=digest(txd)
            let plan=try NativeRenderWarePedModel.prepare(dff:NativeRenderWareDFF.decode(dff),txd:NativeRenderWareTXD.decode(txd))
            let uploaded=try NativeRenderWarePedModel.Uploaded(plan:plan,device:device),actor=uploaded.actor
            let own=OwnTargetRenderer()
            own.pedModels=["7":model];own.skeletalActors=[model:actor];own.skeletalLibrary=library
            var previous:[SIMD3<Double>]?
            for clip in requested {
                try require(library.contains(clip),"original clip "+clip)
                let pose=actor.originalPose(blends:[.init(clip:clip,time:0.31)],library:library)
                own.footAnimationFrame = .init(blends:[.init(clip:clip,time:0.31)],travel:.zero,steps:[],look:0,sprintShare:0,crouchShare:0)
                for yaw:Float in [0,0.73] {
                    var world=simd_float4x4(simd_quatf(angle:yaw,axis:SIMD3(0,0,1)))
                    world.columns.3=SIMD4(3,-2,7,1)
                    let body=NativeLocalShots.posedBody(transform:world){actor.transform(bone:$0,in:pose)}
                    own.actorHeading = -yaw
                    own.crouching=clip=="ped/weapon_crouch"
                    own.scopedCameraHidesPlayer=true
                    let target=own.installedOwnFootShotPerson()
                    try require(target?.posed?.count==12,"actual incoming target uses all original nodes even when camera hides body")
                    try require(target?.aimPoint.map { simd_distance($0,body[2].center)<0.00001 } == true,
                                "police aim follows the original zero-offset spine node, not an upright height")
                    if let target,let aim=target.aimPoint {
                        let ray=NativeLocalShots.Ray(origin:aim+SIMD3(0,-10,0),direction:SIMD3(0,1,0),range:20,minimum:0)
                        try require(NativeLocalShots.personHit(ray:ray,person:target)?.target.id=="offline-player",
                                    "bone-directed police ray reaches standing and fallen original bodies")
                    }
                    for (left,right) in zip(target?.posed ?? [],body) {
                        try require(simd_distance(left.center,right.center)<0.00001 && left.radius==right.radius && left.piece==right.piece,
                                    "incoming target agrees with exact visible original pose")
                    }
                    try require(own.footAnimationFrame?.blends.first?.time==0.31,"query did not advance an animation clock")
                    try require(body.count==12,"all original collision nodes present")
                    for (sphere,node) in zip(body,reference.nodes) {
                        guard let index=plan.skeleton.bones.firstIndex(where:{Int($0.id)==node.bone}) else{throw Failure.check("original skin node")}
                        // Recover the visible bone from the GPU skin palette and
                        // original DFF inverse bind, independently of transform().
                        let visible=pose.palette[index]*plan.skeleton.bones[index].inverseBind.inverse
                        let source=SIMD4(node.centre[0],node.centre[1],node.centre[2],Float(1))
                        let point=world*(visible*source)
                        let expected=SIMD3<Double>(Double(point.x),Double(point.y),Double(point.z))
                        try require(sphere.bone==node.bone && sphere.piece==node.piece,"original bone/piece ownership")
                        try require(sphere.radius==Double(node.radius),"exact original f32 radius")
                        try require(simd_distance(sphere.center,expected)<0.00001,"collision follows visible skin palette")
                    }
                    if yaw==0 {
                        if let previous,zip(previous,body.map(\.center)).contains(where:{simd_distance($0.0,$0.1)>0.01}) {changedPoses += 1}
                        previous=body.map(\.center)
                    }
                    if clip=="ped/idle_stance" {
                        let head=body.first{$0.piece==9}!
                        let ray=NativeLocalShots.Ray(origin:head.center+SIMD3(0,0,3),direction:SIMD3(0,0,-1),range:6,minimum:0)
                        let person=NativeLocalShots.Person(id:"original",feet:SIMD3(3,-2,7),heading:Double(yaw),crouched:false,posed:body)
                        let hit=NativeLocalShots.personHit(ray:ray,person:person)
                        try require(hit?.target.piece==9,"ray selects the original posed head")
                        try require(abs((hit?.distance ?? 0)-(3-head.radius))<0.000001,"head intersection uses the original radius")
                    }
                    samples.append(model+"/"+clip+"/"+String(yaw))
                }
            }
            var invalid=matrix_identity_float4x4;invalid.columns.3.x = .nan
            try require(NativeLocalShots.posedBody(transform:invalid){actor.transform(bone:$0,in:actor.originalPose(blends:[],library:library))}.isEmpty,"nonfinite actor transform refused")
            own.health=0
            try require(own.installedOwnFootShotPerson()==nil,"dead local player is not a new bullet target")
            own.health=100;own.driving=true
            try require(own.installedOwnFootShotPerson()==nil,"foot helper cannot create a standing target for a vehicle seat")
            own.driving=false;own.installedWalkSafeFeet=nil
            try require(own.installedOwnFootShotPerson()==nil,"unplaced installation has no invented body")
            own.installedWalkSafeFeet=SIMD3(3,-2,7);own.localSkin=8
            try require(own.installedOwnFootShotPerson()==nil,"unavailable character resource has no invented body")
            own.localSkin=7;own.footAnimationFrame=nil
            try require(own.installedOwnFootShotPerson()==nil,"missing completed animation has no invented body")
        }
        try require(changedPoses>=8,"collision geometry changes with actual original poses")
        let report:[String:Any]=["status":"PASS","checks":checks,"device":device.name,"samples":samples,
            "changedPoses":changedPoses,"originalResourceHashes":modelHashes,"originalIFPSHA256":digest(ifp),
            "limitations":["Exact sampled original PC node geometry; direct retail and normal phone combat are separate.",
                           "Completed network-pose ownership and real app combat are separate regression and device checks."]]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:out.appendingPathComponent("body-report.json"))
        print("PASS \(checks): original12-node body geometry, two original models and\(samples.count) actual animation/world poses; ray hit regions verified")
    }
}
