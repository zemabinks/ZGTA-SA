// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Metal

@main enum SceneColourGate {
    static var checks=0
    static func check(_ condition: @autoclosure ()->Bool,_ message: String) {
        guard condition() else{fatalError(message)}
        checks+=1
    }
    static func close(_ a: Float,_ b: Float,_ message: String) {check(abs(a-b)<0.00002,message)}
    static func main() throws {
        if CommandLine.arguments[1]=="--gpu" {try gpu();return}
        let source=URL(fileURLWithPath:CommandLine.arguments[1])
        let environment=try NativeWorldEnvironment(original:Data(contentsOf:source))
        let cases=try JSONSerialization.jsonObject(with:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2]))) as! [[String:Any]]
        for item in cases {
            let value=environment.sample(weatherFrom:item["from"] as! Int,to:item["to"] as! Int,
                blend:(item["blend"] as! NSNumber).floatValue,hour:(item["hour"] as! NSNumber).floatValue,
                altitude:(item["altitude"] as! NSNumber).floatValue,
                interiorSky:(item["interior"] as? NSNumber).map{$0.uint8Value},
                underwater:(item["water"] as! NSNumber).floatValue).sceneColours
            guard let value else{fatalError("Original scene colour rows were dropped")}
            let expected=(item["expected"] as! [NSNumber]).map(\.floatValue)
            for i in 0..<4 {
                close(value.first[i],expected[i],"First original colour interpolation")
                close(value.second[i],expected[i+4],"Second original colour interpolation")
            }
        }
        let colours=NativeWorldEnvironment.SceneColours(first:SIMD4(128.9,64.9,32.9,192.9),second:SIMD4(16.9,32.9,64.9,128.9))
        var state=NativeWorldEnvironment.SceneColourState()
        let unchanged=state.prepare(colours,lighting:nil,contactBrightness:nil,delta:1)
        close(unchanged.first.x,128/255,"Truncate before normalizing")
        close(unchanged.first.w,192/255,"Do not scale alpha")
        close(state.retainedLighting,0.35,"No player must leave retained lighting intact")
        let zero=NativeWorldEnvironment.EntityLighting(ambient:.zero,objectAmbient:.zero,directional:0)
        let black=NativeWorldEnvironment.SceneColours(first:.zero,second:.zero)
        for hz:Float in [30,60,120,144] {
            var value=NativeWorldEnvironment.SceneColourState()
            for _ in 0..<Int(hz*4) {_=value.prepare(black,lighting:zero,contactBrightness:0,delta:1/hz)}
            close(value.retainedLighting,0.25,"Retained contact fade must follow time, not frame count")
            let held=value.retainedLighting
            for dt:Float in [0,-1,.nan,.infinity] {_=value.prepare(black,lighting:zero,contactBrightness:0,delta:dt)}
            close(value.retainedLighting,held,"Invalid or paused time must not advance retained contact")
            value.reset();close(value.retainedLighting,0.35,"Reset to original start value")
        }
        _=state.prepare(black,lighting:zero,contactBrightness:0,delta:10)
        close(state.retainedLighting,0.3485,"Original timer frame cap")
        for _ in 0..<300 {_=state.prepare(black,lighting:zero,contactBrightness:0,delta:0.06)}
        close(state.retainedLighting,0,"Original contact target can reach darkness")
        let doubled=state.prepare(colours,lighting:zero,contactBrightness:0,delta:0)
        close(doubled.first.x,0,"Original byte RGB scaling wraps; it does not clamp")
        close(doubled.first.y,128/255,"Original retained-light multiplier")
        close(doubled.first.w,192/255,"Retained-light multiplier leaves alpha unchanged")
        let legacy:[String:Any]=["hours":[0,5,6,7,12,19,20,22],"weatherNames":(0..<23).map{"Authored-\($0)"},
            "colors":Array(repeating:Array(repeating:Array(repeating:Float(0),count:12),count:8),count:23)]
        let prepared=try NativeWorldEnvironment(data:JSONSerialization.data(withJSONObject:legacy))
        check(prepared.sample(weatherFrom:0,to:0,blend:0,hour:12,altitude:0).sceneColours==nil,"Legacy tables must not invent original post effects")
        print("PASS: \(checks) original scene colour, retained-contact, clock and legacy checks")
    }

    static func gpu() throws {
        setbuf(stdout,nil)
        guard let device=MTLCreateSystemDefaultDevice(),let queue=device.makeCommandQueue() else{fatalError("Actual Metal device required for GPU mode")}
        print("GPU device: \(device.name)")
        let text=try String(contentsOfFile:CommandLine.arguments[2],encoding:.utf8)
        let library=try device.makeLibrary(source:text,options:nil)
        guard let owner=NativeSceneColourRenderer(device:device,library:library,format:.bgra8Unorm) else{fatalError("Actual colour renderer did not compile")}
        let width=7,height=5
        let descriptor=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:width,height:height,mipmapped:false)
        descriptor.storageMode = .shared;descriptor.usage=[.shaderRead,.renderTarget]
        let input=device.makeTexture(descriptor:descriptor)!
        descriptor.storageMode = .private
        let output=device.makeTexture(descriptor:descriptor)!
        let readbackBuffer=device.makeBuffer(length:256*height,options:.storageModeShared)!
        var pixels=[UInt8]()
        for i in 0..<(width*height) {pixels += [UInt8((i*37)%256),UInt8((i*17+10)%256),UInt8((i*53+23)%256),255]}
        input.replace(region:MTLRegionMake2D(0,0,width,height),mipmapLevel:0,withBytes:pixels,bytesPerRow:width*4)
        var readback=Array(repeating:UInt8(0),count:pixels.count)
        input.getBytes(&readback,bytesPerRow:width*4,from:MTLRegionMake2D(0,0,width,height),mipmapLevel:0)
        check(readback==pixels,"Authored GPU source upload must be exact")
        for (first,second) in [(SIMD4<Float>.zero,SIMD4<Float>.zero),
            (SIMD4(0.5,0.1,0.8,0.7),SIMD4(0.1,0.9,0.4,0.8)),
            (SIMD4(repeating:1),SIMD4(repeating:1))] {
            let command=queue.makeCommandBuffer()!
            check(owner.encode(command:command,source:input,output:output,first:first,second:second),"Colour passes not encoded")
            let blit=command.makeBlitCommandEncoder()!
            blit.copy(from:output,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(x:0,y:0,z:0),
                sourceSize:MTLSize(width:width,height:height,depth:1),to:readbackBuffer,destinationOffset:0,
                destinationBytesPerRow:256,destinationBytesPerImage:256*height)
            blit.endEncoding()
            command.commit();command.waitUntilCompleted()
            check(command.status == .completed,"Actual GPU command failed")
            let bytes=readbackBuffer.contents().bindMemory(to:UInt8.self,capacity:256*height)
            let result=(0..<height).flatMap{y in (0..<(width*4)).map{x in bytes[y*256+x]}}
            for i in 0..<pixels.count {
                let channel=i%4
                let expected:Int
                if channel==3 {expected=255}
                else {
                    // Render-target byte rounding occurs after each additive
                    // pass, and each reads the original source pixel.
                    let c=2-channel
                    let a=min(255,Int((Float(pixels[i])*(1+first[c]*first.w)).rounded()))
                    expected=min(255,Int((Float(a)+Float(pixels[i])*second[c]*second.w).rounded()))
                }
                check(abs(Int(result[i])-expected)<=1,"Original two-pass pixel mismatch at \(i): \(result[i]) != \(expected)")
            }
        }
        let a=owner.target(for:output)!,b=owner.target(for:output)!
        check(a === b,"Unchanged drawable must reuse GPU scene storage")
        check(a !== output && a.usage.contains(.renderTarget) && a.usage.contains(.shaderRead),"Scene feedback must use distinct renderable source")
        descriptor.width=3;descriptor.height=2
        let resized=device.makeTexture(descriptor:descriptor)!,c=owner.target(for:resized)!
        check(c.width==3 && c.height==2 && c !== a,"Drawable resizing must replace only the offscreen target")
        print("PASS: \(checks) actual two-pass Metal pixels, alpha, orientation, original-source feedback and resize checks on \(device.name)")
    }
}
