import Foundation

/// Original passenger drive-by association names. Selection uses camera
/// direction in vehicle space; it does not change seat or vehicle ownership.
enum NativeDriveByResources {
    enum Family:String,CaseIterable {case car="drivebys",bike="bike_dbz",policeBike="cop_dvbyz",quad="quad_dbz"}
    enum Side: String {
        case left, right

        func forward(vehicleHeading: Double) -> SIMD3<Double> {
            let sign = self == .left ? -1.0 : 1.0
            return SIMD3(cos(vehicleHeading) * sign, -sin(vehicleHeading) * sign, 0)
        }
    }

    static func permitsDriverWeapon(_ weapon: Int) -> Bool {
        [28, 29, 32].contains(weapon)
    }
    /// Driver associations belong to PED, separate from passenger DRIVEBYS.
    static func driverClip(low:Bool,side:Side)->String {
        "ped/driveby" + (low ? "l":"") + (side == .left ? "_l":"_r")
    }
    static func driverSide(keys:UInt16)->Side? {
        guard keys&512==0 else{return nil}
        switch keys&(64|256) {case 256:return .left;case 64:return .right;default:return nil}
    }
    static let clips:[String:[String]] = [
        "drivebys":["gang_drivebylhs","gang_drivebytop_lhs","gang_drivebylhs_fwd","gang_drivebylhs_bwd",
                    "gang_drivebyrhs","gang_drivebytop_rhs","gang_drivebyrhs_fwd","gang_drivebyrhs_bwd"],
        "bike_dbz":["pass_driveby_lhs","pass_driveby_rhs","pass_driveby_fwd","pass_driveby_bwd"],
        "cop_dvbyz":["cop_dvby_l","cop_dvby_r","cop_dvby_ft","cop_dvby_b"],
        "quad_dbz":["pass_driveby_lhs","pass_driveby_rhs","pass_driveby_fwd","pass_driveby_bwd"]
    ]
    static var requiredClips:[String] {
        clips.keys.sorted().flatMap { group in clips[group]!.map { group+"/"+$0 } }
    }
    static func clip(family:Family,seatSide:Int,vehicleHeading:Double,cameraFront:SIMD3<Double>)->String? {
        guard (-1...1).contains(seatSide),(family != .car || seatSide != 0),vehicleHeading.isFinite,
              cameraFront.x.isFinite,cameraFront.y.isFinite,cameraFront.z.isFinite,
              hypot(cameraFront.x,cameraFront.y)>0.00001 else{return nil}
        // Native headings are positive toward +X; the PC heading is opposite.
        let relative=vehicleHeading-atan2(cameraFront.x,cameraFront.y)
        let angle=atan2(sin(relative),cos(relative))+Double.pi/4
        let wrapped=angle<0 ? angle+2*Double.pi:angle
        let direction=Int(floor(wrapped/(Double.pi/2)))%4 // front,left,back,right
        let index:Int
        if family == .car {
            index = seatSide>0 ? [6,5,7,4][direction]:[2,0,3,1][direction]
        } else {index=[2,0,3,1][direction]}
        return family.rawValue+"/"+clips[family.rawValue]![index]
    }
    /// PC CanPedLeanOut checks handling's vehicle animation number before
    /// subtype. These numbers share names with unrelated weapon groups in
    /// the original enum; they are vehicle handling values here.
    static func permitsLeanOut(kind:String,animationGroup:Int?,seat:Int)->Bool {
        guard (0...63).contains(seat) else{return false}
        if animationGroup == 13 {return seat<2}
        if let animationGroup,(14...18).contains(animationGroup){return false}
        return ["car","bike","bicycle"].contains(kind)
    }
}


struct NativeRiderDefinitions: Decodable {
    struct Group:Decodable {
        var open:[String],openRear:[String],getIn:[String],getInRear:[String],pullOut:[String]
        var closeIn:[String],closeInRear:[String],getOut:[String],getOutRear:[String],closeOut:[String],closeOutRear:[String]
        var getInTime:Double,getOutTime:Double
        var doorOpenOut:[Double],doorCloseIn:[Double],doorOpenIn:[Double],doorCloseOut:[Double]
        var special:Int
        var shuffle:String
        var fallOff:[String?]?=nil
        var jacked:[String?]?=nil
    }
    struct DriverEjection {
        let clip:String,opening:Double,length:Double
        let start:SIMD3<Double>,ground:Double

