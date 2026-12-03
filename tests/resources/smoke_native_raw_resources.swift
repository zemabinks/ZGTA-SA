import Foundation
import CryptoKit
import Darwin

private var checks=0
private func check(_ condition:Bool,_ message:String){checks+=1;precondition(condition,message)}
private func wait(_ condition:()->Bool){let end=Date().addingTimeInterval(180);while !condition() && Date()<end{RunLoop.main.run(until:Date().addingTimeInterval(0.002))};check(condition(),"Asynchronous raw operation timed out")}
private func sha(_ data:Data)->String{SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()}
private enum FixtureError:Error{case failed}
private final class Counter {
    let lock=NSLock();private var count=0
    func increment(){lock.lock();count+=1;lock.unlock()}
    var value:Int{lock.lock();defer{lock.unlock()};return count}
}
private final class DiscPresenter: NSObject, NSFilePresenter {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    let contents: Data
    private let lock = NSLock()
    private var accessGranted = false
    let readCount = Counter()

    init(url: URL, contents: Data) {
        presentedItemURL = url
        self.contents = contents
        super.init()
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
    }

    func relinquishPresentedItem(toReader reader: @escaping ((() -> Void)?) -> Void) {
        precondition((try? contents.write(to: presentedItemURL!, options: .atomic)) != nil)
        readCount.increment()
        lock.lock(); accessGranted = true; lock.unlock()
        reader { [self] in
            lock.lock(); accessGranted = false; lock.unlock()
        }
    }

    func requireRead() throws {
        lock.lock(); defer { lock.unlock() }
        guard accessGranted else { throw FixtureError.failed }
    }
}
private func fixtureExtractor(_ counter:Counter,fail:Bool=false,duplicate:Bool=false,slow:Bool=false,physicalCaseAliases:Bool=false,
                              radio:Bool=false,cancelAfterExtraction:Bool=false, requireRead: (() throws -> Void)? = nil)->NativeRawResourceStore.Extractor{
    .init(identity: radio ? NativeRawResourceStore.Extractor.originalRadio.identity : "authored-raw-fixture-v1"){_,token in
        try requireRead?()
        counter.increment()
        let paths = radio ? ["audio/config/strmpaks.dat", "audio/config/traklkup.dat", "AUDIO/STREAMS/CH"] :
            (duplicate ? ["audio/STREAMS/AUTHORED","AUDIO/streams/authored"]:["anim/authored.ifp","data/authored.dat","audio/CONFIG/Authored.dat","AUDIO/STREAMS/AUTHORED"])
        let members=paths.enumerated().map{NativeISOExtraction.Entry(index:$0.offset,path:$0.element,group:$0.element.components(separatedBy:"/")[0],bytes:UInt64(Data($0.element.utf8).count),source:.cabinet)}
        return .init(members:members,extract:{stage,update in
            try requireRead?()
            try FileManager.default.createDirectory(at:stage,withIntermediateDirectories:false)
            for (index,item) in members.enumerated(){
                if token.isCancelled{throw NativeISOExtraction.Failure.cancelled}
                let target=stage.appendingPathComponent(physicalCaseAliases || radio ? item.path.lowercased() : item.path)
                try FileManager.default.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
                try Data(item.path.utf8).write(to:target)
                update(.init(path:item.path,completedBytes:UInt64(index+1),totalBytes:UInt64(members.count),completedFiles:UInt32(index+1),totalFiles:UInt32(members.count)))
                if fail{throw FixtureError.failed}
                if slow{for _ in 0..<200{if token.isCancelled{throw NativeISOExtraction.Failure.cancelled};Thread.sleep(forTimeInterval:0.002)}}
            }
            if cancelAfterExtraction { token.cancel() }
        })
    }
}
private func extract(_ store:NativeRawResourceStore,_ source:URL)->Result<NativeRawResourceStore.Snapshot,Error>{
    var result:Result<NativeRawResourceStore.Snapshot,Error>?
    _=store.extractISO(source,progress:{_ in}){result=$0};wait{result != nil};return result!
}

