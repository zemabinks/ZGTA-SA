// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import simd
import Darwin

// Boundary spies only. The rig, paint decoder and selected encode/material
// functions are compiled from the application sources by the Python runner.
final class MTLRenderCommandEncoder {}
enum NativeWorldEnvironment {
    struct ModelLighting {var ambient:Float=1,diffuse:Float=0;var direction=SIMD3<Float>(0,0,1);var ambientColor=SIMD3<Float>(repeating:1);var extraLights:[(direction:SIMD3<Float>,color:SIMD3<Float>)]=[]}
}
enum NativeRenderWareDFF {
    struct Material {var color:SIMD4<UInt8>;var textureName:String?}
}
enum NativeRenderWareVehicle {
LITERAL_PAINT_SLOT
LITERAL_LIGHT_SLOT
}
struct OwnVehicleDrawSnapshot {var input:NativeVehicleRig.Input;var collisionLightingSamples:[UInt8?]=[]}
struct ParkedVehicleDrawSnapshot {var collisionLightingSamples:[UInt8?]=[]}
struct RemotePlayer {var vehicleHealth:Int}
struct RemoteVehicle {var health:Int}
enum NativeAmbientTrafficScene {struct Frame {}}
LITERAL_CONTEXT
enum NativeRenderWareModel {
    struct Pipelines {}
    struct Environment:Equatable {
        var fog=SIMD4<Float>(1,2,3,4),headlights=[1,2]
        mutating func setHeadlights(_ lamps:[Int]){headlights=lamps}
    }
    struct DrawOverrides {
        var transform=matrix_identity_float4x4
        var ambient:Float=1,diffuse:Float=0
        var lightDirection=SIMD3<Float>(0,0,1)
        var ambientColor=SIMD3<Float>(repeating:1)
        var extraLights:[(direction:SIMD3<Float>,color:SIMD3<Float>)]=[]
        var materialColorOverride:SIMD4<Float>?,textureOverride:Int?
        var ignoreVertexColor=false
    }
}
final class UploadedSpy {
    struct Draw {var instance:Int,part:Int}
    struct Instance {var geometry=0}
    struct Material {var source:NativeRenderWareDFF.Material}
    struct Part {var material:Int}
    struct Geometry {var materials:[Material],parts:[Part]}
    struct Plan {var draws:[Draw],instances:[Instance],geometries:[Geometry]}
    struct Submission {var state:NativeRenderWareModel.DrawOverrides;var environment:NativeRenderWareModel.Environment}
    let plan=Plan(draws:[.init(instance:0,part:0),.init(instance:0,part:1)],instances:[.init()],geometries:[
        .init(materials:[.init(source:.init(color:SIMD4(60,255,0,180),textureName:"authored_body")),
                         .init(source:.init(color:SIMD4(255,175,0,200),textureName:"vehiclelights128"))],
              parts:[.init(material:0),.init(material:1)])])
    var submissions:[Submission]=[]
    func encode(drawIndex:Int,encoder:MTLRenderCommandEncoder,pipelines:NativeRenderWareModel.Pipelines,
                viewProjection:simd_float4x4,modelTransform:simd_float4x4,
                overrides:NativeRenderWareModel.DrawOverrides,environment:NativeRenderWareModel.Environment)throws {
        submissions.append(.init(state:overrides,environment:environment))
    }
}
final class CarCarrier {
    struct Source {var paint:NativeVehiclePaint?;var modelID=411}
    let source:Source,car=UploadedSpy(),carDrawOrder=[0,1],litCarTexture:Int?=7
    var visible=true
    init(_ paint:NativeVehiclePaint){source=Source(paint:paint)}
    func drawPose(instance:Int,frame:NativeVehicleRig.Frame?)->(transform:simd_float4x4,visible:Bool){
        var transform=matrix_identity_float4x4;transform.columns.3=SIMD4(2,3,4,1)
        return(transform,visible)
    }
LITERAL_ENCODE
}
struct Section {let pipelines=NativeRenderWareModel.Pipelines()}
func render(_ originalCar:CarCarrier,context:VehicleDrawContext,carFrame:NativeVehicleRig.Frame?,
            modelLighting:NativeWorldEnvironment.ModelLighting,roadCarScene:NativeRenderWareModel.Environment)throws->Bool {
    let transform=matrix_identity_float4x4,matrix=matrix_identity_float4x4
    let encoder=MTLRenderCommandEncoder(),section=Section()
    // Isolate actual scorch/material dispatch. Original contact/weather
    // calculation has its own real-source data and Metal regressions.
    let carLighting=modelLighting
LITERAL_BINDING
}

