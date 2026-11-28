// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

@main enum WorldLODSmoke {
    static func main() throws {
        var checks=0
        func check(_ value:Bool,_ message:String){precondition(value,message);checks += 1}
        func load(_ groups:String)throws->NativeWorldLOD {
            try NativeWorldLOD(data:Data("{\"tiles\":[{\"name\":\"t3\",\"groups\":\(groups)}]}".utf8))
        }
        let plan=try load("[[-1,0,3],[59,3,6],[60,9,12],[-1,21,3]]")
        func ranges(_ loaded:Set<Int>)->[NativeWorldLOD.Range]{plan.ranges(tile:"t3",indexCount:24,loadedDetails:loaded)}
        check(ranges([])==[.init(start:0,count:24)],"Unloaded details lost their far fallback")
        check(ranges([59])==[.init(start:0,count:3),.init(start:9,count:15)],"Only the loaded detail should replace its far group")
        check(ranges([59,60])==[.init(start:0,count:3),.init(start:21,count:3)],"Unowned distant geometry was removed")
        check(ranges([60])==[.init(start:0,count:9),.init(start:21,count:3)],"Unload did not restore the other cell's far fallback")
        check(ranges([])==[.init(start:0,count:24)],"Final unload did not restore the full far mesh")
        check(plan.ranges(tile:"t3",indexCount:27,loadedDetails:[59,60])==[.init(start:0,count:27)],"Mismatched catalog hid an unknown mesh")
        check(plan.ranges(tile:"t0",indexCount:24,loadedDetails:[59,60])==[.init(start:0,count:24)],"Missing grouping metadata hid the world")
        for groups in ["[]","[[60,0,4]]","[[60,3,3]]","[[60,0,3],[59,0,3]]","[[-2,0,3]]","[[256,0,3]]","[[60,0,3000003]]"] {
            do {_=try load(groups);preconditionFailure("Invalid far grouping accepted: \(groups)")}catch{checks += 1}
        }
        if CommandLine.arguments.count>1 {
            struct Expected:Decodable {let start:Int;let count:Int}
            struct Case:Decodable {let tile:String;let indexCount:Int;let loaded:[Int];let expected:[Expected]}
            struct Reference:Decodable {let status:String;let cases:[Case]}
            let file=URL(fileURLWithPath:CommandLine.arguments[1])
            let reference=try JSONDecoder().decode(Reference.self,from:Data(contentsOf:file))
            check(reference.status=="PASS_ACTUAL_BROWSER_LOD_GROUP_SELECTION","Reference did not execute the actual browser clause")
            let original=try NativeWorldLOD(data:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2])))
            for row in reference.cases {
                let actual=original.ranges(tile:row.tile,indexCount:row.indexCount,loadedDetails:Set(row.loaded))
                check(actual==row.expected.map{.init(start:$0.start,count:$0.count)},"Original browser grouping mismatch: \(row.tile), loaded \(row.loaded)")
            }
            check(reference.cases.count==64,"Original tile/loading coverage changed")
        }
        print("PASS",checks,"far/detail replacement checks; no GPU or retail claim")
    }
}
