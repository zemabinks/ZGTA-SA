// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal

/// Accounted CPU payload plus bounded standalone buffer/texture reservations.
/// Driver/allocator overhead and transient decode/upload work are separate;
/// this is a bounded resident-cache charge, not a whole-process RAM guarantee.
enum NativeStockPedAllocation {
    enum Failure:Error {case budget,geometry,texture,accounting(bytes:Int,remaining:Int,reserved:Int)}
    /// Heap sizing describes suballocation, not dedicated-resource overhead.
    /// Reserve whole blocks plus one block of slack, then still validate the
    /// reported standalone allocation before admitting a resident resource.
    /// This is deliberately conservative and is not a universal RAM estimate.
    static func standalone(_ allocation:MTLSizeAndAlign,minimum:Int)throws->Int {
        let maximum=256*1024*1024,alignment=max(65_536,allocation.align)
        // Dedicated resources do not require heap support. A zero heap query
        // is an unavailable estimate, not zero resident cost. Retain the known
        // payload floor, block slack and post-upload allocation checks.
        guard minimum>0,minimum<=maximum,allocation.size>=0 else{throw Failure.budget}
        let size=allocation.size == 0 ? minimum:allocation.size
        guard size>=minimum,size<=maximum,alignment>0,alignment<=maximum else{throw Failure.budget}
        let rounded=((size+alignment-1)/alignment)*alignment
        guard rounded<=maximum-alignment else{throw Failure.budget}
        return rounded+alignment
    }
    private static func heapMode(_ device:MTLDevice)->MTLStorageMode {
        #if os(macOS)
        // Non-Apple GPUs support private heaps. These queries estimate a
        // standalone resource; they do not choose its actual storage mode.
        if !device.supportsFamily(.apple1){return .private}
        #endif
        return .shared
    }
    private static func bufferEstimate(_ length:Int,device:MTLDevice)throws->Int {
        guard length>0 else{throw Failure.geometry}
        let options:MTLResourceOptions=heapMode(device) == .shared ? .storageModeShared:.storageModePrivate
        return try standalone(device.heapBufferSizeAndAlign(length:length,options:options),minimum:length)
    }
    private static func textureEstimate(_ descriptor:MTLTextureDescriptor,device:MTLDevice)throws->Int {
        guard descriptor.pixelFormat == .rgba8Unorm,descriptor.width>0,descriptor.height>0,
              (1...32).contains(descriptor.mipmapLevelCount) else{throw Failure.texture}
        let maximum=256*1024*1024
        var width=descriptor.width,height=descriptor.height,bytes=0
        for _ in 0..<descriptor.mipmapLevelCount {
            guard width<=maximum/4,height<=maximum/(width*4) else{throw Failure.budget}
            let level=width*height*4
            guard bytes<=maximum-level else{throw Failure.budget}
            bytes+=level;width=max(1,width/2);height=max(1,height/2)
        }
        descriptor.storageMode=heapMode(device)
        return try standalone(device.heapTextureSizeAndAlign(descriptor:descriptor),minimum:bytes)
    }
    static func reservation(_ value:NativeStockPedLoader.Prepared,device:MTLDevice)throws->Int {
        let plan=value.plan
        var bytes=value.resourceBytes
        func add(_ count:Int)throws {
            guard count>0,count<=256*1024*1024,bytes<=256*1024*1024-count else{throw Failure.budget}
            bytes+=count
        }
        func buffer(_ length:Int)throws {
            try add(bufferEstimate(length,device:device))
        }
        for geometry in plan.model.geometries {
            try buffer(geometry.vertices.count*MemoryLayout<NativeRenderWareModel.Vertex>.stride)
            try buffer(max(4,geometry.indices.count*MemoryLayout<UInt32>.stride))
        }
        try buffer(plan.skeleton.vertices.count*MemoryLayout<NativeSkinVertex>.stride)
        func image(width:Int,height:Int,mips:Int)throws {
            guard width>0,height>0,mips>0 else{throw Failure.texture}
            let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:width,height:height,mipmapped:mips>1)
            d.mipmapLevelCount=mips;d.storageMode = .shared;d.usage = .shaderRead
            try add(textureEstimate(d,device:device))
        }
        for texture in plan.model.textures {
            let mips=texture.mipLevels.prefix{$0.rgba8 != nil}
            guard let base=mips.first else{throw Failure.texture}
            try image(width:base.width,height:base.height,mips:mips.count)
        }
        try image(width:1,height:1,mips:1)
        return bytes
    }
    static func upload(_ value:NativeStockPedLoader.Prepared,device:MTLDevice,allowance:Int,validateActor:((NativeSkeletalActor)throws->Void)?=nil)throws->(resource:NativeRenderWarePedModel.Uploaded,chargedBytes:Int) {
        let reserved=try reservation(value,device:device)
        guard reserved<=allowance else{throw Failure.budget}
        let resource=try NativeRenderWarePedModel.Uploaded(plan:value.plan,device:device,validateActor:validateActor)
        var actual=value.resourceBytes
        func add(_ bytes:Int)throws {
            guard bytes>0 else{throw Failure.budget}
            guard bytes<=reserved,actual<=reserved-bytes else{throw Failure.accounting(bytes:bytes,remaining:reserved-actual,reserved:reserved)}
            actual+=bytes
        }
        func buffer(_ value:MTLBuffer)throws {
            let count=value.allocatedSize>0 ? max(value.length,value.allocatedSize):try bufferEstimate(value.length,device:device)
            try add(count)
        }
        for geometry in resource.resources.geometries {
            try buffer(geometry.vertices);try buffer(geometry.indices)
        }
        try buffer(resource.actor.skinVertices)
        for texture in resource.resources.textures+[resource.resources.whiteTexture] {
            // Some drivers report zero for standalone textures. Preserve the
            // constructor dimensions/mips and a bounded estimate in that case.
            let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:texture.pixelFormat,width:texture.width,height:texture.height,mipmapped:texture.mipmapLevelCount>1)
            d.mipmapLevelCount=texture.mipmapLevelCount;d.storageMode = .shared;d.usage = .shaderRead
            let count=texture.allocatedSize>0 ? texture.allocatedSize:try textureEstimate(d,device:device)
            try add(count)
        }
        return (resource,actual)
    }
}
