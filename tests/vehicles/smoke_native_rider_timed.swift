// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
import Darwin

@main enum RiderTimedSmoke {
    typealias F=RiderClockSmoke
    typealias Fixture=(NativeRiderDefinitions.Definition,NativeSkeletalAnimationLibrary,[String:Double])
    struct Failure:Error {let message:String}
    static var checks=0,negativeWitnesses:[[String:Double]]=[]
#if HISTORICAL_CONTROLS
    static let historicalExecuted=true
#else
    static let historicalExecuted=false
#endif
    static func check(_ value:Bool,_ message:String)throws {
        checks+=1;if !value{throw Failure(message:message)}
    }
    static func near(_ a:Double,_ b:Double,_ message:String,_ tolerance:Double=1e-9)throws {
        try check(a.isFinite && b.isFinite && abs(a-b)<=tolerance,message)
    }
    static func interval(_ start:Double,_ end:Double)->NativeRiderPoseClock.Interval {
        .init(start:start,end:end,rejection:nil)
    }
    static func delta(_ interval:NativeRiderPoseClock.Interval,command:Double=0)throws->Double {
        switch interval.admission(commandAt:command) {
        case .elapsed(let value):return value
        case .rejected:throw Failure(message:"unexpected rejected interval")
        }
    }
    static func rejected(_ interval:NativeRiderPoseClock.Interval,command:Double=0)throws {
        switch interval.admission(commandAt:command) {
        case .rejected:try check(true,"rejected")
        case .elapsed:throw Failure(message:"rejected sample flattened to valid zero")
        }
    }
    static func capture(_ a:NativeRiderPlayback.Capture?,_ b:NativeRiderPlayback.Capture?)throws {
        switch (a,b) {
        case (nil,nil):try check(true,"nil capture")
        case (.current?,.current?):try check(true,"current capture")
        case (.sample(let a)?,.sample(let b)?):
            try pose(a.pose,b.pose);try check(simd_distance(a.anchor,b.anchor)<1e-9,"captured anchor")
        default:throw Failure(message:"capture kind or event lost")
        }
    }
    static func pose(_ a:NativeRiderAnimation.Frame,_ b:NativeRiderAnimation.Frame)throws {
        try check(a.base==b.base,"sample base");try near(a.time,b.time,"sample time")
        try check(a.mixes.count==b.mixes.count,"sample mixes count")
        for (x,y) in zip(a.mixes,b.mixes) {
            try check(x.clip==y.clip,"mix clip");try near(x.time,y.time,"mix time");try near(x.weight,y.weight,"mix weight")
        }
    }
    static func frame(_ a:NativeRiderPlayback.Frame,_ b:NativeRiderPlayback.Frame)throws {
        try pose(a.sample.pose,b.sample.pose)
        try check(simd_distance(a.sample.anchor,b.sample.anchor)<1e-9,"final anchor")
        try near(a.turn,b.turn,"final turn");try capture(a.capture,b.capture)
        try check(a.captureSerial==b.captureSerial,"capture serial")
        try near(a.transition,b.transition,"final transition")
        try check(a.transitioning==b.transitioning,"final transitioning flag")
        try check(a.doorPart==b.doorPart,"final held door")
        try near(a.doorOpen,b.doorOpen,"final door angle")
        try check(a.state==b.state,"final state")
        if let x=a.releasedDoor,let y=b.releasedDoor {
            try check(x.0==y.0,"released part");try near(x.1,y.1,"released angle")
        } else {try check(a.releasedDoor==nil && b.releasedDoor==nil,"terminal release lost")}
    }
    static func consumed(_ value:NativeRiderPlayback,_ steps:[Double],input:NativeRiderAnimation.Input = .init())throws->NativeRiderPlayback.Frame {
        var last:NativeRiderPlayback.Frame?,held:NativeRiderPlayback.Capture?,release:(Int,Double)?
        for step in steps {
            guard let row=value.update(delta:step,input:input) else{throw Failure(message:"direct state missing")}
            last=row
            if let event=row.capture{held=event}
            if let event=row.releasedDoor{release=event}
        }
        guard var last else{throw Failure(message:"empty authored schedule")}
        last.capture=held;last.releasedDoor=release
        return last
    }
    static func clockChecks()throws {
        var clock=NativeRiderPoseClock()
        try near(delta(clock.interval(at:100,active:true),command:100),0,"first frame zero")
        let ordinary=clock.interval(at:100.2,active:true)
        try near(delta(ordinary,command:99),0.2,"full old command interval")
        try near(delta(ordinary,command:100.19),0.01,"late command intersection")
        try near(delta(ordinary,command:100.2),0,"same frame new command")
        try rejected(ordinary,command:100.21)
        try rejected(ordinary,command:.nan)
        let long=clock.interval(at:101,active:true)
        try rejected(long);try rejected(long,command:101);try rejected(long,command:100.9)
        try near(delta(clock.interval(at:101.02,active:true)),0.02,"long sample not queued")
        try rejected(clock.interval(at:101,active:true))
        try near(delta(clock.interval(at:101.03,active:true)),0.03,"backward clock rebase")
        try rejected(clock.interval(at:.infinity,active:true))
        try near(delta(clock.interval(at:104,active:true)),0,"nonfinite resets baseline")
        try rejected(clock.interval(at:104.1,active:false))
        try near(delta(clock.interval(at:109,active:true)),0,"inactive time discarded")
        try near(delta(clock.interval(at:109.04,active:true)),0.04,"active time after first resume")
        clock.reset(at:120)
        try near(delta(clock.interval(at:120.02,active:true)),0.02,"explicit resume floor")
        clock.reset();try near(delta(clock.interval(at:150,active:true)),0,"session reset fresh frame")
        clock.reset(at:.nan);try near(delta(clock.interval(at:151,active:true)),0,"invalid reset fresh frame")
        var exact=NativeRiderPoseClock();_=exact.interval(at:0,active:true)
        try near(delta(exact.interval(at:0.5,active:true)),0.5,"half second admitted")
        try rejected(exact.interval(at:1.0000001,active:true),command:1.0000001)
    }
    static func exactSingleCallChecks()throws {
        let fixture=try F.fixture(F.authored)
        for dt in [0,Double.leastNonzeroMagnitude,0.0001,0.025,0.1.nextDown,0.1] {
            let timed=try F.playback(fixture),direct=try F.playback(fixture)
            timed.enter(at:0,side:-1);direct.enter(side:-1)
            let a=timed.update(interval:interval(0,dt),input:.init())!
            let b=direct.update(delta:dt,input:.init())!
            try frame(a,b)
            try frame(timed.update(interval:interval(dt,dt),input:.init())!,direct.update(delta:0,input:.init())!)
        }
        let untimed=try F.playback(fixture)
        untimed.enter(side:-1)
        let first=untimed.update(interval:interval(5,5.2),input:.init())!
        try near(first.sample.pose.time,0,"untimed migration primes at draw")
        let next=untimed.update(interval:interval(5.2,5.4),input:.init())!
        try near(next.sample.pose.time,0.2,"untimed migration next interval")
        untimed.leave(side:-1)
        let fresh=untimed.update(interval:interval(5.4,5.6),input:.init())!
        try near(fresh.sample.pose.time,0,"untimed replacement invalidates old epoch")
    }
    static func wrapperChecks()throws {
        let fixtures=[try F.fixture(F.authored),try F.fixture(["open":0.03125,"getIn":0.0625,"closeIn":0.03125,"getOut":0.03125,"closeOut":0.03125]),try F.fixture([:])]
        let schedules:[(Double,[Double])] = [
            (0.1.nextUp,[0.1,0.1.nextUp-0.1]),(0.125,[0.1,0.025]),(0.2,[0.1,0.1]),
            (0.3.nextDown,[0.1,0.1,0.3.nextDown-0.2]),(0.3,[0.1,0.1,0.3-0.2]),
            (0.1*3,[0.1,0.1,0.1]),(0.5.nextDown,[0.1,0.1,0.1,0.1,0.5.nextDown-0.4]),
            (0.5,[0.1,0.1,0.1,0.1,0.5-0.4])]
        for fixture in fixtures {
            for leave in [false,true] {
                for (dt,steps) in schedules {
                    let timed=try F.playback(fixture),direct=try F.playback(fixture)
                    if leave {timed.sit(at:0);timed.leave(at:0,side:-1);direct.sit();direct.leave(side:-1)}
                    else{timed.enter(at:0,side:-1);direct.enter(side:-1)}
                    let actual=timed.update(interval:interval(0,dt),input:.init())!
                    let expected=try consumed(direct,steps)
                    try frame(actual,expected)
                    let next=timed.update(interval:interval(dt,dt),input:.init())!
                    try check(next.capture==nil && next.releasedDoor==nil,"folded events do not replay")
                    try check(next.captureSerial==actual.captureSerial,"serial stable after folded event")
                }
            }
        }
        // Current capture must survive an earlier slice even with no boundary.
        let current=try F.playback(fixtures[0]);current.sit(at:0);current.leave(at:0,side:-1)
        let leaving=current.update(interval:interval(0,0.2),input:.init())!
        if case .current?=leaving.capture{try check(true,"current preserved")}else{throw Failure(message:"current capture lost across slices")}
        // Multiple boundaries finish before the last slice. Final fields win;
        // the last exact outgoing capture and terminal door release still win.
        let tiny=try F.playback(fixtures[1]);tiny.enter(at:0,side:-1)
        let final=tiny.update(interval:interval(0,0.5),input:.init())!
        try check(final.state == .inside && !final.transitioning && final.doorPart==nil,"final frame semantics after early completion")
        try near(final.transition,1,"final transition after early completion")
        try check(final.releasedDoor?.0==2 && final.captureSerial==4,"release/serial across slices")
        if case .sample(let sample)?=final.capture {
            try check(sample.pose.base=="invented/closein","last capture source phase")
            try near(sample.pose.time,0.03125,"exact final outgoing sample")
        }else{throw Failure(message:"last raw sample capture missing")}
        // No injected callback occurs inside Playback: the literal caller only
        // enqueues once after receiving the folded final Frame.
        let carrier=RendererCarrier();carrier.ownRiderPlayback=tiny;carrier.now=0.5
        var completions=0
        try check(carrier.beginVehicleExit{completions+=1},"literal local exit admission")
        let stood=tiny.update(interval:interval(0.5,1),input:.init())!
        try check(completions==0 && DispatchQueue.main.queued.isEmpty,"no inter-slice callback")
        carrier.consumeDriver(stood)
        try check(carrier.pendingVehicleExit==nil && DispatchQueue.main.queued.count==1 && completions==0,"once-only deferred completion")
        try check(carrier.groundVehicle!.damageController!.state.releases.count==1,"terminal physical release once")
        let hold=tiny.update(interval:interval(1,1),input:.init())!
        carrier.consumeDriver(hold)
        try check(DispatchQueue.main.queued.count==1 && carrier.groundVehicle!.damageController!.state.releases.count==1,"completion/release not replayed")
        DispatchQueue.main.flush();try check(completions==1,"completion delivered once")
        carrier.pendingVehicleExit={completions+=1};carrier.consumePassenger(hold)
        try check(DispatchQueue.main.queued.count==1 && completions==1,"passenger completion stays deferred")
        DispatchQueue.main.flush();try check(completions==2,"passenger deferred completion once")
    }
    static func rejectedChecks()throws {
        let zero=try F.fixture(["open":0,"getIn":0,"closeIn":0,"getOut":0,"closeOut":0])
        for commandAt in [0,1,0.9] {
            let value=try F.playback(zero);value.enter(at:commandAt,side:-1)
            var clock=NativeRiderPoseClock();_=clock.interval(at:0,active:true)
            let rejected=value.update(interval:clock.interval(at:1,active:true),input:.init())!
            try check(rejected.state == .entering && rejected.captureSerial==1,"long global gap/new epoch drains empty phases")
            let admitted=value.update(interval:clock.interval(at:1.1,active:true),input:.init())!
            try check(admitted.state == .inside && admitted.captureSerial==4,"next admitted time drains empty phases")
        }
#if HISTORICAL_CONTROLS
        let historical=HistoricalRiderPlayback(definition:zero.0,library:zero.1)!,oldClock=HistoricalRendererCarrier()
        _=oldClock.successfulDraw(at:100);historical.enter()
        try check(historical.update(delta:oldClock.successfulDraw(at:101),input:.init())!.state == .inside,"literal historical long-gap/empty-phase negative")
#endif
        for bad in [Double.nan,Double.infinity,-0.1,0,0.1,0.5000001] {
            let value=try F.playback(zero);value.enter(at:0,side:-1)
            let invalid=NativeRiderPoseClock.Interval(start:0,end:0,rejection:bad)
            let first=value.update(interval:invalid,input:.init())!
            try check(first.state == .entering && first.captureSerial==1,"rejected sentinel became valid zero")
            let valid=value.update(interval:interval(0,0),input:.init())!
            try check(valid.state == .inside && valid.captureSerial==4,"genuine valid zero remains valid")
        }
        let f=try F.fixture(F.authored),value=try F.playback(f)
        value.enter(at:0);_=value.update(interval:interval(0,0.2),input:.init())
        let before=value.update(interval:interval(0.2,0.2),input:.init())!
        for bad in [Double.nan,Double.infinity,-0.1,0.500001] {
            let held=value.update(interval:.init(start:0.2,end:0.2,rejection:bad),input:.init())!
            try frame(held,before)
        }
    }
    static func rateChecks()throws {
        let f=try F.fixture(["open":10,"getIn":10,"closeIn":10])
        for rate in [5,8,10,15,60,120] {
            let current=try F.playback(f),clock=RendererCarrier()
            clock.now=100;let first=clock.successfulDraw()
            current.enter(at:first.0)
            _=current.update(interval:first.2,input:.init())
#if HISTORICAL_CONTROLS
            let old=HistoricalRiderPlayback(definition:f.0,library:f.1)!,oldClock=HistoricalRendererCarrier()
            old.enter()
            _=old.update(delta:oldClock.successfulDraw(at:100),input:.init())
            var historical:HistoricalRiderPlayback.Frame!
#endif
            var final:NativeRiderPlayback.Frame!
            for frame in 1...rate {
                clock.now=100+Double(frame)/Double(rate);let step=clock.successfulDraw()
                final=current.update(interval:step.2,input:.init())!
#if HISTORICAL_CONTROLS
                historical=old.update(delta:oldClock.successfulDraw(at:clock.now),input:.init())!
#endif
                try near(step.1,1/Double(rate),"shared presentation clock retains admitted elapsed")
            }
            try near(final.sample.pose.time,1,"admitted finite phase elapsed at \(rate)Hz")
#if HISTORICAL_CONTROLS
            let expected=min(1,Double(rate)*0.1)
            try near(historical.sample.pose.time,expected,"literal historical cap witness")
            if rate<10{try check(historical.sample.pose.time<final.sample.pose.time-0.1,"historical negative must fail corrected elapsed contract")}
            else{try near(historical.sample.pose.time,final.sample.pose.time,"ordinary historical control")}
            negativeWitnesses.append(["authoredRate":Double(rate),"currentPhaseSeconds":final.sample.pose.time,"historicalPhaseSeconds":historical.sample.pose.time])
#else
            negativeWitnesses.append(["authoredRate":Double(rate),"currentPhaseSeconds":final.sample.pose.time])
#endif
        }
        let clock=RendererCarrier(),value=try F.playback(f)
        clock.now=10;_=clock.successfulDraw();value.enter(at:10)
        for dt in [0.2,0.125,0.03,0.1,0.005,0.24,0.3] {clock.now+=dt;_=value.update(interval:clock.successfulDraw().2,input:.init())}
        try near(value.update(interval:interval(clock.now,clock.now),input:.init())!.sample.pose.time,1,"jitter full finite time")
    }
    static func rendererOwnershipChecks()throws {
        let f=try F.fixture(F.authored),clock=RendererCarrier()
        for rate in [30, 60, 120] {
            let simulated = try F.playback(f)
            simulated.enter()
            try check(simulated.consumeSimulationPose() == nil && !simulated.inside, "Driver skipped its boarding sequence")
            for _ in 0..<(4 * rate) {
                simulated.advanceSimulation(delta: 1.0 / Double(rate), input: .init())
            }
            try check(simulated.inside, "The simulated driver can stay locked out when Metal presents no frames")
            let firstDraw = simulated.consumeSimulationPose()
            try check(firstDraw?.state == .inside && firstDraw?.capture != nil, "Boarding lost its final transition while the draw was skipped")
            let repeatDraw = simulated.consumeSimulationPose()
            try check(repeatDraw?.state == .inside && repeatDraw?.capture == nil, "A repeated draw consumed the driver transition twice")
        }

        clock.riderDefinitions = .init(models:["invented":f.0])
        let crossed = RendererCarrier(), crossedDriver = try F.playback(f)
        crossed.riderDefinitions = clock.riderDefinitions
        crossed.ownRiderSide = 1
        crossed.ownRiderPlayback = crossedDriver
        crossedDriver.enter(side: 1)
        let entry = crossedDriver.update(delta: 0, input: .init())
        try check(entry?.doorPart == 3 && crossed.riderWireAction == 3,
                  "Passenger-side driver entry did not use the passenger door")
        for _ in 0..<240 { crossedDriver.advanceSimulation(delta: 1.0 / 60, input: .init()) }
        try check(crossedDriver.inside && crossed.riderWireAction == 0, "Cross-seat driver did not reach occupancy")
        try check(crossed.beginVehicleExit(onReady: {}), "Driver could not leave after a cross-seat entry")
        let leavingCrossedSeat = crossedDriver.update(delta: 0.02, input: .init())
        try check(leavingCrossedSeat?.doorPart == 2 && crossed.riderWireAction == 2,
                  "Driver exit did not switch from the approach door to the occupied seat door")
        for _ in 0..<180 { crossedDriver.advanceSimulation(delta: 1.0 / 60, input: .init()) }
        try check(crossedDriver.state == .stood && crossed.riderWireAction == 2,
                  "The driver-side exit action was lost before foot placement")

        clock.now=100;_=clock.successfulDraw()
        let own=try F.playback(f);own.sit(at:100);clock.ownRiderPlayback=own
        var ready=0, starts=0;clock.now=100.19
        try check(clock.beginVehicleExit(onStart:{starts+=1},onReady:{ready+=1}),"late local input admitted")
        try check(starts==1 && ready==0,"exit announcement occurs at animation start")
        clock.now=100.2;let step=clock.successfulDraw()
        let leaving=own.update(interval:step.2,input:.init())!
        try near(leaving.sample.pose.time,0.01,"literal local leave epoch")
#if HISTORICAL_CONTROLS
        let old=HistoricalRiderPlayback(definition:f.0,library:f.1)!,oldClock=HistoricalRendererCarrier()
        _=oldClock.successfulDraw(at:100);old.sit();old.leave()
        try near(old.update(delta:oldClock.successfulDraw(at:100.2),input:.init())!.sample.pose.time,0.1,"literal historical late-command precredit negative")
#endif
        try check(clock.beginVehicleExit(onStart:{starts+=1},onReady:{ready+=100}),"duplicate exit acknowledges pending owner")
        try check(starts==1,"repeated exit input must not announce again")
        clock.now=100.4
        try near(own.update(interval:clock.successfulDraw().2,input:.init())!.sample.pose.time,0.21,"duplicate input does not reset epoch")
        try check(ready==0,"no premature local completion")
        clock.pendingVehicleExit=nil;clock.driving=false
        try check(!clock.beginVehicleExit(onStart:{starts+=1},onReady:{ready+=100}),"revoked local owner rejects exit")
        try check(starts==1,"revoked ownership must not announce an exit")
        for passenger in [false, true] {
            let seat = RendererCarrier(), playback = try F.playback(f)
            seat.riderDefinitions = .init(models: ["invented": f.0])
            seat.passengerSeat = passenger ? 1 : nil
            seat.ownRiderPlayback = playback
            playback.sit(at: 0)
            var callbacks = [String]()
            seat.controllingRCVehicle = true
            try check(seat.requestServerVehicleExit { callbacks.append("rc") } && playback.inside && seat.pendingVehicleExit == nil,
                      "Ordinary server removal interrupted an RC seat")
            seat.controllingRCVehicle = false
            try check(seat.beginVehicleExit { callbacks.append("voluntary") }, "Voluntary exit failed")
            let superseded = seat.pendingVehicleExit
            _ = playback.advanceSimulation(delta: 0.25, input: .init())
            try check(seat.requestServerVehicleExit { callbacks.append("server") }, "Server could not take over a leaving rider")
            superseded?()
            try check(callbacks.isEmpty && playback.state == .leaving, "Superseded voluntary completion released the rider")
            let firstRequest = seat.pendingVehicleExit
            try check(seat.requestServerVehicleExit { callbacks.append("latest") }, "Repeated remove lost the local exit")
            firstRequest?()
            try check(callbacks.isEmpty, "A repeated remove fired an older completion")
            let supersededByEntry = seat.pendingVehicleExit
            try check(seat.finishServerSeatPlacement(vehicle: "same-id", seat: passenger ? 1 : 0), "Could not return to the same seat")
            supersededByEntry?()
            try check(playback.inside && callbacks.isEmpty, "Late completion released the replacement seat")
            try check(seat.requestServerVehicleExit { callbacks.append("completed") } && playback.state == .leaving,
                      "A normal server removal skipped the local exit clip")
            for _ in 0..<300 { _ = playback.advanceSimulation(delta: 1.0 / 60, input: .init()) }
            try check(playback.state == .stood && callbacks.isEmpty, "Seated rider failed to reach the original standing clip endpoint")
            seat.pendingVehicleExit?()
            try check(callbacks == ["completed"], "The ordinary exit used a voluntary completion")
        }
        // Fresh local owners admitted by actual draw command blocks start at
        // zero even when the global interval contains older active time.
        let local=RendererCarrier();local.now=1;_=local.successfulDraw();local.now=1.2
        var s=local.successfulDraw()
        let driver=local.ownDriver(s.2,at:s.0,age:0.2,definition:f.0,library:f.1)!
        try near(driver.sample.pose.time,0,"new local driver cannot consume precreation time")
        try check(local.driverBoardingFeet == local.entryOrigin, "first driver sync stays at original foot position")
        let foot = SIMD3<Float>(12,19,4)
        local.ownRiderFeet = (foot, 0)
        try check(local.driverBoardingFeet == foot, "driver entry follows the animated feet")
        local.controllingRCVehicle=true
        try check(local.driverBoardingFeet == nil, "remote-controlled vehicles have no boarding ped")
        local.controllingRCVehicle=false
        try check(!local.finishServerSeatPlacement(vehicle:"other",seat:0) && local.driverBoardingFeet == foot, "unrelated placement changed the active car")
        try check(local.finishServerSeatPlacement(vehicle:"same-id",seat:0) && local.driverBoardingFeet == nil && local.ownRiderPlayback?.inside == true,
                  "server placement resolves in-progress driver entry without a second door animation")
        local.seatPlacedByServer=false
        local.ownRiderPlayback=nil;local.passengerSeat=1;local.now=1.4;s=local.successfulDraw()
        let passenger=local.ownPassenger(s.2,at:s.0,definition:f.0,library:f.1)!
        try near(passenger.sample.pose.time,0,"new local passenger cannot consume precreation time")
        try check(passenger.state == .entering, "player-initiated entry begins outside")
        for rate in [20, 30, 60, 120] {
            let installed = RendererCarrier()
            installed.usesInstalledGameplay = true
            installed.passengerSeat = 1
            installed.entryFacing = 1.3
            installed.riderDefinitions = .init(models:["invented":f.0])
            installed.skeletalLibrary = f.1
            installed.advancePassengerForTest(0)
            try check(installed.passengerBoardingFeet == installed.entryOrigin && installed.boardingFacing == installed.entryFacing,
                      "Passenger entry lost its initial on-foot pose before any draw")
            installed.ownRiderFeet = (foot, -0.8)
            try check(installed.boardingFacing == -0.8, "An animated pedestrian used the vehicle facing")
            for tick in 1...(rate * 8) {
                installed.now = Double(tick) / Double(rate)
                installed.advancePassengerForTest(1 / Double(rate))
            }
            try check(installed.passengerBoardingFeet == nil && installed.ownRiderPlayback?.consumeSimulationPose()?.state == .inside,
                      "Skipping Metal draws stalled passenger occupancy")
            var began = 0, finished = 0
            var releasedFeet: RendererCarrier.Feet?
            try check(installed.beginVehicleExit(onStart:{began+=1},onReady:{
                finished+=1
                releasedFeet=installed.ownRiderFeet
            }), "Seated passenger could not leave")
            try check(installed.exitCaptureCount == 1, "Exit lost the previous seated pose while Metal was skipped")
            if rate >= 60 { installed.installedFeetForTest = (foot, 1.75) }
            var queued = 0
            for _ in 0..<(rate * 8) {
                installed.advancePassengerForTest(1 / Double(rate))
                if queued == 0, let stood = installed.ownRiderPlayback?.simulationFrame(in: .stood) {
                    installed.consumePassenger(stood)
                    try check(installed.pendingVehicleExit != nil, "A rendered frame took over the installed exit")
                }
                if installed.checkInstalledExitForTest() { queued += 1 }
            }
            try check(queued == 1 && began == 1 && finished == 0, "A skipped Metal draw blocked or duplicated exit placement")
            if rate >= 60 { installed.installedFeetForTest = (foot + SIMD3(0, 0.4, 0), 1.8) }
            try check(installed.beginVehicleExit(onStart:{began+=1},onReady:{finished+=100}), "Queued placement did not consume a repeated button press")
            DispatchQueue.main.flush()
            try check(releasedFeet?.position == installed.installedFeetForTest?.position &&
                      releasedFeet?.heading == installed.installedFeetForTest?.heading,
                      "Queued exit placement ignored a newer vehicle pose or reused feet from entry")
            try check(finished == 1 && began == 1, "The queued exit completed twice or echoed its announcement")
        }
        let delayed = RendererCarrier()
        delayed.usesInstalledGameplay = true
        delayed.passengerSeat = 1
        delayed.now = 2
        try check(delayed.passengerBoardingFeet == nil, "An unavailable rig blocked passenger sync indefinitely")
        delayed.riderDefinitions = .init(models:["invented":f.0])
        delayed.skeletalLibrary = f.1
        delayed.advancePassengerForTest(0)
        try check(delayed.ownRiderPlayback?.inside == true, "Late resources replayed a completed passenger entry")
        local.ownRiderPlayback=nil;local.seatPlacedByServer=true
        let placed=local.ownPassenger(s.2,at:s.0,definition:f.0,library:f.1)!
        try check(placed.state == .inside && placed.doorPart == nil, "server placement is immediately seated")
        local.ownRiderPlayback=nil;local.passengerSeat=nil
        try check(local.ownDriver(s.2,at:s.0,age:0,definition:f.0,library:f.1)!.state == .inside,
                  "server-placed driver is seated on the first frame")
        local.seatPlacedByServer=false

        local.ownRiderPlayback=nil;local.now=1.6;s=local.successfulDraw()
        try check(local.ownDriver(s.2,at:s.0,age:4,definition:f.0,library:f.1)!.state == .inside,"old-entry sit policy preserved")
        // Same-frame commands replace the epoch and latest state, including
        // leave->enter and sit cancellation. Death is current input, not debt.
        let commands=try F.playback(f)
        commands.enter(at:2);commands.leave(at:2)
        let exit=commands.update(interval:interval(1.8,2),input:.init(dead:true))!
        try check(exit.state == .leaving,"same-frame enter/leave latest state")
        try near(exit.sample.pose.time,0,"same-frame leave zero age")
        if case .current?=exit.capture{}else{throw Failure(message:"same-frame current capture")}
        commands.enter(at:2.1);let enter=commands.update(interval:interval(2,2.1),input:.init())!
        try check(enter.state == .entering,"same-frame reentry owns new queue");try near(enter.sample.pose.time,0,"new entry epoch")
        commands.sit(at:2.1);let seated=commands.update(interval:interval(2,2.1),input:.init(dead:true))!
        try check(seated.state == .inside && seated.capture==nil && seated.doorPart==nil,"sit cancellation owns final frame")
        var deadFixture=try F.fixture(["deadLeft":1,"open":1,"getIn":1,"closeIn":1])
        deadFixture.0.clips["deadLeft"]="invented/deadleft"
        let dead=try F.playback(deadFixture);dead.sit(at:0)
        try check(dead.update(interval:interval(0,0.2),input:.init(dead:true))!.sample.pose.base=="invented/deadleft","latest dead input kept across slices")
        // Foreground rebase through the literal Renderer lifecycle method.
        let footA=RemoteFootClockSpy(),footB=RemoteFootClockSpy()
        local.remoteFootAnimations=["a":("same-model",footA),"b":("same-model",footB)]
        var retiredVoices:[NativeRemoteGunAudio.Event]=[]
        local.onRemoteGunAudio={retiredVoices.append($0)}
        _=local.remoteGunAudio.hold(identity:"rider",weapon:38,at:SIMD3(1,2,3))
        local.weaponFlashes.fire(identity:"own",weapon:38,left:false,twin:false,at:10)
        let priorRemoteResets=local.remoteRiderFootHandoff.resets
        local.now=10;local.resetDisplayClock();local.now=10.02
        try check(local.remoteRiderFootHandoff.resets==priorRemoteResets+1,"literal lifecycle retires remote vehicle-to-foot captures")
        try check(footA.resets==1 && footB.resets==1,"literal lifecycle rebases each remote foot owner")
        try check(local.remoteRootClockResets==1,"literal lifecycle retires the remote world-presentation owner")
        try near(delta(local.successfulDraw().2),0.02,"literal resume floor")
        try check(local.remoteRiderFootHandoff.ids==Set(local.remotePlayers.map(\.id)),"literal draw retains actual remote player identities")
        try check(local.renderClock.resets==1,"existing render clock still resets")
        try check(retiredVoices.count==1 && retiredVoices[0].key=="minigun:rider" && !retiredVoices[0].held && !retiredVoices[0].tail,"display reset stops the actual held sound without a delayed tail")
        try check(local.remoteGunAudio.advance(delta:1).isEmpty,"retired held sound cannot emit a later tail")
        try check(!local.weaponFlashes.visible(identity:"own",weapon:38,left:false,at:10.01),"display reset clears live flash timer")
        try check(local.localShotVehicles.isEmpty && local.localShotPeople.isEmpty && local.localShotVehicleSource==nil,"display reset retires old posed pedestrian and vehicle target namespace")
        try check(local.legacyNetworkCamera == nil,"display reset retires the old multiplayer camera sample")
        UIApplication.shared.applicationState = .inactive;local.now=10.1
        try rejected(local.successfulDraw().2)
        UIApplication.shared.applicationState = .active;local.now=13;local.resetDisplayClock();local.now=13.03
        try near(delta(local.successfulDraw().2),0.03,"no suspension debt after return")
        local.clearPoseClock();local.now=20
        let cleared=local.successfulDraw()
        try near(delta(cleared.2),0,"literal multiplayer reset clears pose history")
        try near(cleared.1,0,"existing shared clock reset preserved")
        try check(local.remoteServerTimeOffsetMilliseconds==nil,"existing server clock reset preserved")
    }

