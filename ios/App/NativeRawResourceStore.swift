// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CryptoKit
import Darwin

/// Persistent original bytes only. This store never activates native gameplay.
final class NativeRawResourceStore {
    struct Snapshot {
        var sourceID:String?,contentID:String?,sourceName:String?
        var files=0,bytes:Int64=0,verified=false,issues:[String]=[]
        static let empty=Snapshot()
    }
    struct Input {
        let members:[NativeISOExtraction.Entry]
        let extract:(URL,@escaping(NativeISOExtraction.Progress)->Void)throws->Void
    }
    struct IdentifiedISO {
        let stamp: NativeRawResourceFileStamp
        let sha256: String
    }
    struct Extractor {
        let identity:String
        let open:(URL,NativeISOExtraction.Cancellation)throws->Input
        static let originalISO=Extractor(identity:"zgta-original-raw-selection-v1"){url,cancellation in
            let reader=try NativeISOExtraction(source:url,cancellation:cancellation)
            let selected=try reader.gameResources()
            return Input(members:selected,extract:{stage,progress in
                try reader.extract(indices:selected.map(\.index),to:stage,progress:progress)
            })
        }
        static let originalRadio = Extractor(identity: "zgta-station-packs-v1") { url, cancellation in
            let reader = try NativeISOExtraction(source: url, cancellation: cancellation)
            let entries = try reader.gameResources().filter { radioPaths.contains($0.path.lowercased()) }
            guard validRadioPaths(entries.map(\.path)) else {
                throw Failure.invalid("The disc requires both radio index tables and at least one station pack.")
            }
            return Input(members: entries) { stage, progress in
                try reader.extract(indices: entries.map(\.index), to: stage, progress: progress)
            }
        }
    }
    private static let radioTables: Set<String> = ["audio/config/strmpaks.dat", "audio/config/traklkup.dat"]
    private static let radioPaths = radioTables.union(["ch","co","cr","ds","hc","mh","mr","nj","re","rg","tk"].map { "audio/streams/" + $0 })
    private static func validRadioPaths(_ names: [String]) -> Bool {
        let paths = Set(names.map { $0.lowercased() })
        return paths.count == names.count && paths.count > radioTables.count && radioTables.isSubset(of: paths)
            && paths.isSubset(of: radioPaths)
    }
    struct Resource:Codable {
        let path:String,bytes:Int64,sha256:String,group:String,source:Int
    }
    struct Receipt:Codable {
        let schema:Int,profile:String,selectionIdentity:String
        let sourceID:String,sourceBytes:Int64,sourceName:String,contentID:String
        let resources:[Resource]
        func casefoldIndex()throws->[String:Resource]{
            var result:[String:Resource]=[:]
            for item in resources {
                guard result.updateValue(item,forKey:item.path.lowercased())==nil else{throw Failure.invalid("Ambiguous Windows resource identity: "+item.path)}
            }
            return result
        }
    }
    /// Receipt metadata only. No pack is opened/hashed and no verification or
    /// playable state is conferred. Consumers acquire requested files lazily.
    struct ReceiptDescriptor {
        let sourceID:String,contentID:String,generationID:String,selectionIdentity:String,sourceName:String
        let sourceBytes:Int64
        let resourcesByCasefoldedPath:[String:Resource]
    }
    private struct Catalogue:Codable {
        var schema=1,activeSourceID:String?,sources:[String:String]=[:]
    }
    private struct PendingRadio: Codable {
        struct File: Codable {
            let path: String, group: String, source: Int
            let stamp: NativeRawResourceFileStamp
        }
        let generation: String, sourceID: String, sourceName: String, sourceBytes: Int64
        let files: [File]
    }
    private struct ExtractedNames {
        private var directories: [URL: [String: [String]]] = [:]

