import Foundation
import simd

/// Successful pose draws own these intervals; this is not the gameplay clock.
/// Rejection remains distinct from valid zero (which may consume empty phases).
struct NativeRiderPoseClock {
    enum Admission {case elapsed(Double),rejected(Double)}
    struct Interval {
        let start:Double,end:Double,rejection:Double?
        var canPrime:Bool{rejection == nil && start.isFinite && end.isFinite && end>=start && end-start<=0.5}
        /// Presentation consumers without a timed command share the same
        /// active/suspension boundary as boarding, without dropping slow frames.
        var presentationDelta:Double {
            switch admission(commandAt:start) {
            case .elapsed(let delta):return delta
            case .rejected:return 0
            }
        }
        func admission(commandAt:Double)->Admission {
            if let rejection{return .rejected(rejection)}
            guard canPrime,commandAt.isFinite else{return .rejected(.nan)}
            let delta=end-max(start,commandAt)
            guard delta>=0,delta<=0.5 else{return .rejected(delta)}
            return .elapsed(delta)
        }
    }
    private var previous:Double?
    private var wasActive=false
    mutating func reset(at time:Double?=nil){
        if let time,time.isFinite{previous=time;wasActive=true}
        else{previous=nil;wasActive=false}
    }
    mutating func interval(at time:Double,active:Bool)->Interval {
        guard time.isFinite else{reset();return .init(start:0,end:0,rejection:.nan)}
        let before=previous;previous=time
        guard active else{wasActive=false;return .init(start:time,end:time,rejection:.nan)}
        let start=wasActive ? before ?? time:time;wasActive=true
        guard time>=start else{return .init(start:start,end:time,rejection:time-start)}
        guard time-start<=0.5 else{return .init(start:start,end:time,rejection:time-start)}
        return .init(start:start,end:time,rejection:nil)
    }
}

/// Driver aiming finishes its short PED association, then holds that pose.
/// Its weapon timer is independent of the passenger association's fire loop.
/// Source-level reference: CVehicle::DoDriveByShootings, 0x741FD0.
final class NativeDriverDriveByAnimation {
    static let shotInterval=0.07
    private let duration:(String)->Double?
    private var clock=NativeRiderPoseClock()
    private var owner:String?,clip:String?,prior:NativeDriveByAnimation.Sample?
    private var time=0.0,weight=0.0,untilShot=0.0
    init(duration:@escaping(String)->Double?){self.duration=duration}
    func reset(){clock.reset();owner=nil;clip=nil;prior=nil;time=0;weight=0;untilShot=0}
    private func frame(shots:Int=0)->NativeDriveByAnimation.Frame {
        var result=NativeDriveByAnimation.Frame(shots:shots)
        if let prior,prior.weight>0 {result.samples.append(prior)}
        if let clip,weight>0 {result.samples.append(.init(clip:clip,time:time,weight:weight))}
        return result
    }
    func update(at now:Double,presentationActive:Bool,identity:String,clip wanted:String?,
                allowed:Bool,aiming:Bool,firing:Bool,ready:Bool,
                emitShot:(String,Double)->Bool)->NativeDriveByAnimation.Frame {
        guard now.isFinite,!identity.isEmpty,identity.utf8.count<=256,allowed else{reset();return .init()}
        if owner != identity {reset();owner=identity}
        let interval=clock.interval(at:now,active:presentationActive)
        let dt=interval.presentationDelta
        guard presentationActive else{return frame()}
        guard aiming else{
            prior=nil;untilShot=0
            weight=max(0,weight-8*dt)
            if weight==0 {clip=nil;time=0}
            return frame()
        }
        guard let wanted,let length=duration(wanted),length.isFinite,length>0 else{reset();return .init()}
        if clip != wanted {
            prior=clip.flatMap{weight>0 ? .init(clip:$0,time:time,weight:weight):nil}
            clip=wanted;time=0;weight=0;untilShot=0
        }
        let remaining=max(max(0,length-time),max(0,(1-weight)/16))
        time=min(length,time+dt);weight=min(1,weight+16*dt)
        if let old=prior {prior=old.weight>8*dt ? .init(clip:old.clip,time:old.time,weight:old.weight-8*dt):nil}
        // A rejected/suspended interval can hold a pose, but cannot spend ammo
        // or accumulate shots to replay when input becomes ready again.
        guard interval.canPrime,dt>0,firing,ready,time>=length,weight>=1 else{
            untilShot=max(0,untilShot-dt);return frame()
        }
        var elapsed=max(0,dt-remaining),shots=0
        while elapsed+1e-10>=untilShot {
            elapsed=max(0,elapsed-untilShot)
            untilShot=Self.shotInterval
            guard emitShot(wanted,length) else {return frame(shots:shots)}
            shots+=1
        }
        untilShot=max(0,untilShot-elapsed)
        return frame(shots:shots)
    }
}

