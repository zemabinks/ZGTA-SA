// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CryptoKit

@main enum VerifyOriginalISO {
    static func main()throws {
        let args=CommandLine.arguments
        precondition(args.count==6)
        let iso=URL(fileURLWithPath:args[1]),root=URL(fileURLWithPath:args[2],isDirectory:true)
        let expected=URL(fileURLWithPath:args[3]),expectedSHA=args[4],report=URL(fileURLWithPath:args[5])
        let originalStamp=try NativeISOSourceFileStamp.read(at:iso)
        let store=NativeOriginalSourceStore(root:root)
        let retained=try NativeISOExtraction.withCoordinatedRead(of:iso) { url in
            let reader=try NativeISOExtraction(source:url)
            let names=Set(try reader.gameResources().map{$0.path.lowercased()})
            precondition(names.isSuperset(of:["models/gta3.img","anim/ped.ifp","data/gta.dat"]))
            var last = -1
            return try store.retain(url,progress:{ value in
                let part=Int(value.completed*20/max(1,value.total))
                if part != last {last=part;print("Original source \(part*5)%",terminator:"\n");fflush(stdout)}
            })
        }
        precondition(retained.sourceID==expectedSHA,"Original ISO digest differs from its verified owner receipt")
        try store.activate(retained)
        let reopened=try NativeOriginalSourceStore(root:root).active()!
        precondition(reopened.url==retained.url && reopened.sourceID==expectedSHA)
        // This read uses only the durable copy. No original URL or asset server
        // is supplied to the archive reader after retention.
        let reader=try NativeISOExtraction(source:reopened.url)
        let entry=try reader.gameResources().filter{$0.path.lowercased()=="data/gta.dat"}
        precondition(entry.count==1 && entry[0].bytes<1_048_576)
        let extraction=root.deletingLastPathComponent().appendingPathComponent("extraction-"+UUID().uuidString)
        try reader.extract(indices:[entry[0].index],to:extraction)
        let actual=try Data(contentsOf:extraction.appendingPathComponent(entry[0].path))
        let acceptedBytes=try Data(contentsOf:expected)
        precondition(actual==acceptedBytes,"Retained ISO resource differs from the accepted original installation")
        let unchanged=try originalStamp.hasSameContents(as:NativeISOSourceFileStamp.read(at:iso))
        precondition(unchanged,"Owner original changed")
        let resourceSHA=SHA256.hash(data:actual).map{String(format:"%02x",$0)}.joined()
        let receipt:[String:Any]=["status":"PASS","scope":"Host original ISO retention, durable reopen and real cabinet extraction; no iOS/Metal/gameplay claim", "sourceID":retained.sourceID,"sourceBytes":retained.bytes,"reused":retained.reused,"resource":entry[0].path,"resourceBytes":actual.count,"resourceSHA256":resourceSHA,"sourceUnchanged":true,"assetServerUsed":false]
        try JSONSerialization.data(withJSONObject:receipt,options:[.prettyPrinted,.sortedKeys]).write(to:report,options:.atomic)
        print("PASS actual owner ISO retained and reopened; original gta.dat extracted from the durable copy and matched the accepted installed file. Host only.")
    }
}
