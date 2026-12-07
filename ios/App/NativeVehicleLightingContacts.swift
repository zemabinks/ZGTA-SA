// SPDX-License-Identifier: AGPL-3.0-only
import simd

/// Read-only original COL projection for vehicles without local suspension
/// ownership. Weak world/asset identities prevent profile and resource leaks.
/// The caller supplies its bounded query budget; this never creates a body.
final class NativeVehicleLightingContacts {
    private final class Entry {
        weak var world: AnyObject?
        weak var asset: AnyObject?
        let pose: simd_float4x4
        let samples: [UInt8?]
        let time: Double
        init(world: AnyObject, asset: AnyObject, pose: simd_float4x4, samples: [UInt8?], time: Double) {
            self.world=world;self.asset=asset;self.pose=pose;self.samples=samples;self.time=time
        }
    }
    private var entries: [String:Entry] = [:]
    private func complete(_ samples: [UInt8?]) -> Bool { samples.count == 4 && samples.allSatisfy{$0 != nil} }
    func samples(token: String, world: AnyObject, asset: AnyObject, pose: simd_float4x4,
                 physical: [UInt8?], configuration: NativeRemoteSuspension.Configuration?, now: Double,
                 query: (NativeRemoteSuspension.Ray) -> NativeRemoteSuspension.Contact) -> [UInt8?] {
        guard now.isFinite, token.utf8.count <= 1024 else { return [] }
        func remember(_ values: [UInt8?]) -> [UInt8?] {
            if entries.count >= 512 && entries[token] == nil {
                entries=entries.filter{ $0.value.world != nil && $0.value.asset != nil && now-$0.value.time < 1 }
                if entries.count >= 512, let oldest=entries.min(by:{$0.value.time < $1.value.time})?.key { entries.removeValue(forKey:oldest) }
            }
            entries[token]=Entry(world:world,asset:asset,pose:pose,samples:values,time:now)
            return values
        }
        if complete(physical) { return remember(physical) }
        if let old=entries[token],old.world === world,old.asset === asset,
           now>=old.time,now-old.time<0.5,
           simd_distance(old.pose.columns.3,pose.columns.3)<0.5,
           (0..<3).allSatisfy({simd_distance(old.pose[$0],pose[$0])<0.08}) {
            return old.samples
        }
        entries.removeValue(forKey:token)
        guard let configuration,
              let sample=NativeRemoteSuspension.sample(configuration,model:pose,query:query),
              complete(sample.lightingSamples) else { return [] }
        return remember(sample.lightingSamples)
    }
}
