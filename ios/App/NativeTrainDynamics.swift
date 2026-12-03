import Foundation
import simd

/// Original91584 rail samples retain its Float32 point/cumulative-distance
/// storage, while the train's control and pose calculations remain Double.
final class NativeTrainTracks {
    typealias V=SIMD3<Double>
    struct Line {
        let tram: Bool
        let points: [V]
        let from: [Double]
        let total: Double
        let closed: Bool
        let stations: Set<Int>
        var segmentCount: Int { from.count - 1 }
    }
    struct Nearest { let line:Int;let node:Int;let distance:Double;let away:Double;let way:V }
    let lines:[Line]
    private let usesOriginalRoutes: Bool
    init?(data:Data) {
        guard let document=try? JSONSerialization.jsonObject(with:data) as? [String:Any],let rows=document["lines"] as? [[String:Any]] else { return nil }
        var lines:[Line]=[]
        for row in rows {
            guard let values=row["points"] as? [Double],values.count>=6,values.count%3==0,values.allSatisfy(\.isFinite) else { return nil }
            let points: [V] = stride(from: 0, to: values.count, by: 3).map { index in
                let x = Double(Float(values[index]))
                let y = Double(Float(values[index + 2]))
                let z = Double(Float(-values[index + 1]))
                return V(x, y, z)
            }
            guard let line = Self.makeLine(points: points, tram: row["tram"] as? Bool ?? false,
                                          closed: true, stations: []) else { return nil }
            lines.append(line)
        }
        guard !lines.isEmpty else { return nil };self.lines=lines
        usesOriginalRoutes = false
    }
    // Original PC track order keeps the main rail and San Fierro tram loops
    // ahead of the two branches. Branch endpoints are not connected by rails.
    static let originalPaths = ["data/paths/tracks.dat", "data/paths/tracks3.dat",
                                "data/paths/tracks2.dat", "data/paths/tracks4.dat"]
    static let maximumTrackBytes = 128 << 10

    init(original files: [Data]) throws {
        let invalid = CocoaError(.fileReadCorruptFile)
        guard files.count == Self.originalPaths.count else { throw invalid }
        usesOriginalRoutes = true
        lines = try files.enumerated().map { index, data in
            guard (1...Self.maximumTrackBytes).contains(data.count), !data.contains(0),
                  let text = String(data: data, encoding: .ascii) else { throw invalid }
            let rows = text.split(whereSeparator: \.isNewline).map { $0.split(whereSeparator: \.isWhitespace) }.filter { !$0.isEmpty }
            guard rows.first?.count == 1, let first = rows.first?.first, let size = Int(first),
                  (2...16_384).contains(size), rows.count == size + 1 else { throw invalid }
            var points: [V] = []
            var stations = Set<Int>()
            for row in rows.dropFirst() {
                guard row.count == 4, let x = Float(row[0]), let y = Float(row[1]), let z = Float(row[2]),
                      [x,y,z].allSatisfy({ (-6000...6000).contains($0) }),
                      let marker = Int(row[3]), (0...1).contains(marker) else { throw invalid }
                if marker == 1 { stations.insert(points.count) }
                points.append(V(Double(x), Double(z), Double(-y)))
            }
            guard let line = Self.makeLine(points: points, tram: index == 1, closed: index < 2, stations: stations) else {
                throw invalid
            }
            return line
        }
    }