    static func blockedDoorOwnershipChecks() throws {
        let fixture = try F.fixture(F.authored)
        let model = simd_float4x4(simd_quatf(angle: 0.3, axis: SIMD3<Float>(0, 1, 0)))
        let driver = try F.playback(fixture)
        let anchor = SIMD3<Float>(-0.4, 0, 0.2)
        let root = anchor + SIMD3<Float>(fixture.1.rootPosition("invented/getout", at: fixture.2["getOut"]!))
        let point = model * SIMD4(root, 1)
        let ground = model * SIMD4(anchor.x, anchor.y, -0.8, 1)
        try check(driver.doorExitFeet(side: -1, model: model).map {
            simd_distance($0, SIMD3(point.x, point.y, ground.z)) < 0.00001
        } == true, "Clearance must follow the end of the get-out root on the vehicle's ground plane")

        for (offline, seat) in [(true, 0), (false, 0), (false, 1)] {
            try blockedDoorOwnershipChecks(fixture: fixture, offline: offline, seat: seat)
        }
        try movingDriverExitChecks(fixture)

        var withoutExit = F.authored
        withoutExit.removeValue(forKey: "getOut")
        let incomplete = try F.fixture(withoutExit)
        for seat in [0, 1] {
            try blockedDoorWithoutClipChecks(fixture: incomplete, seat: seat)
        }
    }

