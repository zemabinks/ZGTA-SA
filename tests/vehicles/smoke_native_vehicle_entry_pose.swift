// SPDX-License-Identifier: AGPL-3.0-only
// Actual original rig/clips and literal renderer capture ownership.
let rig=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
let clips=NativeSkeletalAnimationLibrary(data:try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2])))!
let definitions=try JSONDecoder().decode(NativeRiderDefinitions.self,from:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[3])))
let actor=NativeSkeletalActor(data:rig,vertexCount:822,device:MTLCreateSystemDefaultDevice()!)!
let owner=EntryOwner();owner.skeletalActors["ped"]=actor;owner.skeletalLibrary=clips
var checks=0,oldCuts=0,largest:Float=0
for model in ["400","411","420","403"] {
    let definition=definitions.models[model]!
    for seat in 0..<2 {
        let configuration=NativeRiderPlayback.configuration(definition,seat:seat)!
        let planner=NativeBoardingAnimation(duration:clips.duration(of:),root:clips.rootPosition(_:at:))
        // A driver can enter through the passenger door and shuffle across.
        for side in seat==0 ? [-1,1]:[1] {
        let plan=planner.enter(configuration,side:side)
        for heading:Float in [0,0.7,Float.pi,-1.2] {
            for clip in ["ped/idle_stance","ped/walk_player","ped/gun_stand"] where clips.contains(clip) {
                let foot=actor.originalPose(blends:[.init(clip:clip,time:0.23,weight:1)],library:clips)
                var car=simd_float4x4(simd_quatf(angle:-0.7,axis:SIMD3(0,0,1)))
                car *= simd_float4x4(simd_quatf(angle:0.07,axis:SIMD3(1,0,0)))
                car.columns.3=SIMD4(2039,-1610,12,1)
                let near=car*SIMD4(SIMD3<Float>(plan.anchor),1)
                var world=simd_float4x4(simd_quatf(angle:-heading,axis:SIMD3(0,0,1)))
                world.columns.3=SIMD4(near.x+0.12,near.y-0.09,12,1)
                owner.driving=false;owner.health=100;owner.seatPlacedByServer=false
                owner.footPresentationPosition=SIMD3(world.columns.3.x,world.columns.3.y,world.columns.3.z)
                owner.actorHeading=heading
                owner.footAnimationFrame=NativeFootAnimation.Frame(blends:[.init(clip:clip,time:0.23,weight:1)],travel:.zero,steps:[],look:0,sprintShare:0,crouchShare:0)
                owner.rememberFootEntryPose(allow:true)
                precondition(owner.ownFootEntryCapture != nil,"Actual foot frame was not captured")
                owner.vehicleExitSerial &+= 1;owner.driving=true
                owner.isPassenger=seat>0;owner.passengerFrame = .init(transform:car);owner.nativeVehicleTransform=car
                let playback=NativeRiderPlayback(definition:definition,seat:seat,library:clips)!
                playback.enter(side:side)
                var frame=playback.update(delta:0,input:.init())!
                let first=owner.localRiderPose(frame,actor:actor,library:clips)
                precondition(owner.ownFootEntryCapture==nil,"Entry capture was not consumed once")
                frame.capture=nil
                let again=owner.localRiderPose(frame,actor:actor,library:clips)
                precondition(zip(actor.positions(pose:first),actor.positions(pose:again)).allSatisfy{simd_distance($0,$1)<0.00001},"Repeated pose queries changed the entry clock")

                let old=actor.riderPose(frame:.init(base:"ped/idle_stance"),library:clips,figurePosition:SIMD3<Float>(plan.anchor))
                let before=actor.positions(pose:foot)
                func error(_ pose:NativeSkeletalActor.Pose)->Float {
                    zip(before,actor.positions(pose:pose)).map{simd_distance(world*SIMD4($0,1),car*SIMD4($1,1))}.max()!
                }
                let result=error(first);largest=max(largest,result)
                if result>=0.005 {print("FAIL entry capture: \(model)/\(seat)/\(clip)/\(heading): \(result)m");exit(1)}
                if error(old)>0.1{oldCuts+=1}
                checks+=1
            }
        }
        }
    }
}
precondition(checks==144 && oldCuts==144,"Both driver entry sides and the normal passenger side were not covered")
print("PASS actual renderer original entry capture: \(checks) cases, \(oldCuts) old hard-cut witnesses, largest initial world-vertex error \(largest)m. Literal capture/poser integration; device and retail timing acceptance are separate.")
let otherActor=NativeSkeletalActor(data:rig,vertexCount:822,device:MTLCreateSystemDefaultDevice()!)!
let otherLibrary=NativeSkeletalAnimationLibrary(data:try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2])))!
for reason in 0..<12 {
    owner.driving=false;owner.health=100;owner.seatPlacedByServer=false;owner.now=10
    owner.isPassenger=false
    owner.rememberFootEntryPose(allow:reason != 0)
    owner.vehicleExitSerial &+= 1;owner.driving=true
    let playback=NativeRiderPlayback(definition:definitions.models["411"]!,library:clips)!
    playback.enter();var frame=playback.update(delta:0,input:.init())!
    var target=actor,library=clips
    switch reason {
    case 1:owner.vehicleExitSerial &+= 1
    case 2:target=otherActor
    case 3:library=otherLibrary
    case 4:owner.health=0
    case 5:owner.seatPlacedByServer=true
    case 6:owner.driving=false
    case 7:owner.now=9.9
    case 8:frame.transition=1
    case 9:owner.now = .nan
    case 10:frame.state = .inside
    case 11:frame.captureSerial=2
    default:break
    }
    precondition(owner.takeFootEntryPose(frame,actor:target,library:library)==nil,"Invalid entry capture survived reason \(reason)")
    precondition(owner.ownFootEntryCapture==nil,"Rejected capture retained its old owner")
}
print("PASS actual renderer entry capture lifetime: 12 forced/identity/phase/health/clock rejection cases")
// Suspending the application holds the real boarding phase. Wall time alone
// must not discard the original foot pose on the first resumed entry frame.
owner.driving=false;owner.health=100;owner.seatPlacedByServer=false;owner.now=10
owner.rememberFootEntryPose(allow:true)
owner.vehicleExitSerial &+= 1;owner.driving=true;owner.now=70
let resumed=NativeRiderPlayback(definition:definitions.models["411"]!,library:clips)!
resumed.enter()
precondition(owner.takeFootEntryPose(resumed.update(delta:0,input:.init())!,actor:actor,library:clips) != nil,
             "Suspension expired a still-live first entry phase")
print("PASS real entry phase survives suspended wall time")
