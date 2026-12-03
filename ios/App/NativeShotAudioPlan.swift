// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Positioned weapon sounds use one spatial body layer. The local stereo
/// pair and delayed local reload tail remain the existing local-shot path.
enum NativeShotAudioPlan {
    static func spatial(_ row:[Double],random:()->Double={Double.random(in:0..<1)})->NativeVehicleAudioDynamics.Plan? {
        guard row.count>=8,row.allSatisfy(\.isFinite),row[5]>0 else{return nil}
        let pitch=row[5],spread=pitch*(0.98+0.04*random()),level=pow(10,row[6]/20)
        guard level.isFinite else{return nil}
        var layers:[NativeVehicleAudioDynamics.Layer]=[]
        func layer(_ name:String,_ sample:Double,_ rate:Double,_ gain:Double) {
            guard let sample=Int(exactly:sample),sample>=0,rate.isFinite,rate>0,gain.isFinite else{return}
            layers.append(.init(name:name,sound:"143_\(sample)",rate:rate,gain:gain))
        }
        layer("attack",row[0],pitch,0.45*level)
        layer("body",row[1],pitch,0.8*level)
        layer("space",row[2],spread,level)
        if row[4]>=0 {layer("tail",row[4],row[7]*(random()<0.5 ? 1:1.18921),0.3*level)}
        return .init(layers:layers)
    }
}

/// Original minigun sample roles and event lifetime. Mixer levels retain the
/// existing native local-shot balance; matched retail mixes remain unverified.
struct NativeMinigunAudioTask {
    enum Mode { case inactive, spinning, firing }
    struct Layer {
        let id: String, sample: String
        let rate: Float, gain: Float, pan: Float
    }
    struct Frame { let layers: [Layer]; let stop: Bool }
    private var clock = 0.0
    private var lastEvent: Double?
    private var mode = Mode.inactive
    private var pendingShot = false
    private var mainRate: Float = 1
    private var tailLeft: Float = 1, tailRight: Float = 1.1892101
    private var tailDB: Double?
    private var lastLayers: [Layer] = []

    mutating func acceptedShot() { pendingShot = true }
    mutating func reset() { self = NativeMinigunAudioTask() }

    mutating func update(delta: Double, input: Mode,
                         random: () -> Double = { Double.random(in: 0..<1) }) -> Frame {
        guard delta.isFinite, delta >= 0, delta <= 0.25 else {
            return Frame(layers: lastLayers, stop: false)
        }
        clock += delta
        // The accepted event retains its weapon after inventory consumption
        // can select unarmed. It must not depend on the new selection.
        let event = pendingShot ? Mode.firing : input
        pendingShot = false
        var stopping = false
        if event != .inactive {
            if event == .firing {
                if mode != .firing {
                    let value = random()
                    mainRate = Float(0.98 + 0.04 * (value.isFinite ? min(1,max(0,value)) : 0.5))
                    let swap = random() < 0.5
                    tailLeft = swap ? 1.1892101 : 1
                    tailRight = swap ? 1 : 1.1892101
                }
                tailDB = -20
            }
            mode = event; lastEvent = clock
        } else if let lastEvent, clock - lastEvent > 0.3 + 1e-9, mode != .inactive {
            mode = .inactive; stopping = true
        }
        if mode != .firing, let value = tailDB {
            // The source fades 1.5 dB per update. Use admitted nominal 30 Hz
            // time instead of the display callback count.
            let next = value - 45 * delta
            tailDB = next <= -30 ? nil : next
        }
        var layers: [Layer] = []
        func add(_ id: String, _ sample: Int, _ rate: Float, _ gain: Float, _ pan: Float = 0) {
            layers.append(Layer(id: id, sample: "143_\(sample)", rate: rate, gain: gain, pan: pan))
        }
        if mode == .firing {
            add("dry",15,1,0.45); add("sub",16,1,0.8)
            add("left",11,mainRate,0.75,-0.6); add("right",12,mainRate,0.75,0.6)
        } else if mode == .spinning { add("spin",14,1,0.8) }
        if let value = tailDB {
            let gain = Float(0.3 * pow(10,(value + 20)/20))
            add("tailLeft",13,tailLeft,gain,-0.6); add("tailRight",13,tailRight,gain,0.6)
        }
        lastLayers = layers
        return Frame(layers: layers, stop: stopping)
    }
}
