// SPDX-License-Identifier: AGPL-3.0-only
// Only the surrounding owner/transport is a carrier; sender body is production.
final class Owner {
    var isReady=true,vehicleSeats=NativeVehicleSeatSession()
    var localSkin=7,wireHealth=90,wireArmour=34
    var legacy:Int?=1
    var packets=[[String:Any]]()
    func addPendingChat(to packet:inout [String:Any]){}
    func send(_ packet:[String:Any]){packets.append(packet)}
    var walking: [SIMD3<Float>] = []
    var lastFacing: Float?
    func sendPosition(_ feet: SIMD3<Float>, heading:Float, moving:Bool, running:Bool, weapon:Int, paused:Bool) {
        walking.append(feet)
        lastFacing = heading
    }
    // ACTUAL_PASSENGER_SENDER
}
var checks=0
func check(_ value:Bool,_ message:String){checks+=1;precondition(value,message)}
let owner=Owner()
check(owner.vehicleSeats.setLegacyPassenger(vehicle:"19",seat:2),"Server-directed seat grant")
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
_ = owner.vehicleSeats.leavePassenger();send();check(owner.packets.count==count,"Passenger sync continued after its seat grant ended")
_ = owner.vehicleSeats.setLegacyPassenger(vehicle:"19",seat:2);owner.isReady=false;send();check(owner.packets.count==count,"Disconnected passenger continued sending controls")
let boarding = Owner()
check(boarding.vehicleSeats.setLegacyPassenger(vehicle:"19", seat:2, playerInitiated:true), "Player entry")
let feet = SIMD3<Float>(10,20,5)
for tick in 0..<90 {
    let point = feet + SIMD3(Float(tick)/100,0,0)
    let facing = Float(tick) / 60
    boarding.sendPassengerPosition(.zero, heading:0, action:1, velocity:.zero, paused:false, boardingFeet:point, boardingHeading:facing)
    check(boarding.walking.last == point && boarding.packets.isEmpty && boarding.lastFacing == facing, "Boarding lost the animated position or facing")
}
boarding.sendPassengerPosition(.zero, heading:0, action:1, velocity:.zero, paused:false, boardingFeet:feet, boardingHeading:.nan)
check(boarding.walking.count == 90 && boarding.vehicleSeats.awaitingLegacyBoarding, "Invalid facing corrupted pending boarding")
boarding.sendPassengerPosition(feet,heading:0,action:0,velocity:.zero,paused:false)
check(!boarding.vehicleSeats.awaitingLegacyBoarding && boarding.packets.count == 1, "Seated pose did not start passenger sync")
_ = boarding.vehicleSeats.leavePassenger()
_ = boarding.vehicleSeats.setLegacyPassenger(vehicle:"19",seat:1,playerInitiated:true)
check(!boarding.vehicleSeats.setLegacyPassenger(vehicle:"19",seat:1,playerInitiated:true), "Repeated input restarted boarding")
check(boarding.vehicleSeats.setLegacyPassenger(vehicle:"19",seat:1), "Server override did not update the in-progress rider animation")
check(!boarding.vehicleSeats.setLegacyPassenger(vehicle:"19",seat:1), "Repeated server placement restarted the seated rider")
boarding.sendPassengerPosition(feet,heading:0,action:0,velocity:.zero,paused:false,boardingFeet:.zero)
check(boarding.packets.count == 2 && boarding.walking.count == 90, "Server placement failed to take immediate authority")
boarding.vehicleSeats.remove(vehicle:"19")
check(boarding.vehicleSeats.passenger == nil && !boarding.vehicleSeats.awaitingLegacyBoarding, "Streamed-out seat retained pending authority")
print("PASS \(checks) actual native passenger sender weapon, controls, pause and seat-authority checks")
