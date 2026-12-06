// SPDX-License-Identifier: AGPL-3.0-only
#include <metal_stdlib>
using namespace metal;
struct NativeShadowSkin { float4 point; uint4 bones; float4 weights; };
struct NativeShadowPosition { float4 position [[position]]; };
vertex NativeShadowPosition nativeCharacterShadowVertex(uint id [[vertex_id]],
    const device NativeShadowSkin* skin [[buffer(0)]],constant float4x4* palette [[buffer(1)]],
    constant float4x4& matrix [[buffer(2)]]) {
    const auto value = skin[id]; float4 point(0);
    for (uint slot=0;slot<4;++slot) if(value.weights[slot]>0) point += palette[value.bones[slot]]*value.point*value.weights[slot];
    return {matrix*float4(point.xyz,1)};
}
fragment float nativeCharacterShadowMask() { return 1; }
struct NativeShadowQuad { float4 position [[position]]; float2 uv; };
vertex NativeShadowQuad nativeCharacterShadowQuad(uint id [[vertex_id]]) {
    const float2 uv[6] = {{0,1},{1,1},{0,0},{1,1},{1,0},{0,0}};
    const float2 p = uv[id];
    return {float4(p.x*2-1,1-p.y*2,0,1),p};
}
fragment float nativeCharacterShadowFilter(NativeShadowQuad value [[stage_in]],
    texture2d<float> source [[texture(0)]],sampler filter [[sampler(0)]],constant float4& parameters [[buffer(0)]]) {
    const float amount = source.sample(filter,value.uv+parameters.xy).r;
    const float gradient = (128-floor(value.uv.y*parameters.w))/255.0f;
    return amount*(parameters.z>0.5f ? gradient : 1.0f);
}
