// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

@main enum GroundMomentumSmoke {
    struct Failure:Error {let message:String}
    static var checks=0,maxError=0.0
    static func check(_ value:Bool,_ message:String)throws {
        checks+=1;if !value{throw Failure(message:message)}
    }
    static func near(_ a:SIMD3<Double>,_ b:SIMD3<Double>,_ message:String)throws {
        let error=simd_distance(a,b);maxError=max(maxError,error)
        try check(error.isFinite && error<0.0001,message)
    }
    static let velocities:[SIMD3<Double>]=[SIMD3(8,2,-3),SIMD3(-0.2,0,0.1),SIMD3(80,4,-30),.zero]
    // Independent canonical tick oracle. The schedule property below, rather
    // than a second fractional integrator, distinguishes the former Euler bug.
    static func authoredTicks(_ velocity:SIMD3<Double>)->[SIMD3<Double>] {
        var velocity=SIMD3(velocity.x,-velocity.z,0),active=true,result=[SIMD3<Double>]()
        for _ in 0..<300 {
            result.append(active ? velocity*0.02:.zero)
            if active {velocity*=0.96;active=simd_length_squared(velocity)>=0.09}
        }
        return result
    }
    static func expected(_ ticks:[SIMD3<Double>],at time:Double)->SIMD3<Double> {
        let count=min(ticks.count,Int(floor(time*50+1e-10)))
        var sum=ticks.prefix(count).reduce(.zero,+)
        if count<ticks.count{sum+=ticks[count]*max(0,(time-Double(count)*0.02)/0.02)}
        return sum
    }
    static func scheduleChecks(velocity:SIMD3<Double>,ticks:[SIMD3<Double>])throws {
        for total in [0.005,0.017,0.02,0.033,0.1,0.999,1.3,1.62,1.7,3.0,6.0] {
            for rate in [15.0,30,50,60,90,120,144] {
                let motor=NativeFootLocomotion();motor.setKnockMomentum(velocity)
                var clock=NativeGameFrameClock(),time=0.0,travel=SIMD3<Double>.zero
                _=clock.advance(timestamp:0,active:true)
                while time<total-1e-12 {
                    time=min(total,time+1/rate)
                    for step in clock.advance(timestamp:time,active:true).steps {
                        travel+=SIMD3<Double>(motor.groundMomentum(delta:step))
                    }
                }
                try near(travel,expected(ticks,at:total),"grounded momentum depends on render schedule")
            }
        }
    }
    static func boundaries()throws {
        let value=NativeFootLocomotion(),fresh=NativeFootLocomotion(),velocity=SIMD3<Double>(8,2,-3)
        value.setKnockMomentum(velocity);_=value.groundMomentum(delta:0.017)
        for invalid in [Double.nan,.infinity,-0.01,0,0.50001] {
            try check(value.groundMomentum(delta:invalid) == .zero,"invalid time moved grounded knock")
        }
        value.setKnockMomentum(velocity);fresh.setKnockMomentum(velocity)
        try near(SIMD3<Double>(value.groundMomentum(delta:0.02)),SIMD3<Double>(fresh.groundMomentum(delta:0.02)),"reseed retained old tick phase")
        value.reset(heading:1)
        try check(value.groundMomentum(delta:0.02) == .zero,"reset retained external momentum")
        value.setKnockMomentum(velocity);fresh.setKnockMomentum(velocity)
        let first=SIMD3<Double>(value.groundMomentum(delta:0.011))
        _=value.update(delta:0.3,input:.init(air:true))
        let second=SIMD3<Double>(value.groundMomentum(delta:0.009))
        try near(first+second,SIMD3<Double>(fresh.groundMomentum(delta:0.02)),"air time consumed grounded momentum")
    }
    static func main() {
        do {
            var originalRows:[[String:Any]]?
            if CommandLine.arguments.count>1 {
                let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
                let object=try JSONSerialization.jsonObject(with:data) as! [String:Any]
                try check(object["rate"] as? Int==50,"Original replay must use 50 Hz")
                originalRows=object["rows"] as? [[String:Any]]
                try check(originalRows?.count==velocities.count,"Original replay fixture coverage")
            }
            for (index,velocity) in velocities.enumerated() {
                var ticks=authoredTicks(velocity)
                if let originalRows {
                    let row=originalRows[index],seed=row["velocity"] as! [Double]
                    try near(SIMD3(seed[0],seed[1],seed[2]),velocity,"Original replay seed mismatch")
                    let actual=(row["frames"] as! [[Double]]).map{SIMD3($0[0],-$0[2],$0[1])}
                    try check(actual.count==300,"Original replay tick count")
                    for (a,b) in zip(ticks,actual){try near(a,b,"Original 50 Hz tick differs")}
                    ticks=actual
                }
                try scheduleChecks(velocity:velocity,ticks:ticks)
            }
            try boundaries()
            print("{\"status\":\"PASS\",\"checks\":\(checks),\"maxErrorM\":\(maxError),\"originalClauseReplay\":\(originalRows != nil)}")
        }catch let failure as Failure {
            let result:[String:Any]=["status":"FAIL","checks":checks,"failure":failure.message,"maxErrorM":maxError]
            let data=try! JSONSerialization.data(withJSONObject:result,options:[.sortedKeys]);print(String(decoding:data,as:UTF8.self));exit(1)
        }catch{print("{\"status\":\"FAIL\",\"failure\":\"fixture decode\"}");exit(1)}
    }
}
