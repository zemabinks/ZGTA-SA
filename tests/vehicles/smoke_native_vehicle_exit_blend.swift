// SPDX-License-Identifier: AGPL-3.0-only
// Actual native owner/poser and caller-supplied original tracks. No game data.
guard let clips=NativeSkeletalAnimationLibrary(data:try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2]))) else{fatalError("Original CLP1 library rejected")}
let definitions=try JSONDecoder().decode(NativeRiderDefinitions.self,from:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[3])))
let rig=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
func u32(_ at:Int)->UInt32 { (0..<4).reduce(0){$0 | UInt32(rig[at+$1]) << (8*$1)} }
let rootFrame=(0..<Int(u32(8))).first{Int32(bitPattern:u32(144+$0*72+4))==0}!
guard let gpu=MTLCreateSystemDefaultDevice() else{fatalError("Metal GPU access is unavailable in this execution environment")}
guard let actor=NativeSkeletalActor(data:rig,vertexCount:Int(CommandLine.arguments[4])!,device:gpu) else{fatalError("Original rig rejected")}
let owner=ExitBlendOwner();owner.skeletalActors["ped"]=actor;owner.skeletalLibrary=clips
let civilians=CivilianBlendOwner()
let ambient=AmbientBlendOwner()
var ambientHandoffs=0,ambientHardCuts=0,remoteHandoffs=0,remoteOldCuts=0
var largestRemoteError:Float=0
let remoteHandoff=NativeRemoteRiderFootHandoff()
var largestAmbientError:Float=0
var checks=0,distinctExitPoses=0
var distinctCivilianCuts=0
var cabinBeforeControls=0
var largestWorldHandoff:Float=0
func check(_ value:Bool,_ message:String) {precondition(value,message);checks+=1}
func difference(_ a:NativeSkeletalActor.Pose,_ b:NativeSkeletalActor.Pose)->Float {
    zip(actor.positions(pose:a),actor.positions(pose:b)).map{simd_distance($0,$1)}.max() ?? 0
}
func jointDifference(_ a:NativeSkeletalActor.Pose,_ b:NativeSkeletalActor.Pose)->Float {
    var error:Float=0
    for (parent,bone) in [(0,1),(3,21),(21,22),(22,23),(23,24),(3,31),(31,32),(32,33),(33,34),(1,41),(41,42),(42,43),(1,51),(51,52),(52,53)] {
        guard let ap=actor.transform(bone:parent,in:a),let av=actor.transform(bone:bone,in:a),
              let bp=actor.transform(bone:parent,in:b),let bv=actor.transform(bone:bone,in:b) else{preconditionFailure("Original joint unavailable")}
        let x=ap.inverse*av,y=bp.inverse*bv
        for column in 0..<4 {error=max(error,simd_length(x[column]-y[column]))}
    }
    return error
}
let idle=NativeFootAnimation.Frame(blends:[.init(clip:"ped/idle_stance",time:0,weight:1)],travel:.zero,steps:[],look:0,sprintShare:0,crouchShare:0)
for model in ["400","411","420","403"] {
    guard let definition=definitions.models[model] else{preconditionFailure("Required original rider definition unavailable")}
    for seat in 0..<min(2,definition.seats.count) {
        for rate in [15,30,60,120] {
            let configuration=NativeRiderPlayback.configuration(definition,seat:seat)!
            let planner=NativeBoardingAnimation(duration:clips.duration(of:),root:clips.rootPosition(_:at:))
            let beside=planner.beside(configuration,side:seat==0 ? -1:1)!
            let boarding=NativeRiderPlayback(definition:definition,seat:seat,library:clips)!
            boarding.enter(side:seat==0 ? -1:1)
            check(!boarding.cabinEntered,"Original door-opening phase already framed a seated rider")
            let opening=boarding.update(delta:0,input:.init())!
            let openingPose=actor.riderPose(frame:.init(base:"ped/idle_stance"),library:clips,figurePosition:SIMD3<Float>(opening.sample.anchor))
            let openingFeet=actor.riderFeet(pose:openingPose,model:matrix_identity_float4x4,origin:Float(definition.origin))!
            check(simd_distance(SIMD2(openingFeet.position.x,openingFeet.position.y),SIMD2(Float(beside.x),Float(beside.y)))<0.08,
                "Original door target does not meet the first entry pose: \(model)/\(seat), \(beside), \(openingFeet.position)")
            var earlyCabin=false
            for _ in 0..<(rate*12) {
                let frame=boarding.update(delta:1/Double(rate),input:.init())!
                if boarding.cabinEntered && !boarding.inside {
                    earlyCabin=true
                    check(frame.state == .entering,"Cabin framing changed original entry authority")
                }
                if boarding.inside {break}
            }
            check(boarding.inside && boarding.cabinEntered,"Original boarding failed to reach its seated phase")
            if earlyCabin {cabinBeforeControls+=1}
            let playback=NativeRiderPlayback(definition:definition,seat:seat,library:clips)!
            playback.sit();playback.leave(side:seat==0 ? -1:1)
            var previous:NativeSkeletalActor.Pose?,capture:NativeSkeletalActor.Pose?,final:NativeSkeletalActor.Pose?
            for _ in 0..<(rate*12) {
                let frame=playback.update(delta:1/Double(rate),input:.init())!
                if let value=frame.capture {switch value {
                case .current:capture=previous
                case .sample(let sample):capture=actor.riderPose(frame:sample.pose,library:clips,figurePosition:SIMD3<Float>(sample.anchor))
                }}
                let pose=actor.riderPose(frame:frame.sample.pose,library:clips,figurePosition:SIMD3<Float>(frame.sample.anchor),figureTurn:Float(frame.turn),previous:frame.transitioning ? capture:nil,transition:frame.transition)
                previous=pose
                if frame.state == .stood {final=pose;break}
            }
            let endpoint=final!
            var car=simd_float4x4(simd_quatf(angle:-0.7,axis:SIMD3(0,0,1)))
            car *= simd_float4x4(simd_quatf(angle:rate==30 ? 0.12:0,axis:SIMD3(1,0,0)))
            car *= simd_float4x4(simd_quatf(angle:seat==1 ? -0.09:0,axis:SIMD3(0,1,0)))
            car.columns.3=["411","403"].contains(model) ? SIMD4(2039,-1606,12,1):SIMD4(10,20,12,1)
            let feet=actor.riderFeet(pose:endpoint,model:car,origin:Float(definition.origin))!
            let facing=actor.footHeading(fromRider:feet.heading,library:clips)
            owner.now=10;owner.camera=feet.position;owner.actorHeading=facing;owner.ownRiderPrevious=endpoint;owner.beginFootExitBlend(allow:true,riderModel:car)
            check(owner.ownFootExitBlend != nil,"Completed exit did not retain its actual pose")
            let first=owner.localFootPose(actor:actor,library:clips,frame:idle,at:10)
            // The original near-quaternion branch normalizes even at zero
            // weight. Compare orientation and translation, not raw magnitude.
            for index in endpoint.localTurns.indices where index != rootFrame {
                let a=simd_normalize(first.localTurns[index].vector),b=simd_normalize(endpoint.localTurns[index].vector)
                check(abs(simd_dot(a,b))>0.999999,"First on-foot frame lost exit joint orientation")
                check(simd_distance(first.localPlaces[index],endpoint.localPlaces[index])<0.000002,"First on-foot frame lost exit joint translation")
            }
            let cut=actor.originalPose(blends:idle.blends,library:clips)
            var foot=simd_float4x4(simd_quatf(angle:-facing,axis:SIMD3(0,0,1)))
            foot.columns.3=SIMD4(feet.position,1)
            let before=actor.positions(pose:endpoint),after=actor.positions(pose:first)
            let worldError=zip(before,after).map{simd_distance(car*SIMD4($0,1),foot*SIMD4($1,1))}.max()!
            largestWorldHandoff=max(largestWorldHandoff,worldError)
            if worldError>=0.005 {
                let oldRoot=car*actor.transform(bone:0,in:endpoint)!,newRoot=foot*actor.transform(bone:0,in:first)!
                let delta=oldRoot.columns.3-newRoot.columns.3
                let vectorError=zip(before,after).map{simd_length((car*SIMD4($0,1)-foot*SIMD4($1,1))-delta)}.max()!
                let message="WORLD_HANDOFF_DIAGNOSTIC model=\(model) seat=\(seat) rate=\(rate) rootDelta=\(delta) nonTranslationError=\(vectorError) origin=\(definition.origin) oldRoot=\(oldRoot) newRoot=\(newRoot)\n"
                FileHandle.standardError.write(Data(message.utf8))
            }
            check(worldError<0.005,"Exit-to-foot world placement jumped: \(model)/\(seat)/\(rate), \(worldError)m")
            // Fleeing AI can select a new route heading at adoption. Keep the
            // checked physical state, while the visible original exit reaches
            // that heading through its full root and limb blend.
            let walker=NativeInstalledCivilianPopulation.Walker(feet:SIMD3<Double>(feet.position),heading:Double(facing)+1.3)
            civilians.beginInstalledCivilianExitBlend(walker:walker,actor:actor,pose:endpoint,model:car,library:clips,at:10)
            var walkerWorld=simd_float4x4(simd_quatf(angle:-Float(walker.heading),axis:SIMD3(0,0,1)))
            walkerWorld.columns.3=SIMD4(feet.position,1)
            let civilianFirst=civilians.installedCivilianExitPose(walker:walker,actor:actor,blends:idle.blends,library:clips,at:10)
            let civilianError=zip(before,actor.positions(pose:civilianFirst)).map{simd_distance(car*SIMD4($0,1),walkerWorld*SIMD4($1,1))}.max()!
            check(civilianError<0.005,"Adopted driver snapped into on-foot heading: \(model)/\(seat)/\(rate), \(civilianError)m")
            let cutError=zip(before,actor.positions(pose:cut)).map{simd_distance(car*SIMD4($0,1),walkerWorld*SIMD4($1,1))}.max()!
            if cutError>0.1 {distinctCivilianCuts+=1}
            check(difference(civilians.installedCivilianExitPose(walker:walker,actor:actor,blends:idle.blends,library:clips,at:10.25),cut)<0.00001,"Adopted driver retained expired vehicle pose")
            check(civilians.installedCivilianExitBlends.isEmpty,"Civilian handoff retained expired owner")
            for offset in [Float(0),Float(1.3)] {
                let ambientHeading=facing+offset
                var ambientWorld=simd_float4x4(simd_quatf(angle:-ambientHeading,axis:SIMD3(0,0,1)))
                ambientWorld.columns.3=SIMD4(feet.position,1)
                let accepted=ambient.ambientRiderFootBlend(actor:actor,pose:endpoint,model:car,
                    feet:SIMD3<Double>(feet.position),heading:Double(ambientHeading),library:clips,at:10)
                check(accepted != nil,"Network rider did not retain its original root")
                let firstAmbient=ambient.ambientRiderFootPose(actor:actor,library:clips,frame:idle,
                    feet:SIMD3<Double>(feet.position),blend:accepted,at:10)
                let error=zip(before,actor.positions(pose:firstAmbient)).map{
                    simd_distance(car*SIMD4($0,1),ambientWorld*SIMD4($1,1))}.max()!
                largestAmbientError=max(largestAmbientError,error)
                check(error<0.005,"Network rider-to-foot world pose snapped: \(model)/\(seat)/\(rate)/\(offset), \(error)m")
                // Repeated posing is observational. Feet subsequently move
                // under their existing motor; the captured root is fixed in
                // the adopted foot basis, not re-anchored to the old car.
                let again=ambient.ambientRiderFootPose(actor:actor,library:clips,frame:idle,
                    feet:SIMD3<Double>(feet.position),blend:accepted,at:10)
                check(difference(firstAmbient,again)<0.00001,"Ambient pose query advanced the transition")
                let movedFeet=SIMD3<Double>(feet.position)+SIMD3(0.1,0,0)
                let inPlace=ambient.ambientRiderFootPose(actor:actor,library:clips,frame:idle,
                    feet:SIMD3<Double>(feet.position),blend:accepted,at:10.125)
                let moving=ambient.ambientRiderFootPose(actor:actor,library:clips,frame:idle,
                    feet:movedFeet,blend:accepted,at:10.125)
                check(difference(inPlace,moving)<0.00001,"Visual blend re-anchored against moving physical feet")
                let raw=actor.originalPose(blends:idle.blends,library:clips,previous:endpoint,transition:0)
                let oldError=zip(before,actor.positions(pose:raw)).map{
                    simd_distance(car*SIMD4($0,1),ambientWorld*SIMD4($1,1))}.max()!
                if oldError>0.1 {ambientHardCuts+=1}
                for invalid in [9.9,10.25,Double.nan] {
                    let rejected=ambient.ambientRiderFootPose(actor:actor,library:clips,frame:idle,
                        feet:SIMD3<Double>(feet.position),blend:accepted,at:invalid)
                    check(difference(rejected,cut)<0.00001,"Ambient invalid/expired clock retained rider pose")
                }
                let teleported=ambient.ambientRiderFootPose(actor:actor,library:clips,frame:idle,
                    feet:SIMD3<Double>(feet.position)+SIMD3(5,0,0),blend:accepted,at:10.01)
                check(difference(teleported,cut)<0.00001,"Ambient teleport retained old rider pose")
                // The normal network foot heading already belongs to the
                // sender. Preserve the final vehicle pose in that exact basis,
                // including a deliberately different authoritative heading.
                let peer="original-exit-peer"
                remoteHandoff.observe(id:peer,name:"ped",actor:actor,pose:endpoint,model:car,
                    feet:feet.position,normalExit:true,alive:true,at:10)
                let firstRemote=remoteHandoff.pose(id:peer,name:"ped",actor:actor,library:clips,
                    frame:idle,feet:feet.position,heading:ambientHeading,allow:true,at:10.01)
                let remoteError=zip(before,actor.positions(pose:firstRemote)).map{
                    simd_distance(car*SIMD4($0,1),ambientWorld*SIMD4($1,1))}.max()!
                largestRemoteError=max(largestRemoteError,remoteError)
                check(remoteError<0.005,"Remote human exit changed original world pose or reapplied heading conversion")
                let repeatedRemote=remoteHandoff.pose(id:peer,name:"ped",actor:actor,library:clips,
                    frame:idle,feet:feet.position,heading:ambientHeading,allow:true,at:10.01)
                check(difference(firstRemote,repeatedRemote)<0.00001,"Remote pose query advanced the exit blend")
                let stationary=remoteHandoff.pose(id:peer,name:"ped",actor:actor,library:clips,
                    frame:idle,feet:feet.position,heading:ambientHeading,allow:true,at:10.135)
                let movingRemote=remoteHandoff.pose(id:peer,name:"ped",actor:actor,library:clips,
                    frame:idle,feet:feet.position+SIMD3(0.1,0,0),heading:ambientHeading,allow:true,at:10.135)
                check(difference(stationary,movingRemote)<0.00001,"Remote handoff pulled current authoritative movement back to the car")
                let completedRemote=remoteHandoff.pose(id:peer,name:"ped",actor:actor,library:clips,
                    frame:idle,feet:feet.position,heading:ambientHeading,allow:true,at:10.27)
                check(difference(completedRemote,cut)<0.00001,"Remote human retained an expired vehicle pose")
                let oldRemoteError=zip(before,actor.positions(pose:cut)).map{
                    simd_distance(car*SIMD4($0,1),ambientWorld*SIMD4($1,1))}.max()!
                if oldRemoteError>0.1 {remoteOldCuts+=1}
                remoteHandoffs+=1
                ambientHandoffs+=1
            }
            if difference(first,cut)>0.01 {distinctExitPoses+=1}
            var remaining=jointDifference(first,cut)
            let idleRoot=actor.transform(bone:0,in:cut)!
            var rootRemaining=simd_length(actor.transform(bone:0,in:first)!.columns.3-idleRoot.columns.3)
            for age in [0.0625,0.125,0.1875] {
                let actual=owner.localFootPose(actor:actor,library:clips,frame:idle,at:10+age)
                let queriedAgain=owner.localFootPose(actor:actor,library:clips,frame:idle,at:10+age)
                check(difference(actual,queriedAgain)<0.00001,"A pose query advanced the handoff clock")
                let root=actor.transform(bone:0,in:actual)!
                let rootDistance=simd_length(root.columns.3-idleRoot.columns.3)
                check(rootDistance<=rootRemaining+0.00002,"Visual root moved away from its live foot pose")
                check(owner.camera==feet.position,"Visual root blend moved the checked physical feet")
                rootRemaining=rootDistance
                let next=jointDifference(actual,cut)
                check(next<=remaining+0.00002,"Limb blend moved away from its live foot pose")
                remaining=next
            }
            check(difference(owner.localFootPose(actor:actor,library:clips,frame:idle,at:10.25),cut)<0.00001,"Completed handoff retained old limbs")
            check(owner.ownFootExitBlend==nil,"Completed handoff retained its owner")
        }
    }
}
check(distinctExitPoses>0,"Original exit fixtures did not distinguish a hard cut from a handoff")
check(distinctCivilianCuts==32,"Actual original fixtures did not witness civilian hard cuts")
check(cabinBeforeControls==32,"Original door-closing phases never separated cabin framing from input authority")
for reason in 0..<7 {
    var walker=NativeInstalledCivilianPopulation.Walker(feet:SIMD3(10,20,3),heading:0.7)
    let pose=actor.riderPose(frame:.init(base:"ped/car_getoutl_lhs",time:0.6),library:clips,figurePosition:.zero)
    civilians.beginInstalledCivilianExitBlend(walker:walker,actor:actor,pose:pose,model:matrix_identity_float4x4,library:clips,at:10)
    var target=actor,time=10.01
    switch reason {
    case 0:walker.health=0
    case 1:walker.reaction=1
    case 2:time=9.9
    case 3:time = .nan
    case 4:walker.feet.x+=5
    case 5:target=NativeSkeletalActor(data:rig,vertexCount:Int(CommandLine.arguments[4])!,device:gpu)!
    default:time=10.25
    }
    _=civilians.installedCivilianExitPose(walker:walker,actor:target,blends:idle.blends,library:clips,at:time)
    check(civilians.installedCivilianExitBlends.isEmpty,"Invalid civilian handoff survived case \(reason)")
}
owner.footAnimator=NativeFootAnimation(library:clips,random:{0.5})
owner.primeFootExitAnimation()
check(owner.prepared==1 && owner.footAnimationFrame != nil,"Seat release left an empty frame before the next physics step")
check(owner.footAnimationFrame!.travel == .zero && owner.footAnimationFrame!.shots.isEmpty,"Zero-time handoff advanced movement or weapon markers")
// Forced releases, changed vehicle identity, incompatible tasks, backward time
// and replacement actor objects cannot inherit an old vehicle's limb pose.
for reason in 0..<9 {
    owner.now=10;owner.health=100;owner.driving=false;owner.swimming=false;owner.climb=nil
    owner.ownRiderPrevious=actor.riderPose(frame:.init(base:"ped/car_getoutl_lhs",time:0.6),library:clips,figurePosition:.zero)
    owner.beginFootExitBlend(allow:reason != 0)
    var target=actor,time=10.01
    switch reason {
    case 1:owner.vehicleExitSerial+=1
    case 2:owner.health=0
    case 3:owner.driving=true
    case 4:owner.swimming=true
    case 5:time=9.9
    case 6:target=NativeSkeletalActor(data:rig,vertexCount:Int(CommandLine.arguments[4])!,device:gpu)!
    case 7:owner.climb=1
    case 8:time = .nan
    default:break
    }
    _=owner.localFootPose(actor:target,library:clips,frame:idle,at:time)
    check(owner.ownFootExitBlend==nil,"Invalid handoff survived case \(reason)")
}
print("PASS actual local vehicle-exit handoff: \(checks) assertions, \(distinctExitPoses) player and \(distinctCivilianCuts) traffic endpoints distinguish old hard cuts; largest player world handoff \(largestWorldHandoff)m; 15/30/60/120 Hz, lifecycle and shared-pose integration. No retail/device parity claim.")

