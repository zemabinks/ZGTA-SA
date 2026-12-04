// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CryptoKit

/// Decorative placements from the authenticated independent multiplayer host.
/// The caller owns its own Metal resources. Nothing enters the base resource
/// store, local mod library, legacy model table, or collision world.
enum NativeServerScenery {
    static let maximumManifestBytes = 64 * 1024
    static let maximumFileBytes = 8 * 1024 * 1024
    static let maximumPackBytes = 24 * 1024 * 1024
    static let maximumGPUBytes = 48 * 1024 * 1024
    enum Failure: Error { case catalogue, integrity, unavailable, model, limit }

    struct Blob: Decodable, Hashable { let sha256: String; let bytes: Int }
    struct Model: Decodable { let id: String; let dff, txd: Blob }
    struct Placement: Decodable {
        let model: String
        let position: [Float]
        let heading: Float
        var coordinates: SIMD3<Float> { SIMD3(position[0], position[1], position[2]) }
    }
    struct Manifest: Decodable {
        let schema: Int
        let models: [Model]
        let placements: [Placement]
        var files: [Blob] { Set(models.flatMap { [$0.dff, $0.txd] }).sorted { $0.sha256 < $1.sha256 } }
    }
    struct Prepared {
        let models: [String: NativeRenderWareModel.Plan]
        let placements: [Placement]
    }

    static func identity(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    static func decode(_ data: Data, revision: String) throws -> Manifest {
        guard identity(revision), data.count <= maximumManifestBytes, digest(data) == revision else { throw Failure.integrity }
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        let ids = Set(manifest.models.map(\.id))
        guard manifest.schema == 1, (1...16).contains(manifest.models.count), ids.count == manifest.models.count,
              ids.allSatisfy({ id in
                  let bytes = id.utf8
                  return (1...32).contains(bytes.count) && bytes.first.map { (97...122).contains($0) } == true &&
                      bytes.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95 }
              }), (1...128).contains(manifest.placements.count),
              manifest.placements.allSatisfy({
                  ids.contains($0.model) && $0.position.count == 3 &&
                      $0.position.allSatisfy { $0.isFinite && abs($0) <= 6000 } &&
                      $0.heading.isFinite && abs($0.heading) <= 360
              }) else { throw Failure.catalogue }
        let files = manifest.files
        guard files.allSatisfy({ identity($0.sha256) && (1...maximumFileBytes).contains($0.bytes) }),
              Set(files.map(\.sha256)).count == files.count,
              files.reduce(0, { $0 + $1.bytes }) <= maximumPackBytes else { throw Failure.limit }
        return manifest
    }

    static func prepare(_ manifest: Manifest, files: [Blob: Data]) throws -> Prepared {
        var plans: [String: NativeRenderWareModel.Plan] = [:]
        var total = 0
        var dffLimits = NativeRenderWareDFF.Limits()
        dffLimits.fileBytes = maximumFileBytes
        dffLimits.totalVertices = 150_000
        dffLimits.totalTriangles = 200_000
        var txdLimits = NativeRenderWareTXD.Limits()
        txdLimits.maximumFileBytes = maximumFileBytes
        txdLimits.maximumDecodedBytes = maximumGPUBytes / 2
        for model in manifest.models {
            guard let dff = files[model.dff], let txd = files[model.txd] else { throw Failure.unavailable }
            let geometry = try NativeRenderWareDFF.decode(dff, limits: dffLimits)
            guard geometry.geometries.allSatisfy({ $0.skin == nil }) else { throw Failure.model }
            let texture = try NativeRenderWareTXD.decode(txd, limits: txdLimits)
            let plan = try NativeRenderWareModel.prepare(dff: geometry, txd: texture)
            guard plan.isComplete, plan.draws.count <= 64 else { throw Failure.model }
            // This resource profile only supplies static decoration. Embedded
            // collision and animation data are never enqueued for simulation.
            total += plan.meshByteCount + plan.textureByteCount
            guard total <= maximumGPUBytes else { throw Failure.limit }
            plans[model.id] = plan
        }
        guard manifest.placements.reduce(0, { $0 + (plans[$1.model]?.draws.count ?? 0) }) <= 1024 else { throw Failure.limit }
        return Prepared(models: plans, placements: manifest.placements)
    }

    /// Each host has one atomic cache file. Only blobs in the current,
    /// authenticated catalogue can be reused, with their SHA-256 checked again.
    private struct DiskCache {
        static let queue = DispatchQueue(label: "ZGTA.ServerScenery.cache", qos: .utility)
        static let maximumBytes = maximumPackBytes + 64 * 1024
        let directory: URL
        let file: URL

        init(server: ServerAddress, root: URL) {
            directory = root.appendingPathComponent("ServerScenery-v1", isDirectory: true)
            file = directory.appendingPathComponent(digest(Data(server.display.utf8)) + ".plist")
        }

        private func isCacheDirectory() -> Bool {
            guard let values = try? directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
            return values.isDirectory == true && values.isSymbolicLink != true
        }

        func read(_ files: [Blob]) -> [Blob: Data] {
            guard isCacheDirectory(),
                  let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  let size = values.fileSize, (1...Self.maximumBytes).contains(size),
                  let input = try? FileHandle(forReadingFrom: file) else { return [:] }
            defer { try? input.close() }
            guard let data = try? input.read(upToCount: Self.maximumBytes + 1), data.count == size,
                  let stored = try? PropertyListDecoder().decode([String: Data].self, from: data),
                  stored.count <= 32 else { return [:] }
            var verified: [Blob: Data] = [:]
            for blob in files {
                if let bytes = stored[blob.sha256], bytes.count == blob.bytes, digest(bytes) == blob.sha256 {
                    verified[blob] = bytes
                }
            }
            if !verified.isEmpty { try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path) }
            return verified
        }

