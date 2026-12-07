// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

private var checks=0
private func check(_ condition:Bool,_ message:String){
    checks+=1;if !condition{fputs("FAIL camera volume: \(message)\n",stderr);exit(1)}
}
// Only metadata and its index are authored. All three coverage methods below
// are extracted literally from the installed native resource owner.
private final class InstalledCoverage {
    struct SpawnArea {let center:SIMD3<Float>,radius:Float}
    struct Footprint {
        let low,high:SIMD2<Float>
        func distanceSquared(to p:SIMD3<Float>)->Float {
            let d=SIMD2(max(0,max(low.x-p.x,p.x-high.x)),max(0,max(low.y-p.y,p.y-high.y)));return simd_length_squared(d)
        }
    }
    struct Placement {let footprint:Footprint}
    struct Index {let count:Int;func candidates(near:SIMD3<Float>)->Set<Int>{Set(0..<count)}}
    static let admissionRadius:Float=96
    var streamsCollision=false,usesAuthoredFootprintCoverage=false
    var admittedFocus:SIMD3<Float>? = .zero
    var walkingAreas=[SpawnArea(center:.zero,radius:5)],placements=[Placement]()
    var walkingAreaSectors:Index{.init(count:walkingAreas.count)}
    var sectors:Index{.init(count:placements.count)}
    // ACTUAL_INSTALLED_COVERAGE
}

for aspect:Float in [0.5,1,4/3,16/9,2.165,2.222] {for fov:Float in [20,55.41293,70,100] {
    let r=NativeGameCamera.volumeRadius(verticalFov:fov,aspect:aspect)!
    let y:Float=0.15*tan(fov * .pi/360),x=y*aspect
    check(abs(r-simd_length(SIMD3(x,y,0.15)))<0.000001,"near-plane corner radius")
}}
for invalid:Float in [.nan,.infinity,-1,0] {
    check(NativeGameCamera.volumeRadius(verticalFov:55,aspect:invalid)==nil,"invalid aspect accepted")
    check(NativeGameCamera.volumeRadius(verticalFov:invalid,aspect:2)==nil,"invalid FOV accepted")
    check(NativeGameCamera.volumeRadius(verticalFov:55,aspect:2,near:invalid)==nil,"invalid near accepted")
}
for interior in [false,true] {for edge in 1..<16 {
    let x=Float(edge)*375-3000,p=SIMD3<Float>(x-1,31,2),end=p+SIMD3(2,0,0)
    let centre=NativeWorldRay.coverage(from:p,to:p,interior:interior,loaded:{_ in true})!.cells
    let ray=NativeWorldRay.coverage(from:p,to:end,interior:interior,loaded:centre.contains)!
    let volume=NativeWorldRay.coverage(from:p,to:end,interior:interior,radius:0.25,loaded:centre.contains)!
    check(abs(ray.firstUnavailable!-1)<0.00001,"original point coverage changed")
    check(abs(volume.firstUnavailable!-0.75)<0.00001,"volume crossed unloaded neighbour")
    check(volume.cells.count==2 && volume.cells.allSatisfy{$0.first==(interior ? "i":"c")},"volume scene namespace")
    let vertical=NativeWorldRay.coverage(from:SIMD3(x-0.1,31,2),to:SIMD3(x-0.1,31,10),interior:interior,radius:0.25,loaded:centre.contains)!
    check(vertical.firstUnavailable==0,"vertical volume missed side cell")
}}
let outside=NativeWorldRay.coverage(from:SIMD3(2999,31,2),to:SIMD3(3001,31,2),interior:false,radius:0.25,loaded:{_ in true})!
check(abs(outside.firstUnavailable!-0.75)<0.00001,"world-edge envelope escaped")
check(NativeWorldRay.coverage(from:.zero,to:SIMD3(1,0,0),interior:false,radius:.nan,loaded:{_ in true})==nil,"invalid volume coverage")
for axis in [SIMD3<Float>(1,0,0),SIMD3(0,1,0),SIMD3(0,0,1)] {
    let c=InstalledCoverage()
    let expected:Float=axis.z==1 ? 10:4.75
    check(abs(c.coveredDistance(from:.zero,direction:axis,distance:10,radius:0.25)-expected)<0.00001,"installed circular volume coverage")
    check(c.coveredDistance(from:SIMD3(4.9,0,0),direction:SIMD3(0,0,1),distance:10,radius:0.25)==0,"vertical installed edge treated as resident")
}
private let installed=InstalledCoverage()
installed.walkingAreas=[.init(center:.zero,radius:200)];installed.streamsCollision=true
check(abs(installed.residentCoveredDistance(from:SIMD3(95,0,0),direction:SIMD3(1,0,0),distance:10,radius:0.25)-0.75)<0.00001,"live admission radius not inset")
check(installed.residentCoveredDistance(from:SIMD3(95.9,0,0),direction:SIMD3(0,0,1),distance:10,radius:0.25)==0,"live vertical admission envelope escaped")
installed.streamsCollision=false;installed.walkingAreas=[];installed.usesAuthoredFootprintCoverage=true
installed.placements=[.init(footprint:.init(low:SIMD2(10,-2),high:SIMD2(14,2)))]
check(abs(installed.coveredDistance(from:SIMD3(11,0,0),direction:SIMD3(1,0,0),distance:10,radius:0.25)-2.75)<0.00001,"authored footprint not inset")
check(installed.coveredDistance(from:SIMD3(10.1,0,0),direction:SIMD3(0,0,1),distance:10,radius:0.25)==0,"vertical footprint envelope escaped")

