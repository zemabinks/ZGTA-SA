// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CryptoKit
import Darwin
enum NativeISOExtraction {enum Failure:Error {case invalid(String)}}
enum Section {
    static let receiptName="installed-lae-section-v1.zgta"
    // ACTUAL_SECTION_HELPERS
}
enum NativeISOGeographicSection {
    // ACTUAL_BINDING_HELPERS
}
@main enum VerifyBinding {
    static func main()throws {
        let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let fm=FileManager.default
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        func check(_ value:Bool,_ message:String="Source binding mismatch"){precondition(value,message)}
        let target=root.appendingPathComponent(Section.receiptName)
        let first=String(repeating:"a",count:64),second=String(repeating:"b",count:64)
        func world(_ fields:[String:Any])throws->Data {
            let header=try JSONSerialization.data(withJSONObject:fields,options:.sortedKeys)
            var count=UInt32(header.count).littleEndian
            return Data("ZGTA-LA4".utf8)+withUnsafeBytes(of:&count){Data($0)}+Data(SHA256.hash(data:header))+header
        }
        func rejects(_ message:String,_ body:()throws->Void) {
            do {try body()}catch{return};preconditionFailure(message)
        }
        let legacy=try world(["schema":4,"model":"authored-test-model"])
        try legacy.write(to:target)
        check(try NativeISOGeographicSection.installedOriginalSourceID(in:root)==nil)
        try NativeISOGeographicSection.bindInstalledOriginalSource(first,in:root)
        check(try NativeISOGeographicSection.installedOriginalSourceID(in:root)==first)
        check(try Data(contentsOf:target)==legacy,"Source completion rewrote the world")
        try NativeISOGeographicSection.bindInstalledOriginalSource(first,in:root)
        rejects("Another ISO replaced the existing world's source") {try NativeISOGeographicSection.bindInstalledOriginalSource(second,in:root)}
        let relocated=root.deletingLastPathComponent().appendingPathComponent("relocated-world")
        try fm.moveItem(at:root,to:relocated)
        check(try NativeISOGeographicSection.installedOriginalSourceID(in:relocated)==first)
        let replaced=relocated.appendingPathComponent(Section.receiptName)
        try world(["schema":4,"model":"different-authored-model"]).write(to:replaced,options:.atomic)
        check(try NativeISOGeographicSection.installedOriginalSourceID(in:relocated)==nil,"Binding leaked into a different world")
        try world(["schema":4,"originalSourceID":second]).write(to:replaced,options:.atomic)
        check(try NativeISOGeographicSection.installedOriginalSourceID(in:relocated)==second,"Embedded identity did not supersede an obsolete sidecar")
        rejects("Embedded identity was changed") {try NativeISOGeographicSection.bindInstalledOriginalSource(first,in:relocated)}
        try world(["schema":4,"originalSourceID":"../../other.iso"]).write(to:replaced,options:.atomic)
        rejects("Malformed source identity accepted") {_=try NativeISOGeographicSection.installedOriginalSourceID(in:relocated)}
        try world(["schema":3]).write(to:replaced,options:.atomic)
        rejects("Wrong world schema accepted") {_=try NativeISOGeographicSection.installedOriginalSourceID(in:relocated)}
        var damaged=legacy;damaged[12]^=1;try damaged.write(to:replaced,options:.atomic)
        rejects("Bad primary checksum accepted") {_=try NativeISOGeographicSection.installedOriginalSourceID(in:relocated)}
        try Data(legacy.prefix(43)).write(to:replaced,options:.atomic)
        rejects("Truncated world accepted") {_=try NativeISOGeographicSection.installedOriginalSourceID(in:relocated)}
        print("PASS actual source-binding methods: legacy completion, unchanged world, cold/relocated read, repeat completion, wrong-image rejection, replacement isolation, embedded identity and malformed/checksum/truncation bounds. Authored headers only; no full world or iOS claim.")
    }
}