private func checkDiscSourceChanges(in folder: URL) throws {
    typealias Stamp = NativeISOSourceFileStamp
    let source = folder.appendingPathComponent("provider.iso")
    let bytes = Data(repeating: 0x41, count: 4096)
    try bytes.write(to: source)
    let initial = try Stamp.read(at: source)
    var original = stat()
    check(lstat(source.path, &original) == 0, "Initial fixture stat failed")
    var tag: UInt8 = 0
    let touchMetadata = {
        tag += 1
        guard setxattr(source.path, "org.zgta.fixture", &tag, 1, 0, 0) == 0 else { throw FixtureError.failed }
    }
    try touchMetadata()
    let tagged = try Stamp.read(at: source)
    check(initial.file != tagged.file && initial.changedFields(comparedTo: tagged) == ["metadata change time"],
          "The fixture did not reproduce a ctime-only provider metadata change")
    check(try Data(contentsOf: source) == bytes, "Tagging modified the fixture data")
    let strict = Stamp(file: initial.file, version: nil)
    check(strict.hasSameContents(as: strict) && !strict.hasSameContents(as: Stamp(file: tagged.file, version: nil)),
          "Volumes without write generations must retain strict stamp checks")
    if initial.version?.generation ?? 0 > 0 {
        check(initial.hasSameContents(as: tagged), "Tagging unchanged media invalidated its data generation")
        let store = NativeRawResourceStore(root: folder.appendingPathComponent("provider-store"),
                                           extractor: fixtureExtractor(Counter(), requireRead: touchMetadata))
        check(try extract(store, source).get().sourceID == sha(bytes), "Provider tagging prevented raw extraction")
        let reader = try FileHandle(forReadingFrom: source)
        let mapping = mmap(nil, bytes.count, PROT_READ, MAP_PRIVATE, reader.fileDescriptor, 0)
        check(mapping != MAP_FAILED && mapping!.load(as: UInt8.self) == 0x41, "Could not read the private mapping")
        let readOnly = try Stamp.read(reader.fileDescriptor)
        munmap(mapping, bytes.count)
        try reader.close()
        check(tagged.hasSameContents(as: readOnly), "A read-only APFS mapping invalidated the file")
    }
    let writer = try FileHandle(forWritingTo: source)
    try writer.write(contentsOf: Data([0x42]))
    let times = [original.st_atimespec, original.st_mtimespec]
    check(times.withUnsafeBufferPointer { utimensat(AT_FDCWD, source.path, $0.baseAddress, 0) } == 0,
          "Could not restore fixture modification time")
    let edited = try Stamp.read(at: source)
    check(edited.file.size == initial.file.size && edited.file.modifiedSeconds == initial.file.modifiedSeconds &&
          edited.file.modifiedNanoseconds == initial.file.modifiedNanoseconds && !initial.hasSameContents(as: edited),
          "Equal size and restored mtime masked an in-place edit")
    if initial.version?.generation ?? 0 > 0 {
        check(initial.changedFields(comparedTo: edited).contains("write generation"), "Missing write-generation diagnostic")
        try writer.seek(toOffset: 0)
        try writer.write(contentsOf: Data([0x41]))
        check(try Data(contentsOf: source) == bytes, "Fixture failed to restore original contents")
        check(try !initial.hasSameContents(as: Stamp.read(at: source)), "A transient write was missed")
        let fd = open(source.path, O_RDWR)
        check(fd >= 0, "Cannot open mapping fixture")
        defer { Darwin.close(fd) }
        let writable = mmap(nil, bytes.count, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0)
        check(writable != MAP_FAILED, "Could not map fixture")
        let mapped = try Stamp.read(fd)
        munmap(writable, bytes.count)
        check(mapped.version?.generation == 0 && !mapped.hasSameContents(as: mapped),
              "An invalid writable-mapping generation was trusted")
    }
    try writer.close()
    try bytes.write(to: source, options: .atomic)
    let replaced = try Stamp.read(at: source)
    check(initial.file.inode != replaced.file.inode && !initial.hasSameContents(as: replaced) &&
          initial.changedFields(comparedTo: replaced).contains("inode"), "A byte-identical replacement was trusted")
    let replacementStore = NativeRawResourceStore(root: folder.appendingPathComponent("replaced-store"),
        extractor: fixtureExtractor(Counter(), requireRead: { try bytes.write(to: source, options: .atomic) }))
    if case .success = extract(replacementStore, source) { preconditionFailure("Replacement during extraction was published") }
    check(replacementStore.snapshot.sourceID == nil, "Failed replacement published a raw source")
}
private func active(_ root:URL)throws->(String,URL,NativeRawResourceStore.Receipt){
    let json=try JSONSerialization.jsonObject(with:Data(contentsOf:root.appendingPathComponent("catalogue.json"))) as! [String:Any]
    let source=json["activeSourceID"] as! String,generation=(json["sources"] as! [String:String])[source]!
    let stage=root.appendingPathComponent("generations/"+generation)
    return(generation,stage,try JSONDecoder().decode(NativeRawResourceStore.Receipt.self,from:Data(contentsOf:stage.appendingPathComponent("raw-resources.json"))))
}
private final class PreparedService:NativeGameFilesService{
    let snapshot=NativeResourceStore.Snapshot(mode:.development,installedContentID:nil,installedFiles:0,installedBytes:0,cachedFiles:0,cachedBytes:0,hasPlayableInstallation:false,developmentOrigin:nil,issues:[])
    var modeCalls=0
    func observe(_ update:@escaping(NativeResourceStore.Snapshot)->Void)->UUID{update(snapshot);return UUID()}
    func removeObserver(_ id:UUID){}
    func importFolder(_ folder:URL,progress:@escaping(NativeResourceStore.Progress)->Void,completion:@escaping(Result<NativeResourceStore.Snapshot,Error>)->Void)->()->Void{{}}
    func verify(progress:@escaping(NativeResourceStore.Progress)->Void,completion:@escaping(Result<NativeResourceStore.Snapshot,Error>)->Void)->()->Void{{}}
    func cache(origin:URL,progress:@escaping(NativeResourceStore.Progress)->Void,completion:@escaping(Result<NativeResourceStore.Snapshot,Error>)->Void)->()->Void{{}}
    func setMode(_ mode:NativeResourceStore.Mode)throws{modeCalls+=1}
}
private final class RawService:NativeGameFilesRawService{
    struct Job{let progress:(NativeResourceStore.Progress)->Void,completion:(Result<NativeRawResourceStore.Snapshot,Error>)->Void;var cancels=0}
    var snapshot=NativeRawResourceStore.Snapshot.empty,jobs:[Job]=[]
    var canFinishRadio = false
    func begin(_ progress:@escaping(NativeResourceStore.Progress)->Void,_ completion:@escaping(Result<NativeRawResourceStore.Snapshot,Error>)->Void)->()->Void{
        let index=jobs.count;jobs.append(.init(progress:progress,completion:completion));return{self.jobs[index].cancels+=1}
    }
    func extractISO(_ source:URL,progress:@escaping(NativeResourceStore.Progress)->Void,completion:@escaping(Result<NativeRawResourceStore.Snapshot,Error>)->Void)->()->Void{begin(progress,completion)}
    func finishPendingRadio(progress: @escaping (NativeResourceStore.Progress) -> Void, completion: @escaping (Result<NativeRawResourceStore.Snapshot,Error>) -> Void)->()->Void{begin(progress,completion)}
    func verifyRaw(progress:@escaping(NativeResourceStore.Progress)->Void,completion:@escaping(Result<NativeRawResourceStore.Snapshot,Error>)->Void)->()->Void{begin(progress,completion)}
}
@main struct RawResourceSmoke{
    static func main()throws{
        let folder=URL(fileURLWithPath:CommandLine.arguments[1]),source=folder.appendingPathComponent("authored.iso"),other=folder.appendingPathComponent("other.iso")
        try checkDiscSourceChanges(in: folder)
        try Data("authored source identity, not an original game ISO".utf8).write(to:source);try Data("different authored source".utf8).write(to:other)
        let root=folder.appendingPathComponent("raw-store"),count=Counter(),factory=fixtureExtractor(count)
        let store=NativeRawResourceStore(root:root,extractor:factory)
        let initial=extract(store,source)
        if case .failure(let error)=initial{throw error}
        guard case .success(let first)=initial else{preconditionFailure("Initial raw extraction failed")}
        check(first.files==4 && first.verified,"Raw receipt did not reflect checked output")
        let lockPermissions=try FileManager.default.attributesOfItem(atPath:root.appendingPathComponent("operation.lock").path)[.posixPermissions] as! NSNumber
        check(lockPermissions.intValue&0o777==0o600,"Raw lock mode must be Swift octal0600; decimal0600 prevents subsequent operations")
        check(first.sourceID==sha(try Data(contentsOf:source)),"Source identity is not the full streamed source hash")
        let original=try active(root),originalCatalogue=try Data(contentsOf:root.appendingPathComponent("catalogue.json"))
        let index=try original.2.casefoldIndex()
        check(index["audio/config/authored.dat"]?.path=="audio/CONFIG/Authored.dat","Case-insensitive complete-path index lost original spelling")
        let actualPaths = Set(try FileManager.default.subpathsOfDirectory(atPath: original.1.appendingPathComponent("files").path))
        check(index["audio/streams/authored"] != nil && original.2.resources.allSatisfy { actualPaths.contains($0.path) },
              "Saved resource paths do not match their on-disk spelling")
        check(!String(data:try JSONEncoder().encode(original.2),encoding:.utf8)!.contains("buildNumber"),"Raw identity was tied to the App build")
        let reopened=NativeRawResourceStore(root:root,extractor:factory)
        check(reopened.snapshot.sourceID==first.sourceID && reopened.snapshot.files==4 && !reopened.snapshot.verified,"Restart lost raw data or claimed an unperformed fresh hash scan")
        check(count.value==1,"Opening a saved store re-extracted source data")
        _=try extract(reopened,source).get()
        let reused=try active(root)
        check(count.value==1 && reused.0==original.0,"Selecting an unchanged source re-extracted or duplicated its raw stage")
        let discBytes = try Data(contentsOf: source)
        var sourceStat = stat()
        check(lstat(source.path, &sourceStat) == 0, "Missing verified source stamp")
        let identity = NativeRawResourceStore.IdentifiedISO(stamp: .init(sourceStat), sha256: sha(discBytes))
        var phases: [String] = []
        func extractIdentified(_ url: URL, identity: NativeRawResourceStore.IdentifiedISO) -> Result<NativeRawResourceStore.Snapshot, Error> {
            var result: Result<NativeRawResourceStore.Snapshot, Error>?
            phases.removeAll()
            _ = reopened.extractISO(url, identifiedISO: identity, progress: { phases.append($0.phase) }) { result = $0 }
            wait { result != nil }
            return result!
        }
        _ = try extractIdentified(source, identity: identity).get()
        check(phases.first == "Using verified original ISO" && !phases.contains("Identifying original ISO"),
              "The radio stage reread an unchanged, already verified disc")
        let relocated = folder.appendingPathComponent("same-content.iso")
        try discBytes.write(to: relocated)
        _ = try extractIdentified(relocated, identity: identity).get()
        check(phases.first == "Identifying original ISO" && count.value == 1,
              "An equivalent disc with another inode must be hashed before reusing its resources")
        var relocatedStat = stat()
        check(lstat(relocated.path, &relocatedStat) == 0, "Missing relocated source stamp")
        let verifiedRelocated = NativeRawResourceStore.IdentifiedISO(stamp: .init(relocatedStat), sha256: identity.sha256)
        let handle = try FileHandle(forWritingTo: relocated)
        try handle.write(contentsOf: Data([UInt8(discBytes[0] ^ 1)]))
        try handle.close()
        let previousTimes = [relocatedStat.st_atimespec, relocatedStat.st_mtimespec]
        check(previousTimes.withUnsafeBufferPointer { utimensat(AT_FDCWD, relocated.path, $0.baseAddress, 0) } == 0,
              "Could not restore the test disc's modification date")
        if case .success = extractIdentified(relocated, identity: verifiedRelocated) {
            preconditionFailure("A changed disc was admitted using the old verified identity")
        }
        check(phases.first == "Identifying original ISO" && count.value == 1,
              "Changing disc bytes in place with the same size and modification date did not force re-identification")
        check(try Data(contentsOf: root.appendingPathComponent("catalogue.json")) == originalCatalogue,
              "A rejected radio source replaced the active installed resources")
        var verified:Result<NativeRawResourceStore.Snapshot,Error>?
        _=reopened.verifyRaw(progress:{_ in}){verified=$0};wait{verified != nil}
        check(reopened.snapshot.verified,"Explicit raw verification failed")

        let failed=NativeRawResourceStore(root:root,extractor:fixtureExtractor(Counter(),fail:true))
        if case .success=extract(failed,other){preconditionFailure("Partial extraction was committed")};checks+=1
        check(try Data(contentsOf:root.appendingPathComponent("catalogue.json"))==originalCatalogue,"Failed replacement changed the active raw catalogue")
        check(try FileManager.default.contentsOfDirectory(atPath:root.appendingPathComponent("staging").path).isEmpty,"Failed stage leaked raw files")
        let duplicate=NativeRawResourceStore(root:root,extractor:fixtureExtractor(Counter(),duplicate:true))
        if case .success=extract(duplicate,other){preconditionFailure("Casefold duplicate was committed")};checks+=1
        check(try Data(contentsOf:root.appendingPathComponent("catalogue.json"))==originalCatalogue,"Ambiguous source replaced existing raw data")

        let slow=NativeRawResourceStore(root:root,extractor:fixtureExtractor(Counter(),slow:true))
        let installation = NativeISOExtraction.Cancellation()
        var cancelled:Result<NativeRawResourceStore.Snapshot,Error>?,startedSlow=false
        slow.extractISO(other,cancellation:installation,progress:{value in if value.phase=="Extracting original raw resources"{startedSlow=true}}){cancelled=$0}
        wait{startedSlow}
        var contended:Result<NativeRawResourceStore.Snapshot,Error>?
        _=reopened.verifyRaw(progress:{_ in}){contended=$0};wait{contended != nil}
        if case .success=contended!{preconditionFailure("Concurrent store instance bypassed the file lock")};checks+=1
        check(!(try FileManager.default.contentsOfDirectory(atPath:root.appendingPathComponent("staging").path)).isEmpty,"Contending store cleaned the live stage")
        installation.cancel()
        wait{cancelled != nil}
        if case .success=cancelled!{preconditionFailure("Cancelled raw extraction committed")};checks+=1
        check(try Data(contentsOf:root.appendingPathComponent("catalogue.json"))==originalCatalogue,"Cancellation changed active raw resources")
        check(try FileManager.default.contentsOfDirectory(atPath:root.appendingPathComponent("staging").path).isEmpty,"Cancelled stage was not removed")

        let abandoned=root.appendingPathComponent("staging/"+UUID().uuidString+".partial"),orphan=root.appendingPathComponent("generations/"+UUID().uuidString)
        try FileManager.default.createDirectory(at:abandoned,withIntermediateDirectories:false);try FileManager.default.createDirectory(at:orphan,withIntermediateDirectories:false)
        verified=nil;_=reopened.verifyRaw(progress:{_ in}){verified=$0};wait{verified != nil}
        check(!FileManager.default.fileExists(atPath:abandoned.path) && !FileManager.default.fileExists(atPath:orphan.path),"Restart leftovers were not cleaned under the operation lock")
        let victim=original.1.appendingPathComponent("files/data/authored.dat")
        try Data(repeating:88,count:Data("data/authored.dat".utf8).count).write(to:victim)
        verified=nil;_=reopened.verifyRaw(progress:{_ in}){verified=$0};wait{verified != nil}
        check(!reopened.snapshot.verified && !reopened.snapshot.issues.isEmpty,"Corrupt raw data remained verified")
        _=try extract(reopened,source).get()
        let repaired=try active(root)
        check(count.value==2 && repaired.0 != original.0,"Repair did not replace the immutable damaged generation")
        check(!FileManager.default.fileExists(atPath:original.1.path),"Retired damaged generation was not cleaned after commit")
        check(try Data(contentsOf:source)==Data("authored source identity, not an original game ISO".utf8),"Extraction changed the original source")
        let protectedCatalogue=try Data(contentsOf:root.appendingPathComponent("catalogue.json"))
        // The extractor may merge Windows directory spellings on its target
        // filesystem. Exercise the actual persisted receipt and strict lease,
        // rather than accepting extraction alone as successful radio intake.
        let aliasRoot=folder.appendingPathComponent("case-alias-store"),aliasFactory=fixtureExtractor(Counter(),physicalCaseAliases:true)
        let aliases=NativeRawResourceStore(root:aliasRoot,extractor:aliasFactory)
        let aliasSnapshot=try extract(aliases,source).get(),aliasReceipt=try active(aliasRoot)
        check(aliasSnapshot.verified && aliasSnapshot.files==4,"Case-aliased extraction did not commit checked output")
        check(Set(aliasReceipt.2.resources.map{$0.path.lowercased()})==Set(original.2.resources.map{$0.path.lowercased()}),"Physical spelling changed Windows resource identities")
        check(aliasReceipt.2.resources.allSatisfy { $0.path == $0.path.lowercased() },
              "A case-insensitive filesystem hid an alias in the saved receipt")
        let aliasRestart=NativeRawResourceStore(root:aliasRoot,extractor:aliasFactory)
        check(aliasRestart.snapshot.files==4 && aliasRestart.snapshot.issues.isEmpty,"Strict retained lookup could not reopen aliased extraction")
        var aliasVerified:Result<NativeRawResourceStore.Snapshot,Error>?
        aliasRestart.verifyRaw(progress:{_ in}){aliasVerified=$0};wait{aliasVerified != nil}
        check(try aliasVerified!.get().verified,"Strict explicit verification failed for saved case aliases")
        var aliasLease:Result<NativeRawResourceLease,Error>?
        aliasRestart.acquireLocalFile(path:"AUDIO/STREAMS/AUTHORED"){aliasLease=$0};wait{aliasLease != nil}
        let heldAlias=try aliasLease!.get();defer{heldAlias.close()}
        check(try heldAlias.read(atOffset:0,maximumBytes:1024)==Data("AUDIO/STREAMS/AUTHORED".utf8),"Strict descriptor lease could not read the saved physical resource")
        let defaultC=NativeRawResourceStore(root:root)
        if case .success=extract(defaultC,other){preconditionFailure("Malformed ISO reached a committed raw stage")};checks+=1
        check(try Data(contentsOf:root.appendingPathComponent("catalogue.json"))==protectedCatalogue,"Actual C metadata refusal changed existing raw data")
        let outside=folder.appendingPathComponent("outside-raw"),dataDirectory=repaired.1.appendingPathComponent("files/data"),held=folder.appendingPathComponent("held-data")
        try FileManager.default.createDirectory(at:outside,withIntermediateDirectories:false)
        try Data("outside stays unchanged".utf8).write(to:outside.appendingPathComponent("authored.dat"))
        try FileManager.default.moveItem(at:dataDirectory,to:held)
        try FileManager.default.createSymbolicLink(at:dataDirectory,withDestinationURL:outside)
        verified=nil;_=reopened.verifyRaw(progress:{_ in}){verified=$0};wait{verified != nil}
        check(!reopened.snapshot.verified,"A linked raw member directory was trusted")
        check(try Data(contentsOf:outside.appendingPathComponent("authored.dat"))==Data("outside stays unchanged".utf8),"Raw verification changed a linked outside file")
        try FileManager.default.removeItem(at:dataDirectory);try FileManager.default.moveItem(at:held,to:dataDirectory)
        verified=nil;_=reopened.verifyRaw(progress:{_ in}){verified=$0};wait{verified != nil};check(reopened.snapshot.verified,"Restored raw files failed explicit verification")

        let prepared=PreparedService(),raw=RawService();var begins=0,ends=0
        let coordinator=NativeGameFilesCoordinator(service:prepared,scope:.init(begin:{_ in begins+=1;return true},end:{_ in ends+=1}),rawService:raw)
        check(coordinator.extractRawISO(source),"Coordinator raw extraction refused")
        check(coordinator.state.busy && coordinator.state.activity?.kind == .extracting && begins==1 && ends==0,"Raw activity did not own scope/awake busy state")
        check(!coordinator.verifyInstalled() && !coordinator.verifyRawResources(),"A concurrent prepared/raw operation started")
        let old=raw.jobs[0];coordinator.cancel();coordinator.cancel()
        check(raw.jobs[0].cancels==1 && ends==0,"Cancel was duplicated or released scope before worker cleanup")
        old.completion(.failure(FixtureError.failed));check(!coordinator.state.busy && ends==1 && !coordinator.state.failed,"Raw cancellation did not finish safely")
        _=coordinator.extractRawISO(source);let current=coordinator.state.activity?.id
        old.completion(.success(first));check(coordinator.state.activity?.id==current && ends==1,"A stale raw completion released a replacement scope")
        raw.snapshot=first;raw.jobs[1].completion(.success(first))
        check(ends==2 && coordinator.state.raw.files==4 && !coordinator.state.resources.hasPlayableInstallation && prepared.modeCalls==0,"Raw success activated a playable/prepared installation")
        check(coordinator.state.message?.contains("Native conversion is still required")==true,"Raw UI result promised a playable install")
        let chained=RawService(),chain=NativeGameFilesCoordinator(service:prepared,rawService:chained);var handed=false
        let observer=chain.observe{state in if state.activity?.cancelling==true && !handed{handed=true;chained.jobs[0].completion(.failure(FixtureError.failed));_=chain.verifyRawResources()}}
        _=chain.verifyRawResources();chain.cancel();check(handed && chained.jobs.count==2 && chained.jobs[1].cancels==0,"Raw cancellation cancelled a reentrant replacement")
        chain.removeObserver(observer);chained.jobs[1].completion(.success(first))

        let radioRoot = folder.appendingPathComponent("radio-recovery")
        let radioOpens = Counter()
        let radio = NativeRawResourceStore(root: radioRoot, extractor: fixtureExtractor(radioOpens, radio: true))
        let originalRadio = try extract(radio, source).get()
        check(try active(radioRoot).2.resources.contains { $0.path == "audio/streams/ch" },
              "The radio receipt stored an archive alias instead of the extracted file spelling")
        check(!radio.canFinishRadio, "Completed vehicle radio left a finish action")
        let interrupted = NativeRawResourceStore(root: radioRoot, extractor: fixtureExtractor(radioOpens, radio: true, cancelAfterExtraction: true))
        if case .success = extract(interrupted, other) { preconditionFailure("Interrupted radio activated before verification") }; checks += 1
        let pendingURL = radioRoot.appendingPathComponent("pending-radio-v1.json")
        var legacy = try JSONSerialization.jsonObject(with: Data(contentsOf: pendingURL)) as! [String: Any]
        var legacyFiles = legacy["files"] as! [[String: Any]]
        let stationIndex = legacyFiles.firstIndex { $0["path"] as? String == "audio/streams/ch" }!
        legacyFiles[stationIndex]["path"] = "AUDIO/STREAMS/CH"
        legacy["files"] = legacyFiles
        try JSONSerialization.data(withJSONObject: legacy).write(to: pendingURL, options: .atomic)
        let recoveredRadio = NativeRawResourceStore(root: radioRoot, extractor: fixtureExtractor(radioOpens, radio: true))
        check(recoveredRadio.canFinishRadio && recoveredRadio.snapshot.sourceID == originalRadio.sourceID,
              "Restart did not advertise completed extraction alongside the existing active radio")
        let removedSource = folder.appendingPathComponent("detached-other.iso")
        try FileManager.default.moveItem(at: other, to: removedSource)
        func finishRadio(_ store: NativeRawResourceStore) -> Result<NativeRawResourceStore.Snapshot, Error> {
            var value: Result<NativeRawResourceStore.Snapshot, Error>?
            store.finishPendingRadio(progress: { _ in }) { value = $0 }
            wait { value != nil }
            return value!
        }
        let recovered = try finishRadio(recoveredRadio).get()
        let detachedHash = sha(try Data(contentsOf: removedSource))
        check(recovered.verified && recovered.files == 3 && recovered.sourceID == detachedHash,
              "Finishing radio without the ISO did not activate the verified staged source")
        check(try active(radioRoot).2.resources.contains { $0.path == "audio/streams/ch" },
              "Finishing a legacy checkpoint propagated its archive alias into the active receipt")
        check(radioOpens.value == 2 && !recoveredRadio.canFinishRadio, "Finishing staged radio reopened an ISO or left an extra checkpoint")
        try FileManager.default.moveItem(at: removedSource, to: other)

        let third = folder.appendingPathComponent("another.iso")
        try Data("authored third radio source".utf8).write(to: third)
        if case .success = extract(interrupted, third) { preconditionFailure("Interrupted radio published a third source") }; checks += 1
        let pending = try JSONSerialization.jsonObject(with: Data(contentsOf: pendingURL)) as! [String: Any]
        let staged = radioRoot.appendingPathComponent("generations/" + (pending["generation"] as! String))
        let station = staged.appendingPathComponent("files/audio/streams/ch")
        let stationSize = try Data(contentsOf: station).count
        try Data(repeating: 66, count: stationSize).write(to: station)
        if case .success = finishRadio(recoveredRadio) { preconditionFailure("Changed staged radio was published") }; checks += 1
        check(!recoveredRadio.canFinishRadio && recoveredRadio.snapshot.sourceID == recovered.sourceID
              && !FileManager.default.fileExists(atPath: staged.path), "Rejecting changed staged radio disturbed the active installation")
        let repairedRadio = try extract(recoveredRadio, third).get()
        check(repairedRadio.verified && repairedRadio.sourceID != recovered.sourceID && radioOpens.value == 4,
              "The normal ISO repair did not recover from damaged pending radio")

        let radioService = RawService()
        var radioScopes = 0
        let radioUI = NativeGameFilesCoordinator(service: prepared, scope: .init(begin: { _ in radioScopes += 1; return true },
            end: { _ in radioScopes -= 1 }), radioService: radioService)
        check(!radioUI.canFinishVehicleRadio && !radioUI.finishVehicleRadio(), "Game Files allowed finishing radio without a checkpoint")
        radioService.canFinishRadio = true
        check(radioUI.canFinishVehicleRadio && radioUI.finishVehicleRadio() && radioScopes == 0 && radioService.jobs.count == 1,
              "Game Files required a Files grant to finish extracted radio")
        radioService.canFinishRadio = false
        radioService.jobs[0].completion(.success(recovered))
        check(!radioUI.canFinishVehicleRadio && radioUI.state.radio.sourceID == recovered.sourceID && radioUI.state.message?.contains("Vehicle radio installed") == true,
              "Game Files did not update its installed radio after finishing")

        let providerISO = folder.appendingPathComponent("provider-selected.iso")
        try Data("provider placeholder".utf8).write(to: providerISO)
        let delivered = Data("original authored source materialized by the provider".utf8)
        let presenter = DiscPresenter(url: providerISO, contents: delivered)
        NSFileCoordinator.addFilePresenter(presenter)
        defer { NSFileCoordinator.removeFilePresenter(presenter) }
        let coordinatedRadio = NativeRawResourceStore(root: folder.appendingPathComponent("coordinated-radio"),
            extractor: fixtureExtractor(Counter(), radio: true, requireRead: presenter.requireRead))
        let coordinatedResult = extract(coordinatedRadio, providerISO)
        check(presenter.readCount.value == 1, "The ISO importer bypassed the Files document presenter")
        check(try coordinatedResult.get().sourceID == sha(delivered) && coordinatedRadio.snapshot.verified,
              "The radio importer did not identify and extract the coordinated source")
        let inspection = NativeGameFilesCoordinator(service: prepared)
        check(inspection.inspectISO(providerISO), "Game Files did not start inspecting the selected document")
        wait { !inspection.state.busy }
        check(presenter.readCount.value == 2 && inspection.state.failed
              && inspection.state.message == "The selected file is too short to contain an ISO9660 volume.",
              "Game Files inspected the placeholder without coordinating the document read")

        print("PASS raw-resource/coordinator: \(checks) checks; staged receipts, reuse, repair, cancel/scope, stale/reentrant callbacks; no native conversion/playability claim")
    }
}
