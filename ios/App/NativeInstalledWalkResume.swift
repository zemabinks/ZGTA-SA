// SPDX-License-Identifier: AGPL-3.0-only
import Darwin
import Foundation

/// The last grounded position, inventory, and condition in the installed world.
struct NativeInstalledWalkResume: Codable, Equatable {
    /// The gameplay clock pauses with the game. A failed placement stays
    /// available for a manual retry without repeating disk access every frame.
    enum DeathRecovery {
        case alive, dying(since: TimeInterval, previousArrival: TimeInterval?), attempted, arriving(since: TimeInterval)
        case vehicleCapture, arresting(since: TimeInterval)

        private static let hold: TimeInterval = 3
        private static let darken: TimeInterval = 2
        private static let reveal: TimeInterval = 3

        func blackOpacity(at now: TimeInterval) -> Double {
            guard now.isFinite else { return 0 }
            switch self {
            case .dying(let start, let previousArrival):
                let reveal = previousArrival.map { 1 - (now - $0) / Self.reveal } ?? 0
                return min(1, max(0, reveal, (now - start - Self.hold) / Self.darken))
            case .arresting(let start):
                return min(1, max(0, (now - start - Self.hold) / Self.darken))
            case .arriving(let start):
                return min(1, max(0, 1 - (now - start) / Self.reveal))
            case .alive, .attempted, .vehicleCapture:
                return 0
            }
        }

        var canBeginArrest: Bool {
            if case .alive = self { return true }
            return false
        }

        var arrestPending: Bool {
            if case .arresting = self { return true }
            return vehicleCapturePending
        }

        var vehicleCapturePending: Bool {
            if case .vehicleCapture = self { return true }
            return false
        }

        func arrestIsDue(at now: TimeInterval) -> Bool {
            guard case .arresting(let since) = self else { return false }
            return now.isFinite && now >= since + Self.hold + Self.darken
        }

        mutating func isDue(health: Int, at now: TimeInterval) -> Bool {
            guard now.isFinite, now >= 0, !arrestPending else { return false }
            if health > 0 {
                if case .arriving(let start) = self, now < start + Self.reveal { return false }
                self = .alive
                return false
            }
            switch self {
            case .alive:
                self = .dying(since: now, previousArrival: nil)
            case .arriving(let previous):
                self = .dying(since: now, previousArrival: previous)
            case .dying(let start, _) where now >= start + Self.hold + Self.darken:
                self = .attempted
                return true
            default:
                break
            }
            return false
        }
    }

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
            return weapons.count <= 13 && Set(weapons.map(\.id)).count == weapons.count &&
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
        // Older saves decode with integral armour.
        var armourDamageRemainder: Double? = nil

        private var fractionalArmour: Double { Double(armour) - (armourDamageRemainder ?? 0) }

        var isValid: Bool {
            (0...100).contains(health) && (0...100).contains(armour) &&
                (-0.5...0.5).contains(damageRemainder) && (health > 0 || damageRemainder == 0) &&
                (-0.5...0.5).contains(armourDamageRemainder ?? 0) && (0...100).contains(fractionalArmour)
        }

        func damaging(_ amount: Double, bypassArmour: Bool) -> Self {
            guard isValid, health > 0, amount.isFinite, amount > 0 else { return self }
            let absorbed = bypassArmour ? 0 : min(fractionalArmour, amount)
            let remainingArmour = fractionalArmour - absorbed
            let roundedArmour = Int(remainingArmour.rounded())
            let lostHealth = amount - absorbed
            let remainingHealth = max(0, Double(health) - damageRemainder - lostHealth)
            let injuredHealth = remainingHealth < 1 ? 0 : min(100, Int(remainingHealth.rounded()))
            let roundedHealth = lostHealth == 0 ? health : injuredHealth
            let armourRemainder = Double(roundedArmour) - remainingArmour
            return .init(health: roundedHealth, armour: roundedArmour,
                         damageRemainder: roundedHealth == 0 ? 0 : Double(roundedHealth) - remainingHealth,
                         armourDamageRemainder: armourRemainder == 0 ? nil : armourRemainder)
        }

        /// The installed runtime currently caps both vitals at 100. Pickups
        /// refill that existing capacity; a full or dead actor consumes none.
        func restoringHealth() -> Self? {
            guard isValid, health > 0, Double(health) - damageRemainder <= 99.8 else { return nil }
            return .init(health: 100, armour: armour, damageRemainder: 0, armourDamageRemainder: armourDamageRemainder)
        }
        func restoringArmour() -> Self? {
            guard isValid, health > 0, fractionalArmour < 100 else { return nil }
            return .init(health: health, armour: 100, damageRemainder: damageRemainder)
        }
    }

    struct WorldClock {
        // The installed world already advances one game minute per second.
        static let millisecondsPerDay = 1_440_000.0
        static let millisecondsPerWeek = 7 * millisecondsPerDay
        static let restartSkipMinutes = 12 * 60
        private(set) var milliseconds: Double

        init(restored: Double?, epochMilliseconds: Double) {
            if let restored, Self.isValid(restored) {
                milliseconds = restored
            } else if epochMilliseconds.isFinite {
                let value = epochMilliseconds.truncatingRemainder(dividingBy: Self.millisecondsPerWeek)
                milliseconds = value < 0 ? value + Self.millisecondsPerWeek : value
            } else {
                milliseconds = 12 * 60 * 1000
            }
        }

        static func isValid(_ value: Double) -> Bool { (0..<millisecondsPerWeek).contains(value) }

        mutating func advance(by seconds: Double) {
            guard seconds > 0, seconds <= 0.5 else { return }
            milliseconds = (milliseconds + seconds * 1000).truncatingRemainder(dividingBy: Self.millisecondsPerWeek)
        }

        mutating func advanceForRestart() {
            let minute = floor(milliseconds / 1000) + Double(Self.restartSkipMinutes)
            milliseconds = (minute * 1000).truncatingRemainder(dividingBy: Self.millisecondsPerWeek)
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
    var worldClockMilliseconds: Double? = nil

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
                           selected: Int, pickups: [Inventory.PickupCooldown], vitals: Vitals? = nil,
                           worldClockMilliseconds: Double? = nil) -> Self? {
        guard var saved = grounded ?? previous else { return nil }
        saved.vitals = vitals
        saved.worldClockMilliseconds = worldClockMilliseconds
        if rounds.isEmpty && pickups.isEmpty {
            saved.inventory = nil
        } else {
            let selection = rounds.contains { $0.id == selected } ? selected : 0
            saved.inventory = .init(selected: selection, weapons: rounds, pickups: pickups.isEmpty ? nil : pickups)
        }
        return saved
    }

    func save(in root: URL, slot: Slot = .gameplay) throws {
        guard valid, inventory?.isValid != false, vitals?.isValid != false,
              worldClockMilliseconds.map(WorldClock.isValid) != false else { throw CocoaError(.fileWriteInvalidFileName) }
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
        let clock = try? values.decode(Double.self, forKey: .worldClockMilliseconds)
        worldClockMilliseconds = clock.flatMap { WorldClock.isValid($0) ? $0 : nil }
    }
}