@main enum VehicleScorchedSmoke {
    struct Failure:Error {var message:String}
    static var checks=0
    static func check(_ value:Bool,_ message:String)throws{checks+=1;if !value{throw Failure(message:message)}}
    static func near(_ a:Float,_ b:Float,_ message:String)throws{try check(a.isFinite && abs(a-b)<0.000001,message)}
    static func main(){
        do {
            let paint=NativeVehiclePaint(.init(version:1,vertexRGB:"neutral-paint-slot-rgb",palette:[[0,0,0],[214,39,66]],defaults:[1,0],colorVariants:[],customFlag:0x1000000,customLimit:0x2000000))!
            let node=NativeVehicleRig.Node(name:"authored",parent:-1,position:[0,0,0],rotation:[0,0,0,1],scale:[1,1,1],
                matrix:[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1],matrixAutoUpdate:false,visible:true,
                wheel:false,damaged:false,lowDetail:false,hub:nil,node:nil,extra:nil)
            let rig=NativeVehicleRig(originalCarID:411,nodes:[node],wheels:[],doors:[],frames:[])
            let owner=CarCarrier(paint),encoder=MTLRenderCommandEncoder()
            var state=NativeVehicleRig.State()
            for (name,burnt,opaque,missing,ambient,diffuse) in [
                ("day",false,false,false,Float(0.66),Float(0.42)),
                ("wreck-day",true,false,false,0.66,0.42),
                ("wreck-night-opaque",true,true,false,0.24,0.10),
                ("healthy-night",false,false,false,0.24,0.10),
                ("no-pose",false,false,true,0.66,0.42),
                ("wreck-no-pose",true,false,true,0.66,0.42),
            ] {
                var input=NativeVehicleRig.Input();input.scorched=burnt;input.lights=true;input.braking=true
                let raw=rig.pose(input,state:&state,delta:1/60.0)
                try check(raw.draws.isEmpty,"ISO rig fixture unexpectedly uses legacy draw packets")
                let frame:NativeVehicleRig.Frame?=missing ? nil:opaque ? raw.opaque:raw
                let scene=NativeRenderWareModel.Environment()
                owner.car.submissions=[]
                let context=VehicleDrawContext(source:.own(.init(input:input)),token:"authored",appearanceCode:"411.1.0.0.",roll:0,origin:0,exactTransform:nil,heldDoorID:nil)
                let submitted=try render(owner,context:context,carFrame:frame,
                    modelLighting:.init(ambient:ambient,diffuse:diffuse,direction:SIMD3(1,0,0),ambientColor:SIMD3(0.25,0.5,0.75),extraLights:[(direction:SIMD3(0,0,1),color:SIMD3(1,0,0))]),roadCarScene:scene)
                try check(submitted && owner.car.submissions.count==2,"ISO material draws missing")
                for (index,draw) in owner.car.submissions.enumerated(){
                    let lit=index==1 && !missing
                    try near(draw.state.ambient,burnt ? 0.18:lit ? 1:ambient,"scorched ambient not dispatched: "+name)
                    try near(draw.state.diffuse,burnt || lit ? 0:diffuse,"scorched directional light not disabled: "+name)
                    try check(draw.state.ambientColor==(burnt || lit ? SIMD3(repeating:1):SIMD3(0.25,0.5,0.75)),"scorch/lamp RGB override leaked: "+name)
                    try check(draw.state.extraLights.count==(burnt || lit ? 0:1),"generated point lights leaked into scorched or self-lit materials: "+name)
                    try check(draw.environment.headlights==(burnt ? []:scene.headlights),"scorched draw kept point-light additions: "+name)
                    try check(draw.environment.fog==scene.fog,"damage changed weather/fog")
                    try check(draw.state.transform.columns.3==SIMD4(2,3,4,1),"damage changed joint transform")
                    try near(draw.state.materialColorOverride!.w,Float(index==0 ? 180:200)/255,"damage changed material alpha")
                    if index==0 {try check(draw.state.materialColorOverride!.xyz==paint.encodedColor(slot:0,colors:paint.colors(code:"411.1.0.0.",model:411))!,"damage changed paint")}
                    try check(draw.state.textureOverride==(lit ? 7:nil),"damage changed source texture selection")
                }
                try check(scene.headlights==[1,2],"damage modified another entity's scene")
            }
            for (source,burnt) in [(VehicleDrawContext.Source.remote(.init(vehicleHealth:0)),true),
                                  (.remote(.init(vehicleHealth:500)),false),
                                  (.parked(.init(health:0),nil),true),(.parked(.init(health:1),nil),false),
                                  (.traffic(.init()),false),(.carriage(speed:0),false)] {
                owner.car.submissions=[]
                let context=VehicleDrawContext(source:source,token:"roles",appearanceCode:"411.1.0.0.",roll:0,origin:0,exactTransform:nil,heldDoorID:nil)
                _=try render(owner,context:context,carFrame:nil,modelLighting:.init(ambient:0.66,diffuse:0.42),roadCarScene:.init())
                try near(owner.car.submissions[0].state.ambient,burnt ? 0.18:0.66,"registered/compact scorch ownership changed")
            }
            owner.visible=false;owner.car.submissions=[]
            try check(try !owner.encode(appearance:"411",transform:matrix_identity_float4x4,matrix:matrix_identity_float4x4,encoder:encoder,pipelines:.init(),frame:nil),"hidden nodes submitted")
            try check(owner.car.submissions.isEmpty,"hidden node changed encoder state")
            print("{\"status\":\"PASS\",\"checks\":\(checks),\"actualRigAndLiteralISOOwner\":true,\"renderedAcceptance\":false}")
        }catch {
            let message=(error as? Failure)?.message ?? String(describing:error)
            let result:[String:Any]=["status":"FAIL","checks":checks,"failure":message]
            print(String(data:try! JSONSerialization.data(withJSONObject:result),encoding:.utf8)!);exit(1)
        }
    }
}

private extension SIMD4 where Scalar==Float {var xyz:SIMD3<Float>{SIMD3(x,y,z)}}