for hz in [15,30,60,120,144] {for zoom in 1...3 {for aiming in [false,true] {
    let a=NativeGameCamera(persistViews:false),b=NativeGameCamera(persistViews:false)
    for camera in [a,b]{camera.setInstalledWorldProfile(true);camera.setFootZoom(zoom);camera.setDirection(heading:0.3,pitch:-0.2)}
    var calls=0
    a.volumeTrace={_,direction,distance,radius in
        calls+=1;check(abs(simd_length(direction)-1)<0.00001,"volume direction not normalized")
        check(distance>0 && radius>0 && radius<1,"invalid projection query dimensions");return nil
    }
    let foot=NativeGameCamera.Foot(position:SIMD3(30,30,1),weapon:22,aiming:aiming,planarSpeed:0)
    for i in 0..<hz {
        let x=a.followFoot(foot,delta:i==0 ? 0:1/Float(hz))!,y=b.followFoot(foot,delta:i==0 ? 0:1/Float(hz))!
        check(x.source==y.source && x.target==y.target && x.aimSource==y.aimSource,"clear-space archive camera changed")
    }
    check(calls>=hz,"ordinary camera never invoked volume query")
}}}
let reverse=NativeGameCamera(persistViews:false);reverse.setInstalledWorldProfile(true);reverse.setDirection(heading:0,pitch:-0.4)
var rearQuery:(SIMD3<Float>,SIMD3<Float>,Float)?
reverse.volumeTrace={o,d,m,_ in if d.y>0 {rearQuery=(o,d,m);return 0.4};return nil}
let rear=reverse.followFoot(.init(position:SIMD3(30,30,1)),delta:0,look:"behind")!
check(rearQuery != nil && abs(rearQuery!.1.z)>0.1,"look-behind volume tested horizontal ray instead of actual camera height")
check(simd_distance(rear.source,rearQuery!.0+rearQuery!.1*0.395)<0.00001,"look-behind did not use swept-ball centre travel")
check(reverse.heading==0 && reverse.pitch == -0.4 && reverse.radarHeading==0,"look-behind volume mutated persistent input")
print("PASS \(checks) projection/camera-call and literal installed/grid volume-coverage checks")