        func save(_ payloads: [Blob: Data]) {
            let manager = FileManager.default
            do {
                try manager.createDirectory(at: directory, withIntermediateDirectories: true)
                guard isCacheDirectory() else { return }
                let contents = Dictionary(uniqueKeysWithValues: payloads.map { ($0.key.sha256, $0.value) })
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                let data = try encoder.encode(contents)
                guard data.count <= Self.maximumBytes else { return }
                try data.write(to: file, options: .atomic)
                let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
                let files = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
                let others = files.compactMap { candidate -> (URL, Date)? in
                    guard candidate != file, candidate.pathExtension == "plist",
                          identity(candidate.deletingPathExtension().lastPathComponent),
                          let entry = try? candidate.resourceValues(forKeys: keys),
                          entry.isRegularFile == true, entry.isSymbolicLink != true else { return nil }
                    return (candidate, entry.contentModificationDate ?? .distantPast)
                }.sorted { $0.1 > $1.1 }
                for (stale, _) in others.dropFirst(3) { try? manager.removeItem(at: stale) }
            } catch {
                // Cache storage is optional. A verified in-memory pack can
                // still render when iOS storage is unavailable or full.
            }
        }
    }

    /// Main-queue owner, one bounded transfer at a time. Decode away from the
    /// render loop and publish only a complete pack from the current connection.
    final class Loader {
        private let server: ServerAddress
        private let configuration: URLSessionConfiguration
        private let cache: DiskCache?
        private var token = UUID()
        private var task: NativeResourceTask?
        private var revision: String?
        private var payloads: [Blob: Data] = [:]
        init(server: ServerAddress, configuration: URLSessionConfiguration,
             cacheRoot: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first) {
            self.server = server
            self.configuration = configuration
            cache = cacheRoot.map { DiskCache(server: server, root: $0) }
        }
        deinit { task?.cancel() }
        func cancel() {
            token = UUID()
            revision = nil
            task?.cancel()
            task = nil
            payloads.removeAll()
        }
        func load(_ next: String, completion: @escaping (Result<Prepared, Error>) -> Void) {
            guard revision != next else { return }
            cancel()
            guard NativeServerScenery.identity(next) else { completion(.failure(Failure.integrity)); return }
            revision = next
            let owner = token
            read("api/local/scenery/" + next, maximum: maximumManifestBytes, owner: owner) { [weak self] result in
                do {
                    let manifest = try NativeServerScenery.decode(result.get(), revision: next)
                    guard let self else { return }
                    let files = manifest.files
                    let cache = self.cache
                    DiskCache.queue.async { [weak self] in
                        let reused = cache?.read(files) ?? [:]
                        DispatchQueue.main.async {
                            guard let self, self.token == owner else { return }
                            self.payloads = reused
                            self.loadFiles(manifest, missing: files.filter { reused[$0] == nil }, index: 0,
                                           revision: next, owner: owner, completion: completion)
                        }
                    }
                } catch { self?.fail(error, completion: completion) }
            }
        }
        private func loadFiles(_ manifest: Manifest, missing: [Blob], index: Int, revision: String, owner: UUID,
                               completion: @escaping (Result<Prepared, Error>) -> Void) {
            if index == missing.count {
                let ready = payloads
                payloads.removeAll()
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    let result = Result { try NativeServerScenery.prepare(manifest, files: ready) }
                    DispatchQueue.main.async {
                        guard let self, self.token == owner else { return }
                        if case .success = result, !missing.isEmpty, let cache = self.cache {
                            DiskCache.queue.async { [weak self] in
                                cache.save(ready)
                                DispatchQueue.main.async {
                                    guard let self, self.token == owner else { return }
                                    completion(result)
                                }
                            }
                        } else { completion(result) }
                    }
                }
                return
            }
            let blob = missing[index]
            read("api/local/scenery/" + revision + "/" + blob.sha256, maximum: blob.bytes, owner: owner,
                 verify: blob) { [weak self] result in
                guard let self else { return }
                do {
                    self.payloads[blob] = try result.get()
                    self.loadFiles(manifest, missing: missing, index: index + 1, revision: revision,
                                   owner: owner, completion: completion)
                } catch { self.fail(error, completion: completion) }
            }
        }
        private func fail(_ error: Error, completion: (Result<Prepared, Error>) -> Void) {
            payloads.removeAll()
            completion(.failure(error))
        }
        private func read(_ path: String, maximum: Int, owner: UUID, verify: Blob? = nil,
                          completion: @escaping (Result<Data, Error>) -> Void) {
            let request = URLRequest(url: server.path(path), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            let task = NativeBoundedResourceTask(request: request, maximumBytes: maximum, configuration: configuration) { [weak self] data, _, error in
                let result = Result {
                    if let error { throw error }
                    guard let data else { throw Failure.unavailable }
                    if let verify {
                        guard data.count == verify.bytes, NativeServerScenery.digest(data) == verify.sha256 else { throw Failure.integrity }
                    }
                    return data
                }
                DispatchQueue.main.async {
                    guard let self, self.token == owner else { return }
                    self.task = nil
                    completion(result)
                }
            }
            self.task = task
            task.resume()
        }
    }
}
