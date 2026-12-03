// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

@main enum ServerVehicleGate {
    static var checks=0
    static func check(_ condition:Bool,_ message:String) {
        checks+=1;if !condition{fputs("FAIL \(message)\n",stderr);exit(2)}
    }
    static func authored(_ model:Int,plane:Bool)->NativeGroundVehicle.Definition {
        var wheels=[[String:Any]]()
        if !plane {for front in [true,false]{for left in [true,false] {
            wheels.append(["centre":[left ? -0.65:0.65,0.0,front ? 1.0:-1.0],"radius":0.36,"front":front,"left":left])
        }}}
        var row:[String:Any]=["id":model,"solverSupported":true,"kind":plane ? "plane":"car","origin":0.55,
            "table":["mass":1100.0,"turnMass":2600.0,"springs":1.1,"damping":0.12,"traction":0.7,"drag":1.8],
            "wheels":wheels,"chassis":[["kind":"box","centre":[0.0,0,0],"halfExtents":[0.7,0.32,1.3]]],
            "bounds":["box":["min":[-0.7,-1.3,-0.32],"max":[0.7,1.3,0.32]]]]
        if plane {row["flying"]=["thrust":0.2,"moveRes":1.0,"gearUpR":1.0,"turnRes":[1.0,1.0,1.0],"speedRes":[0.0,0.0,0.0]] as [String:Any]}
        return NativeGroundVehicle.Definition(row)!
    }
    static func run(_ definition:NativeGroundVehicle.Definition,model:Int,contactControl:Bool=false) {
        let owner=NativeGroundVehicle()!;owner.installedDrivingCoverage={_ in true}
        owner.setInstalledRoadVehicles([String(model):definition])
        if contactControl {_ = owner.world.addBox(halfExtents:SIMD3(100,0.5,100),position:SIMD3(0,-0.5,0))}
        check(owner.enter(model:String(model),modelPosition:SIMD3(0,0,contactControl ? 3:10000),heading:0.7,
                          pitch:contactControl ? 0:0.25,roll:contactControl ? 0:-0.4),"Actual original/native vehicle admission")
        var input=NativeVehicleDynamics.Input();input.throttle=contactControl ? 0:1
        for _ in 0..<120 {owner.update(delta:1/60,input:input,currentCell:"")}
        if contactControl {check(owner.output?.wheels.contains{$0.counts>0}==true,"Contact control never reached real floor")}
        if model==520 {owner.restoreStreamedFlightKit([0,0,0,0,0,0.4,1])}
        let ids=owner.chassisColliders,body=ids.first.flatMap{owner.world.colliderInfo($0)?.body}!
        let damage=owner.damageController!;damage.state.inflict(137)
        let health=damage.state.health,blade=owner.rotorTurning,engine=owner.rotorScalar,gear=owner.landingGearUp
        let before=owner.world.bodyState(body)!,root=SIMD3<Float>(101,-251,8000)
        owner.world.setVelocities(body,linear:SIMD3(9,-3,14),angular:SIMD3(0.12,0.23,0.34))
        check(owner.setServerPosition(root),"Server root relocation rejected a valid original model")
        let placed=owner.world.bodyState(body)!
        check(owner.chassisColliders==ids && owner.damageController === damage,"Relocation replaced the live body or damage owner")
        check(simd_distance(owner.modelPosition,root)<0.002,"Rotated DFF origin was applied twice or omitted")
        check(placed.rotation==before.rotation && placed.linearVelocity == .zero && placed.angularVelocity == .zero,
              "Relocation changed bank or retained pre-teleport velocity")
        check(damage.state.health==health && owner.rotorTurning==blade && owner.rotorScalar==engine && owner.landingGearUp==gear,
              "Teleport reset damage, engine/propeller spin or landing gear")
        check(owner.wheelAnglesDouble.allSatisfy{$0==0},"Relocation retained the old wheel rotation")
        if definition.flightParameters != nil {check(engine>0 || blade>0,"Aircraft control did not actually spool")}
        let velocity=SIMD3<Float>(9,-3,14),angular=SIMD3<Float>(0.12,0.23,0.34)
        owner.world.setVelocities(body,linear:velocity,angular:angular)
        check(owner.setServerHeading(-.pi/2),"Server heading was not applied")
        let faced=owner.world.bodyState(body)!,up=faced.rotation.act(SIMD3<Float>(0,1,0))
        check(simd_distance(owner.modelPosition,root)<0.002 && simd_distance(up,SIMD3(0,1,0))<0.00001,
              "Heading rotated around the body offset or retained pitch/roll")
        check(faced.linearVelocity==velocity && faced.angularVelocity==angular && owner.chassisColliders==ids,
              "Heading rebuilt the motor or discarded momentum")
        check(owner.damageController === damage && damage.state.health==health && owner.rotorTurning==blade && owner.landingGearUp==gear,
              "Heading reset components or aircraft state")
        let frozen=faced
        check(!owner.setServerPosition(SIMD3(.nan,0,0)) && !owner.setServerHeading(.infinity),"Nonfinite server pose was admitted")
        check(owner.world.bodyState(body)!.position==frozen.position,"Rejected server pose partly changed the physical body")
        let move=SIMD3<Float>(0.2,-0.4,0.6),spin=SIMD3<Float>(0.01,-0.02,0.03)
        check(owner.setServerVelocity(move,angular:false),"Valid server movement was rejected")
        let moved=owner.world.bodyState(body)!
        check(simd_distance(moved.linearVelocity,SIMD3(10,30,20))<0.00001 && moved.angularVelocity==frozen.angularVelocity,
              "Server velocity lost world axes, 50-Hz units or angular momentum")
        check(owner.setServerVelocity(spin,angular:true),"Valid server angular movement was rejected")
        let spun=owner.world.bodyState(body)!
        check(simd_distance(spun.angularVelocity,SIMD3(0.5,1.5,1))<0.00001 && spun.linearVelocity==moved.linearVelocity,
              "Angular velocity used inverse quaternion signs or replaced linear motion")
        check(spun.position==frozen.position && spun.rotation==frozen.rotation && owner.damageController === damage && damage.state.health==health && owner.rotorTurning==blade && owner.landingGearUp==gear,
              "Velocity changed pose, damage or existing motor state")
        check(!owner.setServerVelocity(SIMD3(.greatestFiniteMagnitude,0,0),angular:false) && !owner.setServerVelocity(SIMD3(0,.nan,0),angular:true),
              "Nonfinite/overflowing server velocity was admitted")
        check(owner.world.bodyState(body)!.linearVelocity==spun.linearVelocity,"Rejected velocity partly mutated a live body")
        if contactControl {
            _=owner.setServerPosition(root);input.engineRunning=false;input.throttle=0
            owner.update(delta:1/60,input:input,currentCell:"")
            check(owner.output?.wheels.allSatisfy{$0.counts==0 && $0.compression==1}==true,
                  "Old suspension contacts survived teleport into empty air")
        }
        let projection=RendererWireProjection();projection.groundVehicle=owner
        let origin=Float(definition.configuration.origin)
        let coordinateModel=(400...611).contains(model) ? model:411
        let coordinates=try! NativeSAMPVehicleCoordinates(installedOrigins:[coordinateModel:origin])
        for (h,p,r):(Float,Float,Float) in [(-.pi/2,0,0),(.pi/2,0,0),(0,0.6,-0.4),(1.2,-0.7,2.1)] {
            var pose=owner.world.bodyState(body)!
            pose.rotation=NativeGroundVehicle.rotation(heading:h,pitch:p,roll:r)
            check(owner.world.setBodyState(pose,for:body),"Could not set the actual tilted witness body")
            let wire=projection.legacyVehicleQuaternion!
            let decoded=NativeSAMPProtocol.nativeAngles(wire)
            func angle(_ a:Float,_ b:Float)->Float{atan2(sin(a-b),cos(a-b))}
            check(abs(angle(decoded.heading,h))<0.00001 && abs(decoded.pitch-p)<0.00001 && abs(angle(decoded.roll,r))<0.00001,
                  "Production full-body getter and remote native angles disagree")
            let expected=try! NativeSAMPVehicleCoordinates.rotation(heading:h,pitch:p,roll:r)
            check(min(simd_distance(wire,expected),simd_distance(wire,-expected))<0.00001,
                  "Cached poses and production live body getter disagree")
            let expectedOffset=NativeGroundVehicle.modelOffset(origin:origin,heading:h,pitch:p,roll:r)
            check(simd_distance(try! coordinates.offset(model:coordinateModel,rotation:wire),expectedOffset)<0.00001,
                  "Inverse wire quaternion reversed the original DFF body offset")
            if p==0 && r==0 {
                // Independent known GTAQuat cardinal values: server +90 faces
                // west and stores (sqrt(.5),0,0,-sqrt(.5)), unlike a physical q.
                let expectedZ:Float=h<0 ? -sqrt(0.5):sqrt(0.5)
                check(abs(wire.x-sqrt(0.5))<0.00001 && abs(wire.w-expectedZ)<0.00001 && abs(wire.y)+abs(wire.z)<0.00001,
                      "Live renderer still emits a physical instead of inverse GTA quaternion")
            }
        }
        projection.driving=false
        check(projection.legacyVehicleQuaternion==nil,"Non-driver emitted an owned wire pose")
        projection.driving=true;projection.isPassenger=true
        let passengerVelocity=owner.world.bodyState(body)!.linearVelocity
        projection.receiveLegacyVehicleVelocity(move,angular:false)
        check(owner.world.bodyState(body)!.linearVelocity==passengerVelocity && projection.pendingLegacyVehicleMotion==nil,
              "Passenger took server driver velocity ownership")
        projection.isPassenger=false;owner.exit()
        projection.receiveLegacyVehicleVelocity(move,angular:false)
        projection.receiveLegacyVehicleVelocity(spin,angular:true)
        check(projection.pendingLegacyVehicleMotion?.id=="1","Delayed geometry discarded server motion")
        check(owner.enter(model:String(model),modelPosition:root,heading:0),"Delayed original geometry re-entry failed")
        projection.applyLegacyVehicleMotion()
        check(simd_distance(owner.nativeLinearVelocity,move*50)<0.00001 && simd_distance(owner.nativeAngularVelocity,spin*50)<0.00001 && projection.pendingLegacyVehicleMotion==nil,
              "Ready geometry lost or double-scaled pending server motion")
        owner.exit();projection.receiveLegacyVehicleVelocity(move,angular:false);projection.currentVehicleID="2"
        projection.applyLegacyVehicleMotion()
        check(projection.pendingLegacyVehicleMotion==nil,"Old vehicle motion crossed a replacement driver identity")
        owner.exit();print("PASS server physics model \(model), \(definition.configuration.kind)")
    }
    static func main()throws {
        run(authored(900,plane:false),model:900,contactControl:true)
        run(authored(520,plane:true),model:520)
        if CommandLine.arguments.count>1 {
            let root=URL(fileURLWithPath:CommandLine.arguments[1]),table=try Data(contentsOf:root.appendingPathComponent("handling.cfg"))
            let ide=try Data(contentsOf:root.appendingPathComponent("vehicles.ide"))
            var models=[(411,"infernus","INFERNUS"),(593,"dodo","DODO"),(461,"pcj600","BIKE"),(468,"sanchez","DIRTBIKE")]
            for entry in [(473,"dinghy","DINGHY"),(484,"marquis","MARQUIS")] {
                if FileManager.default.fileExists(atPath:root.appendingPathComponent(entry.1+".dff").path){models.append(entry)}
            }
            for (id,name,key) in models {
                let handling=try NativeOriginalVehicleHandling(table:table,identifier:key)
                let bicycle=[461,468].contains(id) ? try NativeOriginalVehicleHandling.bicycleParameters(table:table,identifier:key):nil
                let flight=id==593 ? try NativeOriginalVehicleHandling.flightParameters(table:table,identifier:key):nil
                let boat=[473,484].contains(id) ? try NativeOriginalVehicleHandling.boatParameters(table:table,identifier:key):nil
                let row=try NativeOriginalCarPhysics.make(ide:ide,dff:Data(contentsOf:root.appendingPathComponent(name+".dff")),handling:handling,
                    modelID:id,bicycleParameters:bicycle,boatParameters:boat,flightParameters:flight)
                run(NativeGroundVehicle.Definition(row)!,model:id)
            }
        }
        print("PASS \(checks) actual server relocation/heading/contact/state-retention checks; optional original models, no app/GPU/retail acceptance")
    }
}