        init?(definition:NativeRiderDefinitions.Definition,side:Int,doorOpen:Bool,
              duration:(String)->Double?,root:(String,Double)->SIMD3<Double>) {
            guard !definition.astride,definition.afloat != true,
                  let seat=definition.seats.first,let at=seat.position,
                  let group=definition.group,let choices=group.jacked else{return nil}
            let index=(seat.side==0 ? side:seat.side)<0 ? 0:1
            func available(_ paths:[String?])->(String,Double)? {
                for i in [index,1-index] where paths.indices.contains(i) {
                    guard let name=paths[i]?.replacingOccurrences(of:":",with:"/"),
                          let value=duration(name),value.isFinite,value>0 else{continue}
                    return (name,value)
                }
                return nil
            }
            guard let pulled=available(choices) else{return nil}
            clip=pulled.0;length=pulled.1
            opening=seat.opens && !doorOpen && group.special&64==0 ? available(group.open)?.1 ?? 0:0
            start=SIMD3<Double>(at)-root(clip,0)
            ground=1-definition.origin
        }
        func sample(at elapsed:Double)->(time:Double,anchor:SIMD3<Float>,blend:Double)? {
            guard elapsed.isFinite,elapsed>=opening else{return nil}
            let time=min(length,elapsed-opening),end=min(length,1.7),begin=max(0,end-0.5)
            func smooth(_ x:Double)->Double {
                let t=min(1,max(0,x));return t*t*(3-2*t)
            }
            var at=start
            at.z+=(ground-start.z)*smooth((time-begin)/(end-begin))
            return (time,SIMD3<Float>(at),smooth(time/0.25))
        }
    }
    struct Seat: Decodable {
        var at: [Float]
        var side: Int
        var rear: Bool
        var opens: Bool
        var door: Int?
        var via: [Float]?
        var shift: [Float]?
        var turn: Double?
        var position: SIMD3<Float>? {
            guard at.count == 3 else { return nil }
            var value = SIMD3(at[0],at[1],at[2])
            if let shift,shift.count == 3 { value += SIMD3(shift[0],shift[1],shift[2]) }
            return value
        }
    }
    struct Definition: Decodable {
        var model: String
        var astride: Bool
        var clips: [String:String]
        var seats: [Seat]
        var origin: Double
        var bike: [String:Double]?
        var afloat:Bool?
        var group:Group?
        var astrideKind:String?=nil
        var originalVehicleAnimationGroup:Int?=nil
        func configuration(seat: Int = 0) -> NativeRiderAnimation.Configuration {
            NativeRiderAnimation.Configuration(astride:astride,clips:clips,passenger:seat>0,side:seats.indices.contains(seat) ? seats[seat].side:-1)
        }
        /// Resource lookup keeps the seat's side first and admits the opposite
        /// side only when its requested clip is absent. Missing optional clips
        /// do not acquire a generic replacement animation.
        func fallOffClip(seat:Int=0,side:Int = -1,contains:(String)->Bool)->String? {
            guard astride,seats.indices.contains(seat),let choices=group?.fallOff else{return nil}
            let direction=seats[seat].side==0 ? side:seats[seat].side
            let first=direction<0 ? 0:1
            for index in [first,1-first] where choices.indices.contains(index) {
                guard let raw=choices[index],!raw.isEmpty else{continue}
                let name=raw.replacingOccurrences(of:":",with:"/")
                if contains(name){return name}
            }
            return nil
        }
        func hitClip(contains:(String)->Bool)->String? {
            guard astride else{return nil}
            // Older prepared catalogs retain the original family but omit
            // the optional flat hit role. Reuse that declared family without
            // reimporting the game or inventing a model-to-family table.
            let family=astrideKind.map{kind in "\(kind)/\(kind == "wayfarer" ? "wf":kind)_hit"}
            guard let raw=clips["hit"] ?? family,!raw.isEmpty else{return nil}
            let name=raw.replacingOccurrences(of:":",with:"/")
            return contains(name) ? name:nil
        }
    }
    var models: [String:Definition]
}

