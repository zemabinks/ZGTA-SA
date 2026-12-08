// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CryptoKit
import Darwin

/// Durable user-supplied source, separate from runtime packs and disposable
/// caches. Files are immutable generations; all stored references are relative.
/// ISO compatibility is established by the installer, not inferred from a hash.
final class NativeOriginalSourceStore {
    struct Retained {
        let sourceID:String,bytes:Int64,name:String,fileStamp:NativeRawResourceFileStamp
        let url:URL
        let reused:Bool
    }
    struct Progress {let completed:Int64,total:Int64;let resuming:Bool}
    enum Failure:Error,LocalizedError {
        case invalid(String),busy,space,changed,checksum
        var errorDescription:String? {switch self {
        case .invalid(let message):return message
        case .busy:return "Another original-source operation is running. Please retry when it finishes."
        case .space:return "There is not enough free storage to retain the original ISO. Existing game files are unchanged."
        case .changed:return "The original ISO changed during source preparation. Your installed game is unchanged."
        case .checksum:return "The retained original source failed verification. Select the original ISO to repair that source."
        }}
    }
    private struct Catalogue:Codable {
        let schema:Int
        var sources:[String:String],active:String?
        static let empty=Self(schema:1,sources:[:],active:nil)
    }
    private struct Receipt:Codable {
        let schema:Int,sourceID:String,name:String
        let bytes:Int64,fileStamp:NativeRawResourceFileStamp
        let originalStamp:NativeRawResourceFileStamp
    }
    private struct Pending:Codable {let schema:Int,name:String;let originalStamp:NativeRawResourceFileStamp}
    private struct MetadataRecovery:Codable {
        let schema:Int,sourceID:String
        let previous:NativeRawResourceFileStamp,current:NativeRawResourceFileStamp
    }
    let root:URL
    private let mutex=NSLock()
    private let availableBytes:((URL)throws->Int64)?
    init(root:URL,availableBytes:((URL)throws->Int64)?=nil){self.root=root;self.availableBytes=availableBytes}
    private static let chunk=1_048_576,reserve:Int64=64*1024*1024
    private static func digest(_ value:String)->Bool {value.utf8.count==64 && value.utf8.allSatisfy{(48...57).contains($0)||(97...102).contains($0)}}
    private func io()->Error{NSError(domain:NSPOSIXErrorDomain,code:Int(errno))}
    private func prepare()throws {
        var existing=stat()
        if lstat(root.path,&existing)==0 {
            guard existing.st_mode&S_IFMT==S_IFDIR,existing.st_uid==geteuid() else{throw Failure.invalid("Original-source storage must be an owned directory, not a link.")}
        } else {
            guard errno==ENOENT else{throw io()}
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        }
        let fd=try NativeRawResourceFileIO.openDirectory(root:root,components:[]);defer{Darwin.close(fd)}
        for name in ["generations","staging"] {
            if mkdirat(fd,name,0o700) != 0 && errno != EEXIST {throw io()}
            let directory=try NativeRawResourceFileIO.openDirectory(root:root,components:[name]);Darwin.close(directory)
        }
        var location=root;var values=URLResourceValues();values.isExcludedFromBackup=true
        try location.setResourceValues(values)
    }
    private func locked<T>(creating:Bool,_ body:()throws->T)throws->T {
        mutex.lock();defer{mutex.unlock()}
        if creating{try prepare()}
        let rootFD=try NativeRawResourceFileIO.openDirectory(root:root,components:[]);defer{Darwin.close(rootFD)}
        let fd=openat(rootFD,"operation.lock",O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0o600)
        guard fd>=0 else{throw io()};defer{Darwin.close(fd)}
        let stamp=try NativeRawResourceFileStamp.read(fd)
        guard stamp.size==0,stamp.mode&0o077==0 else{throw Failure.invalid("Unsafe original-source lock.")}
        guard flock(fd,LOCK_EX|LOCK_NB)==0 else{throw Failure.busy}
        defer{flock(fd,LOCK_UN)}
        return try body()
    }
    private func read(_ directory:[String],_ name:String,limit:Int=65536)throws->Data? {
        let dir=try NativeRawResourceFileIO.openDirectory(root:root,components:directory);defer{Darwin.close(dir)}
        let fd=openat(dir,name,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK)
        if fd<0 && errno==ENOENT{return nil};guard fd>=0 else{throw io()};defer{Darwin.close(fd)}
        let stamp=try NativeRawResourceFileStamp.read(fd)
        guard stamp.size<=limit else{throw Failure.invalid("Original-source metadata is too large.")}
        var bytes=Data();var buffer=[UInt8](repeating:0,count:4096)
        while true {let n=Darwin.read(fd,&buffer,buffer.count);if n<0{if errno==EINTR{continue};throw io()};if n==0{break};bytes.append(contentsOf:buffer.prefix(n));guard bytes.count<=limit else{throw Failure.invalid("Original-source metadata grew during reading.")}}
        guard try NativeRawResourceFileStamp.read(fd)==stamp else{throw Failure.changed}
        return bytes
    }
    private func write(_ data:Data,to fd:Int32)throws {
        try data.withUnsafeBytes { bytes in
            var offset=0
            while offset<bytes.count {
                let n=Darwin.write(fd,bytes.baseAddress!.advanced(by:offset),bytes.count-offset)
                if n<0{if errno==EINTR{continue};throw io()};guard n>0 else{throw Failure.invalid("Original-source write made no progress.")};offset+=n
            }
        }
    }
    private func metadata<T:Encodable>(_ value:T,directory:[String],name:String)throws {
        let data=try JSONEncoder().encode(value);guard data.count<=65536 else{throw Failure.invalid("Original-source metadata exceeds its limit.")}
        let dir=try NativeRawResourceFileIO.openDirectory(root:root,components:directory);defer{Darwin.close(dir)}
        let temporary=".metadata-"+UUID().uuidString
        let fd=openat(dir,temporary,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
        guard fd>=0 else{throw io()};defer{Darwin.close(fd);unlinkat(dir,temporary,0)}
        try write(data,to:fd);guard fsync(fd)==0 else{throw io()}
        guard renameat(dir,temporary,dir,name)==0 else{throw io()}
        // The atomic rename is the commit boundary. Directory sync is best
        // effort where iOS does not support fsync on directories.
        _=fsync(dir)
    }
    private func catalogue()throws->Catalogue {
        guard let data=try read([],"catalogue.json") else{return .empty}
        let value=try JSONDecoder().decode(Catalogue.self,from:data)
        guard value.schema==1,value.sources.count<=8,
              value.sources.allSatisfy({Self.digest($0.key) && UUID(uuidString:$0.value) != nil}),
              value.active.map({value.sources[$0] != nil}) ?? true else{throw Failure.invalid("Invalid original-source catalogue.")}
        return value
    }
    private func receipt(_ generation:String,sourceID:String)throws->Receipt {
        guard UUID(uuidString:generation) != nil,Self.digest(sourceID),
              let data=try read(["generations",generation],"receipt.json") else{throw Failure.invalid("The original-source receipt is missing.")}
        let value=try JSONDecoder().decode(Receipt.self,from:data)
        guard value.schema==1,value.sourceID==sourceID,value.bytes>0,value.bytes<=64*1024*1024*1024,
              value.bytes==value.fileStamp.size,value.bytes==value.originalStamp.size,value.fileStamp.mode&0o777==0o400,value.name.utf8.count<=1024 else{throw Failure.invalid("Invalid original-source receipt.")}
        return value
    }
    private static func sameSealedPayload(_ a:NativeRawResourceFileStamp,_ b:NativeRawResourceFileStamp)->Bool {
        a.device==b.device && a.inode==b.inode && a.mode==b.mode && a.owner==b.owner && a.links==b.links &&
        a.size==b.size && a.modifiedSeconds==b.modifiedSeconds && a.modifiedNanoseconds==b.modifiedNanoseconds
    }
    private func source(_ generation:String,_ receipt:Receipt,reused:Bool)throws->Retained {
        guard UUID(uuidString:generation) != nil else{throw Failure.invalid("Invalid original-source generation.")}
        let parent=try NativeRawResourceFileIO.openDirectory(root:root,components:["generations",generation]);defer{Darwin.close(parent)}
        let fd=openat(parent,"original.iso",O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
        guard fd>=0 else{throw io()};defer{Darwin.close(fd)}
        let observed=try NativeRawResourceFileStamp.read(fd)
        if observed != receipt.fileStamp {
            // Publication/container operations can change file metadata. Never
            // trust that assumption: verify every byte against the recorded
            // digest before repairing a same-size, owned, sealed generation.
            // No-follow/one-link ownership checks already ran above. Wrong
            // size/mode and changed payloads cannot be admitted by this repair.
            guard observed.size==receipt.bytes,observed.mode&0o777==0o400 else{throw Failure.changed}
            var hash=SHA256(),remaining=observed.size
            while remaining>0 {
                let count=Int(min(Int64(Self.chunk),remaining))
                hash.update(data:try readExactly(fd,count:count));remaining-=Int64(count)
            }
            guard try NativeRawResourceFileStamp.read(fd)==observed else{throw Failure.changed}
            let digest=hash.finalize().map{String(format:"%02x",$0)}.joined()
            guard digest==receipt.sourceID else{throw Failure.checksum}
            try metadata(MetadataRecovery(schema:1,sourceID:digest,previous:receipt.fileStamp,current:observed),
                directory:["generations",generation],name:"metadata-recovery.json")
            let refreshed=Receipt(schema:1,sourceID:digest,name:receipt.name,bytes:receipt.bytes,
                fileStamp:observed,originalStamp:receipt.originalStamp)
            try metadata(refreshed,directory:["generations",generation],name:"receipt.json")
        }
        return Retained(sourceID:receipt.sourceID,bytes:receipt.bytes,name:receipt.name,fileStamp:observed,
            url:root.appendingPathComponent("generations").appendingPathComponent(generation).appendingPathComponent("original.iso"),reused:reused)
    }
    /// A process may stop after publishing a sealed generation but before the
    /// catalogue rename. Recover only complete, unchanged receipts. Selection
    /// still remains explicit; an interrupted import never activates a source.
    private func recoverPublished(_ catalogue:inout Catalogue)throws {
        let names=try FileManager.default.contentsOfDirectory(atPath:root.appendingPathComponent("generations").path)
        guard names.count<=128 else{throw Failure.invalid("Original-source history needs review; existing game files are preserved.")}
        for generation in names.sorted() where UUID(uuidString:generation) != nil {
            guard !catalogue.sources.values.contains(generation),
                  let data=try? read(["generations",generation],"receipt.json"),
                  let decoded=try? JSONDecoder().decode(Receipt.self,from:data),
                  let receipt=try? self.receipt(generation,sourceID:decoded.sourceID),
                  (try? source(generation,receipt,reused:true)) != nil else{continue}
            if let current=catalogue.sources[receipt.sourceID],
               (try? source(current,self.receipt(current,sourceID:receipt.sourceID),reused:true)) != nil {continue}
            guard catalogue.sources[receipt.sourceID] != nil || catalogue.sources.count<8 else{continue}
            catalogue.sources[receipt.sourceID]=generation
            try metadata(catalogue,directory:[],name:"catalogue.json")
        }
    }
    /// Matching receipt metadata is a bounded check. Changed sealed metadata
    /// needs full digest verification, without recopying/reselecting the ISO.
    func active()throws->Retained? {try lookup(sourceID:nil)}
    /// A world carrying its source digest must resolve that exact image; never
    /// substitute whichever different image was selected most recently.
    func retained(sourceID:String)throws->Retained? {
        guard Self.digest(sourceID) else{throw Failure.invalid("Invalid installed original-source identity.")}
        return try lookup(sourceID:sourceID)
    }
    private func lookup(sourceID:String?)throws->Retained? {
        guard FileManager.default.fileExists(atPath:root.path) else{return nil}
        return try locked(creating:false){
            let catalogue=try self.catalogue()
            guard let id=sourceID ?? catalogue.active,let generation=catalogue.sources[id] else{return nil}
            return try source(generation,self.receipt(generation,sourceID:id),reused:true)
        }
    }
    /// Publish this association only after the normal game installation succeeds.
    func activate(_ retained:Retained)throws {
        try locked(creating:false){
            var catalogue=try self.catalogue()
            guard let generation=catalogue.sources[retained.sourceID] else{throw Failure.changed}
            let current=try source(generation,self.receipt(generation,sourceID:retained.sourceID),reused:true)
            guard current.url==retained.url,current.bytes==retained.bytes else{throw Failure.changed}
            catalogue.active=retained.sourceID;try metadata(catalogue,directory:[],name:"catalogue.json")
        }
    }
    /// Call under the Files coordinator/security-scoped access. A partial owned
    /// copy is resumed only after comparing every retained byte to the source.
    /// Cancellation leaves that resumable copy and all published generations.
    func retain(_ input:URL,check:()throws->Void={},progress:(Progress)->Void={_ in})throws->Retained {
        // A corrupt interrupted copy is quarantined, never silently trusted or
        // repeatedly selected. Retry once from the still-coordinated original.
        do {return try retainAttempt(input,check:check,progress:progress)}
        catch Failure.checksum {return try retainAttempt(input,check:check,progress:progress)}
    }
    private func retainAttempt(_ input:URL,check:()throws->Void,progress:(Progress)->Void)throws->Retained {
        guard input.isFileURL,input.lastPathComponent.utf8.count<=1024 else{throw Failure.invalid("Choose a local original ISO.")}
        return try locked(creating:true){
            try check()
            let inputFD=open(input.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
            guard inputFD>=0 else{throw io()};defer{Darwin.close(inputFD)}
            let before=try NativeISOSourceFileStamp.read(inputFD)
            guard before.size>0,before.size<=64*1024*1024*1024 else{throw Failure.invalid("The original ISO has an unsupported size.")}
            var catalogue=try self.catalogue()
            try recoverPublished(&catalogue)
            var selectedDigest:String?
            // File identity is only a shortcut to an already hashed immutable
            // generation. A different or changed source must be read again.
            for (id,generation) in catalogue.sources {
                guard let saved=try? self.receipt(generation,sourceID:id) else{continue}
                if (before.version?.generation ?? 0) != 0,
                   saved.originalStamp==before.file || saved.fileStamp==before.file,
                   let existing=try? source(generation,saved,reused:true){return existing}
                // A failed prior publication may already own the complete
                // image. If the selected file only acquired new metadata,
                // prove its content identity before reusing that generation.
                if Self.sameSealedPayload(saved.originalStamp,before.file) {
                    if selectedDigest==nil {
                        guard lseek(inputFD,0,SEEK_SET)==0 else{throw io()}
                        var hash=SHA256(),read:Int64=0
                        while read<before.size {
                            try check();let count=Int(min(Int64(Self.chunk),before.size-read))
                            hash.update(data:try readExactly(inputFD,count:count));read+=Int64(count)
                            progress(.init(completed:read,total:before.size,resuming:true))
                        }
                        guard try before.hasSameContents(as:NativeISOSourceFileStamp.read(inputFD)) else{throw Failure.changed}
                        selectedDigest=hash.finalize().map{String(format:"%02x",$0)}.joined()
                        guard lseek(inputFD,0,SEEK_SET)==0 else{throw io()}
                    }
                    if selectedDigest==id,let existing=try? source(generation,saved,reused:true){return existing}
                }
            }
            try check()
            let staging=root.appendingPathComponent("staging")
            let candidates=try FileManager.default.contentsOfDirectory(atPath:staging.path)
            guard candidates.count<=32 else{throw Failure.invalid("Too many interrupted source preparations; existing sources are preserved.")}
            var token:String?
            for name in candidates where UUID(uuidString:name) != nil {
                if try read(["staging",name],"rejected.json")==nil,
                   let data=try read(["staging",name],"pending.json"),
                   let pending=try? JSONDecoder().decode(Pending.self,from:data),pending.schema==1,pending.originalStamp==before.file {token=name;break}
            }
            let resuming=token != nil
            let id=token ?? UUID().uuidString
            let stagingFD=try NativeRawResourceFileIO.openDirectory(root:root,components:["staging"]);defer{Darwin.close(stagingFD)}
            if !resuming {
                guard mkdirat(stagingFD,id,0o700)==0 else{throw io()}
                try metadata(Pending(schema:1,name:input.lastPathComponent,originalStamp:before.file),directory:["staging",id],name:"pending.json")
            }
            let dir=try NativeRawResourceFileIO.openDirectory(root:root,components:["staging",id]);defer{Darwin.close(dir)}
            var output=openat(dir,"original.iso",O_RDWR|O_CREAT|O_NOFOLLOW|O_CLOEXEC,0o600)
            var sealed=false
            if output<0 && errno==EACCES {
                output=openat(dir,"original.iso",O_RDONLY|O_NOFOLLOW|O_CLOEXEC)
                sealed=true
            }
            guard output>=0 else{throw io()};defer{Darwin.close(output)}
            let outputStamp=try NativeRawResourceFileStamp.read(output)
            guard outputStamp.device != before.file.device || outputStamp.inode != before.file.inode else{throw Failure.invalid("An unfinished source cannot be imported as its own original.")}
            var copied=outputStamp.size
            guard !sealed || (copied==before.size && outputStamp.mode&0o777==0o400) else{throw Failure.invalid("Invalid sealed original-source preparation.")}
            guard copied<=before.size else{throw Failure.invalid("Interrupted source copy exceeds its original image.")}
            let free:Int64
            if let availableBytes {free=try availableBytes(root)}
            else {
                // Provider capacity hints may be absent or zero on a valid
                // mounted volume. Use its actual available blocks, without
                // assuming that purgeable bytes can satisfy this copy.
                let volume=try NativeRawResourceFileIO.openDirectory(root:root,components:[]);defer{Darwin.close(volume)}
                var capacity=statfs();guard fstatfs(volume,&capacity)==0 else{throw io()}
                let bytes=capacity.f_bavail.multipliedReportingOverflow(by:UInt64(capacity.f_bsize))
                guard !bytes.overflow,bytes.partialValue<=UInt64(Int64.max) else{throw Failure.invalid("Original-source volume capacity is invalid.")}
                free=Int64(bytes.partialValue)
            }
            guard free>=before.size-copied+Self.reserve else{throw Failure.space}
            var hash=SHA256()
            var verified:Int64=0
            while verified<copied {
                try check();let wanted=Int(min(Int64(Self.chunk),copied-verified))
                let original=try readExactly(inputFD,count:wanted),retained=try readExactly(output,count:wanted)
                guard original==retained else{
                    try metadata(["reason":"Interrupted copy differs from its original image."],directory:["staging",id],name:"rejected.json")
                    throw Failure.checksum
                }
                hash.update(data:retained);verified+=Int64(wanted)
                progress(.init(completed:verified,total:before.size,resuming:true))
            }
            while copied<before.size {
                try check()
                let count=Int(min(Int64(Self.chunk),before.size-copied))
                let data=try readExactly(inputFD,count:count)
                try write(data,to:output);hash.update(data:data);copied+=Int64(count)
                progress(.init(completed:copied,total:before.size,resuming:resuming))
            }
            try check()
            guard try before.hasSameContents(as:NativeISOSourceFileStamp.read(inputFD)) else{throw Failure.changed}
            if !sealed {guard fchmod(output,0o400)==0,fsync(output)==0 else{throw io()}}
            let stamp=try NativeRawResourceFileStamp.read(output),digest=hash.finalize().map{String(format:"%02x",$0)}.joined()
            if let generation=catalogue.sources[digest],
               let existing=try? source(generation,self.receipt(generation,sourceID:digest),reused:true) {
                // The bytes just hashed are identical to the already verified
                // durable source. Remove only this owned redundant transaction.
                let names=try FileManager.default.contentsOfDirectory(atPath:staging.appendingPathComponent(id).path)
                if Set(names)==Set(["original.iso","pending.json"]),try NativeRawResourceFileStamp.read(output)==stamp {
                    guard unlinkat(dir,"original.iso",0)==0,unlinkat(dir,"pending.json",0)==0,
                          unlinkat(stagingFD,id,AT_REMOVEDIR)==0 else{throw io()}
                }
                return existing
            }
            guard catalogue.sources[digest] != nil || catalogue.sources.count<8 else{throw Failure.invalid("Original-source storage contains eight different images. Keep a backup before removing any older source.")}
            let receipt=Receipt(schema:1,sourceID:digest,name:input.lastPathComponent,bytes:copied,fileStamp:stamp,originalStamp:before.file)
            try metadata(receipt,directory:["staging",id],name:"receipt.json")
            try check()
            let generations=try NativeRawResourceFileIO.openDirectory(root:root,components:["generations"]);defer{Darwin.close(generations)}
            guard renameat(stagingFD,id,generations,id)==0 else{throw io()}
            // Record the published identity, not its pre-rename metadata. Keep
            // the staged receipt for interruption recovery across this boundary.
            let published=try NativeRawResourceFileStamp.read(output)
            guard Self.sameSealedPayload(stamp,published) else{throw Failure.changed}
            let finalReceipt=Receipt(schema:1,sourceID:digest,name:input.lastPathComponent,bytes:copied,
                fileStamp:published,originalStamp:before.file)
            try metadata(finalReceipt,directory:["generations",id],name:"receipt.json")
            catalogue.sources[digest]=id
            try metadata(catalogue,directory:[],name:"catalogue.json")
            return try source(id,finalReceipt,reused:false)
        }
    }
    private func readExactly(_ fd:Int32,count:Int)throws->Data {
        var result=Data(count:count)
        try result.withUnsafeMutableBytes { bytes in
            var offset=0
            while offset<count {
                let n=Darwin.read(fd,bytes.baseAddress!.advanced(by:offset),count-offset)
                if n<0{if errno==EINTR{continue};throw io()};guard n>0 else{throw Failure.changed};offset+=n
            }
        }
        return result
    }
}
