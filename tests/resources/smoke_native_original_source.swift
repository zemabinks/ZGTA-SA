// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CryptoKit
import Darwin
private enum Gate:Error {case cancelled,failed(String)}
private var checks=0
private func check(_ value:Bool,_ message:String)throws{checks+=1;if !value{throw Gate.failed(message)}}
private func hash(_ data:Data)->String {SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()}
private func rejects(_ message:String,_ body:()throws->Void)throws {
    do {try body()}catch{return};throw Gate.failed(message)
}
@main private enum Verify {
    static func main()throws {
        let parent=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let fm=FileManager.default
        let input=parent.appendingPathComponent("owned-source.iso"),root=parent.appendingPathComponent("sources")
        let count:Int=3*1_048_576+173
        let pattern:[UInt8]=(0..<count).map { (index:Int)->UInt8 in
            let encoded:Int=(index*17+3)%251
            return UInt8(encoded)
        }
        let bytes=Data(pattern)
        try bytes.write(to:input)
        let store=NativeOriginalSourceStore(root:root,availableBytes:{_ in 256*1024*1024})
        let original=try store.retain(input)
        try check(original.sourceID==hash(bytes) && original.bytes==bytes.count && !original.reused,"Actual streaming copy/hash")
        try check(try Data(contentsOf:original.url)==bytes,"Published source bytes differ")
        try check(try Data(contentsOf:input)==bytes,"Original changed")
        try check(try NativeISOSourceFileStamp.read(at:original.url).file.mode&0o777==0o400,"Retained source was not sealed")
        try check(try store.active()==nil,"Source activated before game installation")
        try store.activate(original)
        let reopened=NativeOriginalSourceStore(root:root)
        try check(try reopened.active()?.sourceID==original.sourceID,"Source catalogue did not survive reopen")
        let reused=try store.retain(input)
        try check(reused.reused && reused.url==original.url,"Unchanged source copied again")
        // A different file containing identical bytes must not leave a second
        // complete ISO behind after its independently computed hash agrees.
        let duplicate=parent.appendingPathComponent("renamed-original.iso")
        try bytes.write(to:duplicate)
        let same=try store.retain(duplicate)
        try check(same.reused && same.url==original.url,"Equal bytes did not deduplicate")
        try check(try fm.contentsOfDirectory(atPath:root.appendingPathComponent("staging").path).isEmpty,"Verified duplicate ISO left in staging")
        try fm.moveItem(at:input,to:parent.appendingPathComponent("external-original-unavailable.iso"))
        try check(try reopened.active()?.sourceID==original.sourceID,"Offline use depends on original URL")
        // iOS updates may move the data container. Relative generation IDs must
        // continue working without stored absolute container UUIDs.
        let moved=parent.appendingPathComponent("relocated-app-data")
        try fm.moveItem(at:root,to:moved)
        let relocated=NativeOriginalSourceStore(root:moved,availableBytes:{_ in 256*1024*1024})
        let relocatedSource=try relocated.active()!
        try check(relocatedSource.url.path.hasPrefix(moved.path) && relocatedSource.sourceID==original.sourceID,"Absolute old container path survived migration")
        // A sealed source can acquire new ctime during publication. It is not
        // admitted on metadata alone: recovery hashes the entire owned file.
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:relocatedSource.url.path)
        try fm.setAttributes([.posixPermissions:0o400],ofItemAtPath:relocatedSource.url.path)
        let metadataRecovered=try relocated.active()!
        try check(metadataRecovered.url==relocatedSource.url && metadataRecovered.fileStamp != relocatedSource.fileStamp,"Changed sealed metadata was not digest-verified and refreshed")
        try check(fm.fileExists(atPath:metadataRecovered.url.deletingLastPathComponent().appendingPathComponent("metadata-recovery.json").path),"Metadata recovery has no before/after evidence")
        try relocated.activate(relocatedSource)
        // A data-container copy may preserve bytes but replace the inode. The
        // same generation must recover by hash, without selecting another ISO.
        let replacement=metadataRecovered.url.deletingLastPathComponent().appendingPathComponent("relocated-payload.iso")
        try fm.copyItem(at:metadataRecovered.url,to:replacement)
        guard Darwin.rename(replacement.path,metadataRecovered.url.path)==0 else{throw Gate.failed("Cannot simulate data-container payload relocation")}
        let inodeRecovered=try relocated.active()!
        try check(inodeRecovered.fileStamp.inode != metadataRecovered.fileStamp.inode && inodeRecovered.sourceID==original.sourceID,"Copied-container source did not recover its verified identity")
        let selectedAgain=parent.appendingPathComponent("external-original-unavailable.iso")
        let originalMode=try NativeISOSourceFileStamp.read(at:selectedAgain).file.mode&0o777
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:selectedAgain.path)
        try fm.setAttributes([.posixPermissions:originalMode],ofItemAtPath:selectedAgain.path)
        var verifiedSelection=0
        let selectionRecovered=try relocated.retain(selectedAgain,progress:{if $0.resuming{verifiedSelection+=1}})
        try check(selectionRecovered.reused && selectionRecovered.url==inodeRecovered.url && verifiedSelection>0,"Selected-image metadata changes forced another source copy instead of verified reuse")
        let second=parent.appendingPathComponent("second.iso"),secondBytes=Data(repeating:71,count:2*1_048_576+99)
        try secondBytes.write(to:second)
        var cancel=false
        try rejects("Cancellation did not interrupt the copy") {
            _=try relocated.retain(second,check:{if cancel{throw Gate.cancelled}},progress:{if $0.completed>=1_048_576{cancel=true}})
        }
        try check(try relocated.active()?.sourceID==original.sourceID,"Cancelled source preparation replaced active source")
        var resumed=0
        let recovered=try relocated.retain(second,progress:{if $0.resuming{resumed+=1}})
        try check(resumed>0 && recovered.sourceID==hash(secondBytes),"Interrupted copy was not byte-verified and resumed")
        try check(try Data(contentsOf:recovered.url)==secondBytes,"Resumed data differs")
        try check(try relocated.active()?.sourceID==original.sourceID,"Unactivated second source changed the running installation")
        try check(try relocated.retained(sourceID:recovered.sourceID)?.url==recovered.url,"Exact inactive world source did not resolve")
        try check(try relocated.retained(sourceID:String(repeating:"a",count:64))==nil,"Unknown world source fell back to the active image")
        try rejects("Malformed source identity accepted") {_=try relocated.retained(sourceID:"../original.iso")}
        let catalogue=moved.appendingPathComponent("catalogue.json")
        func removeMapping(_ sourceID:String)throws {
            var value=try JSONSerialization.jsonObject(with:Data(contentsOf:catalogue)) as! [String:Any]
            var sources=value["sources"] as! [String:String];sources.removeValue(forKey:sourceID);value["sources"]=sources
            try JSONSerialization.data(withJSONObject:value).write(to:catalogue,options:.atomic)
        }
        // Simulate process death at the actual directory/catalogue commit gap.
        try removeMapping(recovered.sourceID)
        var recoveredProgress=0
        let orphan=try relocated.retain(second,progress:{_ in recoveredProgress+=1})
        try check(orphan.url==recovered.url && orphan.reused && recoveredProgress==0,"Published orphan was recopied rather than recovered")
        try check(try relocated.active()?.sourceID==original.sourceID,"Orphan recovery activated an unfinished installation")
        // Earlier interruption: all payload bytes sealed, generation not yet
        // published. Resume must read and compare the entire retained prefix.
        try removeMapping(recovered.sourceID)
        let token=recovered.url.deletingLastPathComponent().lastPathComponent
        let sealed=moved.appendingPathComponent("staging").appendingPathComponent(token)
        try fm.moveItem(at:recovered.url.deletingLastPathComponent(),to:sealed)
        var sealedProgress=0
        let sealedRecovery=try relocated.retain(second,progress:{if $0.resuming{sealedProgress+=1}})
        try check(sealedRecovery.sourceID==recovered.sourceID && sealedProgress>=3,"Sealed staging copy was not verified and recovered")
        let damagedInput=parent.appendingPathComponent("interrupted.iso"),damagedBytes=Data(repeating:32,count:2*1_048_576+23)
        try damagedBytes.write(to:damagedInput);cancel=false
        try rejects("Interrupted copy not left for corruption test") {
            _=try relocated.retain(damagedInput,check:{if cancel{throw Gate.cancelled}},progress:{if $0.completed>=1_048_576{cancel=true}})
        }
        let stage=moved.appendingPathComponent("staging")
        let damaged=try fm.contentsOfDirectory(at:stage,includingPropertiesForKeys:nil).first { folder in
            guard let data=try? Data(contentsOf:folder.appendingPathComponent("pending.json")),
                  let pending=try? JSONSerialization.jsonObject(with:data) as? [String:Any] else{return false}
            return pending["name"] as? String==damagedInput.lastPathComponent
        }!
        let corrupted=try FileHandle(forWritingTo:damaged.appendingPathComponent("original.iso"));try corrupted.write(contentsOf:Data([99]));try corrupted.close()
        let fresh=try relocated.retain(damagedInput)
        try check(fresh.sourceID==hash(damagedBytes) && (try Data(contentsOf:fresh.url))==damagedBytes,"Corrupt interrupted copy was not repaired from the original")
        try check(fm.fileExists(atPath:damaged.appendingPathComponent("rejected.json").path),"Rejected partial source was not preserved separately")
        try check(try relocated.active()?.sourceID==original.sourceID,"Partial repair replaced the active source")
        let third=parent.appendingPathComponent("third.iso");try Data(repeating:13,count:128).write(to:third)
        let noSpace=NativeOriginalSourceStore(root:moved,availableBytes:{_ in 0})
        try rejects("Insufficient space accepted") {_=try noSpace.retain(third)}
        try check(try noSpace.active()?.sourceID==original.sourceID,"Space failure replaced original source")
        // Exercise the real volume-capacity path too. The injected quota cases
        // above must not hide a missing/zero platform capacity-hint regression.
        let actualVolume=NativeOriginalSourceStore(root:parent.appendingPathComponent("real-volume-capacity"))
        let small=try actualVolume.retain(third)
        try check(small.bytes==128 && (try Data(contentsOf:small.url))==Data(repeating:13,count:128),"Actual available-block capacity path rejected a small valid copy")
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:small.url.path)
        let bad=try FileHandle(forWritingTo:small.url);try bad.write(contentsOf:Data([99]));try bad.close()
        try fm.setAttributes([.posixPermissions:0o400],ofItemAtPath:small.url.path)
        var badDigestRejected=false
        do {_=try actualVolume.retained(sourceID:small.sourceID)}
        catch NativeOriginalSourceStore.Failure.checksum {badDigestRejected=true}
        try check(badDigestRejected,"Sealed changed bytes were not rejected by the full metadata-repair digest check")
        try check(try Data(contentsOf:third)==Data(repeating:13,count:128),"Metadata failure changed the selected original")
        // The metadata fence detects changed retained data before returning a
        // URL. A repair publishes a new generation and preserves the old one.
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:relocatedSource.url.path)
        try Data(repeating:0,count:bytes.count).write(to:relocatedSource.url)
        try rejects("Changed retained bytes admitted") {_=try relocated.active()}
        let repaired=try relocated.retain(duplicate)
        try check(repaired.sourceID==original.sourceID && repaired.url != relocatedSource.url,"Corrupt generation not repaired transactionally")
        try check(try Data(contentsOf:repaired.url)==bytes,"Repair published incorrect source")
        try rejects("Stale source activated") {try relocated.activate(relocatedSource)}
        try check(try relocated.active()?.url==repaired.url,"Repair lost existing active identity")
        try check(fm.fileExists(atPath:relocatedSource.url.path),"Repair deleted old generation")
        // Root symlinks must be rejected before creating any directories there.
        let outside=parent.appendingPathComponent("outside"),link=parent.appendingPathComponent("linked-source-root")
        try fm.createDirectory(at:outside,withIntermediateDirectories:false)
        try fm.createSymbolicLink(at:link,withDestinationURL:outside)
        try rejects("Symlink source store accepted") {_=try NativeOriginalSourceStore(root:link).retain(duplicate)}
        try check(try fm.contentsOfDirectory(atPath:outside.path).isEmpty,"Source store wrote through a symlink root")
        let inputLink=parent.appendingPathComponent("linked.iso")
        try fm.createSymbolicLink(at:inputLink,withDestinationURL:duplicate)
        try rejects("Uncoordinated symlink source accepted") {_=try relocated.retain(inputLink)}
        print("PASS original source storage: \(checks) real-file checks; durable hash/copy, deduplication, offline reopen, container relocation, verified partial resume, cancellation, space and transactional repair. Authored bytes only; actual ISO/iOS installer acceptance remains separate.")
    }
}
