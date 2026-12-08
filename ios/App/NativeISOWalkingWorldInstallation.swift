// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// The region installer keeps its original image open for the avatar stage and
/// commits one section receipt. A missing optional skin is reported separately.
enum NativeISOWalkingWorldInstallation {
    static func install(from iso: URL, store: NativeResourceStore, cancellation: NativeISOExtraction.Cancellation,
                        requirePlayableAvatar: Bool = false, pagingGeometry: Bool = false, completeExterior: Bool = false,
                        loadingArtwork: ((NativeISOGeographicSection.LoadingArtwork) -> Void)? = nil,
                        onIdentifiedISO: ((NativeRawResourceStore.IdentifiedISO) -> Void)? = nil,
                        verifiedISO:NativeRawResourceStore.IdentifiedISO?=nil,
                        progress: @escaping (String) -> Void = { _ in }) throws -> (region: NativeISORegionInstallation.Region, avatar: Result<NativeISOAvatarInstallation.Avatar, Error>) {
        var prepared: Result<NativeISOAvatarInstallation.Avatar, Error>?
        let region = try NativeISOGeographicSection.install(from: iso, store: store, cancellation: cancellation, preparingAvatar: { archive in
            do {
                let bytes = try NativeISOAvatarInstallation.prepareReceipt(from: iso, using: archive, store: store, cancellation: cancellation, progress: progress)
                progress("Verifying the civilian rig, gait and material textures…")
                prepared = .success(try NativeISOAvatarInstallation.restore(bytes))
                return bytes
            } catch NativeISOExtraction.Failure.cancelled { throw NativeISOExtraction.Failure.cancelled }
            catch {
                if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
                // A gameplay installation cannot replace a working generation
                // unless its controllable character can also be reopened.
                if requirePlayableAvatar { throw error }
                prepared = .failure(error)
                return nil
            }
        }, pagingGeometry: pagingGeometry, completeExterior: completeExterior, loadingArtwork: loadingArtwork,
           onIdentifiedISO: onIdentifiedISO, verifiedISO:verifiedISO, progress: progress)
        if let prepared { return (region, prepared) }
        guard completeExterior, let receipt = region.walkingAvatarReceipt else {
            throw NativeISOExtraction.Failure.invalid("The original walking avatar was not processed.")
        }
        return (region, .success(try NativeISOAvatarInstallation.restore(receipt)))
    }
}
