import Foundation
import simd

/// Normalized aircraft forces in Rapier's Y-up axes. PC aerodynamic corrections
/// use the immutable handling values; rotor/nozzle controls retain their owner.
final class NativeFlightDynamics {
    typealias V=SIMD3<Double>
    struct Environment {
        /// PC wind uses the same normalized per-tick units as body velocity.
        /// Mission ownership suppresses air-relative velocity, but the PC
        /// helicopter's wind-tilted recovery axis still uses the shared wind.
        let wind:V
        let missionVehicle:Bool
        init(wind:V = .zero,missionVehicle:Bool = true) {
            self.wind=wind.x.isFinite && wind.y.isFinite && wind.z.isFinite ? wind:.zero
            self.missionVehicle=missionVehicle
        }
        static func originalGTA(_ wind:V,missionVehicle:Bool)->Self {
            .init(wind:V(wind.x,wind.z,-wind.y),missionVehicle:missionVehicle)
        }
        func airVelocity(_ movement:V,multiplier:Double)->V {
            missionVehicle ? movement:movement-wind*multiplier
        }
        func recoveryUp(multiplier:Double)->V {
            let tilted=V(0,1,0)+wind*multiplier
            return simd_length_squared(tilted)>1e-12 ? simd_normalize(tilted):V(0,1,0)
        }
    }
    var environment=Environment()
    struct Parameters {
        let thrust:Double,thrustFallOff:Double,yaw:Double,yawStab:Double,sideSlip:Double
        var roll:Double,rollStab:Double,pitch:Double,pitchStab:Double,formLift:Double,attackLift:Double
        let gearUpR:Double,gearDownL:Double,windMult:Double,moveRes:Double
        var turnRes:[Double],speedRes:[Double]
        init?(_ values:[String:Any]) {
            func n(_ key:String)->Double { (values[key] as? NSNumber)?.doubleValue ?? 0 }
            guard let turnRes=values["turnRes"] as? [Double],turnRes.count==3,
                  let speedRes=values["speedRes"] as? [Double],speedRes.count==3 else { return nil }
            thrust=n("thrust");thrustFallOff=n("thrustFallOff");yaw=n("yaw");yawStab=n("yawStab");sideSlip=n("sideSlip")
            roll=n("roll");rollStab=n("rollStab");pitch=n("pitch");pitchStab=n("pitchStab");formLift=n("formLift");attackLift=n("attackLift")
            gearUpR=n("gearUpR");gearDownL=n("gearDownL");windMult=n("windMult");moveRes=n("moveRes")
            self.turnRes=turnRes;self.speedRes=speedRes
        }
    }
    let kind:String
    let parameters:Parameters
    let jets:Bool
    let hover:Bool
    let rearExtent:Double
    let remoteControlled:Bool
    private(set) var rotor=0.0
    private(set) var gearUp=false
    private(set) var nozzle=0.0
    private(set) var throttle=0.0
    private var propeller=0.0,pitchInput=0.0,rollInput=0.0,yawInput=0.0
    private var engineRunning = true
    var turning:Double { kind=="heli" ? rotor:propeller }
    var drag:Double { kind=="plane" && gearUp ? parameters.gearUpR:1 }
    init(parameters:Parameters,kind:String,rearExtent:Double,jets:Bool=false,hover:Bool=false,model:Int?=nil) {
        self.parameters=parameters;self.kind=kind;self.rearExtent=rearExtent;self.jets=jets;self.hover=hover
        remoteControlled = model.map { [464,465,501].contains($0) } ?? false
        nozzle=jets ? 5000:0
    }
    /// PC HeightAboveCeiling includes a discontinuous RC range. Keep it explicit
    /// rather than applying the ordinary aircraft limit to the small RC models.
    static func heightAboveCeiling(_ altitude:Double,remoteControlled:Bool)->Double {
        if remoteControlled {
            return (altitude>=500 && altitude<950) || altitude>=1500 ? altitude-500 : -1
        }
        return altitude<800 ? -1 : altitude-800
    }
    func setGear(_ value:Bool) { gearUp=value }
    func restoreNozzle(_ value: Double) {
        guard jets, value.isFinite, (0...5000).contains(value) else { return }
        nozzle = value
    }
    func setTurning(_ value:Double) {
        if kind=="heli" { rotor=Self.clamp(value,0,0.22) }
        else { propeller=Self.clamp(value,0,0.34) }
    }
    private static func clamp(_ v:Double,_ low:Double,_ high:Double)->Double { min(high,max(low,v)) }
    private func stopTurning(_ amount:Double,_ step:Double)->Double {
        Self.stoppedTurning(kind:kind,amount:amount,ticks:step)
    }
    /// Original89888.s2 is shared by a physical aircraft and its demoted
    /// parked visual state. Ticks are normalized50Hz steps, not seconds.
    static func stoppedTurning(kind:String,amount:Double,ticks:Double)->Double {
        if kind=="heli" { return max(0,min(amount,0.22)-0.00055*ticks) }
        let limited=min(amount,0.34);return max(0,limited-(limited>0.18 ? 0.003:0.001)*ticks)
    }
    private func dampAxes(_ body:NativeVehicleForces,_ step:Double,_ speed:Double,_ values:Parameters) {
        let axes=[body.right,body.forward,body.up], components=axes.map { simd_dot(body.turn,$0) }
        body.turn = .zero
        for index in 0..<3 {
            let component=components[index],resistance=values.speedRes[index],decay=pow(values.turnRes[index],step)
            let damped:Double
            if resistance<=0 { damped=component*pow(decay,speed) }
            else { damped=component+(pow(decay/(component*component*resistance+1),step)*component-component)*speed }
            body.turn += axes[index]*damped
        }
        let moveLength=simd_length(body.move),turnLength=simd_length(body.turn)
        if moveLength>1.5 { body.move *= 1.5/moveLength }
        if turnLength>0.2 { body.turn *= 0.2/turnLength }
    }
    private func helicopter(_ body:NativeVehicleForces,_ input:NativeVehicleDynamics.Input,_ step:Double,direction:V?=nil) {
        let e=parameters
        let air=environment.airVelocity(body.move,multiplier:e.windMult)
        var controls=e
        if direction != nil {
            controls.pitch=0.001;controls.roll=0.001;controls.formLift=0.5;controls.attackLift=0.001
            controls.turnRes=[0.992,0.992,0.992];controls.speedRes=[2,2,7]
        }
        body.move *= pow(e.moveRes,step)
        let thrustDirection=direction ?? body.up
        var speed=simd_dot(air,thrustDirection);if speed>0 { speed *= 2 }
        body.move.y += (0.5-body.move.y)*0.008*step
        var power=Self.clamp(input.throttle,-1,1)*e.thrust+0.45-speed*e.thrustFallOff
        let ceiling=Self.heightAboveCeiling(body.place.y,remoteControlled:remoteControlled)
        if ceiling>0 { power *= 10/(ceiling+10) }
        body.move += thrustDirection*(0.008*power*step)
        let recoveryUp=environment.recoveryUp(multiplier:e.windMult)
        func attitude(_ axis:V)->Double {
            body.up.y>0 ? Self.clamp(simd_dot(recoveryUp,axis),-controls.formLift,controls.formLift) : axis.y<0 ? -controls.formLift:controls.formLift
        }
        body.torque(body.up,-attitude(body.right)*controls.attackLift*step,at:body.right)
        body.torque(body.up,-attitude(body.forward)*controls.attackLift*step,at:body.forward)
        let pitch=Self.clamp(input.pitch,-1,1),roll=Self.clamp(input.roll,-1,1),yaw=Self.clamp(input.yaw,-1,1)
        body.torque(body.up,pitch*controls.pitch*step,at:body.forward)
        body.torque(body.up,-roll*controls.roll*step,at:body.right)
        let side = -simd_dot(air,body.right),signedSquared=side*abs(side)
        body.move += body.right*(e.sideSlip*signedSquared*step)
        body.torque(body.right,(e.yawStab*signedSquared+e.yaw*yaw)*step,at:-body.forward)
        body.torque(body.forward,yaw*e.yaw*step,at:body.right)
        dampAxes(body,step,remoteControlled ? 1:simd_length(body.move)+1,controls)
    }
    private func plane(_ body:NativeVehicleForces,_ input:NativeVehicleDynamics.Input,_ step:Double,direction:V?=nil) {
        let e=parameters
        // All aerodynamic projections sample the same pre-thrust air velocity.
        // Tail stabilization separately samples the current rotating body.
        let air=environment.airVelocity(body.move,multiplier:e.windMult)
        var roll=Self.clamp(input.roll,-1,1),pitch = -Self.clamp(input.pitch,-1,1)
        let angle=atan2(-pitch,roll),quarter=Double.pi/4
        var square=1.0
        if roll != 0 || pitch != 0 {
            if angle>(-quarter) && angle<=quarter { square=1/cos(angle) }
            else if angle>quarter && angle<=3*quarter { square=1/cos(angle-Double.pi/2) }
            else if angle>3*quarter { square=1/cos(angle-Double.pi) }
            else if angle<=(-3*quarter) { square=1/cos(angle+Double.pi) }
            else { square=1/cos(angle+Double.pi/2) }
        }
        roll *= square;pitch *= square
        let yaw=Self.clamp(input.yaw,-1,1),speed=simd_dot(air,body.forward),throttle=Self.clamp(input.throttle,-1,1)
        if remoteControlled { body.move.y += 0.004*step }
        let ground=throttle<=0 && (hover || body.wheels>0)
        var power:Double
        if ground {
            power=throttle != 0 && simd_dot(body.forward,body.move)<0.02 ? min(throttle-7.76*speed,0)*e.thrust:0
        } else {
            power=(hover ? throttle:(1+throttle)*0.5)*e.thrust
            if speed>0 && e.thrustFallOff<1 {
                let falloff=e.thrustFallOff
                power *= max(0,1-(falloff<0 ? 3*pow(speed+falloff,2):0.65*pow(speed-falloff,2)))
            }
        }
        if !engineRunning { power = 0 }
        body.move += (direction ?? body.forward)*(0.008*power*step)
        let side = -simd_dot(air,body.right)
        body.move += body.right*(e.sideSlip*side*abs(side)*step)
        let rear=body.forward*rearExtent,tailSpeed=body.speed(at:rear),tailSide = -simd_dot(tailSpeed,body.right)
        let steeringSpeed=hover ? (speed>0 ? max(speed,power):min(speed,power)):speed
        let yawImpulse:Double = (e.yawStab*tailSide*abs(tailSide)+e.yaw*yaw*steeringSpeed)*body.turnMass*step
        body.pushTurn(body.right*yawImpulse,at:rear+body.middle)
        body.torque(body.right,roll*e.roll*speed*step,at:body.up)
        var horizon=V(-body.forward.z,0,body.forward.x);if body.up.y<=0 { horizon = -horizon }
        let stabilization=e.rollStab*(body.right.y>0 ? -1.0:1)*(1-simd_dot(body.right,horizon))*(1-abs(body.forward.y))*0.5
        body.torque(body.right,stabilization*step,at:body.up)
        let tailVertical = -simd_dot(tailSpeed,body.up)
        let pitchImpulse:Double = (e.pitchStab*tailVertical*abs(tailVertical)+e.pitch*pitch*speed)*body.turnMass*step
        body.pushTurn(body.up*pitchImpulse,at:rear+body.middle)
        let vertical=simd_dot(air,body.up)/max(0.01,simd_length(air))
        var form=e.formLift
        if remoteControlled {
            if speed*speed*form>0.004 { form=0.004/(speed*speed) }
        } else if kind=="plane" && !gearUp { form *= e.gearDownL }
        let attack = -asin(Self.clamp(vertical,-1,1))
        var lift=(form+e.attackLift*attack)*speed*speed*step
        let gravity=0.008*step,ceiling=Self.heightAboveCeiling(body.place.y,remoteControlled:remoteControlled)
        if lift>gravity && ceiling>0 { lift=max(0,1-ceiling*0.02)*gravity }
        body.move += body.up*lift
        dampAxes(body,step,(remoteControlled ? 6:2)*simd_length(body.move),e)
    }
    func step(_ body:NativeVehicleForces,input:NativeVehicleDynamics.Input,step:Double) {
        guard step.isFinite,step>0 else { return }
        engineRunning = input.engineRunning
        if jets { nozzle=Self.clamp(nozzle+input.jets*25*step,0,5000) }
        throttle=input.nobody || !engineRunning ? 0:Self.clamp(input.throttle,-1,1)
        if kind=="heli" {
            // CHeli owns direct steering input. CPlane keeps its caller slew,
            // including Hydra while its nozzles select helicopter-like forces.
            pitchInput=Self.clamp(input.pitch,-1,1)
            rollInput=Self.clamp(input.roll,-1,1)
            yawInput=Self.clamp(input.yaw,-1,1)
        } else {
            let share=min(1,0.2*step)
            pitchInput += (Self.clamp(input.pitch,-1,1)-pitchInput)*share
            rollInput += (Self.clamp(input.roll,-1,1)-rollInput)*share
            yawInput += (Self.clamp(input.yaw,-1,1)-yawInput)*share
        }
        var controls=input;controls.pitch=pitchInput;controls.roll=rollInput;controls.yaw=yawInput
        if !engineRunning { controls.throttle = 0 }
        if jets {
            let target=input.nobody || !engineRunning ? 0:0.22*(0.45+0.55*max(0,controls.throttle))
            rotor += Self.clamp(target-rotor,-0.004*step,0.004*step)
            if input.nobody { propeller=stopTurning(propeller,step);return }
            if !engineRunning {
                propeller=stopTurning(propeller,step)
                if nozzle<=3000 {
                    let angle=nozzle/5000*(Double.pi/2),direction=body.up*sin(angle)+body.forward*cos(angle)
                    plane(body,controls,step,direction:direction)
                }
                return
            }
            let gas=Self.clamp(controls.throttle,-1,1)
            propeller += (0.18+gas*(gas>0 ? 0.34-0.18:0.18-0.05)-propeller)*min(1,0.01*step)
            let angle=nozzle/5000*(Double.pi/2),direction=body.up*sin(angle)+body.forward*cos(angle)
            if nozzle>3000 { helicopter(body,controls,step,direction:direction) }
            else { plane(body,controls,step,direction:direction) }
        } else if kind=="heli" {
            if input.nobody || !engineRunning { rotor=stopTurning(rotor,step);return }
            if rotor<0.22 { rotor=min(0.22,rotor+0.001*step) }
            let moving=abs(body.move.x)>0.02 || abs(body.move.y)>0.02 || abs(body.move.z)>0.02
            if rotor>0.15 && (body.wheels<4 || controls.throttle>0 || moving) { helicopter(body,controls,step) }
        } else {
            let target=engineRunning ? 0.22*(0.45+0.55*max(0,controls.throttle)):0
            rotor += Self.clamp(target-rotor,-0.004*step,0.004*step)
            let gas=Self.clamp(controls.throttle,-1,1)
            if input.nobody || !engineRunning { propeller=stopTurning(propeller,step) }
            else { propeller += (0.18+gas*(gas>0 ? 0.34-0.18:0.18-0.05)-propeller)*min(1,0.01*step) }
            plane(body,controls,step)
        }
    }
}
