// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Maps the low-car and standard sedan seat families to their original PED.IFP clips.
enum NativeInstalledCarRider {
    static func rail(model: String, seats: [SIMD3<Float>], origin: Float,
                     library: NativeSkeletalAnimationLibrary?) -> NativeRiderDefinitions.Definition? {
        guard let library, seats.count == 1, origin.isFinite, let seat = seats.first else { return nil }
        let tram = model == "tram", prefix = tram ? "ped/car_" : "truck/truck_"
        func sides(_ clip: String) -> [String] { [prefix + clip + "_lhs", prefix + clip + "_rhs"] }
        let open = sides("open"), enter = sides("getin"), leave = sides("getout")
        let pull = sides("pullout"), shut = sides("closedoor"), close = sides("close")
        let sit = tram ? "ped/car_sit" : "ped/drive_truck"
        let clips = ["sit": sit, "still": sit, "entry": enter[0], "exit": leave[0]]
        guard (open + enter + leave + pull + shut + close + Array(clips.values)).allSatisfy({
            (library.duration(of: $0) ?? 0) > 0
        }) else { return nil }
        let group = NativeRiderDefinitions.Group(open: open, openRear: open, getIn: enter, getInRear: enter,
            pullOut: pull, closeIn: shut, closeInRear: shut, getOut: leave, getOutRear: leave, closeOut: close,
            closeOutRear: close, getInTime: 0.5, getOutTime: -0.5, doorOpenOut: [0.41,0.8],
            doorCloseIn: [0.3,0.45], doorOpenIn: tram ? [0.06,0.43] : [0.03,0.23],
            doorCloseOut: [0.2,0.43], special: tram ? 0 : 40, shuffle: "")
        let position = NativeRiderDefinitions.Seat(at: [seat.x, seat.y, seat.z], side: -1, rear: false,
                                                    opens: true, door: 2)
        return .init(model: model, astride: false, clips: clips, seats: [position], origin: Double(origin),
                     bike: nil, afloat: false, group: group)
    }

    static func twoWheeler(model: String, animationGroup name: String, seats: [SIMD3<Float>], pedalled: Bool,
                        origin: Double, parameters: [String: Double],
                        library: NativeSkeletalAnimationLibrary?,originalVehicleAnimationGroup:Int?=nil) -> NativeRiderDefinitions.Definition? {
        guard let library, origin.isFinite, seats.count == 1 || (!pedalled && seats.count == 2),
              seats.allSatisfy({ seat in (0..<3).allSatisfy { seat[$0].isFinite } }) else { return nil }
        let prefix = name == "wayfarer" ? "wf" : name
        func clip(_ suffix: String) -> String { "\(name)/\(prefix)_\(suffix)" }
        let rightMountFirst = ["bikes", "biked", "bikev"].contains(name)
        let rightExitFirst = rightMountFirst || name == "bikeh"
        let mount: [String], dismount: [String]
        if name == "quad" {
            mount = [clip("geton_lhs"), clip("geton_rhs")]
            dismount = [clip("getoff_lhs"), clip("getoff_rhs")]
        } else {
            mount = (rightMountFirst ? ["jumponr", "jumponl"] : ["jumponl", "jumponr"]).map(clip)
            dismount = (rightExitFirst ? ["getoffrhs", "getofflhs"] : ["getofflhs", "getoffrhs"]).map(clip)
        }
        // The original QUAD bank has a riding pose and no separate idle clip.
        var clips = ["sit": clip("ride"), "still": clip(name == "quad" ? "ride" : "still"), "left": clip("left"),
                     "right": clip("right"), "forward": clip("fwd"), "backward": clip("back"),
                     "entry": mount[0], "exit": dismount[0]]
        if pedalled {
            for role in ["pedal", "sprint", "bunnyhop"] { clips[role] = clip(role) }
        } else {
            if seats.count == 2 { clips["passenger"] = clip("passenger") }
            if (library.duration(of: clip("hit")) ?? 0) > 0 { clips["hit"] = clip("hit") }
        }
        guard (Array(clips.values) + mount + dismount).allSatisfy({ (library.duration(of: $0) ?? 0) > 0 }) else { return nil }
        let none = ["", ""]
        let group = NativeRiderDefinitions.Group(open: none, openRear: none, getIn: mount, getInRear: mount,
            pullOut: ["ped/bike_elbowl", "ped/bike_elbowr"], closeIn: none, closeInRear: none,
            getOut: dismount, getOutRear: dismount, closeOut: none, closeOutRear: none,
            getInTime: 0.5, getOutTime: -0.5, doorOpenOut: [0,0], doorCloseIn: [0,0],
            doorOpenIn: [0,0], doorCloseOut: [0,0], special: 0, shuffle: "",
            fallOff: ["ped/bike_fall_off", "ped/bike_fall_off"])
        let positions: [NativeRiderDefinitions.Seat] = seats.enumerated().map { index, seat in
            .init(at: [seat.x, seat.y, seat.z], side: 0, rear: index > 0, opens: false)
        }
        return .init(model: model, astride: true, clips: clips, seats: positions,
                     origin: origin, bike: name == "quad" ? nil : parameters, afloat: false, group: group, astrideKind: name,
                     originalVehicleAnimationGroup:originalVehicleAnimationGroup)
    }

