// SPDX-License-Identifier: AGPL-3.0-only
#include <metal_stdlib>
using namespace metal;

struct NativeSceneColourRaster {
    float4 position [[position]];
};

vertex NativeSceneColourRaster nativeSceneColourVertex(uint id [[vertex_id]]) {
    float2 point=float2((id<<1)&2,id&2);
    return {float4(point*2.0-1.0,0.0,1.0)};
}

fragment float4 nativeSceneColourFragment(NativeSceneColourRaster in [[stage_in]],
    texture2d<float> scene [[texture(0)]],constant float4 &colour [[buffer(0)]]) {
    // Both passes sample the original scene at the same integer pixel. No
    // feedback from the first additive pass, filtering or gamma conversion.
    return scene.read(uint2(in.position.xy))*colour;
}