    private static func makeLine(points: [V], tram: Bool, closed: Bool, stations: Set<Int>) -> Line? {
        let count = points.count
        let segmentCount = closed ? count : count - 1
        var from = [Double](repeating: 0, count: segmentCount + 1)
        for index in 0..<segmentCount {
            let difference = points[(index + 1) % count] - points[index]
            from[index + 1] = Double(Float(from[index] + hypot3(difference)))
        }
        guard let total = from.last, total.isFinite, total > 0 else { return nil }
        return Line(tram: tram, points: points, from: from, total: total, closed: closed, stations: stations)
    }
    private static func hypot3(_ v:V)->Double {
        let scale=max(abs(v.x),max(abs(v.y),abs(v.z)));if scale==0 { return 0 }
        var sum=0.0,compensation=0.0
        for component in [v.x,v.y,v.z] {
            let fraction=abs(component)/scale,term=fraction*fraction-compensation,total=sum+term
            compensation=(total-sum)-term;sum=total
        }
        return sqrt(sum)*scale
    }
    func lineIndex(model:Int)->Int? { model==449 ? lines.firstIndex(where:{$0.tram}):0 }
    func nearestRoute(model: Int, position: V) -> Nearest? {
        guard let first = lineIndex(model: model) else { return nil }
        let candidates = usesOriginalRoutes && model != 449 ? lines.indices.filter { !lines[$0].tram } : [first]
        return candidates.compactMap { index in
            var node: Int?
            return nearest(on: index, position: position, node: &node)
        }.min { $0.away < $1.away }
    }
    func sample(line:Int,distance:Double,node:inout Int?)->V {
        let track=lines[line],count=track.segmentCount
        let wrapped = track.closed
            ? ((distance.truncatingRemainder(dividingBy:track.total))+track.total).truncatingRemainder(dividingBy:track.total)
            : min(track.total, max(0, distance))
        var at = node.flatMap { (0..<count).contains($0) ? $0 : nil } ?? min(count-1,Int(floor(wrapped/track.total*Double(count))))
        for _ in 0..<count {
            if track.from[at]<=wrapped && wrapped<=track.from[at+1] { break }
            at=(at+(wrapped<track.from[at] ? count-1:1))%count
        }
        node=at
        let share=(wrapped-track.from[at])/max(0.000001,track.from[at+1]-track.from[at])
        return track.points[at]+(track.points[(at+1)%track.points.count]-track.points[at])*share
    }
    func nearest(on line: Int, position: V, node: inout Int?) -> Nearest? {
        let track=lines[line],count=track.segmentCount
        func search(start:Int,amount:Int)->Nearest? {
            var best:Nearest?
            for offset in 0..<amount {
                let at=(((start+offset)%count)+count)%count,next=(at+1)%track.points.count
                let a=track.points[at],difference=track.points[next]-a,length=simd_length(difference)
                if length<0.000001 { continue }
                let share=min(1,max(0,simd_dot(position-a,difference)/(length*length)))
                let point=a+difference*share,away=simd_length(point-position)
                if best==nil || away<best!.away { best=Nearest(line:line,node:at,distance:track.from[at]+share*length,away:away,way:difference*(1/length)) }
            }
            return best
        }
        var result:Nearest?
        if let node, (0..<count).contains(node), count > 25 {
            let start = track.closed ? node - 12 : max(0, min(node - 12, count - 25))
            if let nearby = search(start: start, amount: 25), nearby.away <= 6 { result = nearby }
        }
        if result==nil { result=search(start:0,amount:count) }
        if let result { node=result.node };return result
    }
}

