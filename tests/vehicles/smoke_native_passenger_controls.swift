// SPDX-License-Identifier: AGPL-3.0-only
// Only the surrounding owner/transport is a carrier; sender body is production.
struct SeatBoundary {var passenger:(vehicle:String,index:Int)?=("19",2)}
final class Owner {
    var isReady=true,vehicleSeats=SeatBoundary()
    var localSkin=7,wireHealth=90,wireArmour=34
    var legacy:Int?=1
    var packets=[[String:Any]]()
    func addPendingChat(to packet:inout [String:Any]){}
    func send(_ packet:[String:Any]){packets.append(packet)}
    // ACTUAL_PASSENGER_SENDER
}
var checks=0
func check(_ value:Bool,_ message:String){checks+=1;precondition(value,message)}
let owner=Owner()
func send(_ paused:Bool=false,_ weapon:Int=28,_ axes:SIMD2<Int16>=SIMD2(-128,128)) {
    owner.sendPassengerPosition(SIMD3(1,2,3),heading:0,action:0,velocity:.zero,paused:paused,weapon:weapon,keys:132,axes:axes,driveBy:true)
}
send()
let active=owner.packets.last!
check(active["weapon"]as?Int==28 && active["keys"]as?Int==132 && active["lr"]as?Int == -128 && active["ud"]as?Int==128,"Native passenger discarded selected weapon or live controls")
check(active["riding"]as?String=="19" && active["seat"]as?Int==2 && active["driving"]as?Bool==false && active["walking"]as?Bool==true,"Passenger control sender acquired driver ownership")
check(active["driveby"]as?Bool==true,"Live passenger driveby request was dropped")
send(true)
let paused=owner.packets.last!
check(paused["weapon"]as?Int==28 && paused["keys"]as?Int==0 && paused["lr"]as?Int==0 && paused["ud"]as?Int==0 && paused["driveby"]as?Bool==false,"Paused passenger retained held controls or lost weapon identity")
owner.wireHealth=0;send();check(owner.packets.last?["driveby"]as?Bool==false,"Dead passenger advertised a live shooting task")
owner.wireHealth=90;owner.legacy=nil;send()
check(owner.packets.last?["weapon"]as?Int==28 && owner.packets.last?["driveby"]==nil && owner.packets.last?["keys"]==nil,"Independent destination changed its passenger protocol contract")
let count=owner.packets.count
send(false,47);send(false,28,SIMD2(129,0));send(false,28,SIMD2(0,-129))
check(owner.packets.count==count,"Invalid controls were queued")
owner.vehicleSeats.passenger=nil;send();check(owner.packets.count==count,"Passenger sync continued after its seat grant ended")
owner.vehicleSeats.passenger=("19",2);owner.isReady=false;send();check(owner.packets.count==count,"Disconnected passenger continued sending controls")
print("PASS \(checks) actual native passenger sender weapon, controls, pause and seat-authority checks")