/// Shared original passenger drive-by association clock. A caller must explicitly
/// accept each shot; remote presentation cannot grant damage or ammunition.
final class NativeDriveByAnimation {
    static let loopStart=Double(Float(0.2667)),loopEnd=Double(Float(0.4333)),fireTime=Double(Float(0.3))
    struct Sample {let clip:String,time:Double,weight:Double}
    struct Frame {var samples:[Sample]=[];var shots=0}
    private let duration:(String)->Double?
    private var clock=NativeRiderPoseClock()
    private var owner:String?,clip:String?,prior:Sample?
    private var time=0.0,weight=0.0,enabled=false,waitingForBlend=false,cycling=false
    init(duration:@escaping(String)->Double?){self.duration=duration}
    func reset(){clock.reset();owner=nil;clip=nil;prior=nil;time=0;weight=0;enabled=false;waitingForBlend=false;cycling=false}
    private func frame(shots:Int=0)->Frame {
        var result=Frame(shots:shots)
        if let prior,prior.weight>0 {result.samples.append(prior)}
        if let clip,weight>0 {result.samples.append(.init(clip:clip,time:time,weight:weight))}
        return result
    }
    func update(at now:Double,presentationActive:Bool,identity:String,clip wanted:String?,
                allowed:Bool,aiming:Bool,firing:Bool,ready:Bool,emitShot:()->Bool)->Frame {
        guard now.isFinite,!identity.isEmpty,identity.utf8.count<=256,allowed else{reset();return Frame()}
        if owner != identity {reset();owner=identity}
        let interval=clock.interval(at:now,active:presentationActive)
        let dt=interval.presentationDelta
        guard presentationActive else{return frame()}
        guard aiming else{
            enabled=false;prior=nil;cycling=false
            if let clip,let length=duration(clip){time=min(length,time+dt)}
            weight=max(0,weight-4*dt)
            if weight==0 {clip=nil;time=0}
            return frame()
        }
        guard let wanted,let length=duration(wanted),length.isFinite,length>Self.loopEnd else{reset();return Frame()}
        if !enabled || clip != wanted {
            prior=clip.flatMap{weight>0 ? .init(clip:$0,time:time,weight:weight):nil}
            waitingForBlend=enabled
            cycling=false
            time=enabled ? Self.loopStart:0;weight=0;clip=wanted
        }
        enabled=true;weight=min(1,weight+4*dt)
        if let old=prior {prior=old.weight>4*dt ? .init(clip:old.clip,time:old.time,weight:old.weight-4*dt):nil}
        if waitingForBlend {if weight>0.9 {waitingForBlend=false};return frame()}
        if !cycling,firing,ready {cycling=true}
        guard cycling else{time=min(Self.loopStart,time+dt);return frame()}
        var left=dt,shots=0
        while left>0 {
            let next=min(Self.loopEnd,time+left),used=max(0,next-time)
            if time<=Self.fireTime,next>Self.fireTime,weight>0.9,ready {
                guard emitShot() else{time=Self.loopStart;cycling=false;return frame(shots:shots)}
                shots+=1
            }
            time=next;left=max(0,left-used)
            if time>=Self.loopEnd,(!firing || !ready) {time=Self.loopStart;cycling=false;left=0}
            if left>0 {time=Self.loopStart}
        }
        return frame(shots:shots)
    }
}

extension NativeRiderAnimation {
    /// Keep the existing per-step response and direct-delta reference API.
    /// Ordinary slow displays carry time in bounded slices; suspension holds.
    func update(interval:NativeRiderPoseClock.Interval,configuration:Configuration,input:Input)->Frame {
        update(presentation:(interval.start,interval.end,interval.canPrime),configuration:configuration,input:input)
    }
}

