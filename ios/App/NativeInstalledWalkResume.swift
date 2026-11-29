// SPDX-License-Identifier: AGPL-3.0-only
import Darwin
import Foundation

/// The last grounded position, inventory, and condition in the installed world.
struct NativeInstalledWalkResume: Codable, Equatable {
    struct Inventory: Codable, Equatable {
        struct Rounds: Codable, Equatable {
            let id: Int
            let clip: Int
            let reserve: Int
        }
        struct PickupCooldown: Codable, Equatable {
            let id: Int
            let remaining: TimeInterval
        }
        let selected: Int
        let weapons: [Rounds]
        var pickups: [PickupCooldown]? = nil

        var isValid: Bool {
            if let pickups {
                guard pickups.count <= 1024, Set(pickups.map(\.id)).count == pickups.count, pickups.allSatisfy({
                    (1..<16 * 1024 * 1024).contains($0.id) && (0...36).contains($0.remaining)
                }) else { return false }
            }
            return weapons.count <= 12 && Set(weapons.map(\.id)).count == weapons.count &&
                (selected == 0 || weapons.contains { $0.id == selected }) && weapons.allSatisfy {
                    (1...46).contains($0.id) && (0...9_999).contains($0.clip) &&
                        (0...9_999).contains($0.reserve) && $0.clip + $0.reserve > 0
                }
        }
    }

    struct Vitals: Codable, Equatable {
        let health: Int
        let armour: Int
        let damageRemainder: Double

        var isValid: Bool {
            (0...100).contains(health) && (0...100).contains(armour) &&
                (-0.5...0.5).contains(damageRemainder) && (health > 0 || damageRemainder == 0)
        }
    }

    let feet: SIMD3<Float>
    let facing: Float
    let cameraHeading: Float
    let cameraPitch: Float
    var inventory: Inventory? = nil
    var interior: UInt8? = nil
    var exteriorDoor: UInt8? = nil
    var interiorRoom: String? = nil
    var vitals: Vitals? = nil

    enum Slot: String {
        case gameplay = "east-los-santos-walk-v1.json"
        case preview = "original-map-preview-walk-v1.json"
    }

    enum ReadResult: Equatable {
        case missing, unavailable
        case loaded(NativeInstalledWalkResume)

        var position: NativeInstalledWalkResume? {
            guard case let .loaded(position) = self else { return nil }
            return position
        }
    }

    private static let maximumBytes = 64 << 10

    private var valid: Bool {
        feet.x.isFinite && feet.y.isFinite && feet.z.isFinite && facing.isFinite && cameraHeading.isFinite && cameraPitch.isFinite
    }

    static func permitsSaving(hasUnavailableSectors: Bool, previous: Self?, restoredPrevious: Bool) -> Bool {
        !hasUnavailableSectors && (previous == nil || restoredPrevious)
    }

    static func checkpoint(grounded: Self?, previous: Self?, rounds: [Inventory.Rounds],
                           selected: Int, pickups: [Inventory.PickupCooldown], vitals: Vitals? = nil) -> Self? {
        guard var saved = grounded ?? previous else { return nil }
        saved.vitals = vitals
        if rounds.isEmpty && pickups.isEmpty {
            saved.inventory = nil
        } else {
            let selection = rounds.contains { $0.id == selected } ? selected : 0
            saved.inventory = .init(selected: selection, weapons: rounds, pickups: pickups.isEmpty ? nil : pickups)
        }
        return saved
    }

    func save(in root: URL, slot: Slot = .gameplay) throws {
        guard valid, inventory?.isValid != false, vitals?.isValid != false else { throw CocoaError(.fileWriteInvalidFileName) }
        try JSONEncoder().encode(self).write(to: root.appendingPathComponent(slot.rawValue), options: .atomic)
    }

    static func load(from root: URL, slot: Slot = .gameplay) -> Self? {
        read(from: root, slot: slot).position
    }

    static func read(from root: URL, slot: Slot = .gameplay) -> ReadResult {
        let file = root.appendingPathComponent(slot.rawValue)
        let fd = Darwin.open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            return errno == ENOENT ? .missing : .unavailable
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, UInt32(info.st_mode) & UInt32(S_IFMT) == UInt32(S_IFREG),
              (1...Int64(Self.maximumBytes)).contains(info.st_size),
              let data = try? handle.read(upToCount: Self.maximumBytes + 1), Int64(data.count) == info.st_size,
              let saved = try? JSONDecoder().decode(Self.self, from: data), saved.valid else { return .unavailable }
        return .loaded(saved)
    }
}

extension NativeInstalledWalkResume {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        feet = try values.decode(SIMD3<Float>.self, forKey: .feet)
        facing = try values.decode(Float.self, forKey: .facing)
        cameraHeading = try values.decode(Float.self, forKey: .cameraHeading)
        cameraPitch = try values.decode(Float.self, forKey: .cameraPitch)
        interior = try values.decodeIfPresent(UInt8.self, forKey: .interior)
        exteriorDoor = try? values.decode(UInt8.self, forKey: .exteriorDoor)
        interiorRoom = try? values.decode(String.self, forKey: .interiorRoom)
        let restored = try? values.decode(Inventory.self, forKey: .inventory)
        inventory = restored?.isValid == true ? restored : nil
        let restoredVitals = try? values.decode(Vitals.self, forKey: .vitals)
        vitals = restoredVitals?.isValid == true ? restoredVitals : nil
    }
}