        mutating func component(in directory: URL, named name: String) throws -> String {
            if directories[directory] == nil {
                let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
                guard names.count <= 16_384 else { throw Failure.invalid("Raw resource directory exceeds its entry bound") }
                directories[directory] = Dictionary(grouping: names, by: { $0.lowercased() })
            }
            guard let matches = directories[directory]?[name.lowercased()], matches.count == 1 else {
                throw Failure.invalid("Missing or ambiguous extracted resource component: " + name)
            }
            return matches[0]
        }
    }
    final class Operation {
        let cancellation: NativeISOExtraction.Cancellation
        init(cancellation: NativeISOExtraction.Cancellation = .init()) { self.cancellation = cancellation }
        func cancel(){cancellation.cancel()}
        fileprivate func check()throws{if cancellation.isCancelled{throw Failure.cancelled}}
    }
    enum Failure:LocalizedError {
        case invalid(String),cancelled
        var errorDescription:String? {switch self {
        case .invalid(let reason):return reason
        case .cancelled:return "Raw extraction cancelled. Previously saved raw and installed resources were preserved."
        }}
    }
    enum Contents { case gameFiles, vehicleRadio }
    static let shared = NativeRawResourceStore(profile: .current, contents: .gameFiles)
    static let originalRadio = NativeRawResourceStore(profile: .current, contents: .vehicleRadio)
    convenience init(profile: NativeResourceProfile, contents: Contents) {
        switch contents {
        case .gameFiles: self.init(root: profile.root(.raw))
        case .vehicleRadio: self.init(root: profile.root(.radio), extractor: .originalRadio)
        }
    }
    let root:URL
    private let extractor:Extractor,files=FileManager.default,lock=NSLock()
    private let worker=DispatchQueue(label:"org.zgtasa.raw-resources",qos:.userInitiated)
    private let leaseWorker:OperationQueue={let queue=OperationQueue();queue.name="org.zgtasa.raw-resource-reads";queue.qualityOfService = .utility;queue.maxConcurrentOperationCount=2;return queue}()
    private var value=Snapshot.empty,busy=false,leaseRequests=0,liveLeaseStorages=0,receiptRequests=0
    private var snapshotRevision=UUID()
    init(root:URL,extractor:Extractor = .originalISO){
        self.root=root.standardizedFileURL.resolvingSymlinksInPath();self.extractor=extractor
        do{try prepareRoot();let catalogue=try loadCatalogue();value=try retained(catalogue)}
        catch{value.issues=[error.localizedDescription]}
    }
    var snapshot:Snapshot{lock.lock();defer{lock.unlock()};return value}
    var canFinishRadio: Bool {
        guard storesRadio, let catalogue = try? loadCatalogue() else { return false }
        return pendingRadio(in: catalogue) != nil
    }
    private func set(_ snapshot:Snapshot){lock.lock();value=snapshot;snapshotRevision=UUID();lock.unlock()}
    private func prepareRoot()throws{
        for directory in [root,root.appendingPathComponent("staging"),root.appendingPathComponent("generations"),root.appendingPathComponent("lease-locks")]{
            try files.createDirectory(at:directory,withIntermediateDirectories:true)
            let info=try directory.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            guard info.isDirectory==true,info.isSymbolicLink != true else{throw Failure.invalid("Raw resource storage is not an app-owned directory")}
        }
        var location=root;var flags=URLResourceValues();flags.isExcludedFromBackup=true;try? location.setResourceValues(flags)
    }
    private func loadCatalogue()throws->Catalogue{
        let path=root.appendingPathComponent("catalogue.json")
        guard files.fileExists(atPath:path.path) else{return Catalogue()}
        let info=try path.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile==true,info.isSymbolicLink != true,(info.fileSize ?? Int.max)<=1_048_576 else{throw Failure.invalid("Invalid saved raw-resource catalogue")}
        let result=try JSONDecoder().decode(Catalogue.self,from:Data(contentsOf:path))
        guard result.schema==1,result.sources.count<=128,result.sources.allSatisfy({Self.digest($0.key)&&UUID(uuidString:$0.value) != nil}),
              result.activeSourceID.map({result.sources[$0] != nil}) ?? true else{throw Failure.invalid("Invalid raw-resource source identities")}
        return result
    }
    private var pendingRadioURL: URL { root.appendingPathComponent("pending-radio-v1.json") }
    private var storesRadio: Bool { extractor.identity == Extractor.originalRadio.identity }
    private func pendingRadio(in catalogue: Catalogue) -> PendingRadio? {
        guard storesRadio, let info = try? pendingRadioURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? Int.max) <= 64 * 1024,
              let data = try? Data(contentsOf: pendingRadioURL), data.count <= 64 * 1024,
              let pending = try? JSONDecoder().decode(PendingRadio.self, from: data),
              UUID(uuidString: pending.generation) != nil, !catalogue.sources.values.contains(pending.generation),
              Self.digest(pending.sourceID), pending.sourceName.utf8.count <= 1024,
              pending.sourceBytes > 0, pending.sourceBytes <= 64 * 1024 * 1024 * 1024,
              Self.validRadioPaths(pending.files.map(\.path)), pending.files.allSatisfy({
                  (0...Int64(UInt32.max)).contains($0.stamp.size) && [1,2].contains($0.source)
                  && $0.group.utf8.count <= 1024 && $0.group.utf8.allSatisfy { (32...126).contains($0) }
              }), pending.files.reduce(0, { $0 + $1.stamp.size }) <= 32 * 1024 * 1024 * 1024,
              (try? generation(pending.generation)) != nil else { return nil }
        return pending
    }
    private static func digest(_ text:String)->Bool{text.utf8.count==64&&text.utf8.allSatisfy{(48...57).contains($0)||(97...102).contains($0)}}
    private static func validPath(_ path:String)->Bool{
        NativeRawResourceSelection.isGameResourcePath(path)&&path.utf8.count<=1024&&path.utf8.allSatisfy{(32...126).contains($0)}
    }
    private func generation(_ id:String)throws->URL{
        guard UUID(uuidString:id) != nil else{throw Failure.invalid("Invalid raw stage identity")}
        let path=root.appendingPathComponent("generations/"+id,isDirectory:true)
        let info=try path.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard info.isDirectory==true,info.isSymbolicLink != true else{throw Failure.invalid("Saved raw-resource stage is missing")}
        return path
    }
    private func resourceURL(_ path: String, at stage: URL,
                             resolveComponent: (URL, String) throws -> String = { _, name in name }) throws -> URL {
        guard Self.validPath(path),!path.contains(":"),!path.contains("\\") else{throw Failure.invalid("Invalid saved raw-resource path")}
        var result=stage.appendingPathComponent("files",isDirectory:true)
        let components=path.split(separator:"/",omittingEmptySubsequences:false)
        for (index,component) in components.enumerated(){
            guard !component.isEmpty,component != ".",component != "..",component.utf8.count<=255 else{throw Failure.invalid("Unsafe saved raw-resource path")}
            let parent=try result.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            guard parent.isDirectory==true,parent.isSymbolicLink != true else{throw Failure.invalid("Raw resource directory was replaced or linked")}
            let name = try resolveComponent(result, String(component))
            let child = result.appendingPathComponent(name)
            let keys:Set<URLResourceKey>=[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey]
            let info = try child.resourceValues(forKeys: keys)
            guard info.isSymbolicLink != true,
                  index==components.count-1 ? info.isRegularFile==true : info.isDirectory==true else{throw Failure.invalid("Raw resource is missing, linked or has the wrong type: "+path)}
            result=child
        }
        return result
    }
    private func receipt(at stage:URL,sourceID:String)throws->Receipt{
        let path=stage.appendingPathComponent("raw-resources.json"),info=try path.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile==true,info.isSymbolicLink != true,(info.fileSize ?? Int.max)<=32*1_048_576 else{throw Failure.invalid("Missing or oversized raw-resource receipt")}
        let receipt=try JSONDecoder().decode(Receipt.self,from:Data(contentsOf:path))
        guard receipt.schema==1,receipt.profile=="zgta-raw-resources-v1",receipt.selectionIdentity==extractor.identity,
              receipt.sourceID==sourceID,Self.digest(sourceID),receipt.sourceBytes>0,receipt.sourceName.utf8.count<=1024,
              !receipt.resources.isEmpty,receipt.resources.count<=10000 else{throw Failure.invalid("Unsupported saved raw-resource receipt")}
        var seen=Set<String>(),total:Int64=0
        for item in receipt.resources{
            guard Self.validPath(item.path),Self.digest(item.sha256),item.bytes>=0,item.bytes<=Int64(UInt32.max),
                  seen.insert(item.path.lowercased()).inserted,[1,2].contains(item.source),item.group.utf8.count<=1024,
                  item.group.utf8.allSatisfy({(32...126).contains($0)}) else{throw Failure.invalid("Ambiguous or invalid raw-resource receipt entry")}
            total+=item.bytes;guard total<=32*1024*1024*1024 else{throw Failure.invalid("Raw resource receipt exceeds its byte bound")}
        }
        guard Self.contentID(receipt.resources)==receipt.contentID else{throw Failure.invalid("Raw resource receipt identity mismatch")}
        _=try receipt.casefoldIndex()
        return receipt
    }
    private static func contentID(_ items:[Resource])->String{
        var hash=SHA256();hash.update(data:Data("zgta-raw-resources-v1\n".utf8))
        for item in items.sorted(by:{$0.path<$1.path}){hash.update(data:Data("\(item.path)\0\(item.bytes)\0\(item.sha256)\0\(item.source)\0\(item.group)\n".utf8))}
        return hash.finalize().map{String(format:"%02x",$0)}.joined()
    }
    private func retained(_ catalogue:Catalogue)throws->Snapshot{
        guard let sourceID=catalogue.activeSourceID,let id=catalogue.sources[sourceID] else{return .empty}
        let stage=try generation(id),receipt=try receipt(at:stage,sourceID:sourceID)
        for item in receipt.resources{let path=try resourceURL(item.path,at:stage);guard try path.resourceValues(forKeys:[.fileSizeKey]).fileSize==Int(item.bytes) else{throw Failure.invalid("Saved raw resources need repair: "+item.path)}}
        return Snapshot(sourceID:sourceID,contentID:receipt.contentID,sourceName:receipt.sourceName,files:receipt.resources.count,bytes:receipt.resources.reduce(0){$0+$1.bytes},verified:false,issues:[])
    }
    private func hash(_ path:URL,operation:Operation,progress:((Int64)->Void)?=nil)throws->(Int64,String){
        let input=try FileHandle(forReadingFrom:path);defer{try? input.close()}
        return try hash(input,operation:operation,progress:progress)
    }
    private func hash(_ input: FileHandle, operation: Operation, progress: ((Int64) -> Void)? = nil) throws -> (Int64,String) {
        var hash=SHA256(),count:Int64=0
        while true {
            let read=try autoreleasepool{()throws->Int in
                try operation.check()
                guard let part=try input.read(upToCount:1_048_576),!part.isEmpty else{return 0}
                count+=Int64(part.count);hash.update(data:part);progress?(count);return part.count
            }
            if read==0{break}
        }
        try operation.check();return(count,hash.finalize().map{String(format:"%02x",$0)}.joined())
    }
    private func verify(_ receipt:Receipt,at stage:URL,operation:Operation,update:(NativeResourceStore.Progress)->Void)throws{
        var done:Int64=0;let total=receipt.resources.reduce(Int64(0)){$0+$1.bytes}
        for (index,item) in receipt.resources.enumerated(){
            try operation.check();let path=try resourceURL(item.path,at:stage),actual=try hash(path,operation:operation)
            guard actual.0==item.bytes,actual.1==item.sha256 else{throw Failure.invalid("Raw resource checksum mismatch: "+item.path)}
            done+=item.bytes;update(.init(phase:"Verifying saved raw resources",completedFiles:index+1,totalFiles:receipt.resources.count,completedBytes:done,totalBytes:total,currentPath:item.path))
        }
    }
    private func perform(cancellation: NativeISOExtraction.Cancellation = .init(),
                         progress:@escaping(NativeResourceStore.Progress)->Void,completion:@escaping(Result<Snapshot,Error>)->Void,invalidateOnFailure:Bool=false,
                         work:@escaping(Operation,@escaping(NativeResourceStore.Progress)->Void)throws->Snapshot)->Operation{
        let operation=Operation(cancellation: cancellation);lock.lock();let alreadyBusy=busy;if !alreadyBusy{busy=true};lock.unlock()
        guard !alreadyBusy else{DispatchQueue.main.async{completion(.failure(Failure.invalid("A raw resource operation is already running")))};return operation}
        worker.async{
            var lastProgressTime = -Double.infinity,lastPhase=""
            let update:(NativeResourceStore.Progress)->Void={value in
                let now=ProcessInfo.processInfo.systemUptime
                guard value.phase != lastPhase || now-lastProgressTime>=0.1 || value.completedFiles==value.totalFiles else{return}
                lastProgressTime=now;lastPhase=value.phase
                DispatchQueue.main.async{progress(value)}
            }
            let result=Result{()throws->Snapshot in
                try self.prepareRoot();let descriptor=open(self.root.appendingPathComponent("operation.lock").path,O_CREAT|O_RDWR|O_NOFOLLOW|O_CLOEXEC,0o600)
                guard descriptor>=0 else{throw Failure.invalid("Cannot lock app-owned raw resource storage")}
                defer{flock(descriptor,LOCK_UN);close(descriptor)}
                guard flock(descriptor,LOCK_EX|LOCK_NB)==0 else{throw Failure.invalid("Another raw resource operation owns this storage")}
                try operation.check()
                for path in try self.files.contentsOfDirectory(at:self.root.appendingPathComponent("staging"),includingPropertiesForKeys:nil){
                    if path.pathExtension=="partial",UUID(uuidString:path.deletingPathExtension().lastPathComponent) != nil{try self.files.removeItem(at:path)}
                }
                let catalogue = try self.loadCatalogue()
                let pending = self.pendingRadio(in: catalogue)
                var referenced = Set(catalogue.sources.values)
                if let pending { referenced.insert(pending.generation) }
                for path in try self.files.contentsOfDirectory(at:self.root.appendingPathComponent("generations"),includingPropertiesForKeys:nil){
                    if UUID(uuidString:path.lastPathComponent) != nil,!referenced.contains(path.lastPathComponent){try self.removeUnleasedGeneration(path.lastPathComponent)}
                }
                return try work(operation,update)
            }
            if case .success(let snapshot)=result{self.set(snapshot)}
            if case .failure(let error)=result,invalidateOnFailure{var snapshot=self.snapshot;snapshot.verified=false;snapshot.issues=[error.localizedDescription];self.set(snapshot)}
            self.lock.lock();self.busy=false;self.lock.unlock()
            DispatchQueue.main.async{completion(result)}
        };return operation
    }
    @discardableResult func extractISO(_ source:URL, cancellation: NativeISOExtraction.Cancellation = .init(),
                                     identifiedISO: IdentifiedISO? = nil,
                                     progress:@escaping(NativeResourceStore.Progress)->Void,completion:@escaping(Result<Snapshot,Error>)->Void)->Operation{
        perform(cancellation: cancellation, progress:progress,completion:completion){operation,update in
            guard source.isFileURL else{throw Failure.invalid("Choose your original local ISO in Files")}
            let sourceName = source.lastPathComponent
            guard sourceName.utf8.count <= 1024 else { throw Failure.invalid("The original source filename is too long.") }
            return try NativeISOExtraction.withCoordinatedRead(of: source) { coordinatedURL in
                try operation.check()
                let file = coordinatedURL.resolvingSymlinksInPath()
                let before = try self.sourceStamp(file)
                guard before.size<=64*1024*1024*1024 else{throw Failure.invalid("The original source exceeds the supported ISO size")}
                let sourceID: String
                if let identifiedISO, identifiedISO.stamp == before {
                    sourceID = identifiedISO.sha256
                    update(.init(phase:"Using verified original ISO", completedFiles:1, totalFiles:1,
                                 completedBytes:before.size, totalBytes:before.size, currentPath:sourceName))
                } else {
                    let identified=try self.hash(file,operation:operation){count in update(.init(phase:"Identifying original ISO",completedFiles:0,totalFiles:1,completedBytes:count,totalBytes:before.size,currentPath:sourceName))}
                    guard identified.0 == before.size else { throw Failure.invalid("The ISO changed while it was being identified") }
                    if let identifiedISO, identifiedISO.sha256 != identified.1 {
                        throw Failure.invalid("The selected ISO no longer matches the disc used to install the world.")
                    }
                    sourceID = identified.1
                }
                guard try self.sourceStamp(file)==before else{throw Failure.invalid("The ISO changed while it was being identified")}
                var catalogue=try self.loadCatalogue()
                guard catalogue.sources[sourceID] != nil || catalogue.sources.count<128 else{throw Failure.invalid("Raw resource storage has reached its supported source count")}
                if let id=catalogue.sources[sourceID]{
                    do{
                        let stage=try self.generation(id),receipt=try self.receipt(at:stage,sourceID:sourceID)
                        try self.verify(receipt,at:stage,operation:operation,update:update);try operation.check()
                        if catalogue.activeSourceID != sourceID{catalogue.activeSourceID=sourceID;try self.commit(catalogue)}
                        var snapshot=try self.retained(catalogue);snapshot.verified=true;return snapshot
                    }catch{try operation.check()} // Re-extract a corrupt saved generation; never reuse it silently.
                }
                let previousRadio = self.pendingRadio(in: catalogue)
                if let previousRadio, previousRadio.sourceID == sourceID {
                    do { return try self.finishRadio(previousRadio, catalogue: catalogue, operation: operation, update: update) }
                    catch Failure.invalid { try operation.check() } // A changed checkpoint needs its original source again.
                }
                let input=try self.extractor.open(file,operation.cancellation)
                var seen=Set<String>();let members=input.members
                guard !members.isEmpty,members.count<=10000 else{throw Failure.invalid("No bounded raw game-resource selection was found")}
                for item in members{guard Self.validPath(item.path),seen.insert(item.path.lowercased()).inserted,item.bytes<=UInt64(UInt32.max) else{throw Failure.invalid("Ambiguous raw resource destination: "+item.path)}}
                let total=members.reduce(Int64(0)){$0+Int64($1.bytes)};guard total<=32*1024*1024*1024 else{throw Failure.invalid("Raw extraction exceeds its output byte bound")}
                let id=UUID().uuidString
                let stage = self.root.appendingPathComponent(self.storesRadio ? "generations/" + id : "staging/" + id + ".partial", isDirectory: true)
                try self.files.createDirectory(at:stage,withIntermediateDirectories:false);var moved:URL?, retainRadio = false
                defer {
                    if !retainRadio { try? self.files.removeItem(at: stage) }
                    if let moved { try? self.removeUnleasedGeneration(moved.lastPathComponent) }
                }
                try input.extract(stage.appendingPathComponent("files",isDirectory:true)){value in
                    update(.init(phase:"Extracting original raw resources",completedFiles:Int(value.completedFiles),totalFiles:Int(value.totalFiles),completedBytes:Int64(value.completedBytes),totalBytes:Int64(value.totalBytes),currentPath:value.path))
                }
                // Resolve Windows names while the new extraction is locked. On a
                // case-insensitive volume, opening an alias succeeds without
                // revealing the spelling needed for strict traversal on resume.
                var extracted = ExtractedNames()
                if self.storesRadio {
                    let records = try members.map { item in
                        let (_, storedPath) = try self.extractedResource(item.path, at: stage, names: &extracted)
                        let descriptor = try NativeRawResourceFileIO.openResource(root: self.root, generation: id, path: storedPath)
                        defer { Darwin.close(descriptor) }
                        let stamp = try NativeRawResourceFileStamp.read(descriptor)
                        guard stamp.size == Int64(item.bytes) else { throw Failure.invalid("Raw resource size mismatch: " + item.path) }
                        return PendingRadio.File(path: storedPath, group: item.group, source: Int(item.source.rawValue), stamp: stamp)
                    }
                    guard Self.validRadioPaths(records.map(\.path)), try self.sourceStamp(file) == before else {
                        throw Failure.invalid("The original radio selection or ISO changed during extraction.")
                    }
                    let pending = PendingRadio(generation: id, sourceID: sourceID, sourceName: sourceName,
                                               sourceBytes: before.size, files: records)
                    try JSONEncoder().encode(pending).write(to: self.pendingRadioURL, options: .atomic)
                    retainRadio = true
                    if let previousRadio { try? self.removeUnleasedGeneration(previousRadio.generation) }
                    return try self.finishRadio(pending, catalogue: catalogue, operation: operation, update: update)
                }
                var resources:[Resource]=[],done:Int64=0
                for (index,item) in members.enumerated(){
                    try operation.check();let (path,storedPath)=try self.extractedResource(item.path,at:stage,names:&extracted),actual=try self.hash(path,operation:operation)
                    guard actual.0==Int64(item.bytes) else{throw Failure.invalid("Raw resource size mismatch: "+item.path)}
                    resources.append(.init(path:storedPath,bytes:actual.0,sha256:actual.1,group:item.group,source:Int(item.source.rawValue)))
                    done+=actual.0;update(.init(phase:"Checking extracted raw resources",completedFiles:index+1,totalFiles:members.count,completedBytes:done,totalBytes:total,currentPath:item.path))
                }
                guard try self.sourceStamp(file)==before else{throw Failure.invalid("The original ISO changed during extraction; retry with an unchanged source")}
                let receipt=Receipt(schema:1,profile:"zgta-raw-resources-v1",selectionIdentity:self.extractor.identity,sourceID:sourceID,sourceBytes:before.size,sourceName:sourceName,contentID:Self.contentID(resources),resources:resources)
                try JSONEncoder().encode(receipt).write(to:stage.appendingPathComponent("raw-resources.json"),options:.atomic)
                _=try self.receipt(at:stage,sourceID:sourceID);try operation.check()
                let destination=self.root.appendingPathComponent("generations/"+id,isDirectory:true)
                try self.files.moveItem(at:stage,to:destination);moved=destination
                let prior=catalogue.sources[sourceID];catalogue.sources[sourceID]=id;catalogue.activeSourceID=sourceID
                try operation.check();try self.commit(catalogue);moved=nil
                if let prior,prior != id{try? self.removeUnleasedGeneration(prior)}
                var snapshot=try self.retained(catalogue);snapshot.verified=true;return snapshot
            }
        }
    }
    private func extractedResource(_ name: String, at stage: URL, names: inout ExtractedNames) throws -> (URL, String) {
        let path = try resourceURL(name, at: stage) { try names.component(in: $0, named: $1) }
        let prefix = stage.appendingPathComponent("files", isDirectory: true).path + "/"
        guard path.path.hasPrefix(prefix) else { throw Failure.invalid("Extracted raw resource escaped its stage") }
        let stored = String(path.path.dropFirst(prefix.count))
        guard stored.lowercased() == name.lowercased() else { throw Failure.invalid("Extracted raw resource changed its identity") }
        return (path, stored)
    }

    @discardableResult func finishPendingRadio(progress: @escaping (NativeResourceStore.Progress) -> Void,
                                                completion: @escaping (Result<Snapshot, Error>) -> Void) -> Operation {
        perform(progress: progress, completion: completion) { operation, update in
            let catalogue = try self.loadCatalogue()
            guard let pending = self.pendingRadio(in: catalogue) else {
                throw Failure.invalid("Choose the original ISO to install vehicle radio.")
            }
            return try self.finishRadio(pending, catalogue: catalogue, operation: operation, update: update)
        }
    }

    private func finishRadio(_ pending: PendingRadio, catalogue: Catalogue, operation: Operation,
                             update: (NativeResourceStore.Progress) -> Void) throws -> Snapshot {
        guard catalogue.sources[pending.sourceID] != nil || catalogue.sources.count < 128 else {
            throw Failure.invalid("Raw resource storage has reached its supported source count")
        }
        let stage = try generation(pending.generation)
        let total = pending.files.reduce(0) { $0 + $1.stamp.size }
        var resources: [Resource] = [], completed: Int64 = 0
        var names = ExtractedNames()
        do {
            for (index, item) in pending.files.enumerated() {
                try operation.check()
                // Older checkpoints could contain an archive alias. Resolve it
                // only within the unpublished stage, and still require its stamp.
                let (_, path) = try extractedResource(item.path, at: stage, names: &names)
                let input = try openPendingRadioFile(path, stamp: item.stamp, in: pending.generation)
                defer { try? input.close() }
                let (bytes, digest) = try hash(input, operation: operation)
                guard bytes == item.stamp.size, try NativeRawResourceFileStamp.read(input.fileDescriptor) == item.stamp else {
                    throw Failure.invalid("Saved vehicle radio changed. Repair it from the original ISO.")
                }
                resources.append(.init(path: path, bytes: bytes, sha256: digest, group: item.group, source: item.source))
                completed += bytes
                update(.init(phase: "Checking extracted raw resources", completedFiles: index + 1, totalFiles: pending.files.count,
                             completedBytes: completed, totalBytes: total, currentPath: item.path))
            }
            for (file, item) in zip(resources, pending.files) {
                try openPendingRadioFile(file.path, stamp: item.stamp, in: pending.generation).close()
            }
        } catch Failure.invalid(let reason) {
            try files.removeItem(at: pendingRadioURL)
            try? removeUnleasedGeneration(pending.generation)
            throw Failure.invalid(reason)
        }
        let receipt = Receipt(schema: 1, profile: "zgta-raw-resources-v1", selectionIdentity: extractor.identity,
                              sourceID: pending.sourceID, sourceBytes: pending.sourceBytes, sourceName: pending.sourceName,
                              contentID: Self.contentID(resources), resources: resources)
        try JSONEncoder().encode(receipt).write(to: stage.appendingPathComponent("raw-resources.json"), options: .atomic)
        _ = try self.receipt(at: stage, sourceID: pending.sourceID)
        var updated = catalogue
        let prior = updated.sources.updateValue(pending.generation, forKey: pending.sourceID)
        updated.activeSourceID = pending.sourceID
        var snapshot = try retained(updated)
        try operation.check()
        try commit(updated)
        try? files.removeItem(at: pendingRadioURL)
        if let prior { try? removeUnleasedGeneration(prior) }
        snapshot.verified = true
        return snapshot
    }

    private func openPendingRadioFile(_ path: String, stamp: NativeRawResourceFileStamp, in generation: String) throws -> FileHandle {
        do {
            let fd = try NativeRawResourceFileIO.openResource(root: root, generation: generation, path: path)
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            guard try NativeRawResourceFileStamp.read(fd) == stamp else { throw NativeRawResourceLease.Failure.changed }
            return file
        } catch NativeRawResourceLease.Failure.io(let code) where [ENOENT, ENOTDIR, ELOOP].contains(code) {
            throw Failure.invalid("Saved vehicle radio changed. Repair it from the original ISO.")
        } catch NativeRawResourceLease.Failure.invalid, NativeRawResourceLease.Failure.changed {
            throw Failure.invalid("Saved vehicle radio changed. Repair it from the original ISO.")
        }
    }
    @discardableResult func verifyRaw(progress:@escaping(NativeResourceStore.Progress)->Void,completion:@escaping(Result<Snapshot,Error>)->Void)->Operation{
        perform(progress:progress,completion:completion,invalidateOnFailure:true){operation,update in
            let catalogue=try self.loadCatalogue();guard let source=catalogue.activeSourceID,let id=catalogue.sources[source] else{throw Failure.invalid("No saved raw resources are selected")}
            let stage=try self.generation(id),receipt=try self.receipt(at:stage,sourceID:source)
            try self.verify(receipt,at:stage,operation:operation,update:update)
            var snapshot=try self.retained(catalogue);snapshot.verified=true;return snapshot
        }
    }
    /// Called only while the existing global exclusive operation lock is held.
    /// Persistent lock files are deliberately retained to avoid inode races.
    private func removeUnleasedGeneration(_ id:String)throws {
        guard let exclusive=try NativeRawResourceGenerationLock.acquire(root:root,generation:id,exclusive:true) else{return}
        defer{exclusive.close()}
        let path=try generation(id);try files.removeItem(at:path)
    }
    /// Whole-file verification runs on a bounded worker queue. Progress is
    /// immutable and synchronous on that worker; UI clients must marshal it.
    /// Completion is main-queue, and reading never verifies the whole source.
    @discardableResult func acquireLocalFile(path:String,expectedSourceID:String?=nil,expectedContentID:String?=nil,
        expectedGenerationID:String?=nil,maximumBytes:Int64=Int64(UInt32.max),
        verificationProgress:((NativeRawResourceLease.VerificationProgress)->Void)?=nil,
        completion:@escaping(Result<NativeRawResourceLease,Error>)->Void)->NativeRawResourceLease.Request {
        let request=NativeRawResourceLease.Request()
        lock.lock();let admitted=leaseRequests<16;if admitted{leaseRequests+=1};lock.unlock()
        guard admitted else{request.deliver(.failure(NativeRawResourceLease.Failure.invalid("Too many pending raw file acquisitions.")),fence:{},completion:completion);return request}
        leaseWorker.addOperation {
            var binding:NativeRawResourceLease.Binding?,catalogueStamp:NativeRawResourceFileStamp?,receiptStamp:NativeRawResourceFileStamp?
            self.lock.lock();let observationRevision=self.snapshotRevision;self.lock.unlock()
            let result=Result{()throws->NativeRawResourceLease in
                self.lock.lock();let reserved=self.liveLeaseStorages<16;if reserved{self.liveLeaseStorages+=1};self.lock.unlock()
                guard reserved else{throw NativeRawResourceLease.Failure.invalid("Too many live raw file leases.")}
                var slotOwned=true;defer{if slotOwned{self.releaseLeaseStorage()}}
                try request.check()
                guard Self.validPath(path),!path.contains(":"),!path.contains("\\"),maximumBytes>=0,maximumBytes<=Int64(UInt32.max),
                    expectedSourceID.map(Self.digest) ?? true,expectedContentID.map(Self.digest) ?? true,
                    expectedGenerationID.map({UUID(uuidString:$0) != nil}) ?? true else{throw NativeRawResourceLease.Failure.invalid("Invalid raw file lease request.")}
                try self.prepareRoot()
                let catalogueLock=try NativeRawResourceFileIO.operationReadLock(root:self.root)
                var shared:NativeRawResourceGenerationLock?,descriptor:Int32 = -1
                defer{catalogueLock.close();if descriptor>=0{Darwin.close(descriptor)};shared?.close()}
                let catalogue=try self.loadCatalogue()
                guard let source=catalogue.activeSourceID,let id=catalogue.sources[source] else{throw NativeRawResourceLease.Failure.invalid("No saved raw resource source is selected.")}
                guard expectedSourceID.map({$0==source}) ?? true,expectedGenerationID.map({$0==id}) ?? true else{throw NativeRawResourceLease.Failure.stale}
                guard let held=try NativeRawResourceGenerationLock.acquire(root:self.root,generation:id,exclusive:false) else{throw NativeRawResourceLease.Failure.busy};shared=held
                let stage=try self.generation(id),receipt=try self.receipt(at:stage,sourceID:source)
                guard expectedContentID.map({$0==receipt.contentID}) ?? true else{throw NativeRawResourceLease.Failure.stale}
                guard let item=try receipt.casefoldIndex()[path.lowercased()] else{throw NativeRawResourceLease.Failure.invalid("Requested file is absent from the selected raw receipt: "+path)}
                guard item.bytes<=maximumBytes else{throw NativeRawResourceLease.Failure.invalid("Raw file exceeds this reader's byte budget.")}
                let selected=NativeRawResourceLease.Binding(sourceID:source,contentID:receipt.contentID,generationID:id,selectionIdentity:receipt.selectionIdentity,path:item.path,bytes:item.bytes,sha256:item.sha256);binding=selected
                receiptStamp=try NativeRawResourceFileIO.metadataStamp(root:self.root,components:["generations",id],name:"raw-resources.json")
                descriptor=try NativeRawResourceFileIO.openResource(root:self.root,generation:id,path:item.path)
                let before=try NativeRawResourceFileStamp.read(descriptor)
                guard before.size==item.bytes else{throw NativeRawResourceLease.Failure.changed}
                // The generation lock pins immutable bytes while repair/source
                // replacement proceeds independently under operation.lock.
                catalogueLock.close()
                var hash=SHA256(),offset:Int64=0
                while offset<item.bytes {
                    try request.check()
                    let count=Int(min(Int64(NativeRawResourceLease.maximumReadBytes),item.bytes-offset))
                    var chunk=Data(count:count),done=0
                    while done<count {
                        try request.check()
                        let read=chunk.withUnsafeMutableBytes{buffer in Darwin.pread(descriptor,buffer.baseAddress!.advanced(by:done),count-done,off_t(offset+Int64(done)))}
                        if read<0{if errno==EINTR{continue};throw NativeRawResourceLease.Failure.io(errno)}
                        guard read>0 else{throw NativeRawResourceLease.Failure.changed};done+=read
                    }
                    hash.update(data:chunk);offset+=Int64(count)
                    verificationProgress?(.init(binding:selected,verifiedBytes:offset))
                }
                try request.check()
                guard try NativeRawResourceFileStamp.read(descriptor)==before else{throw NativeRawResourceLease.Failure.changed}
                guard hash.finalize().map({String(format:"%02x",$0)}).joined()==item.sha256 else{throw NativeRawResourceLease.Failure.checksum}
                let finalLock=try NativeRawResourceFileIO.operationReadLock(root:self.root);defer{finalLock.close()}
                let current=try self.loadCatalogue()
                guard current.activeSourceID==source,current.sources[source]==id,
                    try NativeRawResourceFileIO.metadataStamp(root:self.root,components:["generations",id],name:"raw-resources.json")==receiptStamp else{throw NativeRawResourceLease.Failure.stale}
                catalogueStamp=try NativeRawResourceFileIO.catalogueStamp(root:self.root)
                try request.check()
                finalLock.close()
                let storage=NativeRawResourceLease.Storage(binding:selected,fd:descriptor,generationLock:held,stamp:before,
                    fault:{[weak self] in self?.noteLeaseFault($0,revision:observationRevision)},released:{[weak self] in self?.releaseLeaseStorage()})
                descriptor = -1;shared=nil;slotOwned=false
                verificationProgress?(.init(binding:selected,verifiedBytes:item.bytes,stage:.verified))
                try request.check()
                return NativeRawResourceLease(storage:storage)
            }
            if case .failure(let error)=result,let binding {
                if let failure=error as? NativeRawResourceLease.Failure {
                    switch failure{case .changed,.checksum:self.noteLeaseFault(binding,revision:observationRevision);default:break}
                }
            }
            request.deliver(result,fence:{
                guard case .success=result,let binding,let catalogueStamp,let receiptStamp else{return}
                let current=try NativeRawResourceFileIO.operationReadLock(root:self.root);defer{current.close()}
                guard try NativeRawResourceFileIO.catalogueStamp(root:self.root)==catalogueStamp,
                    try NativeRawResourceFileIO.metadataStamp(root:self.root,components:["generations",binding.generationID],name:"raw-resources.json")==receiptStamp else{throw NativeRawResourceLease.Failure.stale}
            },completion:{value in
                self.lock.lock();self.leaseRequests-=1;self.lock.unlock();completion(value)
            })
        }
        return request
    }
    private func releaseLeaseStorage(){lock.lock();liveLeaseStorages-=1;lock.unlock()}
    @discardableResult func acquireLocalFile(path:String,matching descriptor:ReceiptDescriptor,maximumBytes:Int64=Int64(UInt32.max),
        verificationProgress:((NativeRawResourceLease.VerificationProgress)->Void)?=nil,
        completion:@escaping(Result<NativeRawResourceLease,Error>)->Void)->NativeRawResourceLease.Request {
        acquireLocalFile(path:path,expectedSourceID:descriptor.sourceID,expectedContentID:descriptor.contentID,
            expectedGenerationID:descriptor.generationID,maximumBytes:maximumBytes,
            verificationProgress:verificationProgress,completion:completion)
    }
    /// Lightweight immutable index for radio catalogue construction. Only the
    /// bounded receipt is decoded; stream/config bytes are verified on demand.
    @discardableResult func readReceiptDescriptor(expectedSourceID:String?=nil,expectedContentID:String?=nil,
        completion:@escaping(Result<ReceiptDescriptor,Error>)->Void)->NativeRawResourceLease.Request {
        let request=NativeRawResourceLease.Request()
        lock.lock();let admitted=receiptRequests<2;if admitted{receiptRequests+=1};lock.unlock()
        guard admitted else{request.deliverValue(.failure(NativeRawResourceLease.Failure.invalid("Too many pending raw receipt reads.")),fence:{},completion:completion);return request}
        leaseWorker.addOperation {
            var catalogueStamp:NativeRawResourceFileStamp?,receiptStamp:NativeRawResourceFileStamp?
            let result=Result{()throws->ReceiptDescriptor in
                try request.check()
                guard expectedSourceID.map(Self.digest) ?? true,expectedContentID.map(Self.digest) ?? true else{throw NativeRawResourceLease.Failure.invalid("Invalid expected raw receipt identity.")}
                try self.prepareRoot();let global=try NativeRawResourceFileIO.operationReadLock(root:self.root);defer{global.close()}
                let catalogue=try self.loadCatalogue()
                guard let source=catalogue.activeSourceID,let id=catalogue.sources[source] else{throw NativeRawResourceLease.Failure.invalid("No saved raw resource source is selected.")}
                guard expectedSourceID.map({$0==source}) ?? true else{throw NativeRawResourceLease.Failure.stale}
                guard let shared=try NativeRawResourceGenerationLock.acquire(root:self.root,generation:id,exclusive:false) else{throw NativeRawResourceLease.Failure.busy};defer{shared.close()}
                let before=try NativeRawResourceFileIO.metadataStamp(root:self.root,components:["generations",id],name:"raw-resources.json")
                let receipt=try self.receipt(at:self.generation(id),sourceID:source)
                guard expectedContentID.map({$0==receipt.contentID}) ?? true else{throw NativeRawResourceLease.Failure.stale}
                guard try NativeRawResourceFileIO.metadataStamp(root:self.root,components:["generations",id],name:"raw-resources.json")==before else{throw NativeRawResourceLease.Failure.stale}
                receiptStamp=before;catalogueStamp=try NativeRawResourceFileIO.catalogueStamp(root:self.root)
                try request.check()
                return ReceiptDescriptor(sourceID:source,contentID:receipt.contentID,generationID:id,selectionIdentity:receipt.selectionIdentity,
                    sourceName:receipt.sourceName,sourceBytes:receipt.sourceBytes,resourcesByCasefoldedPath:try receipt.casefoldIndex())
            }
            request.deliverValue(result,fence:{
                guard case .success(let descriptor)=result,let catalogueStamp,let receiptStamp else{return}
                let current=try NativeRawResourceFileIO.operationReadLock(root:self.root);defer{current.close()}
                guard try NativeRawResourceFileIO.catalogueStamp(root:self.root)==catalogueStamp,
                    try NativeRawResourceFileIO.metadataStamp(root:self.root,components:["generations",descriptor.generationID],name:"raw-resources.json")==receiptStamp else{throw NativeRawResourceLease.Failure.stale}
            },completion:{value in self.lock.lock();self.receiptRequests-=1;self.lock.unlock();completion(value)})
        }
        return request
    }
    private func noteLeaseFault(_ binding:NativeRawResourceLease.Binding,revision:UUID) {
        worker.async {
            do {
                let current=try NativeRawResourceFileIO.operationReadLock(root:self.root);defer{current.close()}
                let catalogue=try self.loadCatalogue()
                guard catalogue.activeSourceID==binding.sourceID,catalogue.sources[binding.sourceID]==binding.generationID else{return}
                self.lock.lock();defer{self.lock.unlock()}
                guard self.snapshotRevision==revision,self.value.sourceID==binding.sourceID,self.value.contentID==binding.contentID else{return}
                self.value.verified=false
                self.snapshotRevision=UUID()
                let message="Raw file changed; verify or repair: "+binding.path
                if !self.value.issues.contains(message){self.value.issues.append(message)}
            }catch{} // Stale/busy observations never revoke a newer generation.
        }
    }
    private func commit(_ catalogue:Catalogue)throws{try JSONEncoder().encode(catalogue).write(to:root.appendingPathComponent("catalogue.json"),options:.atomic)}
    private func sourceStamp(_ url: URL) throws -> NativeRawResourceFileStamp {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size > 0 else {
            throw Failure.invalid("A readable regular original ISO file is required")
        }
        return NativeRawResourceFileStamp(info)
    }
}
