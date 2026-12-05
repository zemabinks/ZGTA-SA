// SPDX-License-Identifier: AGPL-3.0-only
var checks=0
func check(_ value:Bool,_ message:String) {checks+=1;precondition(value,message)}
check(NativeDriveByResources.requiredClips.count==20 && Set(NativeDriveByResources.requiredClips).count==20,"Drive-by resource families lost an association")
for family in NativeDriveByResources.Family.allCases {
    for side in [-1,1] {
        for heading in [-3.1,-1.2,0,1.5,3.1] {
            // Cardinal directions are independent of implementation's quadrant
            // arithmetic. Native positive yaw points right, PC yaw points left.
            let aliases=family == .car
                ? (side>0 ? ["gang_drivebyrhs_fwd","gang_drivebyrhs","gang_drivebyrhs_bwd","gang_drivebytop_rhs"]
                           : ["gang_drivebylhs_fwd","gang_drivebytop_lhs","gang_drivebylhs_bwd","gang_drivebylhs"])
                : (family == .policeBike ? ["cop_dvby_ft","cop_dvby_r","cop_dvby_b","cop_dvby_l"]
                                        : ["pass_driveby_fwd","pass_driveby_rhs","pass_driveby_bwd","pass_driveby_lhs"])
            for direction in 0..<4 {
                let aim=heading+Double(direction)*Double.pi/2
                let front=SIMD3(sin(aim),cos(aim),0.4)
                let actual=NativeDriveByResources.clip(family:family,seatSide:side,vehicleHeading:heading,cameraFront:front)
                check(actual==family.rawValue+"/"+aliases[direction],"Original seat-side/direction association changed")
            }
        }
    }
}
for family in NativeDriveByResources.Family.allCases where family != .car {
    for direction in 0..<4 {
        let angle=Double(direction)*Double.pi/2
        let front=SIMD3(sin(angle),cos(angle),0)
        check(NativeDriveByResources.clip(family:family,seatSide:0,vehicleHeading:0,cameraFront:front)==NativeDriveByResources.clip(family:family,seatSide:-1,vehicleHeading:0,cameraFront:front),"Original centerline motorcycle/quad seat lost its pose")
    }
}
for kind in ["car","bike","bicycle"] {
    for group in 0...29 {
        for seat in 0...7 {
            let expected=group==13 ? seat<2:!(14...18).contains(group)
            check(NativeDriveByResources.permitsLeanOut(kind:kind,animationGroup:group,seat:seat)==expected,"Original vehicle lean-out handling restriction changed")
        }
    }
}
for kind in ["boat","heli","plane","train",""] {
    check(!NativeDriveByResources.permitsLeanOut(kind:kind,animationGroup:0,seat:1),"Unsupported vehicle subtype acquired lean-out capability")
}
for seat in [-1,64] {check(!NativeDriveByResources.permitsLeanOut(kind:"car",animationGroup:0,seat:seat),"Invalid seat acquired lean-out capability")}
for side in [-2,0,2] {
    check(NativeDriveByResources.clip(family:.car,seatSide:side,vehicleHeading:0,cameraFront:SIMD3(0,1,0))==nil,"Unknown seat side acquired a drive-by pose")
}
for front in [SIMD3<Double>.zero,SIMD3(0,0,1),SIMD3(.nan,1,0),SIMD3(1,.infinity,0),SIMD3(1,0,.nan)] {
    check(NativeDriveByResources.clip(family:.car,seatSide:1,vehicleHeading:0,cameraFront:front)==nil,"Invalid camera direction acquired a pose")
}
check(NativeDriveByResources.clip(family:.car,seatSide:1,vehicleHeading:.nan,cameraFront:SIMD3(0,1,0))==nil,"Invalid vehicle orientation acquired a pose")
for heading in [-3.1,-1.2,0,1.5,3.1] {
    let left = NativeDriveByResources.Side.left.forward(vehicleHeading: heading)
    let right = NativeDriveByResources.Side.right.forward(vehicleHeading: heading)
    check(left == -right && abs(left.x * sin(heading) + left.y * cos(heading)) < 1e-10,
          "Driver ray must point across the current vehicle heading")
    check(NativeDriveByResources.clip(family:.car,seatSide:-1,vehicleHeading:heading,cameraFront:left)?.hasSuffix("/gang_drivebylhs")==true,
          "Left driver aim must select the left-door pose")
    check(NativeDriveByResources.clip(family:.car,seatSide:-1,vehicleHeading:heading,cameraFront:right)?.hasSuffix("/gang_drivebytop_lhs")==true,
          "Right driver aim must select the cross-car pose")
}
check((0...46).filter(NativeDriveByResources.permitsDriverWeapon) == [28, 29, 32], "Driver firearm class escaped SMG eligibility")
print("PASS \(checks) original drive-by association, heading conversion, seat-side and invalid-input checks")