    static func blockedDoorWithoutClipChecks(fixture: Fixture, seat: Int) throws {
        let owner = RendererCarrier()
        let playback = NativeRiderPlayback(definition: fixture.0, seat: seat, library: fixture.1)!
        owner.usesInstalledGameplay = true
        owner.riderDefinitions = .init(models: ["invented": fixture.0])
        owner.skeletalLibrary = fixture.1
        owner.passengerSeat = seat == 0 ? nil : seat
        let side = fixture.0.seats[seat].side
        owner.ownRiderSide = -side
        owner.nativeVehicleTransform = matrix_identity_float4x4
        owner.ownRiderPlayback = playback
        playback.sit()
        try check(playback.doorExitFeet(side: side, model: matrix_identity_float4x4) == nil,
                  "Fixture must lack the occupied seat's exit clip")

        var announcements = 0, refusals = 0, releases = 0
        var landing: SIMD3<Float>?
        func requestExit() -> Bool {
            owner.beginVehicleExit(onStart: { announcements += 1 }, onBlocked: { refusals += 1 }, onReady: {
                releases += 1
                landing = owner.checkedDoorLanding
            })
        }
        try check(requestExit() && refusals == 1 && announcements == 0 && playback.inside,
                  "A missing exit clip bypassed occupied-door clearance")

        let clear = SIMD3<Float>(1.6 * Float(side), 0.1, 0)
        owner.exitGround = clear
        try check(requestExit() && playback.state == .stood && announcements == 0, "A clear door could not exit without its clip")
        playback.advanceSimulation(delta: 1.0 / 60, input: .init())
        try check(owner.checkInstalledExitForTest(), "The unanimated exit did not queue its handoff")
        owner.exitGround = nil
        DispatchQueue.main.flush()
        try check(playback.inside && refusals == 2 && releases == 0, "A late obstruction lost the seat")

        owner.exitGround = clear
        owner.installedFeetForTest = (SIMD3(0.4 * Float(side), 0, 0), 0)
        try check(requestExit(), "A cleared door did not retry")
        playback.advanceSimulation(delta: 1.0 / 60, input: .init())
        try check(owner.checkInstalledExitForTest(), "The repeated exit did not queue")
        DispatchQueue.main.flush()
        try check(landing == clear && releases == 1 && owner.lastDoorTarget == nil,
                  "Missing animation must use the occupied door's physical clearance")
    }