/// Public bA phase plans and 0.25 s pose transitions. Ordinary elapsed time
/// carries across phase boundaries instead of rounding every phase to a frame.
/// A capture names the exact raw phase-end pose, not the preceding display.
final class NativeRiderPlayback {
    enum State:String {case out,entering,inside="in",leaving,stood}
    struct Sample {var pose:NativeRiderAnimation.Frame;var anchor:SIMD3<Double>}
    enum Capture {case sample(Sample),current}
    struct Frame {
        var sample:Sample
        var turn:Double
        var capture:Capture?
        var captureSerial:Int
        var transition:Double
        var transitioning:Bool
        var doorPart:Int?
        var doorOpen:Double
        var releasedDoor:(Int,Double)?
        var state:State
    }
    private struct CrawlingExit {
        let vehicle: simd_float4x4
        let ground: simd_float4x4
        let landing: SIMD3<Float>

        func model(blend: Float) -> simd_float4x4 {
            guard blend < 1 else { return ground }
            let rotation = simd_slerp(simd_quatf(vehicle), simd_quatf(ground), blend)
            var model = simd_float4x4(rotation)
            model.columns.3 = vehicle.columns.3 + (ground.columns.3 - vehicle.columns.3) * blend
            return model
        }
    }
    private let definition:NativeRiderDefinitions.Definition
    private let configuration:NativeBoardingAnimation.Configuration
    private let planner:NativeBoardingAnimation
    private let duration:(String)->Double?
    private static let crawlClip = "ped/car_crawloutrhs"
    private let rootPosition: (String, Double) -> SIMD3<Double>
    private let crawlLength: Double?
    private var crawlingExit: CrawlingExit?
    private var seated:NativeRiderAnimation
    private var queue:[NativeBoardingAnimation.Phase]=[]
    private var phase:NativeBoardingAnimation.Phase?
    private var elapsed:Double=0,transition:Double=1,turn:Double=0
    private var anchor=SIMD3<Double>.zero
    private var part:Int?,opening:Double=0
    private var capture:Capture?
    private var serial=0
    private var timedCommandAt:Double?
    private var simulatedFrame: Frame?
    private(set) var state:State = .out
    init?(definition:NativeRiderDefinitions.Definition,seat:Int=0,library:NativeSkeletalAnimationLibrary){
        guard let configuration=Self.configuration(definition,seat:seat) else{return nil}
        self.definition=definition;self.configuration=configuration
        self.duration=library.duration(of:);self.planner=NativeBoardingAnimation(duration:library.duration(of:),root:library.rootPosition(_:at:))
        self.rootPosition = library.rootPosition(_:at:)
        self.crawlLength = library.hasRoot(Self.crawlClip) ? library.duration(of: Self.crawlClip) : nil
        self.seated=NativeRiderAnimation(duration:library.duration(of:))
    }
    var inside:Bool{state == .inside}
    /// Camera framing may move to the car once the entry pose reaches the
    /// cabin. Door closing/shuffling still owns input until `inside` becomes
    /// true; camera presentation must not grant control or network authority.
    var cabinEntered:Bool{inside || (state == .entering && phase?.cabin == true)}
    func beside(side:Int = -1,model:simd_float4x4)->SIMD3<Float>? {
        guard inside,let at=planner.beside(configuration,side:side) else{return nil}
        let point=model*SIMD4(SIMD3<Float>(at),1)
        return SIMD3(point.x,point.y,point.z)
    }
    func doorExitFeet(side: Int, model: simd_float4x4) -> SIMD3<Float>? {
        let plan = planner.leave(configuration, side: side, leaveOpen: true)
        guard let exit = plan.phases.first, let length = duration(exit.clip) else { return nil }
        let anchor = SIMD3<Float>(plan.anchor)
        let root = anchor + SIMD3<Float>(rootPosition(exit.clip, length))
        let point = model * SIMD4(root, 1)
        let plane = model * SIMD4(anchor.x, anchor.y, -Float(configuration.origin), 1)
        return SIMD3(point.x, point.y, plane.z)
    }
    func driverArrestAccess(model: simd_float4x4) -> (feet: SIMD3<Float>, side: Int)? {
        guard configuration.seat == 0 else { return nil }
        let authoredSide = definition.seats[0].side
        let side = authoredSide == 0 ? -1 : authoredSide
        guard let feet = beside(side: side, model: model) else { return nil }
        return (feet, side)
    }
    func sit(){timedCommandAt=nil;crawlingExit=nil;queue=[];phase=nil;state = .inside;capture=nil;transition=1;turn=definition.seats[configuration.seat].turn ?? 0}
    func entryDoorPart(side:Int = -1,jack:Bool=false)->Int? {
        planner.entryDoorPart(configuration,side:side,jack:jack)
    }
    func enter(side:Int = -1,jack:Bool=false,doorOpen:Double=0){
        timedCommandAt=nil;crawlingExit=nil
        let plan=planner.enter(configuration,side:side,jack:jack,doorOpen:doorOpen)
        anchor=plan.anchor;queue=plan.phases;phase=queue.isEmpty ? nil:queue.removeFirst();elapsed=0
        state=phase==nil ? .inside:.entering;transition=0;serial+=1
        capture = .sample(.init(pose:.init(base:"ped/idle_stance"),anchor:anchor))
        seated=NativeRiderAnimation(duration:duration)
    }
    func leave(side:Int = -1,leaveOpen:Bool=false,doorOpen:Double=0){
        timedCommandAt=nil;crawlingExit=nil
        let plan=planner.leave(configuration,side:side,leaveOpen:leaveOpen,doorOpen:doorOpen)
        anchor=plan.anchor;queue=plan.phases;phase=queue.isEmpty ? nil:queue.removeFirst();elapsed=0
        state=phase==nil ? .stood:.leaving;transition=0;serial+=1;capture = .current
    }

