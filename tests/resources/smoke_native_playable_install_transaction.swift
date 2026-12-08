// SPDX-License-Identifier: AGPL-3.0-only
// Build with the production NativeISOWalkingWorldInstallation.swift.
import Foundation

enum NativeISOExtraction {
    final class Cancellation { var isCancelled = false }
    enum Failure: Error { case cancelled, invalid(String) }
}

private enum ActorFailure: Error { case source, receipt }
enum NativeRawResourceStore { struct IdentifiedISO:Equatable {let digest:String} }
final class NativeResourceStore {
    var generation = 7
    var invalidSource = false
    var invalidReceipt = false
    var usesPaging = false
    var resumedAvatar: Data?
    var verifiedSource:NativeRawResourceStore.IdentifiedISO?
}
enum NativeISORegionInstallation { struct Region { var walkingAvatarReceipt: Data? = nil } }
enum NativeISOAvatarInstallation {
    struct Avatar {}
    static func prepareReceipt(from iso: URL, using archive: Int, store: NativeResourceStore,
                               cancellation: NativeISOExtraction.Cancellation, progress: (String) -> Void) throws -> Data {
        if cancellation.isCancelled { throw NativeISOExtraction.Failure.cancelled }
        if store.invalidSource { throw ActorFailure.source }
        return Data([store.invalidReceipt ? 0 : 1])
    }
    static func restore(_ data: Data) throws -> Avatar {
        guard data == Data([1]) else { throw ActorFailure.receipt }
        return Avatar()
    }
}
enum NativeISOGeographicSection {
    struct LoadingArtwork {}
    static func install(from iso: URL, store: NativeResourceStore, cancellation: NativeISOExtraction.Cancellation,
                        preparingAvatar: (Int) throws -> Data?, pagingGeometry: Bool, completeExterior: Bool,
                        loadingArtwork: ((LoadingArtwork) -> Void)?,
                        onIdentifiedISO: ((NativeRawResourceStore.IdentifiedISO) -> Void)?,
                        verifiedISO:NativeRawResourceStore.IdentifiedISO?,
                        progress: (String) -> Void) throws -> NativeISORegionInstallation.Region {
        store.verifiedSource=verifiedISO
        if completeExterior, let receipt = store.resumedAvatar {
            _ = try NativeISOAvatarInstallation.restore(receipt)
            store.generation += 1
            onIdentifiedISO?(.init(digest:"resumed-source"))
            return .init(walkingAvatarReceipt: receipt)
        }
        _ = try preparingAvatar(1)
        store.usesPaging = pagingGeometry
        store.generation += 1
        return .init()
    }
}

@main enum PlayableInstallTransactionTests {
    static func main() throws {
        let url = URL(fileURLWithPath: "/user-selected-disc")
        let store = NativeResourceStore()
        let token = NativeISOExtraction.Cancellation()
        var forwardedIdentities = 0
        func install(playable: Bool, paged: Bool = false, completeExterior: Bool = false) throws -> Result<NativeISOAvatarInstallation.Avatar, Error> {
            try NativeISOWalkingWorldInstallation.install(from: url, store: store, cancellation: token,
                requirePlayableAvatar: playable, pagingGeometry: paged, completeExterior: completeExterior,
                onIdentifiedISO: { _ in forwardedIdentities += 1 },verifiedISO:.init(digest:"retained-source")).avatar
        }
        for sourceFailure in [true, false] {
            store.invalidSource = sourceFailure
            store.invalidReceipt = !sourceFailure
            do {
                _ = try install(playable: true)
                fatalError("Unusable character committed a gameplay installation")
            } catch is ActorFailure { precondition(store.generation == 7) }
        }
        switch try install(playable: false) {
        case .failure(let error): precondition(error is ActorFailure && store.generation == 8 && !store.usesPaging)
        case .success: fatalError("Diagnostic installation reported a verified character")
        }
        store.invalidReceipt = false
        token.isCancelled = true
        for playable in [false, true] {
            do {
                _ = try install(playable: playable)
                fatalError("Cancelled installation committed")
            } catch NativeISOExtraction.Failure.cancelled { precondition(store.generation == 8) }
        }
        token.isCancelled = false
        _ = try install(playable: true, paged: true).get()
        precondition(store.generation == 9 && store.usesPaging)
        store.resumedAvatar = Data([1])
        store.invalidSource = true
        _ = try install(playable: true, paged: true, completeExterior: true).get()
        precondition(store.generation == 10)
        precondition(forwardedIdentities == 1)
        precondition(store.verifiedSource?.digest=="retained-source")
        print("PASS the resumed world returns its verified local character without converting the source archive again")
        print("PASS original-source and converted-character failures preserve the installed gameplay generation, cancelled diagnostics and gameplay retain it, and playable replacement commits")
    }
}