    static func movingDriverExitChecks(_ fixture: Fixture) throws {
        let owner = RendererCarrier()
        let playback = try F.playback(fixture)
        owner.usesClassicPlayerMovement = true
        owner.usesInstalledGameplay = true
        owner.riderDefinitions = .init(models: ["invented": fixture.0])
        owner.ownRiderPlayback = playback
        owner.nativeVehicleTransform = matrix_identity_float4x4
        owner.nativeVehicleWheels = [(0, 0.8)]
        let velocity = SIMD3<Float>(-26.4, 0, 0)
        owner.groundVehicle?.nativeLinearVelocity = velocity
        playback.sit()
        var blocked = false, releases = 0, announcements = 0, side: Int?, momentum: SIMD3<Float>?
        var ordered = [String]()
        func request() -> Bool {
            owner.beginVehicleExit(onStart: {
                announcements += 1
                ordered.append("notify")
                // The wire exit must still find the driver in the car.
                assert(owner.ownRiderPlayback?.inside == true)
            }, onBlocked: { blocked = true }, onReady: {
                releases += 1
                ordered.append("release")
                side = owner.movingDriverExit?.side
                momentum = owner.movingDriverExit?.velocity
            })
        }
        try check(request() && blocked && releases == 0 && announcements == 0 && playback.inside,
                  "Blocked moving exit must keep the seat and suppress notification")
        owner.exitGround = SIMD3(-1.6, 0, 0)
        try check(request() && releases == 1 && announcements == 1 && ordered == ["notify", "release"] &&
                  side == -1 && momentum == velocity, "Moving exit must notify before releasing the driver with chassis momentum")
        try check(owner.checkedDoorLanding == nil && owner.movingDriverExit == nil, "A later exit must not inherit the rollout")
        owner.footAnimator?.available = false
        try check(request() && releases == 1 && playback.state == .leaving, "A missing rollout track must keep the normal door path")
    }