    func beginDriverPullout(_ ejection: NativeRiderDefinitions.DriverEjection, landing: SIMD3<Double>) -> Bool {
        guard inside, configuration.seat == 0, !definition.astride, definition.afloat != true,
              landing.x.isFinite, landing.y.isFinite, landing.z.isFinite else { return false }
        let end = min(ejection.length, 1.7)
        guard end > 0 else { return false }
        timedCommandAt = nil
        crawlingExit = nil
        queue.removeAll(keepingCapacity: true)
        let seat = configuration.seats[0]
        phase = .init(clip: ejection.clip, anchor: ejection.start,
                      lower: SIMD4(ejection.start.z, ejection.ground, max(0, end - 0.5), end),
                      door: seat.opens ? SIMD4(1, 1, 0, 0) : nil, part: seat.door)
        anchor = landing
        elapsed = 0
        state = .leaving
        transition = 0
        serial += 1
        capture = .current
        return true
    }

    func needsGroundedCrawl(vehicle: simd_float4x4, side: Int) -> Bool {
        guard let crawlLength, crawlLength > 0, !definition.astride, definition.afloat != true,
              [-1, 1].contains(side), vehicle.columns.2.z < 0.3 else { return false }
        let exitSideHeight = vehicle.columns.0.z * Float(side)
        return exitSideHeight > -0.8 && exitSideHeight <= 0.5
    }

    /// The original crawl moves across the car's side while remaining level
    /// with the ground. Keep that root travel and finish at the checked feet.
    func crawlOut(vehicle: simd_float4x4, side: Int, landing: SIMD3<Float>,
                  clear: (SIMD3<Float>, SIMD3<Float>) -> Bool) -> Bool {
        guard inside, needsGroundedCrawl(vehicle: vehicle, side: side),
              let length = crawlLength else { return false }
        let clip = Self.crawlClip
        let front = SIMD3(vehicle.columns.1.x, vehicle.columns.1.y, 0)
        let right = SIMD3(vehicle.columns.0.x, vehicle.columns.0.y, 0) * Float(side)
        let horizontal = simd_length(front)
        let projection = SIMD3(front.y, -front.x, 0)
        guard horizontal > 0.001, simd_length_squared(right) > 0.001,
              [landing.x, landing.y, landing.z].allSatisfy(\.isFinite) else { return false }
        let lateral = projection * (simd_dot(projection, right) < 0 ? -1 : 1) / horizontal
        let forward = SIMD3(-lateral.y, lateral.x, 0)
        let first = SIMD3<Float>(rootPosition(clip, 0)), last = SIMD3<Float>(rootPosition(clip, length))
        let position = landing - last.x * lateral - last.y * forward
        let entry = position + first.x * lateral + first.y * forward
        guard clear(entry, landing) else { return false }
        let ground = simd_float4x4(columns: (SIMD4(lateral, 0), SIMD4(forward, 0), SIMD4(0, 0, 1, 0), SIMD4(position, 1)))
        crawlingExit = .init(vehicle: vehicle, ground: ground, landing: landing)
        timedCommandAt = nil
        queue.removeAll(keepingCapacity: true)
        phase = .init(clip: clip, anchor: SIMD3(0, 0, 1))
        anchor = SIMD3(Double(last.x), Double(last.y), 1)
        elapsed = 0
        state = .leaving
        transition = 0
        serial += 1
        capture = .current
        return true
    }

