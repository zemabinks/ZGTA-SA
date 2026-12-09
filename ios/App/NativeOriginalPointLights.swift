// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd

/// Original 2DFX admission and object-light sampling. Registration order is
/// significant at the original 32-source and four/six-directional budgets.
enum NativeOriginalPointLights {
    enum Kind {case point,anti}
    struct Source {
        let kind: Kind
        let position: SIMD3<Float>
        let radius: Float
        var color: SIMD3<Float>
    }
    struct Directional {
        let direction: SIMD3<Float>
        let color: SIMD3<Float>
        var strength: Float {max(color.x,max(color.y,color.z))}
    }
    struct Lighting {
        var multiplier: Float = 1
        var dynamicBrightness: Float = 0
        var directions: [Directional] = []

        func applying(to base: NativeWorldEnvironment.ModelLighting) -> NativeWorldEnvironment.ModelLighting {
            var result=base
            result.ambient *= multiplier
            result.diffuse *= multiplier
            result.extraLights=directions.map { (direction:$0.direction,color:$0.color) }
            return result
        }
    }
    struct Frame {
        let camera: SIMD3<Float>
        private(set) var sources: [Source] = []

        @discardableResult
        mutating func register(_ input: Source) -> Bool {
            guard sources.count<32,finite(camera),finite(input.position),finite(input.color),
                  input.radius.isFinite,input.radius>0 else{return false}
            let limit=input.radius+15,delta=input.position-camera
            guard limit.isFinite,abs(delta.x)<limit,abs(delta.y)<limit,abs(delta.z)<limit else{return false}
            let distance=simd_length(delta)
            guard distance.isFinite,distance<limit else{return false}
            let fade=distance<limit*0.75 ? 1:1-(distance/limit-0.75)*4
            var source=input;source.color *= fade
            sources.append(source)
            return true
        }

        func lighting(at point: SIMD3<Float>, interior: Bool) -> Lighting {
            var result=Lighting()
            guard finite(point) else{return result}
            let budget=interior ? 6:4
            for source in sources {
                let delta=source.position-point,radius=source.radius
                guard abs(delta.x)<radius,abs(delta.y)<radius,abs(delta.z)<radius else{continue}
                let distance=simd_length(delta)
                guard distance.isFinite,distance<radius else{continue}
                let ratio=distance/radius
                if source.kind == .anti {result.multiplier *= ratio;continue}
                result.dynamicBrightness += (1-ratio)*(source.color.x+source.color.y+source.color.z)/3
                guard distance>0 else{continue}
                let intensity=ratio<0.5 ? 1:1-(ratio-0.5)*2
                guard intensity>0 else{continue}
                let light=Directional(direction:delta/distance,color:source.color*intensity)
                if result.directions.count<budget {result.directions.append(light);continue}
                var candidate: Int?
                var strength=light.strength
                for index in result.directions.indices where strength>result.directions[index].strength {
                    candidate=index;strength=result.directions[index].strength
                }
                // Qualified PC735840 starts with slot-1 and searches only
                // the active four/six slots. A weaker light is discarded.
                if let candidate {result.directions[candidate]=light}
            }
            return result
        }
    }

    struct Context {
        var milliseconds: UInt32
        var night: Float
        var rain: Float = 0
        var wetRoads: Float = 0
        var seed: UInt16 = 0
        var camera: SIMD3<Float> = .zero
        var spriteBrightness: Float = 10
        var frameCounter: UInt32 = 0
        var randomNumber: UInt32 = 0
        var visible = true
        var upright = true
        var damaged = false
        var trainCrossing = false
        var bridgeFlashing = false
    }

