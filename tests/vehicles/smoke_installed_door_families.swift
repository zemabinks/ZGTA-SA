// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

@main enum InstalledDoorFamilies {
    struct Failure: Error { let description: String }
    static func checkInstalledSeats(handlingURL: URL, handling: Data, models: [String: NativeRiderDefinitions.Definition],
                                    library: NativeSkeletalAnimationLibrary) throws {
        let directory = handlingURL.deletingLastPathComponent()
        let ide = try Data(contentsOf: directory.appendingPathComponent("vehicles.ide"))
        let image = directory.deletingLastPathComponent().appendingPathComponent("models/gta3.img")
        let file = try FileHandle(forReadingFrom: image)
        defer { try? file.close() }
        func read(_ offset: Int64, _ count: Int) throws -> Data {
            try file.seek(toOffset: UInt64(offset))
            return try file.read(upToCount: count) ?? Data()
        }
        let catalog = try NativeVER2Archive.scan(byteCount: Int64(try file.seekToEnd()), read: read)
        var checked = 0, openCabs = 0, fourWheelIDs = Set<Int>()
        for line in String(decoding: ide, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let f = line.prefix { $0 != "#" }.split { $0.isWhitespace || $0 == "," }
            guard f.count >= 7, let id = Int(f[0]),
                  let expected = models[String(id)] else { continue }
            let twoWheels = ["bike", "bmx"].contains(f[3])
            let openCab = f[3] == "car" && ![441, 564, 594].contains(id) &&
                expected.seats.count == 1 && expected.seats[0].side == 0 && !expected.seats[0].opens
            let fourWheel = f[3] == "quad" || f[3] == "mtruck"
            guard twoWheels || openCab || fourWheel else { continue }
            let name = String(f[1]).lowercased(), key = String(f[4])
            let entries = catalog.filter { $0.name == name + ".dff" }
            guard entries.count == 1, let entry = entries.first, (12...16*1024*1024).contains(entry.allocatedBytes) else {
                throw Failure(description: "Original DFF entry for " + name)
            }
            let buffer = try read(entry.offset, Int(entry.allocatedBytes))
            guard buffer.count == entry.allocatedBytes else { throw Failure(description: "Short DFF for " + name) }
            let count = buffer.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self))) } + 12
            guard count <= buffer.count else { throw Failure(description: "DFF range for " + name) }
            let tuning = try NativeOriginalVehicleHandling(table: handling, identifier: key)
            let bicycle = twoWheels ? try NativeOriginalVehicleHandling.bicycleParameters(table: handling, identifier: key) : nil
            let values: [String: Any]
            do {
                values = try NativeOriginalCarPhysics.make(ide: ide, dff: Data(buffer.prefix(count)), handling: tuning,
                    modelID: id, bicycleParameters: bicycle)
            } catch { throw Failure(description: "Original vehicle \(id) \(name): \(error)") }
            let positions = expected.seats.compactMap(\.position)
            guard let seats = values["seatPositions"] as? [SIMD3<Float>], seats.count == positions.count,
                  zip(seats, positions).allSatisfy({ simd_distance($0, $1) < 0.001 }) else {
                throw Failure(description: "Installed physics saddle positions for " + name)
            }
            if fourWheel {
                guard values["kind"] as? String == "car", (values["wheels"] as? [[String: Any]])?.count == 4,
                      (values["doorPositions"] as? [SIMD3<Float>])?.count == expected.seats.filter(\.opens).count else {
                    throw Failure(description: "Four-wheel handling or doors for " + name)
                }
                if f[3] == "mtruck" {
                    guard let doors = values["doorPositions"] as? [SIMD3<Float>],
                          let rider = NativeInstalledCarRider.definition(seats: seats, doors: doors, origin: Float(expected.origin),
                            modelFlags: tuning.values["modelFlags"] as? Int ?? 0, library: library, modelName: name,
                            animationGroup: tuning.animationGroup, special: tuning.doorTiming?.flags ?? 0),
                          rider.seats.map(\.door) == expected.seats.map(\.door) else { throw Failure(description: name + " cab doors") }
                }
                fourWheelIDs.insert(id)
            } else if openCab {
                guard let doors = values["doorPositions"] as? [SIMD3<Float>], doors.isEmpty,
                      let flags = tuning.values["modelFlags"] as? Int,
                      let rider = NativeInstalledCarRider.definition(seats: seats, doors: doors, origin: Float(expected.origin),
                          modelFlags: flags, library: library, modelName: name, animationGroup: tuning.animationGroup,
                          special: tuning.doorTiming?.flags ?? 0),
                      rider.seats.count == 1, rider.seats[0].side == 0, !rider.seats[0].opens, rider.seats[0].door == nil,
                      ["entry", "exit", "sit", "left", "right"].allSatisfy({ rider.clips[$0] == expected.clips[$0] })
                else { throw Failure(description: "Open cab original seat/animation for " + name) }
                openCabs += 1
            } else {
                checked += 1
            }
        }
        guard fourWheelIDs == [406, 444, 471, 556, 557, 573] else { throw Failure(description: "Original quad and monster truck coverage") }
        print("PASS original quad and five heavy trucks, four-wheel handling, actual saddle positions and cab doors")
        guard checked >= 12 else { throw Failure(description: "Original bicycle and motorcycle DFF coverage") }
        print("PASS collision, handling and saddle geometry for", checked, "original motorcycles and bicycles")
        guard openCabs >= 7 else { throw Failure(description: "Missing original open-cab models") }
        print("PASS native physics, single seat and original entry/exit/steering clips for", openCabs, "open-cab models")
    }
    static func checkTimings(data: Data, ide: URL, models: [String: NativeRiderDefinitions.Definition],
                             library: NativeSkeletalAnimationLibrary) throws {
        let text = try String(contentsOf: ide, encoding: .isoLatin1)
        var parsed: [String: NativeOriginalVehicleHandling] = [:]
        var ids = Set<String>()
        var groups = Set<Int>()
        var boarding = Set<String>()
        for line in text.components(separatedBy: .newlines) {
            let body = line.prefix { $0 != "#" && $0 != ";" }
            let columns = body.split { $0 == "," || $0.isWhitespace }.map(String.init)
            guard columns.count >= 5, let expected = models[columns[0]]?.group else { continue }
            let key = columns[4]
            if parsed[key] == nil { parsed[key] = try NativeOriginalVehicleHandling(table: data, identifier: key) }
            guard let vehicle = parsed[key], let id = vehicle.animationGroup, let value = vehicle.doorTiming,
                  value.getIn == expected.getInTime, value.getOut == expected.getOutTime,
                  value.flags == expected.special, value.openOut == expected.doorOpenOut,
                  value.closeIn == expected.doorCloseIn, value.openIn == expected.doorOpenIn,
                  value.closeOut == expected.doorCloseOut else { throw Failure(description: "Door timing for " + key) }
            ids.insert(columns[0])
            groups.insert(id)
            guard [2, 13, 15, 16, 17, 18, 19, 20, 21, 25].contains(id),
                  let model = models[columns[0]], let flags = vehicle.values["modelFlags"] as? Int else { continue }
            let seats = model.seats.compactMap(\.position)
            guard [2, 4].contains(seats.count), seats[0].x < 0, seats[1].x > 0 else { continue }
            let rider = NativeInstalledCarRider.definition(seats: seats, doors: seats, origin: Float(model.origin),
                modelFlags: flags, library: library, modelName: model.model, animationGroup: id, special: value.flags)
            guard let selected = rider?.group else { throw Failure(description: model.model) }
            func roles(_ g: NativeRiderDefinitions.Group) -> [[String]] {
                [g.open, g.openRear, g.getIn, g.getInRear, g.closeIn, g.closeInRear, g.getOut, g.getOutRear,
                 g.closeOut, g.closeOutRear, g.pullOut, g.jacked?.compactMap { $0 } ?? [], [g.shuffle]]
            }
            let expectedRoles = roles(expected).map { $0.map { $0.replacingOccurrences(of: ":", with: "/") } }
            guard roles(selected) == expectedRoles, rider?.clips["entry"] == model.clips["entry"],
                  rider?.clips["exit"] == model.clips["exit"] else { throw Failure(description: "Special door sequence: " + model.model) }
            boarding.insert(columns[0])
        }
        guard let taxi = parsed["TAXI"], let group = taxi.animationGroup,
              let source = String(data: data, encoding: .ascii),
              let original = source.split(whereSeparator: \.isNewline).first(where: { line in
                  let f = line.prefix { $0 != ";" }.split(whereSeparator: \.isWhitespace)
                  return f.count >= 2 && f[0] == "^" && Int(f[1]) == group
              }), ids.count >= 140, groups.count > 10 else { throw Failure(description: "Original vehicle coverage") }
        func parse(_ extra: String) throws -> NativeOriginalVehicleHandling {
            try NativeOriginalVehicleHandling(table: Data((taxi.row + "\n" + extra).utf8), identifier: "TAXI")
        }
        guard try parse("").doorTiming == nil else { throw Failure(description: "Legacy row without a timing table") }
        var reversed = original.prefix { $0 != ";" }.split(whereSeparator: \.isWhitespace).map(String.init)
        reversed[27] = "0.9"
        reversed[28] = "0.2"
        do {
            _ = try parse(reversed.joined(separator: " "))
            throw Failure(description: "Accepted reversed phase interval")
        } catch NativeOriginalVehicleHandling.Failure.invalidRow {}
        do {
            _ = try parse(String(original) + "\n" + original)
            throw Failure(description: "Accepted duplicate timing rows")
        } catch NativeOriginalVehicleHandling.Failure.duplicateIdentifier {}
        print("PASS original door timings and flags for", ids.count, "models in", groups.count, "groups; legacy and invalid inputs checked")
        guard boarding.count >= 20 else { throw Failure(description: "Insufficient special-door coverage") }
        print("PASS original front and rear boarding roles for", boarding.count, "specialized vehicle definitions")
    }
    static func main() throws {
        guard CommandLine.arguments.count == 4 else {throw Failure(description:"Pass handling.cfg, riders.json and animations.clips.bin")}
        let files=CommandLine.arguments.dropFirst().map{URL(fileURLWithPath:$0)}
        let handling=try Data(contentsOf:files[0])
        let source=try JSONDecoder().decode(NativeRiderDefinitions.self,from:Data(contentsOf:files[1]))
        guard let library=NativeSkeletalAnimationLibrary(data:try Data(contentsOf:files[2],options:.mappedIfSafe)) else{throw Failure(description:"Original clip library unavailable")}
        try checkInstalledSeats(handlingURL: files[0], handling: handling, models: source.models, library: library)
        try checkTimings(data: handling, ide: files[0].deletingLastPathComponent().appendingPathComponent("vehicles.ide"), models: source.models, library: library)
        var bikes = 0, trucks = 0
        for expected in source.models.values {
            guard let group = expected.group else { continue }
            let seats = expected.seats.compactMap(\.position)
            if let family = expected.astrideKind {
                guard let rider = NativeInstalledCarRider.twoWheeler(model: expected.model, animationGroup: family,
                    seats: seats, pedalled: expected.clips["pedal"] != nil, origin: expected.origin, parameters: [:], library: library),
                      let selected = rider.group, rider.seats.count == expected.seats.count,
                      selected.getIn == group.getIn.map({ $0.replacingOccurrences(of: ":", with: "/") }),
                      selected.getOut == group.getOut.map({ $0.replacingOccurrences(of: ":", with: "/") }),
                      rider.clips["entry"] == expected.clips["entry"], rider.clips["exit"] == expected.clips["exit"],
                      rider.clips["sit"] == expected.clips["sit"], rider.clips["left"] == expected.clips["left"],
                      seats.count == 1 || rider.clips["passenger"] == expected.clips["passenger"] else {
                    throw Failure(description: "Mounted rider or boarding side for " + expected.model)
                }
                bikes += 1
            } else if group.special & 8 != 0, [2, 4].contains(seats.count), seats[0].x < 0, seats[1].x > 0 {
                guard let rider = NativeInstalledCarRider.definition(seats: seats, doors: seats, origin: Float(expected.origin),
                    modelFlags: 0, library: library, modelName: expected.model, special: group.special),
                      ["sit", "left", "right", "slowLeft", "slowRight"].allSatisfy({ rider.clips[$0] == expected.clips[$0] }) else {
                    throw Failure(description: "Truck driving posture for " + expected.model)
                }
                trucks += 1
            }
        }
        guard bikes >= 9, trucks >= 3 else { throw Failure(description: "Missing original riding families") }
        print("PASS mount and dismount sides for", bikes, "astride models and steering posture for", trucks, "heavy vehicles")
        for (id,key) in [("411","INFERNUS"),("420","TAXI"),("494","HOTRING"),("502","HOTRING"),("503","HOTRING"),("587","EUROS")] {
            let original=try NativeOriginalVehicleHandling(table:handling,identifier:key)
            guard let flags=original.values["modelFlags"] as? Int,let expected=source.models[id],
                  let roles=expected.group else{throw Failure(description:key)}
            let seats=expected.seats.compactMap(\.position)
            // Only the door count and side are consumed by this selector. The
            // renderer owns the actual door transforms.
            guard let result=NativeInstalledCarRider.definition(seats:seats,doors:seats,origin:Float(expected.origin),
                modelFlags:flags,library:library,modelName:expected.model,animationGroup:original.animationGroup),
                  let selected=result.group else{throw Failure(description:"Unavailable installed rider "+key)}
            func paths(_ a:[String])->[String] {a.map{$0.replacingOccurrences(of:":",with:"/")}}
            for (a,b) in [(selected.getIn,roles.getIn),(selected.getOut,roles.getOut),(selected.pullOut,roles.pullOut),
                          (selected.closeIn,roles.closeIn),(selected.closeOut,roles.closeOut),
                          (selected.jacked?.compactMap{$0} ?? [],roles.jacked?.compactMap{$0} ?? []),
                          ([selected.shuffle],[roles.shuffle])] {
                guard paths(a)==paths(b),paths(a).allSatisfy({(library.duration(of:$0) ?? 0)>0}) else{throw Failure(description:"Door clips for "+key)}
            }
            guard result.clips["sit"]==expected.clips["sit"],result.clips["left"]==expected.clips["left"] else{throw Failure(description:"Driving posture for "+key)}
            print("PASS",id,expected.model,result.clips["sit"]!,selected.getIn[0])
        }
    }
}