    var crawlLanding: SIMD3<Float>? { crawlingExit?.landing }
    func riderModel(_ vehicle: simd_float4x4, frame: Frame) -> simd_float4x4 {
        guard let crawlingExit else { return vehicle }
        return crawlingExit.model(blend: frame.state == .leaving ? Float(frame.transition) : 1)
    }
    /// Callers inject one monotonic domain. Commands observed inside a pose
    /// draw use its timestamp; an input command between draws uses its own time.
    func sit(at time:Double){sit();timedCommandAt=time}
    func enter(at time:Double,side:Int = -1,jack:Bool=false,doorOpen:Double=0){
        enter(side:side,jack:jack,doorOpen:doorOpen);timedCommandAt=time
    }
    func leave(at time:Double,side:Int = -1,leaveOpen:Bool=false,doorOpen:Double=0){
        leave(side:side,leaveOpen:leaveOpen,doorOpen:doorOpen);timedCommandAt=time
    }
    func update(interval:NativeRiderPoseClock.Interval,input:NativeRiderAnimation.Input)->Frame? {
        // An untimed caller switching to this adapter starts here, never at an
        // old global draw. The direct delta API below retains its own contract.
        if timedCommandAt == nil,interval.canPrime{timedCommandAt=interval.end}
        switch interval.admission(commandAt:timedCommandAt ?? .nan) {
        case .rejected:return update(delta:.nan,input:input)
        case .elapsed(let delta):
            if delta<=0.1{return update(delta:delta,input:input)}
            let count=min(5,max(1,Int(ceil(delta/0.1))))
            var final:Frame?,lastCapture:Capture?,released:(Int,Double)?
            for index in 0..<count {
                let step=min(0.1,max(0,delta-Double(index)*0.1))
                if step==0{continue}
                guard let frame=update(delta:step,input:input) else{continue}
                final=frame
                if let capture=frame.capture{lastCapture=capture}
                if let release=frame.releasedDoor{released=release}
            }
            guard var frame=final else{return nil}
            frame.capture=lastCapture;frame.releasedDoor=released
            return frame
        }
    }
    /// A locally controlled driver advances on simulation steps. Keep the
    /// newest pose and any unpresented transition capture for the next draw.
    @discardableResult func advanceSimulation(delta: Double, input: NativeRiderAnimation.Input) -> (Int, Double)? {
        guard var frame = update(delta: delta, input: input) else { return nil }
        if frame.capture == nil { frame.capture = simulatedFrame?.capture }
        let release = frame.releasedDoor
        frame.releasedDoor = nil
        simulatedFrame = frame
        return release
    }

    func consumeSimulationPose() -> Frame? {
        let frame = simulatedFrame
        simulatedFrame?.capture = nil
        return frame
    }

    func simulationFrame(in expected: State) -> Frame? {
        guard state == expected, simulatedFrame?.state == expected else { return nil }
        return simulatedFrame
    }