check(ambientHandoffs==64 && ambientHardCuts>0,"Original fixtures did not witness a network ROOT interpretation failure")
let compatibilityPose=actor.riderPose(frame:.init(base:"ped/car_getoutl_lhs",time:0.6),library:clips,figurePosition:.zero)
let compatibility=ambient.ambientRiderFootBlend(actor:actor,pose:compatibilityPose,model:matrix_identity_float4x4,
    feet:.zero,heading:0,library:clips,at:10)!
let sameRig=NativeSkeletalActor(data:rig,vertexCount:Int(CommandLine.arguments[4])!,device:gpu)!
let sameA=ambient.ambientRiderFootPose(actor:actor,library:clips,frame:idle,feet:.zero,blend:compatibility,at:10)
let sameB=ambient.ambientRiderFootPose(actor:sameRig,library:clips,frame:idle,feet:.zero,blend:compatibility,at:10)
check(actor.matchesRig(sameRig) && difference(sameA,sameB)<0.00001,"Compatible original actor upload lost the handoff")
var alteredRig=rig
var shiftedRest=Float(bitPattern:u32(200))+0.05
withUnsafeBytes(of:&shiftedRest){alteredRig.replaceSubrange(200..<204,with:$0)}
let wrongRig=NativeSkeletalActor(data:alteredRig,vertexCount:Int(CommandLine.arguments[4])!,device:gpu)!
check(!actor.matchesRig(wrongRig),"Rig-identity rejection fixture remained compatible")
let wrongPose=ambient.ambientRiderFootPose(actor:wrongRig,library:clips,frame:idle,feet:.zero,blend:compatibility,at:10)
let wrongCut=wrongRig.originalPose(blends:idle.blends,library:clips)
check(zip(wrongRig.positions(pose:wrongPose),wrongRig.positions(pose:wrongCut)).allSatisfy{simd_distance($0,$1)<0.00001},"Incompatible actor inherited a rider root")
for invalid in 0..<4 {
    var time=10.0,heading=0.0,feet=SIMD3<Double>.zero,model=matrix_identity_float4x4
    switch invalid {case 0:time = .nan;case 1:heading = .infinity;case 2:feet.x = .nan;default:model.columns.3.x = .nan}
    check(ambient.ambientRiderFootBlend(actor:actor,pose:compatibilityPose,model:model,feet:feet,
        heading:heading,library:clips,at:time)==nil,"Invalid ambient source created a root capture")
}
print("PASS ambient original handoffs=\(ambientHandoffs) oldRawRootWitnesses=\(ambientHardCuts) largestWorldVertexDifference=\(largestAmbientError)m")