    static func source(_ light: NativeRenderWareDFF.Light, transform: simd_float4x4,
                       entityOrigin: SIMD3<Float>, context: Context,
                       entityTransform: simd_float4x4? = nil) -> Source? {
        guard context.visible,context.upright,!context.damaged,finite(entityOrigin),
              finite(context.camera),context.spriteBrightness.isFinite,
              let data=light.configuration,data.pointRange.isFinite,data.pointRange>0,
              let amount=activation(data,origin:entityOrigin,context:context) else{return nil}
        let point=transform*SIMD4(light.position,1)
        guard (0..<4).allSatisfy({point[$0].isFinite}),abs(point.w-1)<0.00001 else{return nil}
        if data.flags&0x800 != 0 {
            let offset=SIMD3<Float>(Float(data.directionOffset.x),Float(data.directionOffset.y),Float(data.directionOffset.z))
            let direction=(entityTransform ?? transform)*SIMD4(offset,0)
            guard (0..<3).allSatisfy({direction[$0].isFinite}),
                  simd_dot(SIMD3(direction.x,direction.y,direction.z),context.camera-SIMD3(point.x,point.y,point.z))>=0 else{return nil}
        }
        let seed=UInt32(context.seed ^ seedOffsets[data.effectIndex%8])
        var brightness=amount
        if data.flags&0x80 != 0 {brightness *= 1-Float(context.randomNumber%32)*0.012}
        let clock=context.frameCounter &+ seed
        if data.flags&0x200 != 0 && clock&3 != 0 {brightness=0}
        if data.flags&0x1000 != 0 && clock&0x3f != 0 {brightness *= clock&0x3f==1 ? 0.5:0}
        brightness *= context.spriteBrightness/10
        let color=SIMD3(Float(light.color.x),Float(light.color.y),Float(light.color.z))
        let kind: Kind=light.color.x==0 && light.color.y==0 && light.color.z==0 ? .anti:.point
        return .init(kind:kind,position:SIMD3(point.x,point.y,point.z),radius:data.pointRange,color:color*(brightness/256))
    }

    static func activation(_ data: NativeRenderWareDFF.Light.Configuration,
                           origin: SIMD3<Float>, context: Context) -> Float? {
        guard finite(origin),context.night.isFinite,context.rain.isFinite,context.wetRoads.isFinite,
              (0...255).contains(data.effectIndex) else{return nil}
        let night=max(0,min(1,context.night)),rain=max(0,min(1,context.rain))
        let day=data.flags&0x20 != 0,dark=data.flags&0x40 != 0
        let admitted=(day && dark)||(day && night<1)||(dark && night>0)
        guard admitted || (data.flashMode==2 && context.wetRoads>0.5) else{return nil}
        var fade: Float=1
        if !(day && dark) {
            if day && night<1 {fade=1-night}
            else if dark && night>0 {fade=night}
        }
        let seed=UInt32(context.seed ^ seedOffsets[data.effectIndex%8]),time=context.milliseconds
        switch data.flashMode {
        case 0:return fade
        case 1,2:
            return ((time^seed)&0x60 != 0 || (seed^(time/4096))&3 != 0) ? fade:nil
        case 3,4,5:
            let shift=UInt32(data.flashMode-3)
            let clock=time &+ UInt32(data.effectIndex)*(128<<shift)
            return clock&(0x200<<shift) != 0 ? fade:nil
        case 6:
            if UInt8(truncatingIfNeeded:seed)>0x10 {return fade}
            return ((time^(seed*8))&0x60 != 0 || (seed^(time/4096))&3 != 0) ? fade:nil
        case 7:return nil // Traffic aspects have their own controller.
        case 8:
            guard context.trainCrossing,data.effectIndex<4 else{return nil}
            let on=(time&0x400 != 0) != (data.effectIndex&1 != 0)
            return on ? fade:nil
        case 9:return context.bridgeFlashing && time&0x1ff<0x3c ? fade:nil
        case 10:return rain>0.0001 ? fade*rain:nil
        case 11...13:
            // The owned PC uses signed accumulated coordinate conversions,
            // signed remainder, then9*remainder/10000. Do not copy the public
            // reconstruction's9*(remainder/10000), which loses every bucket.
            var clock=Int32(bitPattern:time &+ UInt32(data.flashMode-11)*3333)
            guard let x=coordinate(clock,origin.x,20),let y=coordinate(x,origin.y,10) else{return nil}
            clock=y
            let phase=clock%10000,bin=(phase*9)/10000
            guard (0...3).contains(bin) else{return nil}
            // Owned file constant0x872538 is Float(1/1111), not0.0009.
            let edge=Float(phase-bin*1111)*(1.0/1111)
            if bin==0 {return fade*edge}
            if bin==3 {return fade*(1-edge)}
            return fade
        default:return nil
        }
    }

    private static func coordinate(_ clock: Int32,_ position: Float,_ scale: Float) -> Int32? {
        let accumulated=Double(clock)+Double(position)*Double(scale)
        guard accumulated.isFinite,accumulated>=Double(Int64.min),accumulated<Double(Int64.max) else{return nil}
        return Int32(truncatingIfNeeded:Int64(accumulated))
    }
    private static func finite(_ value: SIMD3<Float>) -> Bool {(0..<3).allSatisfy{value[$0].isFinite}}
    private static let seedOffsets: [UInt16]=[0,27034,43861,52326,64495,38437,21930,39117]
}