    func update(delta dt:Double,input:NativeRiderAnimation.Input)->Frame? {
        guard state != .out else{return nil}
        // Suspension/invalid samples hold the clock; they do not become old
        // boarding input on a later frame. Ordinary low-FPS time is retained.
        let advances=dt.isFinite && dt>=0 && dt<=0.5
        let delta=advances ? dt:0
        var sample:Sample?
        var released:(Int,Double)?
        var transitionDelta=delta
        let hadPhase=phase != nil
        func length(_ phase:NativeBoardingAnimation.Phase)->Double {
            guard let value=duration(phase.clip),value.isFinite,value>=0 else{return 0}
            return value
        }
        func sampled(_ phase:NativeBoardingAnimation.Phase,at time:Double)->Sample {
            let clipLength=length(phase),time=min(clipLength,max(0,time))
            var place=phase.anchor
            if let lower=phase.lower {place.z=lower.x+(lower.y-lower.x)*smooth(time,lower.z,lower.w)}
            if let door=phase.door {
                part=phase.part ?? configuration.seats[configuration.seat].door
                opening=time>=clipLength ? door.y:door.x+(door.y-door.x)*(door.w>door.z ? min(1,max(0,(time-door.z)/(door.w-door.z))):1)
            }
            return Sample(pose:.init(base:phase.clip,time:time),anchor:place)
        }
        if phase != nil {
            if advances {
                elapsed+=delta
                // Every iteration consumes one finite queued phase, including
                // absent/zero-length clips; it cannot spin on a zero duration.
                var remainingPhases=queue.count+1
                while let current=phase,remainingPhases>0 {
                    let duration=length(current)
                    guard elapsed>=duration else{break}
                    let overflow=max(0,elapsed-duration)
                    serial+=1;capture = .sample(sampled(current,at:duration));transition=0
                    elapsed=overflow;transitionDelta=overflow;remainingPhases-=1
                    var nextPhase=queue.isEmpty ? nil:queue.removeFirst()
                    // PC outside-closing checks movement/target input when
                    // the task starts. Do not cancel a close already playing,
                    // or latch an earlier request that was released in time.
                    while state == .leaving,input.skipOutsideClose,nextPhase?.closes == true {
                        nextPhase=queue.isEmpty ? nil:queue.removeFirst()
                    }
                    self.phase=nextPhase
                    if self.phase==nil {
                        state=state == .entering ? .inside:.stood
                        if let part{released=(part,opening)}
                        part=nil;elapsed=0
                    }
                }
            }
            if let phase {sample=sampled(phase,at:elapsed)}
        }
        if phase==nil {
            if state == .inside {
                let seat=definition.seats[configuration.seat],at=seat.position.map(SIMD3<Double>.init) ?? configuration.seats[configuration.seat].at
                sample=Sample(pose:seated.update(delta:hadPhase ? transitionDelta:delta,configuration:definition.configuration(seat:configuration.seat),input:input),anchor:at)
            } else {sample=Sample(pose:.init(base:"ped/idle_stance"),anchor:anchor)}
        }
        let transitioning=transition<1
        transition=min(1,transition+transitionDelta/0.25)
        let target=phase==nil && state == .inside ? definition.seats[configuration.seat].turn ?? 0:0
        let turnDelta=hadPhase && phase==nil && state == .inside ? transitionDelta:delta
        turn+=(target-turn)*min(1,turnDelta/0.25*2)
        // Original bA's door getter hides its cached part after a forced sit.
        // Remote action cancellation must release the renderer's door override.
        let holdingDoor=state == .entering || state == .leaving
        let frame=Frame(sample:sample ?? Sample(pose:.init(base:"ped/idle_stance"),anchor:anchor),turn:turn,capture:capture,captureSerial:serial,
            transition:smooth(transition,0,1),transitioning:transitioning,doorPart:holdingDoor ? part:nil,doorOpen:opening,releasedDoor:released,state:state)
        capture=nil
        return frame
    }
    private func smooth(_ value:Double,_ lower:Double,_ upper:Double)->Double {
        if value<=lower{return 0};if value>=upper{return 1}
        let x=(value-lower)/(upper-lower);return x*x*(3-2*x)
    }
    static func configuration(_ definition:NativeRiderDefinitions.Definition,seat:Int)->NativeBoardingAnimation.Configuration? {
        guard definition.seats.indices.contains(seat),let group=definition.group else{return nil}
        let seats=definition.seats.compactMap{seat->NativeBoardingAnimation.Seat? in
            guard seat.at.count==3 else{return nil}
            let at=SIMD3(Double(seat.at[0]),Double(seat.at[1]),Double(seat.at[2])),via=seat.via.flatMap{$0.count==3 ? SIMD3(Double($0[0]),Double($0[1]),Double($0[2])):nil}
            return .init(at:at,side:seat.side,rear:seat.rear,opens:seat.opens,door:seat.door,via:via)
        }
        guard seats.count==definition.seats.count else{return nil}
        let clips=["open":group.open,"openRear":group.openRear,"getIn":group.getIn,"getInRear":group.getInRear,"pullOut":group.pullOut,
            "closeIn":group.closeIn,"closeInRear":group.closeInRear,"getOut":group.getOut,"getOutRear":group.getOutRear,"closeOut":group.closeOut,"closeOutRear":group.closeOutRear].mapValues{$0.map{$0.replacingOccurrences(of:":",with:"/")}}
        return .init(seats:seats,seat:seat,origin:definition.origin,astride:definition.astride,afloat:definition.afloat ?? false,clips:clips,
            shuffle:group.shuffle.isEmpty ? nil:group.shuffle.replacingOccurrences(of:":",with:"/"),getInTime:group.getInTime,getOutTime:group.getOutTime,special:group.special,
            doorOpenOut:group.doorOpenOut,doorCloseIn:group.doorCloseIn,doorOpenIn:group.doorOpenIn,doorCloseOut:group.doorCloseOut)
    }
}
