// SPDX-License-Identifier: AGPL-3.0-only
// Actual Effects helper, authored snapshots and explicit collision availability.
import Foundation
import simd

var checks=0,cases=0
func check(_ ok:Bool,_ message:String){if !ok{fputs("FAIL: "+message+"\n",stderr);exit(23)};checks+=1}
func rows(_ weapon:Int,age:Float=0,lifetime:Float=0.5,lying:Bool=false)->[[String:Any]] {
    [["id":"projectile-1","weapon":weapon,"position":[10.0,20.0,30.0],"velocity":[1.0,2.0,3.0],
      "age":age,"lifetime":lifetime,"rocket":[19,20,35,36].contains(weapon),"lying":lying]]
}
do {
    cases += 1
    let effect = NativeWeaponEffects()
    let origin = SIMD3<Float>(0, 0, 0.9)
    let direction = SIMD3<Float>(1, 0, 0)
    let target = NativeWeaponEffects.Target(id: "civilian", position: SIMD3(3, 0, 0))
    var hits: [String] = []
    effect.onStreamHit = { id, _ in hits.append(id) }
    let flame = effect.stream(weapon: 37, from: origin, direction: direction, delta: 1 / 60, people: [target])!
    check(hits == [target.id] && effect.streamReaches(atFeet: target.position, stream: flame),
          "Shared stream geometry admits a visible target on the first frame")
    check(!effect.streamReaches(atFeet: SIMD3(3, 0.81, 0), stream: flame), "Stream misses outside its contact width")
    check(!effect.streamReaches(atFeet: SIMD3(5.2, 0, 0), stream: flame), "Flame stops at its own range")
    check(!effect.streamReaches(atFeet: SIMD3(-1, 0, 0), stream: flame), "Stream cannot hit behind its nozzle")
    let extinguisher = effect.stream(weapon: 42, from: origin, direction: direction, delta: 1 / 60)!
    check(effect.streamReaches(atFeet: SIMD3(5.2, 0, 0), stream: extinguisher), "Extinguisher has its own reach")
    effect.trace = { _, _, _ in .init(distance: 1, normal: SIMD3(-1, 0, 0)) }
    check(!effect.streamReaches(atFeet: target.position, stream: flame), "An intervening wall blocks a fire stream")
    effect.trace = nil
    effect.geometryAvailable = { _, _, _ in false }
    check(!effect.streamReaches(atFeet: target.position, stream: extinguisher), "Unavailable cells cannot extinguish someone behind them")
}
for weapon in [16,17,18,19,20,35,36,39] {
    cases+=1;let effect=NativeWeaponEffects();var traces=0,booms=0,trails=0
    effect.synchronizeServer(rows(weapon));effect.geometryAvailable={_,_,_ in false}
    effect.trace={_,_,_ in traces+=1;return nil};effect.onDetonation={_ in booms+=1};effect.onTrail={_,_,_ in trails+=1}
    effect.update(delta:0.25)
    check(effect.projectiles.count==1,"pre-expiry prediction retained")
    check(abs(effect.projectiles[0].age-0.25)<0.00001,"unknown coverage cannot freeze projectile age")
    check(effect.projectiles[0].position==SIMD3(10,20,30) && effect.projectiles[0].velocity==SIMD3(1,2,3),"unknown coverage cannot invent travel or momentum")
    effect.update(delta:0.25)
    check(effect.projectiles.isEmpty,"uncovered expired prediction retires")
    check(traces==0 && booms==0 && trails==0,"uncovered expiry cannot invent collision, blast or trail")
    for _ in 0..<4{effect.update(delta:0.25)}
    check(booms==0,"expired prediction cannot replay")
    effect.synchronizeServer(rows(weapon,age:0.1))
    check(effect.projectiles.count==1 && abs(effect.projectiles[0].age-0.1)<0.00001,"real server snapshot remains authoritative after local expiry")
}
for rate in [15,30,60,120,144] {
    cases+=1;let effect=NativeWeaponEffects();effect.synchronizeServer(rows(16,lifetime:0.75));effect.geometryAvailable={_,_,_ in false}
    for _ in 0..<(rate/2){effect.advance(delta:1/Double(rate))}
    check(effect.projectiles.count==1,"pre-fuse display schedule retains projectile")
    check(abs(Double(effect.projectiles[0].age)-floor(Double(rate/2)/Double(rate)*60)/60)<0.0001,"fixed prediction clock advances through streaming wait")
    for _ in 0..<rate{effect.advance(delta:1/Double(rate))}
    check(effect.projectiles.isEmpty,"all display schedules retire unavailable prediction")
}
do {
    cases+=1;let effect=NativeWeaponEffects();var covered=false,booms=0
    effect.synchronizeServer(rows(16,lifetime:0.5));effect.geometryAvailable={_,_,_ in covered};effect.onDetonation={_ in booms+=1}
    effect.update(delta:0.25);covered=true;effect.update(delta:0.25)
    check(effect.projectiles.isEmpty && booms==1,"restored known coverage retains ordinary fuse branch")
    effect.update(delta:0.25);check(booms==1,"known fuse emits once per admitted prediction")
}
for weapon in [16,17,18,35,39] {
    cases+=1;let effect=NativeWeaponEffects();var booms=0
    effect.synchronizeServer(rows(weapon,lifetime:0.5,lying:true));effect.geometryAvailable={_,_,_ in false};effect.onDetonation={_ in booms+=1}
    effect.update(delta:0.5)
    check(effect.projectiles.isEmpty,"known resting prediction expires without a movement-coverage request")
    check(booms==([17,39].contains(weapon) ? 0:1),"resting gas/satchel expiry and explosive policy preserved")
}
do {
    cases+=1;let effect=NativeWeaponEffects();effect.synchronizeServer(rows(18));effect.geometryAvailable={_,_,_ in false};effect.update(delta:0.5)
    check(effect.fires.isEmpty,"uncovered local molotov expiry cannot create fire")
    effect.groundHeight={_,_,_ in 0};effect.receiveBlast(weapon:18,position:SIMD3(1,2,0))
    check(effect.fires.count==1 && !effect.fires[0].flames.isEmpty,"actual authoritative molotov echo still creates its own fire")
}
do {
    cases+=1;let effect=NativeWeaponEffects();effect.synchronizeServer(rows(16));effect.geometryAvailable={_,_,_ in false}
    effect.advance(delta:0.6);check(effect.projectiles[0].age==0,"suspension-sized rejected delta does not extrapolate time")
    effect.clear();effect.advance(delta:0.25);check(effect.projectiles.isEmpty,"session clear retains no old prediction clock")
}
for rate in [15, 60, 120] {
    cases += 1
    let effect = NativeWeaponEffects()
    var events: [NativeWeaponEffects.Detonation] = []
    effect.onDetonation = { events.append($0) }
    check(effect.lob(weapon: 16, from: SIMD3(0, 0, 100), direction: SIMD3(1, 0, 0), owner: "local") != nil,
          "Accepted grenade has a local owner")
    for _ in 0..<(3 * rate) { effect.advance(delta: 1 / Double(rate)) }
    check(effect.projectiles.isEmpty && events.count == 1 && events[0].owner == "local",
          "Owned grenade emits a single fuse event at \(rate) Hz")
    let feet = events[0].position + SIMD3(1, 0, -0.9)
    check(events[0].damage(atFeet: feet, visible: { _, _ in true }) > 0, "Exposed actor receives radial damage")
    check(events[0].damage(atFeet: feet, visible: { _, _ in false }) == 0, "World cover shields the actor")
    check(events[0].damage(atFeet: feet + SIMD3(20, 0, 0)) == 0, "Actor outside the radius takes no damage")
}
do {
    cases += 1
    let effect = NativeWeaponEffects()
    var events: [NativeWeaponEffects.Detonation] = []
    effect.onDetonation = { events.append($0) }
    _ = effect.lob(weapon: 39, from: .zero, direction: SIMD3(1, 0, 0), owner: "local")
    _ = effect.lob(weapon: 39, from: .zero, direction: SIMD3(1, 0, 0), owner: "other")
    check(effect.detonateSatchels(owner: "local") && events.count == 1 && events[0].owner == "local",
          "Detonator activates the caller's charge")
    check(!effect.detonateSatchels(owner: "local") && effect.projectiles.map(\.owner) == ["other"],
          "Repeated detonation leaves other owners' charges in place")
}
do {
    cases += 1
    let effect = NativeWeaponEffects()
    let direction = SIMD3<Float>(0, 1, 0)
    for charge: Float? in [0, nil, 1] {
        check(effect.lob(weapon: 16, from: .zero, direction: direction, charge: charge) != nil,
              "Finite offline throw charge produces one projectile")
    }
    let speeds = effect.projectiles.map { simd_length($0.velocity) }
    check(speeds[0] < speeds[1] && speeds[1] < speeds[2], "A held offline throw travels faster than a tap")
    check(abs(speeds[1] - hypot(NativeWeaponEffects.throwSpeed, NativeWeaponEffects.throwLift)) < 0.0001,
          "Ordinary projectile callers retain the default throw impulse")
    check(effect.lob(weapon: 16, from: .zero, direction: direction, charge: .nan) == nil,
          "Invalid input cannot create a projectile")
}
print("Projectile clock PASS \(checks) checks / \(cases) cases; no live damage or rendering claim")
