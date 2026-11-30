import simd

/// Held-model placement from the public 60662.Ko holder. This concerns the
/// folded weapon46 bag; deployed canopy/jetpack presentation remains separate.
/// These are browser attachment rules, not a verified retail runtime replay.
enum NativeWeaponAttachment {
    typealias Matrix = simd_float4x4
    static let rightHandBone = 24
    static let parachuteBone = 3

    // Ko overwrites the identity gun_para root position/rotation, below the
    // animated SPINE1 bone. Its model vertices retain their DFF-local basis.
    static var foldedParachute: Matrix {
        Matrix(columns: (SIMD4(0,0,-1,0), SIMD4(0,1,0,0),
                         SIMD4(1,0,0,0), SIMD4(0.1,-0.15,0,1)))
    }

    static func transform(weapon: Int, rightHand: Matrix?, spine: Matrix?) -> Matrix? {
        // The original holder requires R_HAND even for the spine attachment.
        guard let rightHand else { return nil }
        if weapon == 46, let spine { return spine * foldedParachute }
        // Original missing-SPINE1 fallback carries the unmodified model in
        // R_HAND; applying the back offset to that hand would be incorrect.
        return rightHand
    }

    /// Original local-player t8 effective selection. Chuting and wearing a
    /// grounded jetpack do not mean jetpackFlying; they retain their selection.
    static func selectedWeapon(_ selected: Int, swimming: Bool,
                               jetpackFlying: Bool, armWeapon: Bool) -> Int {
        !swimming && (!jetpackFlying || armWeapon) ? selected : 0
    }
}

/// Independent original minigun presentation. The caller supplies admitted
/// gameplay time; rendering samples this state without advancing it.
struct NativeMinigunBarrel {
    private(set) var speed = 0.0
    private(set) var angle = 0.0
    private var remainder = 0.0

    mutating func step(delta: Double, equipped: Bool, associationTime: Double?, loopEnd: Double?) {
        guard delta.isFinite, delta > 0, delta <= 0.25 else { return }
        guard equipped else { remainder = 0; return }
        remainder += delta
        while remainder + 1e-10 >= 0.02 {
            remainder = max(0, remainder - 0.02)
            if let time = associationTime, let end = loopEnd, time.isFinite, end.isFinite {
                if time - delta < end { speed = min(0.45, speed + 0.025) }
            } else { speed = max(0, speed - 0.003) }
            angle = (angle + speed).truncatingRemainder(dividingBy: 2 * Double.pi)
        }
    }

    func correction(frame: simd_float4x4) -> simd_float4x4 {
        guard (0..<4).allSatisfy({ c in (0..<4).allSatisfy { r in frame[c][r].isFinite } }),
              abs(simd_determinant(frame)) > 1e-8 else { return matrix_identity_float4x4 }
        // Uploaded.encode applies an override before the static frame. This
        // conjugation rotates its local X axis while retaining its pivot.
        let turn = simd_float4x4(simd_quatf(angle: Float(angle), axis: SIMD3(1,0,0)))
        return frame * turn * simd_inverse(frame)
    }
}