/// Original91584 train motor: rail-constrained velocity kinematics, including
/// original acceleration/braking, reverse, chord pose and coupled carriages.
final class NativeTrainDynamics {
    typealias V=SIMD3<Double>
    struct Configuration:Equatable {
        let model:Int;let origin:Double;let lower:Double;let minimum:V;let maximum:V
        var carriages:[Int]=[]
    }
    struct Pose { let position:V;let rotation:simd_quatd }
    /// Opaque geometric state for ownership transfer. Reprojecting a body's
    /// chord centre onto a curve loses its original front/rear rail distance.
    /// Speed retains the existing fresh-driver policy; this carries no input.
    struct RailPosition {
        fileprivate let configuration:Configuration,tracks:NativeTrainTracks
        fileprivate let line:Int,direction:Double,distance:Double,consistLength:Double
    }
    struct Output { let pose:Pose;let target:Pose;let linearVelocity:V;let angularVelocity:V }
    private final class PoseCache { var front:Int?;var rear:Int? }
    let configuration:Configuration
    let tracks:NativeTrainTracks
    let direction:Double
    let line:Int
    private let cache=PoseCache()
    private var carriageCaches:[PoseCache]=[]
    private var carriageNode:Int?
    private var distance:Double
    private var normalizedSpeed=0.0
    private let back:Double,front:Double,weight:Double
    private let consistLength: Double
    private(set) var initial=Pose(position:.zero,rotation:simd_quatd(ix:0,iy:0,iz:0,r:1))
    var speed:Double { 50*normalizedSpeed }
    var railPosition:RailPosition {
        .init(configuration:configuration,tracks:tracks,line:line,direction:direction,distance:distance,consistLength:consistLength)
    }
    init?(configuration:Configuration,tracks:NativeTrainTracks,position:V,heading:Double,
          following: [Configuration] = [],railPosition:RailPosition?=nil) {
        let clearance = following.reduce(0) { $0 + ($1.maximum.y - $1.minimum.y) + 0.6 }
        let length=configuration.maximum.y-configuration.minimum.y+clearance
        let saved=railPosition.flatMap {
            $0.configuration==configuration && $0.tracks === tracks && $0.consistLength==length ? $0:nil
        }
        let nearest=saved == nil ? tracks.nearestRoute(model:configuration.model,position:position):nil
        guard saved != nil || nearest != nil else{return nil}
        self.configuration=configuration;self.tracks=tracks;line=saved?.line ?? nearest!.line
        back = -configuration.minimum.y;front=configuration.maximum.y
        consistLength = back + front + clearance
        guard back + front > 0, clearance.isFinite, clearance >= 0,
              tracks.lines[line].closed || tracks.lines[line].total >= consistLength else { return nil }
        direction = saved?.direction ?? (-nearest!.way.x*sin(heading)-nearest!.way.z*cos(heading)>=0 ? 1:-1)
        distance=saved?.distance ?? (nearest!.distance+direction*front)
        weight=3+Double(configuration.carriages.count)
        distance = railDistance(distance, length: consistLength, direction: direction)
        initial=pose(at:distance,configuration:configuration,cache:cache)
    }
    private func railDistance(_ distance: Double, length: Double, direction: Double) -> Double {
        let track = tracks.lines[line]
        guard !track.closed else { return distance }
        return direction > 0 ? min(track.total, max(length, distance))
                             : max(0, min(track.total - length, distance))
    }
    private static func normalized(_ v:V)->V { let length=simd_length(v);return length>0 ? v*(1/length):v }
    private static func rotation(right:V,up:V,back:V)->simd_quatd {
        let m11=right.x,m12=up.x,m13=back.x,m21=right.y,m22=up.y,m23=back.y,m31=right.z,m32=up.z,m33=back.z
        let trace=m11+m22+m33
        let x:Double,y:Double,z:Double,w:Double
        if trace>0 {
            let scale=0.5/sqrt(trace+1);w=0.25/scale;x=(m32-m23)*scale;y=(m13-m31)*scale;z=(m21-m12)*scale
        } else if m11>m22 && m11>m33 {
            let scale=2*sqrt(1+m11-m22-m33);w=(m32-m23)/scale;x=0.25*scale;y=(m12+m21)/scale;z=(m13+m31)/scale
        } else if m22>m33 {
            let scale=2*sqrt(1+m22-m11-m33);w=(m13-m31)/scale;x=(m12+m21)/scale;y=0.25*scale;z=(m23+m32)/scale
        } else {
            let scale=2*sqrt(1+m33-m11-m22);w=(m21-m12)/scale;x=(m13+m31)/scale;y=(m23+m32)/scale;z=0.25*scale
        }
        return simd_quatd(ix:x,iy:y,iz:z,r:w)
    }
    private func pose(at distance:Double,configuration:Configuration,cache:PoseCache,direction suppliedDirection:Double? = nil)->Pose {
        let direction=suppliedDirection ?? self.direction
        let rearExtent = -configuration.minimum.y,frontExtent=configuration.maximum.y
        let distance = railDistance(distance, length: rearExtent + frontExtent, direction: direction)
        let head=tracks.sample(line:line,distance:distance,node:&cache.front)
        if cache.rear==nil { cache.rear=cache.front }
        let tail=tracks.sample(line:line,distance:distance-direction*(rearExtent+frontExtent),node:&cache.rear)
        let backward=Self.normalized(tail-head),right=Self.normalized(simd_cross(V(0,1,0),backward)),up=simd_cross(backward,right)
        let height=configuration.lower-configuration.minimum.z-configuration.origin
        return Pose(position:tail+backward*(-rearExtent)+up*height,rotation:Self.rotation(right:right,up:up,back:backward))
    }
    /// Original91584.wY places every carriage from the locomotive's current
    /// Float32 Rapier pose, retaining its independent nearest-node cache.
    func carriages(body:Pose,configurations:[Configuration])->[Pose] {
        guard !configurations.isEmpty,
              let nearest=tracks.nearest(on:line,position:body.position,node:&carriageNode) else { return [] }
        while carriageCaches.count<configurations.count { carriageCaches.append(PoseCache()) }
        let direction=simd_dot(body.rotation.act(V(0,0,-1)),nearest.way)>=0 ? 1.0:-1.0
        var distance=nearest.distance+direction*configuration.maximum.y
        var length=configuration.maximum.y-configuration.minimum.y
        var result: [Pose] = []
        for (index,configuration) in configurations.enumerated() {
            distance -= direction*(length+0.6)
            length=configuration.maximum.y-configuration.minimum.y
            let track = tracks.lines[line]
            if !track.closed, abs(railDistance(distance, length: length, direction: direction) - distance) > 0.025 { break }
            result.append(pose(at:distance,configuration:configuration,cache:carriageCaches[index],direction:direction))
        }
        return result
    }
    func step(delta:Double,throttle:Double,handbrake:Bool,engineRunning:Bool=true)->Output {
        let ticks=50*delta,input=min(1,max(-1,throttle)),accelerate=max(0,input),braking=max(0,-input)
        var drive=accelerate-braking,brake=0.0
        if abs(normalizedSpeed)>=0.001 || !engineRunning && normalizedSpeed != 0 {
            if normalizedSpeed>0 { drive=accelerate;brake=braking }
            else { drive = -braking;brake=accelerate }
        }
        // The signed pedal also brakes a train moving in the opposite direction.
        // Cut drive after resolving it, so engine OFF never cuts the service brake.
        if !engineRunning { drive=0 }
        if handbrake { drive=0;brake=1 }
        normalizedSpeed += drive*ticks*0.002/weight
        if brake != 0 {
            let change=brake*ticks*0.006/weight
            normalizedSpeed=abs(normalizedSpeed)>=change ? normalizedSpeed-(normalizedSpeed<0 ? -change:change):0
        }
        normalizedSpeed=min(1,max(-1,normalizedSpeed*pow(0.99975,ticks)))
        let current=pose(at:distance,configuration:configuration,cache:cache)
        let intended = distance + direction * normalizedSpeed * ticks
        distance = railDistance(intended, length: consistLength, direction: direction)
        if distance != intended { normalizedSpeed = 0 }
        let next=pose(at:distance,configuration:configuration,cache:cache)
        let linear=(next.position-current.position)*(1/delta),a=next.rotation,b=current.rotation.conjugate
        var difference=simd_quatd(ix:a.imag.x*b.real+a.real*b.imag.x+a.imag.y*b.imag.z-a.imag.z*b.imag.y,
            iy:a.imag.y*b.real+a.real*b.imag.y+a.imag.z*b.imag.x-a.imag.x*b.imag.z,
            iz:a.imag.z*b.real+a.real*b.imag.z+a.imag.x*b.imag.y-a.imag.y*b.imag.x,
            r:a.real*b.real-a.imag.x*b.imag.x-a.imag.y*b.imag.y-a.imag.z*b.imag.z)
        if difference.real<0 { difference=simd_quatd(vector:-difference.vector) }
        let angle=2*acos(min(1,difference.real)),sine=sqrt(max(0,1-difference.real*difference.real))
        let scale=sine>0.000001 ? angle/sine/delta:0
        return Output(pose:current,target:next,linearVelocity:linear,angularVelocity:difference.imag*scale)
    }
}