    private static func originalDoors(_ base: NativeRiderDefinitions.Group, family: Int?,
                                      library: NativeSkeletalAnimationLibrary) -> NativeRiderDefinitions.Group {
        var group = base
        func sides(_ stem: String) -> [String] { [stem + "_lhs", stem + "_rhs"] }
        switch family {
        case 2, 20:
            group.open = sides("truck/truck_open")
            group.openRear = group.open
            group.getIn = sides("truck/truck_getin")
            group.getInRear = group.getIn
            group.pullOut = sides("truck/truck_pullout")
            group.closeIn = sides("truck/truck_closedoor")
            group.closeInRear = group.closeIn
            group.getOut = sides("truck/truck_getout")
            group.getOutRear = group.getOut
            group.closeOut = sides("truck/truck_close")
            group.closeOutRear = group.closeOut
            group.shuffle = "truck/truck_shuffle"
            group.jacked = ["truck/truck_jackedlhs", "truck/truck_jackedrhs"]
        case 13:
            group.openRear = sides("van/van_open_back")
            group.getInRear = sides("van/van_getin_back")
            group.closeInRear = sides("van/van_close_back")
            group.getOutRear = sides("van/van_getout_back")
        case 15, 21:
            group.open = ["coach/coach_opnl", "coach/coach_opnr"]
            group.getIn = ["coach/coach_inl", "coach/coach_inr"]
            group.getOut = ["coach/coach_outl", "coach/coach_outr"]
        case 16:
            group.open = ["bus/bus_open", "bus/bus_open_rhs"]
            group.getIn = sides("bus/bus_getin")
            group.getOut = sides("bus/bus_getout")
            group.closeIn = ["bus/bus_close", ""]
            group.pullOut = Array(repeating: "bus/bus_pullout_lhs", count: 2)
            group.jacked = Array(repeating: "bus/bus_jacked_lhs", count: 2)
        case 17:
            group.getIn = sides("dozer/dozer_getin")
            group.getOut = sides("dozer/dozer_getout")
            group.getInRear = group.getIn
            group.getOutRear = group.getOut
            group.pullOut = sides("dozer/dozer_pullout")
            group.jacked = sides("dozer/dozer_jacked")
        case 18:
            group.getIn = sides("kart/kart_getin")
            group.getOut = sides("kart/kart_getout")
        case 19:
            group.getIn[0] = "ped/car_jumpin_lhs"
            group.getInRear = group.getIn
        case 25:
            group.getIn = sides("bf_injection/bf_getin")
            group.getOut = sides("bf_injection/bf_getout")
        default:
            return base
        }
        let roles = [group.open, group.openRear, group.getIn, group.getInRear, group.getOut, group.getOutRear,
                     group.closeIn, group.closeInRear, group.closeOut, group.closeOutRear, group.pullOut,
                     group.jacked?.compactMap { $0 } ?? [], [group.shuffle]]
        // Installed receipts from before the additional IFP banks are still playable.
        return roles.joined().allSatisfy { $0.isEmpty || library.contains($0) } ? group : base
    }