/// Seated public bA.es/ec clip selection and state; root/figure anchoring is
/// supplied independently by the raw rider poser, never by the foot motor.
final class NativeRiderAnimation {
    struct Configuration { var astride: Bool;var clips: [String:String];var passenger = false;var side: Int = -1 }
    struct Input { var speed: Double = 0;var steer: Double = 0;var lean: Double = 0;var tuck: Double = 0;var pedal: Int?;var crank: Double?;var hop: Double = 0;var dead = false;var hopClipTime:Double?;var hopClipWeight:Double?;var skipOutsideClose = false }
    struct Sample { var clip: String;var time: Double;var weight: Double }
    struct Frame { var base: String?;var time: Double = 0;var mixes: [Sample] = [] }
    private let duration:(String)->Double?
    private var presentationPreviousEnd:Double?
    private var still:Double=1,lean:Double=0,tuck:Double=0,steer:Double=0,pedal:Double=0,sprint:Double=0,hop:Double=0,crank:Double=0,hopTime:Double=0
    init(duration:@escaping(String)->Double?){self.duration=duration}
    /// A newly admitted pose owns no earlier display time. Missing draws do
    /// not accumulate debt, and duplicate intervals cannot advance it twice.
    /// The tuple keeps this CPU planner independent of the renderer clock type.
    func update(presentation interval:(start:Double,end:Double,valid:Bool),configuration:Configuration,input:Input)->Frame {
        let previous=presentationPreviousEnd
        presentationPreviousEnd=interval.end.isFinite ? interval.end:nil
        guard interval.valid,interval.start.isFinite,interval.end.isFinite,
              interval.end>=interval.start,interval.end-interval.start<=0.5,
              let previous,interval.end>=previous else {
            return update(delta:0,configuration:configuration,input:input)
        }
        let delta=interval.end-max(interval.start,previous)
        if delta<=0.1{return update(delta:delta,configuration:configuration,input:input)}
        let count=min(5,max(1,Int(ceil(delta/0.1))))
        var final:Frame?
        for index in 0..<count {
            let step=min(0.1,max(0,delta-Double(index)*0.1))
            if step>0{final=update(delta:step,configuration:configuration,input:input)}
        }
        return final ?? update(delta:0,configuration:configuration,input:input)
    }
    func update(delta dt:Double,configuration c:Configuration,input t:Input)->Frame {
        func clip(_ role:String)->String?{guard let name=c.clips[role],let length=duration(name),length>0 else{return nil};return name}
        func clamp(_ value:Double)->Double{min(1,max(-1,value))}
        var result=Frame(base:clip("sit"))
        func mix(_ role:String,_ time:Double?,_ weight:Double){guard weight>0.001,let name=clip(role),let length=duration(name) else{return};result.mixes.append(Sample(clip:name,time:time ?? length,weight:min(1,weight)))}
        let ease=min(1,6*dt),speed=abs(t.speed)
        if c.astride {
            if c.passenger {result.base=clip("passenger") ?? clip("sit");return result}
            let progress=min(1,max(0,(speed-1.2)/(3.5-1.2))),smooth=progress*progress*(3-2*progress)
            still += (1-smooth-still)*ease;lean += (clamp(t.lean/0.6)-lean)*ease;tuck += (clamp(t.tuck)-tuck)*ease
            mix("still",0,still);mix(lean<0 ? "left":"right",nil,abs(lean)*(1-still));mix(tuck>0 ? "forward":"backward",nil,abs(tuck))
            if let pedalling=clip("pedal"),let length=duration(pedalling){
                let mode=t.pedal ?? (speed>3.5 ? 1:0)
                if t.crank == nil && mode != 0 {crank += 1.1*dt}
                let rotation=t.crank ?? crank,phase=rotation-floor(rotation)
                pedal += ((mode==1 ? 1.0:0)-pedal)*ease;sprint += ((mode==2 ? 1.0:0)-sprint)*ease
                mix("pedal",phase*length,pedal)
                if let clip=clip("sprint"),let duration=duration(clip){mix("sprint",phase*duration,sprint)}
                if let clip=clip("bunnyhop"),let length=duration(clip){
                    if let time=t.hopClipTime,let weight=t.hopClipWeight,time.isFinite,weight.isFinite {
                        hopTime=max(0,time-0.2);hop=min(1,max(0,weight))
                        mix("bunnyhop",min(length,max(0,time)),hop)
                    } else {
                        hopTime=t.hop<0 ? hopTime+1.5*dt:0;hop += ((t.hop != 0 ? 1.0:0)-hop)*min(1,8*dt)
                        mix("bunnyhop",t.hop<0 ? min(length,0.2+hopTime):0.2*t.hop,hop)
                    }
                }
            }
            return result
        }
        if t.dead,let name=clip((c.side == 0 ? -1:c.side)<0 ? "deadLeft":"deadRight") {result.base=name;result.time=duration(name) ?? 0;return result}
        if c.passenger {result.base=clip("passenger") ?? clip("sit");return result}
        steer += (clamp(t.steer/0.61)-steer)*min(1,10*dt)
        let normal=steer<0 ? "left":"right",slow=steer<0 ? "slowLeft":"slowRight"
        mix(speed<=20 && clip(slow) != nil ? slow:normal,nil,abs(steer))
        return result
    }
}
