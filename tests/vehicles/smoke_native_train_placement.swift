// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

@main enum TrainPlacementGate {
    static var checks=0
    static func check(_ condition:Bool,_ message:String) {
        checks+=1
        if !condition {fputs("FAIL \(message)\n",stderr);exit(2)}
    }
    static func authored(_ model:Int,carriages:[Int]=[])->NativeGroundVehicle.Definition {
        NativeGroundVehicle.Definition(["id":model,"solverSupported":true,"kind":"train","origin":2.0,
            "table":["mass":10000.0,"turnMass":20000.0,"lower":-0.1],"wheels":[[String:Any]](),
            "chassis":[["kind":"box","centre":[0.0,1.0,0.0],"halfExtents":[0.8,1.0,3.0]]],
            "bounds":["box":["min":[-0.8,-3.0,-0.5],"max":[0.8,3.0,3.0]]],"carriages":carriages])!
    }
    static func authoredTracks()throws->NativeTrainTracks {
        let rows:[[String:Any]]=[
            ["points":[0.0,0,10, 100,0,10, 100,100,20, 0,100,20],"tram":false],
            ["points":[0.0,0,30, 100,0,30, 100,100,40, 0,100,40],"tram":true]]
        return NativeTrainTracks(data:try JSONSerialization.data(withJSONObject:["lines":rows]))!
    }
    static func run(_ definitions:[String:NativeGroundVehicle.Definition],tracks:NativeTrainTracks,
                    model:String,point:SIMD3<Float>,heading:Float) {
        let owner=NativeGroundVehicle()!
        owner.setInstalledRoadVehicles(definitions);owner.useInstalledTracks(tracks)
        let configuration=definitions[model]!.trainConfiguration!
        let following=configuration.carriages.map{definitions[String($0)]!.trainConfiguration!}
        let expected=NativeTrainDynamics(configuration:configuration,tracks:tracks,
            position:SIMD3<Double>(SwiftRapierWorld.gtaToRapier(point)),heading:-Double(heading),following:following)!.initial
        var source=NativeOtherVehicles.Pose(id:"same-id",code:model,position:point,heading:heading,pitch:0,roll:0)
        func observe(_ delta:Double=0) {
            owner.synchronizeOtherVehicles([source],excluding:nil,near:source.position,delta:delta)
        }
        func aligned(_ message:String) {
            let result=owner.otherVehicle(source.id)!
            check(simd_distance(result.physicalPose.position,expected.position)<0.000001,message+" \(model) position \(result.physicalPose.position) != \(expected.position)")
            check(abs(simd_dot(result.physicalPose.rotation.vector,expected.rotation.vector))>0.999999,message+" rotation")
            check(!result.dynamic,"Stationary train was promoted to generic road forces")
            owner.world.step()
            let colliders=owner.otherVehicleColliders(id:source.id)
            check(!colliders.isEmpty,"Train has no real original chassis")
            let body=colliders.first.flatMap{owner.world.colliderInfo($0)?.body}.flatMap{owner.world.bodyState($0)}!
            check(simd_distance(SIMD3<Double>(body.position),expected.position)<0.001,"Rail model and actual contact body disagree")
        }
        // Rows without an initial legacy marker keep their authoritative pose.
        observe()
        check(owner.otherVehicle(source.id)!.position==point,"Browser/authoritative parked pose was reinterpreted as a train spawn")
        source.railSpawn=true;observe();aligned("Initial legacy rail placement")
        check(simd_distance(SIMD3<Double>(SwiftRapierWorld.gtaToRapier(point)),expected.position)>0.5,
              "Control source did not expose the original buried/raised spawn discrepancy")
        let before=owner.otherVehicle(source.id)!
        let carriages=owner.trainCarriages(id:source.id,model:model,bodyPosition:before.position,heading:before.heading,
            pitch:before.pitch,roll:before.roll,bodyPose:before.physicalPose)
        check(carriages.count==configuration.carriages.count,"Initial locomotive omitted its native consist")
        if [449,537,538].contains(configuration.model) {
            let driver=NativeGroundVehicle()!
            driver.setInstalledRoadVehicles(definitions);driver.useInstalledTracks(tracks)
            driver.installedDrivingCoverage={_ in true}
            check(driver.enter(model:model,modelPosition:before.position,heading:before.heading,bodyPose:before.physicalPose,railPosition:before.railPosition),
                  "Actual local train motor did not admit its parked body")
            check(simd_distance(driver.bodyPosition,before.position)<0.001,"Boarding shifted the train away from its parked rail body")
            check(driver.carriages.count==carriages.count,"Boarding changed the original carriage count")
            for (parked,owned) in zip(carriages,driver.carriages) {
                check(parked.model==owned.model && simd_distance(parked.position,owned.position)<0.001,
                      "Boarding shifted a carriage away from the original parked consist")
            }
            var input=NativeVehicleDynamics.Input();input.engineRunning=false
            driver.update(delta:1/60,input:input,currentCell:"")
            check(simd_distance(driver.bodyPosition,before.position)<0.001,"First motor tick reprojected the curved track chord")
            for _ in 0..<3 {
                driver.parkCurrentVehicle(id:source.id,code:model,health:900,damage:"",work:0)
                let parked=driver.takeOtherVehicle(source.id)!
                check(parked.railPosition != nil,"Local exit discarded its rail distance")
                check(driver.enter(model:model,modelPosition:parked.position,heading:parked.heading,bodyPose:parked.physicalPose,railPosition:parked.railPosition),"Reboarding lost the retained rail state")
                driver.update(delta:1/60,input:input,currentCell:"")
                check(simd_distance(driver.bodyPosition,before.position)<0.001,"Repeated exit/re-entry drifted along the curve")
            }
            input.engineRunning=true;input.throttle=1
            for _ in 0..<120 {driver.update(delta:1/60,input:input,currentCell:"")}
            let movingPosition=driver.bodyPosition
            check(simd_distance(movingPosition,before.position)>0.1,"Rail handoff control did not actually move")
            driver.parkCurrentVehicle(id:source.id,code:model,health:900,damage:"",work:0)
            let moved=driver.takeOtherVehicle(source.id)!
            check(driver.enter(model:model,modelPosition:moved.position,heading:moved.heading,bodyPose:moved.physicalPose,railPosition:moved.railPosition),
                  "Moved train could not transfer its current rail distance")
            input.engineRunning=false;input.throttle=0
            driver.update(delta:1/60,input:input,currentCell:"")
            check(simd_distance(driver.bodyPosition,movingPosition)<0.001,"Moved train restored its obsolete initial rail distance")
            driver.exit()
        }
        source.health=900;source.work=1;observe();aligned("Condition-only snapshot retained rail placement")
        // Occupied poses, including pitch/roll and off-track positions, remain
        // authoritative. Removing the driver must not treat them as new spawns.
        source = .init(id:source.id,code:model,position:point+SIMD3(25,0,4),heading:heading,pitch:0.15,roll:-0.2,occupied:true)
        for _ in 0..<120 {observe(1/60)}
        let driven=owner.otherVehicle(source.id)!
        check(driven.position==source.position,"Driver pose was snapped back onto rails")
        check(abs(driven.pitch-source.pitch)<0.00001 && abs(driven.roll-source.roll)<0.00001,"Driver banking was replaced by track orientation")
        source.occupied=false;observe()
        check(owner.otherVehicle(source.id)!.physicalPose.position==driven.physicalPose.position,"Driver release reanchored a parked train")
        owner.clearOtherVehicles()
        source = .init(id:source.id,code:model,position:point,heading:heading,pitch:0,roll:0,railSpawn:true);observe()
        aligned("New stream reused the same ID without retaining the old driver pose")
        owner.clearOtherVehicles()
        // A missing track/model page never fabricates a rail pose. Admission
        // retries after the actual verified pages are made available.
        let cold=NativeGroundVehicle()!
        cold.setInstalledRoadVehicles([model:definitions[model]!])
        func retry(){cold.synchronizeOtherVehicles([source],excluding:nil,near:point)}
        retry();check(cold.otherVehicle(source.id)!.position==point,"Missing tracks fabricated a train placement")
        cold.useInstalledTracks(tracks);retry()
        if !following.isEmpty {
            check(cold.otherVehicle(source.id)!.position==point,"Missing carriage definitions fabricated consist clearance")
            for id in Set(configuration.carriages){cold.updateInstalledRoadVehicle(definitions[String(id)],model:String(id))}
            retry()
        }
        check(simd_distance(cold.otherVehicle(source.id)!.physicalPose.position,expected.position)<0.000001,"Delayed verified pages did not complete rail placement")
        cold.clearOtherVehicles()
        print("PASS placement model \(model), original/body height \(point.z) -> \(expected.position.y)")
    }
    static func main()throws {
        let definitions=["537":authored(537,carriages:[569,569,569]),"569":authored(569),"449":authored(449)]
        let tracks=try authoredTracks()
        for heading:Float in [0,.pi,-.pi/2] {
            run(definitions,tracks:tracks,model:"537",point:SIMD3(25,0,-5),heading:heading)
        }
        run(definitions,tracks:tracks,model:"449",point:SIMD3(25,0,-5),heading:.pi/2)
        // A retained distance belongs to one exact track and model geometry.
        let donor=NativeTrainDynamics(configuration:definitions["537"]!.trainConfiguration!,tracks:tracks,position:SIMD3(25,10,0),heading:0)!
        let replacement=try authoredTracks()
        for (model,route) in [("449",tracks),("537",replacement)] {
            let config=definitions[model]!.trainConfiguration!,point=SIMD3<Double>(75,30,0)
            let fresh=NativeTrainDynamics(configuration:config,tracks:route,position:point,heading:0)!
            let restored=NativeTrainDynamics(configuration:config,tracks:route,position:point,heading:0,railPosition:donor.railPosition)!
            check(restored.initial.position==fresh.initial.position,"Wrong model/track accepted an obsolete rail distance")
        }
        if CommandLine.arguments.count>1 {
            let root=URL(fileURLWithPath:CommandLine.arguments[1])
            let table=try Data(contentsOf:root.appendingPathComponent("handling.cfg"))
            let ide=try Data(contentsOf:root.appendingPathComponent("vehicles.ide"))
            var owned:[String:NativeGroundVehicle.Definition]=[:]
            for (id,name,identifier) in [(449,"tram","TRAM"),(537,"freight","FREIGHT"),(538,"streak","STREAK"),
                (569,"freiflat","FREIFLAT"),(570,"streakc","CSTREAK"),(590,"freibox","FREIFLAT")] {
                let handling=try NativeOriginalVehicleHandling(table:table,identifier:identifier)
                let row=try NativeOriginalCarPhysics.make(ide:ide,dff:Data(contentsOf:root.appendingPathComponent(name+".dff")),handling:handling,modelID:id)
                owned[String(id)]=NativeGroundVehicle.Definition(row)!
            }
            let original=try NativeTrainTracks(original:(0..<4).map{try Data(contentsOf:root.appendingPathComponent("track-\($0).dat"))})
            for model in ["449","537","538","569","570","590"] {
                let rail=original.lines[model=="449" ? 1:0].points[10]
                let point=SwiftRapierWorld.rapierToGTA(SIMD3<Float>(rail))-SIMD3(0,0,3)
                run(owned,tracks:original,model:model,point:point,heading:-.pi/2)
            }
            let lowWire=SIMD3<Float>(1725.12,-1953.81,13.55)
            let origin=Float(owned["537"]!.configuration.origin)
            run(owned,tracks:original,model:"537",point:lowWire-SIMD3(0,0,origin),heading:-.pi/2)
        }
        print("PASS \(checks) actual rail admission/contact/ownership checks; optional original models and tracks, no retail or rendered acceptance")
    }
}