    static func blockedDoorOwnershipChecks(fixture: Fixture, offline: Bool, seat: Int) throws {
        let owner = RendererCarrier()
        let playback = NativeRiderPlayback(definition: fixture.0, seat: seat, library: fixture.1)!
        owner.installedOffline = offline
        owner.riderDefinitions = .init(models: ["invented": fixture.0])
        owner.skeletalLibrary = fixture.1
        owner.passengerSeat = seat == 0 ? nil : seat
        let side: Float = seat == 0 ? -1 : 1
        owner.ownRiderSide = -Int(side)
        owner.usesInstalledGameplay = true
        owner.nativeVehicleTransform = matrix_identity_float4x4
        owner.ownRiderPlayback = playback
        owner.drivingSpeed = 4
        owner.nativeVehicleWheels = [(0, 0.8)]
        playback.sit()
        var begins = 0, releases = 0, blocks = 0
        var releasedAt: SIMD3<Float>?
        let start = { begins += 1 }
        let ready = { releases += 1; releasedAt = owner.checkedDoorLanding }
        let blocked = { blocks += 1 }
        func requestExit() -> Bool { owner.beginVehicleExit(onStart: start, onBlocked: blocked, onReady: ready) }
        func completeAnimation() throws {
            for _ in 0..<90 { playback.advanceSimulation(delta: 1.0 / 60, input: .init()) }
            try check(owner.checkInstalledExitForTest(), "Animation did not reach placement")
            DispatchQueue.main.flush()
        }
        try check(requestExit() && blocks == 1 && begins == 0 && playback.inside,
                  "A blocked door started the exit before its clearance check")
        owner.exitGround = SIMD3(side * 1.5, 0, 0)
        try check(requestExit() && playback.state == .leaving && begins == 0 &&
                  owner.riderWireAction == (seat == 0 ? 2 : 4),
                  "The cleared door should animate the occupied seat without early legacy release")
        owner.exitGround = nil
        try completeAnimation()
        try check(blocks == 2 && releases == 0 && playback.inside && owner.ownRiderFeet == nil,
                  "A newly blocked door released the seat instead of restoring it")
        let landing = SIMD3<Float>(side * 1.6, 0.1, 0)
        owner.exitGround = landing
        try check(requestExit() && playback.state == .leaving && begins == 0, "A retried exit did not start")
        let startTarget = owner.lastDoorTarget!
        owner.nativeVehicleTransform!.columns.3.y += 3
        try completeAnimation()
        try check(releases == 1 && owner.ownRiderFeet?.position == landing && blocks == 2,
                  "The validated door landing did not reach the foot handoff")
        try check(owner.lastDoorTarget == startTarget + SIMD3(0, 3, 0), "A rolling car fell back to the stale door position")
        try check(releasedAt == landing && owner.checkedDoorLanding == nil, "The checked point was not scoped to the release")
        playback.sit()
        owner.exitGround = nil
        try check(owner.requestServerVehicleExit { releases += 1 } && playback.state == .leaving,
                  "A server-directed release was blocked by the voluntary door check")
        try completeAnimation()
        try check(releases == 2 && blocks == 2, "Server release did not retain its emergency placement path")
    }