    static func isOpenCab(seats: [SIMD3<Float>], doors: [SIMD3<Float>]) -> Bool {
        guard doors.isEmpty else { return false }
        switch seats.count {
        case 1: return abs(seats[0].x) < 0.15
        case 2:
            let driver = seats[0], passenger = seats[1]
            return driver.x <= -0.15 && passenger == SIMD3(-driver.x, driver.y, driver.z)
        default: return false
        }
    }

    static func definition(seats: [SIMD3<Float>], doors: [SIMD3<Float>], origin: Float,
                           modelFlags: Int, library: NativeSkeletalAnimationLibrary?, modelName: String = "infernus",
                           animationGroup: Int? = nil, special: Int = 0, afloat: Bool = false,
                           aircraftCabin: Bool = false) -> NativeRiderDefinitions.Definition? {
        let low = modelFlags & 4 != 0
        // Driving posture follows the chassis flag. Original standard and low
        // door animations are selected separately by the handling row.
        let lowDoors: Bool
        switch animationGroup ?? -1 {
        case 0, 2, 13, 15...21, 25: lowDoors = false
        case 1: lowDoors = true
        default: lowDoors = low
        }
        guard origin.isFinite, let library else { return nil }
        let openCab = isOpenCab(seats: seats, doors: doors)
        let oneDoorSeat = seats.count == 1 && doors.count == 1
        if aircraftCabin {
            guard (2...9).contains(seats.count), (1...2).contains(doors.count),
                  seats[0].x < 0, seats[1].x > 0, doors[0].x < 0,
                  doors.count == 1 || doors[1].x > 0 else { return nil }
        } else if oneDoorSeat {
            guard seats[0].x < 0.15 else { return nil }
        } else if afloat {
            guard seats.count == 1, doors.isEmpty else { return nil }
        } else if !openCab {
            let singleDoorCab = seats.count == 2 && doors.count == 1
            guard [2, 4].contains(seats.count), singleDoorCab || doors.count == seats.count,
                  seats[0].x < 0, seats[1].x > 0, doors[0].x < 0,
                  singleDoorCab || doors[1].x > 0 else { return nil }
        }
        let boatPose = afloat && modelFlags & 0x400 == 0
        func sides(_ stem: String) -> [String] { ["ped/" + stem + "_lhs", "ped/" + stem + "_rhs"] }
        let open = sides("car_open"), getIn = sides(lowDoors ? "car_getinl" : "car_getin"), pull = sides(lowDoors ? "car_pulloutl" : "car_pullout")
        let closeIn = sides(lowDoors ? "car_closedoorl" : "car_closedoor"), getOut = sides(lowDoors ? "car_getoutl" : "car_getout"), closeOut = sides("car_close")
        let shuffle = lowDoors ? "ped/car_lshuffle_rhs" : "ped/car_shuffle_rhs"
        let sit: String, left: String, right: String
        if boatPose {
            (sit, left, right) = ("ped/drive_boat", "ped/drive_boat_l", "ped/drive_boat_r")
        } else if special & 4 != 0 {
            (sit, left, right) = ("ped/kart_drive", "ped/kart_l", "ped/kart_r")
        } else if special & 8 != 0 {
            (sit, left, right) = ("ped/drive_truck", "ped/drive_truck_l", "ped/drive_truck_r")
        } else if low {
            (sit, left, right) = ("ped/car_lsit", "ped/drive_lo_l", "ped/drive_lo_r")
        } else {
            (sit, left, right) = ("ped/car_sit", "ped/drive_l", "ped/drive_r")
        }
        var clips = ["sit": sit, "still": sit, "passenger": low ? "ped/car_sitplo" : "ped/car_sitp",
                     "left": left, "right": right, "deadLeft": "ped/car_dead_lhs",
                     "deadRight": "ped/car_dead_rhs", "entry": getIn[0], "exit": getOut[0]]
        if !low && !boatPose && special & 12 == 0 {
            clips["slowLeft"] = "ped/drive_l_slow"
            clips["slowRight"] = "ped/drive_r_slow"
        }
        if !afloat && !aircraftCabin && special & 4 == 0 {
            for side in [NativeDriveByResources.Side.left,.right] {
                let clip=NativeDriveByResources.driverClip(low:low,side:side)
                if let length=library.duration(of:clip),length.isFinite,length>0 {
                    clips[side == .left ? "driverDriveByLeft":"driverDriveByRight"]=clip
                }
            }
        }
        let roles = [open, getIn, pull, closeIn, getOut, closeOut, [shuffle], Array(clips.values)]
        guard roles.joined().allSatisfy({ (library.duration(of: $0) ?? 0) > 0 }) else { return nil }
        // Normalized hand/door phases and the low-car entry/exit time offsets
        // correspond to the source clip roles above and both front hinges.
        let group = NativeRiderDefinitions.Group(open: open, openRear: open, getIn: getIn, getInRear: getIn, pullOut: pull,
            closeIn: closeIn, closeInRear: closeIn, getOut: getOut, getOutRear: getOut, closeOut: closeOut, closeOutRear: closeOut,
            getInTime: 0.5, getOutTime: -0.5, doorOpenOut: [0.41,0.8], doorCloseIn: [0.3,0.45],
            doorOpenIn: [0.06,0.43], doorCloseOut: [0.2,0.43], special: 0, shuffle: shuffle,
            jacked: afloat ? nil : (lowDoors ? ["ped/car_ljackedlhs","ped/car_ljackedrhs"] : ["ped/car_jackedlhs","ped/car_jackedrhs"]))
        let positions: [NativeRiderDefinitions.Seat] = seats.enumerated().map { index, p in
            if aircraftCabin {
                let entrance = doors.count == 1 ? 0 : index % 2
                let anchor = seats[entrance]
                return .init(at: [p.x,p.y,p.z], side: entrance == 0 ? -1 : 1, rear: false,
                             opens: true, door: entrance + 2, via: index == entrance ? nil : [anchor.x,anchor.y,anchor.z])
            }
            if afloat || openCab {
                return .init(at: [p.x,p.y,p.z], side: abs(p.x) < 0.15 ? 0 : p.x > 0 ? 1 : -1, rear: false, opens: false)
            }
            let hasDoor = doors.indices.contains(index)
            return .init(at: [p.x,p.y,p.z], side: oneDoorSeat && abs(p.x) < 0.15 ? 0 : (index.isMultiple(of: 2) ? -1 : 1), rear: index >= 2,
                         opens: hasDoor, door: hasDoor ? index + 2 : nil,
                         shift: animationGroup == 13 && index == 2 ? [0,0.6,0] : nil,
                         turn: animationGroup == 13 && index >= 2 ? (index == 2 ? -Double.pi/2 : Double.pi/2) : nil)
        }
        let selected = originalDoors(group, family: animationGroup, library: library)
        clips["entry"] = selected.getIn.first
        clips["exit"] = selected.getOut.first
        return .init(model: modelName, astride: false, clips: clips, seats: positions, origin: Double(origin),
                     bike: nil, afloat: afloat, group: selected,originalVehicleAnimationGroup:animationGroup)
    }
}
