// SPDX-License-Identifier: AGPL-3.0-only
#include <metal_stdlib>
using namespace metal;
struct NativeSimpleShadowVertex {
    float3 position;
    float2 uv;
    float4 color;
};
struct NativeSimpleShadowFragment {
    float4 position [[position]];
    float2 uv;
    float4 color;
};
vertex NativeSimpleShadowFragment nativeSimpleShadowVertex(
    uint id [[vertex_id]], const device NativeSimpleShadowVertex* vertices [[buffer(0)]],
    constant float4x4& matrix [[buffer(1)]]) {
    const auto source = vertices[id];
    return {matrix*float4(source.position,1),source.uv,source.color};
}
fragment float4 nativeSimpleShadowFragment(NativeSimpleShadowFragment source [[stage_in]],
    texture2d<float> image [[texture(0)]], sampler filter [[sampler(0)]]) {
    return image.sample(filter,source.uv)*source.color;
}
fragment float4 nativeAnimatedGroundShadowFragment(NativeSimpleShadowFragment source [[stage_in]],
    texture2d<float> image [[texture(0)]], sampler filter [[sampler(0)]]) {
    return float4(image.sample(filter,source.uv).r*source.color.rgb,1);
}