var fallenHandoffs=0
for model in [481,468,461,522] {
    let definition=definitions.models[String(model)]!
    check(definition.astride,"Original fall fixture was not an astride vehicle")
    for seat in 0..<min(2,definition.seats.count) {
        for rate in [15,30,60,120] {
            let descriptor=NativeTrafficOccupants.Seat(id:1,generation:2,model:UInt16(model),index:seat,skin:7,dead:false)
            let source=NativeTrafficRiderActor(identity:"original-fall",name:"ped",seat:descriptor,
                actor:actor,definition:definition,library:clips)
            var modelWorld=simd_float4x4(simd_quatf(angle:0.7,axis:SIMD3(0,0,1)))
            modelWorld *= simd_float4x4(simd_quatf(angle:0.12,axis:SIMD3(1,0,0)))
            modelWorld.columns.3=SIMD4(2039,-1606,12,1)
            _=source.update(interval:.init(start:10,end:10,rejection:nil),model:modelWorld,
                origin:Float(definition.origin),input:.init())
            var landed:NativeTrafficRiderActor.Output?
            for index in 1...(12*rate) {
                let begin=10+Double(index-1)/Double(rate),end=10+Double(index)/Double(rate)
                let output=source.update(interval:.init(start:begin,end:end,rejection:nil),model:modelWorld,
                    origin:Float(definition.origin),input:.init(dead:true))!
                if output.down,output.feet != nil {landed=output;break}
            }
            check(landed != nil,"Original astride fall never exported its feet: \(model)/\(seat)")
            let actual=landed!,feet=actual.feet!
            let facing=actor.footHeading(fromRider:feet.heading,library:clips)
            let captured=ambient.ambientRiderFootBlend(actor:actor,pose:actual.pose,model:actual.model,
                feet:SIMD3<Double>(feet.position),heading:Double(facing),library:clips,at:10)
            let shown=ambient.ambientRiderFootPose(actor:actor,library:clips,frame:idle,
                feet:SIMD3<Double>(feet.position),blend:captured,at:10)
            var footWorld=simd_float4x4(simd_quatf(angle:-facing,axis:SIMD3(0,0,1)))
            footWorld.columns.3=SIMD4(feet.position,1)
            let error=zip(actor.positions(pose:actual.pose),actor.positions(pose:shown)).map{
                simd_distance(actual.model*SIMD4($0,1),footWorld*SIMD4($1,1))}.max()!
            largestAmbientError=max(largestAmbientError,error)
            check(captured != nil && error<0.005,"Actual fallen rider changed world root at NPC adoption: \(model)/\(seat)/\(rate), \(error)m")
            fallenHandoffs+=1
        }
    }
}
let expectedFallenHandoffs=[481,468,461,522].reduce(0){$0+4*min(2,definitions.models[String($1)]!.seats.count)}
check(fallenHandoffs==expectedFallenHandoffs && fallenHandoffs>0,"Original bicycle/motorcycle fall coverage was incomplete")
print("PASS actual original astride-fall handoffs=\(fallenHandoffs); total checks=\(checks); largest ambient world-vertex difference=\(largestAmbientError)m")

