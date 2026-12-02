// SPDX-License-Identifier: AGPL-3.0-only
// Authored force/control cases. No original handling tables or game assets.
import Foundation
import simd

@main enum VehiclePowerGate {
    static var checks = 0
    static func check(_ condition: Bool, _ message: String) {
        checks += 1
        precondition(condition, message)
    }
    static func body() -> NativeVehicleDynamics.BodyState {
        .init(position:SIMD3(0,20,0),rotation:simd_quatd(angle:0,axis:SIMD3(0,1,0)),
              linearVelocity:SIMD3(2,0,-10),angularVelocity:SIMD3(0,0.2,0))
    }
    static func forces() -> NativeVehicleForces {
        .init(move:SIMD3(0,0,-0.2),turn:.zero,right:SIMD3(1,0,0),forward:SIMD3(0,0,-1),
              up:SIMD3(0,1,0),middle:.zero,place:SIMD3(0,100,0),
              quaternion:simd_quatd(angle:0,axis:SIMD3(0,1,0)),mass:1000,turnMass:1500,wheels:0)
    }
    static func main() throws {
        let table=NativeVehicleDynamics.Table(model:400,values:[:])
        let config=NativeVehicleDynamics.Configuration(table:table,origin:0,wheels:[])
        let parameters=NativeFlightDynamics.Parameters(["thrust":2.0,"moveRes":1.0,"gearUpR":1.0,
            "turnRes":[1.0,1.0,1.0],"speedRes":[0.0,0.0,0.0]])!
        for rate in [15.0,30,50,60,120] {
            let delta=1/rate
            let motor=NativeVehicleDynamics(configuration:config,random:{0.37})!
            var input=NativeVehicleDynamics.Input();input.throttle=1;input.engineRunning=false
            let state=body()
            let off=motor.step(delta:delta,input:input,body:state){_,_,_ in nil}
            check(off.gas==0,"Unpowered car retained accelerator torque")
            check(off.linearVelocity.z < -5 && off.linearVelocity.x > 1,"Engine OFF froze momentum")
            check(off.linearVelocity.y < 0,"Engine OFF froze gravity")
            check(off.angularVelocity.y != 0,"Engine OFF froze body rotation")
            for _ in 0..<120 {
                check(motor.stepTransmission(delta:delta,throttle:1,speed:0,contacts:4)==0,"Engine OFF produced transmission force")
            }
            check(motor.boostForce(throttle:1,contacts:4,delta:delta)==0,"Engine OFF retained boost force")
            input.engineRunning=true
            _=motor.step(delta:delta,input:input,body:state){_,_,_ in nil}
            let resumed=(0..<120).map{_ in motor.stepTransmission(delta:delta,throttle:1,speed:0,contacts:4)}
            check(resumed.contains{$0>0},"Engine ON could not resume propulsion")
            check(motor.boostForce(throttle:1,contacts:4,delta:delta)>0,"Engine ON retained its old power cut")
            input.engineRunning=false;input.pedals=SIMD2(1,0.8)
            let braking=motor.step(delta:delta,input:input,body:state){_,_,_ in nil}
            check(braking.gas==0 && braking.brake>0,"Engine OFF disabled the independent brake input")
            let gated=NativeVehicleInputOwnership.gated(input,enabled:false)
            check(!gated.engineRunning && gated.handbrake,"Control handoff changed engine authority")
            for pedalled in [false,true] {
                let bike=NativeBikeDynamics(configuration:.init(table:table,origin:0,
                    front:.init(at:SIMD3(0,1,0),radius:0.3),rear:.init(at:SIMD3(0,-1,0),radius:0.3),
                    parameters:["desLean":0.9,"maxLean":0.5],pedalled:pedalled),random:{0.37})!
                input=NativeVehicleDynamics.Input();input.throttle=1;input.engineRunning=false
                let rolling=bike.step(delta:delta,input:input,body:state){_,_,_ in nil}
                check(rolling.gas.isFinite && (pedalled ? rolling.gas>0:rolling.gas==0),"Motor power and human pedalling have the same off policy")
                check(rolling.linearVelocity.y<0 && rolling.linearVelocity.z < -5,"Unpowered bike lost gravity or momentum")
            }
            let boatParameters=NativeVehicleBuoyancy.Parameters(["moveRes":[1.0,1.0,1.0],"turnRes":[1.0,1.0,1.0]])!
            func boat()->NativeVehicleBuoyancy {
                let v=NativeVehicleBuoyancy(table:.init(model:473,values:[:]),minimum:SIMD3(-1,-2,-1),
                    maximum:SIMD3(1,2,1),parameters:boatParameters)!
                v.waterLevel={_ in 100};return v
            }
            let offBoat=boat(),neutralBoat=boat(),poweredBoat=boat()
            let offHull=forces(),neutralHull=forces(),poweredHull=forces()
            input=NativeVehicleDynamics.Input();input.throttle=1;input.engineRunning=false
            offBoat.step(offHull,input:input,step:50*delta,wheels:0)
            input.engineRunning=true;input.throttle=0
            neutralBoat.step(neutralHull,input:input,step:50*delta,wheels:0)
            input.throttle=1;poweredBoat.step(poweredHull,input:input,step:50*delta,wheels:0)
            check(offBoat.touching && offHull.move.y>0,"Engine OFF disabled boat buoyancy")
            check(offBoat.gas==0 && simd_distance(offHull.move,neutralHull.move)<1e-12,"Unpowered boat retained propeller thrust or changed passive water forces")
            check(poweredHull.move.z<offHull.move.z,"Powered boat did not resume propeller thrust")
            for jets in [false,true] {
                let powered=NativeFlightDynamics(parameters:parameters,kind:"plane",rearExtent:-1,jets:jets)
                let idle=NativeFlightDynamics(parameters:parameters,kind:"plane",rearExtent:-1,jets:jets)
                if jets {powered.restoreNozzle(0);idle.restoreNozzle(0)}
                let moving=forces(),coasting=forces()
                input=NativeVehicleDynamics.Input();input.throttle=1
                powered.step(moving,input:input,step:50*delta)
                input.engineRunning=false
                idle.step(coasting,input:input,step:50*delta)
                check(moving.move.z < coasting.move.z,"Plane/jet did not distinguish powered thrust")
                check(abs(coasting.move.z + 0.2)<1e-12,"Unpowered plane/jet created forward thrust or stopped coasting")
                check(idle.throttle==0,"Unpowered aircraft retained engine throttle")
            }
            let helicopter=NativeFlightDynamics(parameters:parameters,kind:"heli",rearExtent:-1)
            helicopter.setTurning(0.22)
            input=NativeVehicleDynamics.Input();input.throttle=1;input.engineRunning=false
            helicopter.step(forces(),input:input,step:50*delta)
            check(helicopter.turning>=0 && helicopter.turning<0.22,"Helicopter rotor did not wind down")
            let tracks=NativeTrainTracks(data:try JSONSerialization.data(withJSONObject:["lines":[["points":[0,0,0,0,1000,0,1000,1000,0,1000,0,0]]]]))!
            let trainConfig=NativeTrainDynamics.Configuration(model:537,origin:0,lower:0,
                minimum:SIMD3(-1,-5,-1),maximum:SIMD3(1,5,1))
            func train()->NativeTrainDynamics {
                NativeTrainDynamics(configuration:trainConfig,tracks:tracks,position:SIMD3(0,0,-500),heading:0)!
            }
            for direction in [-1.0,1.0] {
                let rolling=train(),braking=train(),idle=train()
                for _ in 0..<Int(rate) {
                    _=rolling.step(delta:delta,throttle:direction,handbrake:false)
                    _=braking.step(delta:delta,throttle:direction,handbrake:false)
                    _=idle.step(delta:delta,throttle:direction,handbrake:false,engineRunning:false)
                }
                check(idle.speed==0,"Unpowered stationary train produced drive force")
                let before=abs(rolling.speed)
                _=rolling.step(delta:delta,throttle:direction,handbrake:false,engineRunning:false)
                _=braking.step(delta:delta,throttle:-direction,handbrake:false,engineRunning:false)
                check(abs(rolling.speed)>0 && abs(rolling.speed)<before,"Engine OFF train lost coasting or kept accelerating")
                check(abs(braking.speed)<abs(rolling.speed),"Engine OFF disabled the signed train service brake")
                for _ in 0..<Int(rate)*2 {
                    _=braking.step(delta:delta,throttle:-direction,handbrake:false,engineRunning:false)
                }
                check(braking.speed==0,"Unpowered train service brake did not reach zero or began reverse drive")
                _=braking.step(delta:delta,throttle:-direction,handbrake:false,engineRunning:true)
                check(braking.speed*direction<0,"Train did not resume reverse drive after engine restart")
            }
        }
        typealias D=NativeVehicleAudioDynamics
        let engine=D.Layer(name:"idle",sound:"authored-engine",rate:1,gain:1)
        let passive=["tyres","flat","track","brake","horn","siren"].map{D.Layer(name:$0,sound:"authored-"+$0,rate:1,gain:1)}
        let plan=D.Plan(layers:D.engineLayers([engine])+passive,retain:["fall"])
        let stopped=plan.engine(running:false)
        check(stopped.layers.map(\.name)==passive.map(\.name),"Engine OFF removed passive or electrical sound owners")
        check(stopped.retain.isEmpty,"A stopped engine retained an old motor tail")
        check(plan.engine(running:true).layers.count==7,"Engine ON lost normal sound layers")
        let train=D.engineLayers([engine,D.Layer(name:"track",sound:"authored-track",rate:1,gain:1)],named:["idle"])
        check(D.Plan(layers:train).engine(running:false).layers.map(\.name)==["track"],"Train engine OFF removed track sound")
        print("PASS engine authority: \(checks) actual force/clock/audio checks at five rates; authored data, no App or retail claim")
    }
}