    static func groundedCrawlOwnershipChecks() throws {
        let fixture = try F.fixture(F.authored, crawl: true)
        let owner = RendererCarrier(), playback = try F.playback(fixture)
        owner.installedOffline = true
        owner.usesInstalledGameplay = true
        owner.ownRiderPlayback = playback
        owner.nativeVehicleTransform = simd_float4x4(simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 1, 0)))
        playback.sit()
        var begins = 0, releases = 0
        let start = { begins += 1 }, ready = { releases += 1 }
        try check(owner.beginVehicleExit(onStart: start, onReady: ready) && playback.inside && begins == 0,
                  "An unavailable roof exit released the native player's seat")
        owner.exitGround = SIMD3(1.7, 0.1, 0)
        owner.crawlClear = false
        try check(owner.beginVehicleExit(onStart: start, onReady: ready) && playback.inside && begins == 0,
                  "A wall across the crawl could not hold the native player's seat")
        owner.crawlClear = true
        try check(owner.beginVehicleExit(onStart: start, onReady: ready) && begins == 1 && releases == 0,
                  "A clear roof exit did not start native playback")
        for _ in 0..<90 { playback.advanceSimulation(delta: 1.0 / 60, input: .init()) }
        try check(!owner.checkInstalledExitForTest() && releases == 0 && playback.consumeSimulationPose()?.sample.pose.base == "ped/car_crawloutrhs",
                  "Seat released before the original crawl association completed")
        for _ in 0..<35 { playback.advanceSimulation(delta: 1.0 / 60, input: .init()) }
        try check(owner.checkInstalledExitForTest() && owner.pendingVehicleExit == nil && !owner.checkInstalledExitForTest(),
                  "The completed crawl did not consume the seat-release request exactly once")
    }
    static func remoteChecks()throws {
        let f=try F.fixture(F.authored)
        for driver in [false,true] {
            let carrier=RendererCarrier();var player=Player(),actor=Actor()
            func draw(_ time:Double,consume:Bool=true,model:String="invented")->NativeRiderPlayback.Frame? {
                carrier.now=time;let s=carrier.successfulDraw()
                guard consume else{return nil}
                if driver{return carrier.driver(s.2,at:s.0,player:player,model:model,actor:actor,source:f.0,library:f.1)}
                return carrier.passenger(s.2,at:s.0,player:player,vehicleID:player.vehicleID!,model:model,actor:actor,definition:f.0,library:f.1)
            }
            _=draw(100,consume:false)
            try near(draw(100.2)!.sample.pose.time,0,"new remote command zero age")
            try near(draw(100.4)!.sample.pose.time,0.2,"duplicate action does not reset")
            player.action=0
            try near(draw(100.45)!.sample.pose.time,0.25,"ignored default while entering preserves epoch")
            _=draw(100.6,consume:false);_=draw(100.8,consume:false)
            try near(draw(101)!.sample.pose.time,0.45,"culled/resource owner receives latest global interval only")
            // No successful draws were made during this gap. It is admitted
            // globally through0.5; no per-owner previous-visible clock exists.
            try near(draw(101.2)!.sample.pose.time,0.65,"failed draw does not consume a clock sample")
            let held=draw(102)!
            try near(held.sample.pose.time,0.65,"long active gap holds phase")
            actor=Actor()
            try near(draw(102.2)!.sample.pose.time,0,"actor replacement creates a fresh owner")
            player.vehicleID="replacement"
            try near(draw(102.4)!.sample.pose.time,0,"vehicle replacement creates fresh owner")
            if !driver {player.ridingSeat=0;try near(draw(102.6)!.sample.pose.time,0,"seat replacement creates fresh owner")}
            try near(draw(102.8,model:"replacement-model")!.sample.pose.time,0,"model replacement creates fresh owner")
            player.action=2
            try near(draw(103)!.sample.pose.time,0,"new remote leave starts at admission")
            try check(carrier.remoteRiderPlayback[player.id]!.1.state == .leaving,"remote latest leave state")
            player.action=1;player.life=0
            try near(draw(103.2)!.sample.pose.time,0,"dead input does not age a new command")
        }
    }
    static func openDoorCommandChecks()throws {
        let f=try F.fixture(F.authored)
        for driver in [false,true] { for action in [1,3,2] {
            let carrier=RendererCarrier(),actor=Actor()
            var player=Player();player.ridingSeat=driver ? 0:1;player.action=action
            let part=driver && action != 3 ? 2:3
            player.vehicleDamage=String(1 << part)
            carrier.now=10;let interval=carrier.successfulDraw()
            let frame=driver ? carrier.driver(interval.2,at:interval.0,player:player,actor:actor,source:f.0,library:f.1) :
                carrier.passenger(interval.2,at:interval.0,player:player,vehicleID:"car",damage:player.vehicleDamage,actor:actor,definition:f.0,library:f.1)
            guard let frame else{throw Failure(message:"open door command missing playback")}
            try check(frame.state == (action==2 ? .leaving:.entering),"open door bypassed rider command")
            try check(frame.doorPart==part,"remote open door changed seat side")
            try near(frame.doorOpen,1,"literal remote command lost existing open door")
            try check(frame.sample.pose.base == (action==2 ? "invented/getout":"invented/getin"),"remote open entry replayed door-opening phase")
        } }
        for seat in [0,1] {
            let carrier=RendererCarrier()
            carrier.passengerSeat=seat==0 ? nil:seat
            carrier.riderDefinitions = .init(models:["invented":f.0])
            carrier.ownRiderPlayback=NativeRiderPlayback(definition:f.0,seat:seat,library:f.1)
            carrier.ownRiderPlayback!.sit(at:0)
            carrier.groundVehicle!.damageController!.state.openParts.insert(seat+2)
            carrier.groundVehicle!.damageController!.state.doors[seat+2].angle=1
            carrier.passengerFrame=Shared(vehicle:Vehicle(damage:String(1 << (seat+2))))
            try check(carrier.beginVehicleExit(onReady:{}),"local open-door exit not accepted")
            let frame=carrier.ownRiderPlayback!.update(interval:interval(0,0),input:.init())!
            try check(frame.state == .leaving && frame.doorPart==seat+2,"local open-door exit changed occupant")
            try near(frame.doorOpen,1,"literal local exit lost existing open door")
        }
    }
    static func ownedRightDoorCommandChecks()throws {
        let f=try F.fixture(F.authored)
        for installed in [false,true] {
            let carrier=RendererCarrier()
            carrier.riderDefinitions = .init(models:["invented":f.0])
            carrier.groundVehicle!.damageController!.state.openParts.insert(3)
            carrier.groundVehicle!.damageController!.state.doors[3].angle=1
            let start=SIMD3<Float>(2,0,0)
            let frame=installed ? carrier.installedDriverCommand(definition:f.0,library:f.1,entryOrigin:start,damage:"8") :
                carrier.ownDriver(interval(0,0),at:0,age:0,definition:f.0,library:f.1,entryOrigin:start)
            guard let frame else{throw Failure(message:"owned right entry missing frame")}
            try check(frame.state == .entering && frame.doorPart==3,"owned driver did not select the right entry door")
            try near(frame.doorOpen,1,"owned right entry read the left door state")
            let seated=try F.advance(carrier.ownRiderPlayback!,to:4,schedule:[1/60.0])
            try check(seated.state == .inside,"right entry failed to finish its shuffle")
            carrier.now=4
            try check(carrier.beginVehicleExit(onReady:{}),"right-entry driver could not request exit")
            let leaving=carrier.ownRiderPlayback!.update(interval:interval(4,4),input:.init())!
            try check(leaving.state == .leaving && leaving.doorPart==2,"driver exit reused the passenger entry door")
            try near(leaving.doorOpen,0,"driver exit reused the right entry opening")
        }
    }
    static func burningExitOwnerChecks()throws {
        // Binary-exact authored phase lengths isolate the outside-close boundary;
        // these are not measurements of retail animation duration or fire timing.
        let f=try F.fixture(["getOut":0.375,"closeOut":0.25])
        func setup(_ mode:String)throws->RendererCarrier {
            let c=RendererCarrier(),seat=mode=="driver" ? 0:1
            c.riderDefinitions = .init(models:["invented":f.0]);c.skeletalLibrary=f.1
            c.passengerSeat=seat==0 ? nil:seat;c.passengerFrame=seat==0 ? nil:Shared()
            c.usesInstalledGameplay=mode=="installed-passenger"
            c.ownRiderPlayback=NativeRiderPlayback(definition:f.0,seat:seat,library:f.1)
            c.ownRiderPlayback!.sit(at:0)
            try check(c.beginVehicleExit(onReady:{}),"burning fixture exit admission")
            return c
        }
        func advance(_ c:RendererCarrier,_ mode:String,_ start:Double,_ end:Double)throws->NativeRiderPlayback.Frame {
            c.now=end
            let frame:NativeRiderPlayback.Frame?
            if mode=="driver" {
                frame=c.ownRiderPlayback!.update(interval:interval(start,end),input:c.driverInputForTest)
            }else if mode=="installed-passenger" {
                c.advancePassengerForTest(end-start);frame=c.ownRiderPlayback!.consumeSimulationPose()
            }else {
                frame=c.ownPassenger(interval(start,end),at:end,definition:f.0,library:f.1)
            }
            guard let frame else{throw Failure(message:"local exit owner lost its pose: "+mode)}
            return frame
        }
        for mode in ["driver","installed-passenger","draw-passenger"] {
            let cases=mode=="driver" ? ["healthy","burning","held"]:
                ["healthy","burning","shared-hot","shared-wreck","shared-threshold","physical-cold","physical-hot","physical-health","unattached","held"]
            for name in cases {
                let c=try setup(mode)
                switch name {
                case "burning":
                    c.groundVehicle!.damageController!.state.burning=true
                    if mode != "driver" {c.groundVehicle!.others["same-id"] = .init(health:1000,burning:true)}
                case "shared-hot":c.passengerFrame!.vehicle.health=249
                case "shared-wreck":c.passengerFrame!.vehicle.health=0
                case "shared-threshold":c.passengerFrame!.vehicle.health=250
                case "physical-cold":
                    c.passengerFrame!.vehicle.health=100
                    c.groundVehicle!.others["same-id"] = .init(health:100,burning:false)
                case "physical-hot":c.groundVehicle!.others["same-id"] = .init(health:1000,burning:true)
                case "physical-health":c.groundVehicle!.others["same-id"] = .init(health:249,burning:nil)
                case "unattached":
                    c.passengerFrame=nil;c.groundVehicle!.damageController!.state.burning=true
                case "held":c.exitFootIntent=true
                default:break
                }
                let skip=["burning","shared-hot","physical-hot","physical-health","held"].contains(name)
                _=try advance(c,mode,0,0)
                _=try advance(c,mode,0,0.25)
                let frame=try advance(c,mode,0.25,0.375)
                if skip {
                    try check(frame.state == .stood,"burning or held exit still closes outside door: "+mode+"/"+name)
                    try near(frame.doorOpen,1,"skipped close lost its open door")
                    if mode=="installed-passenger" {
                        try check(frame.releasedDoor == nil,"simulation door event leaked into the presentation pose")
                    }else {
                        try check(frame.releasedDoor?.0 == (mode=="driver" ? 2:3),"skipped close released the wrong occupant door")
                    }
                }else {
                    try check(frame.state == .leaving && frame.sample.pose.base=="invented/closeout",
                              "healthy, submerged or wrecked observation incorrectly skipped close: "+mode+"/"+name)
                }
            }
            // Fire is observed at phase admission, without latching an earlier
            // transient or interrupting a close animation already in progress.
            let c=try setup(mode)
            _=try advance(c,mode,0,0)
            _=try advance(c,mode,0,0.25)
            c.groundVehicle!.damageController!.state.burning=true
            if mode != "driver" {c.groundVehicle!.others["same-id"] = .init(health:200,burning:true)}
            let late=try advance(c,mode,0.25,0.375)
            try check(late.state == .stood,"late fire did not skip unstarted outside close: "+mode)
            let closing=try setup(mode)
            _=try advance(closing,mode,0,0)
            _=try advance(closing,mode,0,0.375)
            closing.groundVehicle!.damageController!.state.burning=true
            if mode != "driver" {closing.groundVehicle!.others["same-id"] = .init(health:200,burning:true)}
            let held=try advance(closing,mode,0.375,0.5)
            try check(held.state == .leaving && held.sample.pose.base=="invented/closeout",
                      "new fire interrupted an already started outside close: "+mode)
            let extinguished=try setup(mode)
            extinguished.groundVehicle!.damageController!.state.burning=true
            if mode != "driver" {extinguished.groundVehicle!.others["same-id"] = .init(health:200,burning:true)}
            _=try advance(extinguished,mode,0,0.25)
            extinguished.groundVehicle!.damageController!.state.burning=false
            extinguished.groundVehicle!.others.removeAll()
            let normal=try advance(extinguished,mode,0.25,0.375)
            try check(normal.state == .leaving && normal.sample.pose.base=="invented/closeout",
                      "extinguished fire latched an earlier skip: "+mode)
        }
        // A remote observer must not borrow this machine's local fire/input.
        for seat in [0,1] {
            let c=RendererCarrier(),actor=Actor();c.exitFootIntent=true
            c.groundVehicle!.damageController!.state.burning=true
            var peer=Player();peer.ridingSeat=seat;peer.action=2
            func remote(_ start:Double,_ end:Double)->NativeRiderPlayback.Frame? {
                if seat==0{return c.driver(interval(start,end),at:end,player:peer,actor:actor,source:f.0,library:f.1)}
                return c.passenger(interval(start,end),at:end,player:peer,vehicleID:"car",actor:actor,definition:f.0,library:f.1)
            }
            _=remote(0,0);_=remote(0,0.25)
            let frame=remote(0.25,0.375)
            try check(frame?.state == .leaving && frame?.sample.pose.base=="invented/closeout",
                      "remote exit inherited local fire or movement")
        }
    }
    static func passengerDoorReleaseChecks()throws {
        let f=try F.fixture(["open":0.125,"getIn":0.125,"closeIn":0.125,"getOut":0.125,"closeOut":0.125])
        for installed in [false,true] {for action in ["entry","exit","held-exit"] {for ownership in ["offline","network","missing","rigless"] {
            let c=RendererCarrier(),entry=OtherDoorEntry()
            c.riderDefinitions = .init(models:["invented":f.0]);c.skeletalLibrary=f.1
            c.passengerSeat=1;c.passengerFrame=Shared();c.usesInstalledGameplay=installed
            entry.source.offlineDamage=ownership != "network"
            let damage=entry.rig!.damage!
            damage.doors[3].open = -1.4
            if ownership=="rigless" {entry.rig=nil}
            if ownership != "missing" {c.groundVehicle!.others.entries["same-id"]=entry}
            c.ownRiderPlayback=NativeRiderPlayback(definition:f.0,seat:1,library:f.1)
            if action=="entry" {c.ownRiderPlayback!.enter(at:0,side:1)}
            else {
                c.ownRiderPlayback!.sit(at:0)
                c.exitFootIntent=action=="held-exit"
                try check(c.beginVehicleExit(onReady:{}),"passenger release exit admission")
            }
            for step in 0...6 {
                let end=Double(step)*0.125,start=max(0,end-0.125);c.now=end
                if installed {c.advancePassengerForTest(end-start);_=c.ownRiderPlayback!.consumeSimulationPose()}
                else {_=c.ownPassenger(interval(start,end),at:end,definition:f.0,library:f.1)}
            }
            try check(c.ownRiderPlayback!.state == (action=="entry" ? .inside:.stood),"passenger animation did not finish")
            if ownership=="offline" {
                try check(damage.releases.count==1,"passenger door release missing or repeated: \(installed)/\(action)")
                try check(damage.releases[0].0==3,"passenger release changed the driver door")
                try near(damage.releases[0].1,action=="held-exit" ? -1.4:0,"shared damage did not receive the terminal hinge angle")
            }else {
                try check(damage.releases.isEmpty,"passenger changed damage without an offline physical owner: "+ownership)
            }
            // The same literal sink must reject unknown bodies and invalid parts.
            c.groundVehicle!.others.releaseDoor("absent",part:3,amount:1)
            c.groundVehicle!.others.releaseDoor("same-id",part:-1,amount:1)
            c.groundVehicle!.others.releaseDoor("same-id",part:8,amount:1)
            try check(damage.releases.count==(ownership=="offline" ? 1:0),"invalid release reached a damage owner")
        }}}
    }
    static func localDoorAngleChecks()throws {
        let f=try F.fixture(F.authored)
        for limit in [-1.4,1.4] {for fraction in [0.0,0.2,0.6,1.0] {
            let carrier=RendererCarrier()
            carrier.riderDefinitions = .init(models:["invented":f.0])
            carrier.ownRiderPlayback=try F.playback(f);carrier.ownRiderPlayback!.sit(at:0)
            let state=carrier.groundVehicle!.damageController!.state
            state.doors[2].open=limit;state.doors[2].angle=limit*fraction
            if fraction>0 {state.openParts.insert(2)}
            try check(carrier.beginVehicleExit(onReady:{}),"partial-door exit not accepted")
            let frame=carrier.ownRiderPlayback!.update(interval:interval(0,0),input:.init())!
            try near(frame.doorOpen,fraction,"literal local exit discarded physical hinge angle")
        }}
    }
    static func remoteExitPlacementChecks() throws {
        let fixture = try F.fixture(["getOut": 0.03, "closeOut": 0.03])
        for seat in [0, 1] {
            let sender = RendererCarrier(), observer = RendererCarrier(), actor = Actor()
            guard let own = NativeRiderPlayback(definition: fixture.0, seat: seat, library: fixture.1)
            else { throw Failure(message: "Missing authored seat") }
            own.sit(at: 0)
            sender.ownRiderPlayback = own
            sender.passengerSeat = seat == 0 ? nil : seat
            sender.ownRiderSide = seat == 0 ? -1 : 1
            var peer = Player()
            peer.ridingSeat = seat
            func publish(_ time: Double) -> NativeRiderPlayback.Frame? {
                peer.action = sender.riderWireAction
                observer.now = time
                let (_, _, interval) = observer.successfulDraw()
                if seat == 0 {
                    return observer.driver(interval, at: time, player: peer, actor: actor,
                                           source: fixture.0, library: fixture.1)
                }
                return observer.passenger(interval, at: time, player: peer, vehicleID: "car", actor: actor,
                                          definition: fixture.0, library: fixture.1)
            }
            try check(publish(0)?.state == .inside, "Observer starts in the occupied seat")
            var placed = false
            try check(sender.beginVehicleExit {
                sender.deferVehicleExit { placed = true }
            }, "Local get-out starts")
            try check(publish(0.01)?.state == .leaving, "Observer starts the same exit")
            let stood = own.update(interval: interval(0, 0.2), input: .init())!
            try check(stood.state == .stood, "Local get-out reaches its standing endpoint")
            if seat == 0 { sender.consumeDriver(stood) } else { sender.consumePassenger(stood) }
            DispatchQueue.main.flush()
            try check(sender.driving && sender.pendingExitPlacement != nil && !placed, "Foot placement is deferred")
            for time in [0.21, 0.41, 0.61] {
                let frame = publish(time)
                try check(frame?.state == .stood && frame?.sample.pose.base == "ped/idle_stance",
                          "Remote occupant reseated before delayed foot placement")
                try check(frame?.sample.anchor == stood.sample.anchor, "Remote actor lost the exit endpoint")
            }
            sender.pendingExitPlacement?()
            sender.resetOwnerForTest()
            try check(placed && sender.riderWireAction == 0, "Retiring occupancy clears the exit action")
        }
    }
    static func queuedExitOwnershipChecks()throws {
        let f=try F.fixture(["open":0.03125,"getIn":0.03125,"closeIn":0.03125,"getOut":0.03125,"closeOut":0.03125])
#if HISTORICAL_CONTROLS
        let historical=RendererCarrier(),old=try F.playback(f)
        historical.ownRiderPlayback=old;old.sit()
        var staleCompletions=0
        _=historical.beginHistoricalVehicleExit{staleCompletions+=1}
        historical.consumeDriver(old.update(delta:0.2,input:.init())!)
        let stale=DispatchQueue.main.queued.removeFirst(),replacement=try F.playback(f)
        replacement.sit(at:0.2);historical.admitOwnerForTest(replacement)
        stale()
        try check(staleCompletions==1,"literal historical dequeued callback reaches replacement negative")
#endif
        for passenger in [false,true] {
            let carrier=RendererCarrier(),playback=try F.playback(f)
            carrier.ownRiderPlayback=playback;playback.sit(at:0);carrier.now=0
            var completions=0
            try check(carrier.beginVehicleExit{completions+=1},"normal queued exit admitted")
            let frame=playback.update(interval:interval(0,0.2),input:.init())!
            try check(frame.state == .stood,"actual exit phases complete before queue")
            if passenger {carrier.consumePassenger(frame);carrier.consumePassenger(frame)}
            else {carrier.consumeDriver(frame);carrier.consumeDriver(frame)}
            try check(DispatchQueue.main.queued.count==1 && completions==0,"one deferred completion for repeated final frame")
            DispatchQueue.main.flush()
            try check(completions==1,"unchanged owner completion delivered once")
        }
        // The ready closure is removed from pendingVehicleExit by the actual
        // caller before each invalidation. Clearing pending alone cannot save
        // it; its captured generation, object identity and driving must guard it.
        for mode in ["reset","placement","new-driver-same-id","new-passenger-same-id","identity-only","driving-only"] {
            let carrier=RendererCarrier(),old=try F.playback(f)
            carrier.ownRiderPlayback=old;old.sit(at:0);carrier.now=0
            var completions=0
            _=carrier.beginVehicleExit{completions+=1}
            let stood=old.update(interval:interval(0,0.2),input:.init())!
            carrier.consumeDriver(stood)
            try check(carrier.pendingVehicleExit==nil && DispatchQueue.main.queued.count==1,"old exit has already been dequeued")
            let dequeued=DispatchQueue.main.queued.removeFirst(),serial=carrier.vehicleExitSerial
            let replacement=try F.playback(f);replacement.sit(at:0.2)
            switch mode {
            case "reset":carrier.resetOwnerForTest();try check(carrier.vehicleExitSerial != serial,"actual reset discard advances generation");carrier.admitOwnerForTest(replacement)
            case "placement":carrier.revokeVehicleForServerPlacement();try check(carrier.vehicleExitSerial != serial,"actual authoritative TP revoke advances generation");carrier.admitOwnerForTest(replacement)
            case "new-driver-same-id":carrier.admitOwnerForTest(replacement);try check(carrier.vehicleExitSerial != serial,"actual driver-enter reset advances generation")
            case "new-passenger-same-id":carrier.admitOwnerForTest(replacement,passenger:true);try check(carrier.vehicleExitSerial != serial,"actual passenger-enter reset advances generation")
            case "identity-only":carrier.ownRiderPlayback=replacement;try check(carrier.vehicleExitSerial==serial,"identity-only adversarial fixture")
            default:carrier.driving=false;try check(carrier.ownRiderPlayback === old && carrier.vehicleExitSerial==serial,"driving-only adversarial fixture")
            }
            if carrier.driving {try check(carrier.currentVehicleID=="same-id","same vehicle identifier intentionally retained")}
            dequeued()
            try check(completions==0,"stale dequeued exit reached a replacement owner: "+mode)
        }
        var owner:RendererCarrier?=RendererCarrier()
        owner!.ownRiderPlayback=try F.playback(f);owner!.ownRiderPlayback!.sit(at:0)
        var completions=0
        _=owner!.beginVehicleExit{completions+=1}
        let stood=owner!.ownRiderPlayback!.update(interval:interval(0,0.2),input:.init())!
        owner!.consumeDriver(stood)
        let dequeued=DispatchQueue.main.queued.removeFirst()
        weak var releasedPlayback=owner!.ownRiderPlayback
        weak var releasedOwner=owner
        owner=nil
        try check(releasedOwner==nil && releasedPlayback==nil,"queued callback does not retain retired renderer or playback")
        dequeued();try check(completions==0,"disposed owner callback is harmless")
    }
    static func main() {
        do {
            try burningExitOwnerChecks()
            try passengerDoorReleaseChecks()
            try clockChecks();try exactSingleCallChecks();try wrapperChecks();try rejectedChecks()
            try rateChecks();try rendererOwnershipChecks();try blockedDoorOwnershipChecks();try groundedCrawlOwnershipChecks();try remoteChecks();try openDoorCommandChecks();try ownedRightDoorCommandChecks();try localDoorAngleChecks();try remoteExitPlacementChecks();try queuedExitOwnershipChecks()
            let result:[String:Any]=["status":"PASS","checks":checks,"fixtureChecks":F.checks,
                "authoredRateWitnesses":negativeWitnesses,
                "literalHistoricalWitnesses":historicalExecuted ? negativeWitnesses:[],"actualPlaybackAndCLP1":true,
                "historicalExecuted":historicalExecuted,"literalHistoricalQueuedExitWitness":historicalExecuted,
                "literalRendererClockCommandsCacheAndCompletion":true,"renderedOrRetailAcceptance":false]
            print(String(data:try JSONSerialization.data(withJSONObject:result,options:[.sortedKeys]),encoding:.utf8)!)
        }catch {
            let reason=(error as? Failure)?.message ?? String(describing:error)
            let result:[String:Any]=["status":"FAIL","checks":checks,"fixtureChecks":F.checks,"failure":reason]
            print(String(data:try! JSONSerialization.data(withJSONObject:result,options:[.sortedKeys]),encoding:.utf8)!)
            exit(1)
        }
    }
}