// Discontinuity and lifecycle rejections use actual original poses/rigs. No
// invalid source may leave a pending capture for the next player frame.
for reason in 0..<18 {
    let handoff=NativeRemoteRiderFootHandoff(),peer="lifetime-peer"
    var model=matrix_identity_float4x4,at=10.01,feet=SIMD3<Float>.zero,target=actor,name="ped",allow=true
    if reason==14 {model.columns.0.x = .nan}
    if reason==15 {model.columns.0 = .zero}
    if reason==16 {model.columns.3.w=2}
    handoff.observe(id:peer,name:"ped",actor:actor,pose:compatibilityPose,model:model,feet:.zero,
        normalExit:reason != 0,alive:reason != 1,at:10)
    switch reason {
    case 2:at=10.5
    case 3:at=9.9
    case 4:at = .nan
    case 5:feet=SIMD3(3,0,0)
    case 6:name="new-skin"
    case 7:target=wrongRig
    case 8:allow=false
    case 9:handoff.reset()
    case 10:handoff.retain([],at:10.01)
    case 11:handoff.remove(peer)
    case 12:handoff.observe(id:peer,name:"ped",actor:actor,pose:compatibilityPose,model:model,feet:.zero,
        normalExit:false,alive:true,at:10.005)
    case 13:handoff.retain([peer],at:9)
    case 17:
        _=handoff.pose(id:peer,name:"ped",actor:actor,library:clips,frame:idle,feet:.zero,heading:0,allow:true,at:10)
        at=10.25
    default:break
    }
    let shown=handoff.pose(id:peer,name:name,actor:target,library:clips,frame:idle,feet:feet,heading:0,allow:allow,at:at)
    let expected=target.originalPose(blends:idle.blends,library:clips)
    check(zip(target.positions(pose:shown),target.positions(pose:expected)).allSatisfy{simd_distance($0,$1)<0.00001},
        "Invalid remote exit capture survived lifecycle case \(reason)")
}
check(remoteHandoffs==64 && remoteOldCuts>0,"Original remote-human cases did not witness the discarded-pose failure")
print("PASS remote human original exit handoffs=\(remoteHandoffs); old hard cuts=\(remoteOldCuts); max world-vertex difference=\(largestRemoteError)m; lifetime rejections18; total checks=\(checks). Live rendered network acceptance remains separate.")
