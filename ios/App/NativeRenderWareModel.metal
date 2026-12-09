// SPDX-License-Identifier: AGPL-3.0-only
#include <metal_stdlib>
using namespace metal;

struct NativeRWVertex {
    float3 position;
    float3 normal;
    float2 uv;
    uchar4 nightColor;
    float4 color;
};
struct NativeRWUniforms {
    float4x4 viewProjection;
    float4x4 model;
    float4x4 normalMatrix;
    float4 color;
    float4 lightDirectionAmbient;
    float4 settings;
    float4 textureBasis;
    float2 textureOffset;
    float nightShare;
    float alphaMaximum;
    float4 ambientColor;
    float4 extraDirections[6];
    float4 extraColors[6];
};
struct NativeRWOut {
    float4 position [[position]];
    float2 uv;
    float4 color;
    float3 normal;
    float depth;
    float3 worldPosition;
};
vertex NativeRWOut native_rw_model_vertex(uint index [[vertex_id]],
                                        const device NativeRWVertex *vertices [[buffer(0)]],
                                        constant NativeRWUniforms &u [[buffer(1)]]) {
    NativeRWVertex v = vertices[index];
    NativeRWOut out;
    const float4 world = u.model * float4(v.position, 1);
    out.position = u.viewProjection * world;
    out.worldPosition = world.xyz;
    out.depth = out.position.w;
    out.normal = (u.normalMatrix * float4(v.normal, 0)).xyz;
    out.uv = u.textureBasis.xy * v.uv.x + u.textureBasis.zw * v.uv.y + u.textureOffset;
    const float4 prelight = mix(v.color, float4(v.nightColor) / 255.0f, u.nightShare);
    out.color = (u.settings.z > 0.5f ? float4(1) : prelight) * u.color;
    return out;
}
static float4 nativeRWTexture(float2 uv, texture2d<float> image, sampler imageSampler,
                             constant NativeRWUniforms &u) {
    // No-map materials have no texture operation. A bound identity texture
    // alone is insufficient: a border sampler can turn it into zero outside
    // the image. The fallback binding still satisfies Metal's resource ABI.
    return u.settings.w > 0.5f ? image.sample(imageSampler, uv) : float4(1);
}
struct NativeRWHeadlight { float4 originRange; float4 axisPower; float4 occluder; };
struct NativeRWWorldEnvironment {
    float4 fogColor;
    float4 fogSettings;
    NativeRWHeadlight headlights[4];
};
static float nativeRWHeadlight(float3 point, float3 normal, bool hasNormal,
                               constant NativeRWHeadlight &lamp) {
    if (lamp.axisPower.w <= 0.0f) return 0.0f;
    const float3 fromLamp = point - lamp.originRange.xyz;
    const float squared = dot(fromLamp, fromLamp);
    const float range = lamp.originRange.w;
    if (squared <= 0.01f || squared >= range * range) return 0.0f;
    const float planeSide = dot(lamp.occluder.xyz, fromLamp) - lamp.occluder.w;
    const float visibility = smoothstep(-0.2f, -0.05f, planeSide);
    if (visibility <= 0.0f) return 0.0f;
    const float distance = sqrt(squared);
    const float3 ray = fromLamp / distance;
    const float cone = smoothstep(0.90f, 0.99f, dot(ray, lamp.axisPower.xyz));
    const float reach = (1.0f - smoothstep(range * 0.42f, range, distance)) * smoothstep(0.4f, 2.4f, distance);
    const float facing = hasNormal ? max(0.0f, dot(-ray, normal)) : 0.3f;
    return lamp.axisPower.w * cone * reach * sqrt(facing) * visibility;
}
static float4 nativeRWScene(NativeRWOut in, texture2d<float> image, sampler imageSampler,
                           constant NativeRWUniforms &u, constant NativeRWWorldEnvironment &scene) {
    const float4 texel = nativeRWTexture(in.uv, image, imageSampler, u);
    float4 color = texel * in.color;
    if (color.a < u.settings.y || color.a > u.alphaMaximum) discard_fragment();
    const float n2 = dot(in.normal, in.normal);
    const bool hasNormal = n2 > 1e-12f;
    const float3 normal = hasNormal ? in.normal * rsqrt(n2) : float3(0);
    const float l2 = dot(u.lightDirectionAmbient.xyz, u.lightDirectionAmbient.xyz);
    const float diffuse = l2 > 1e-12f
        ? max(0.0f, dot(normal, u.lightDirectionAmbient.xyz * rsqrt(l2))) : 0.0f;
    float3 lighting = u.ambientColor.rgb * u.lightDirectionAmbient.w + u.settings.x * diffuse;
    for (uint i = 0; i < 6; ++i) {
        const float3 direction = u.extraDirections[i].xyz;
        const float lengthSquared = dot(direction, direction);
        if (lengthSquared > 1e-12f) {
            lighting += u.extraColors[i].rgb * max(0.0f, dot(normal, direction * rsqrt(lengthSquared)));
        }
    }
    color.rgb *= max(float3(0), lighting);
    if (scene.headlights[0].axisPower.w > 0.0f) {
        float beam = 0.0f;
        for (uint i = 0; i < 4; ++i) {
            beam += nativeRWHeadlight(in.worldPosition, normal, hasNormal, scene.headlights[i]);
        }
        // Added light reflects from the surface texture before baked night
        // shading. The driving beam has a brighter pool on upward faces.
        const float3 albedo = texel.rgb * u.color.rgb;
        const float road = smoothstep(0.35f, 0.9f, normal.z);
        const float3 reflected = (0.075f + albedo * mix(0.50f, 0.90f, road)) * float3(1, 0.97f, 0.91f);
        color.rgb += reflected * min(beam * mix(1.0f, 2.5f, road), 2.6f);
    }
    float fog = scene.fogSettings.z * clamp((in.depth - scene.fogSettings.x) /
        max(1.0f, scene.fogSettings.y - scene.fogSettings.x), 0.0f, 1.0f);
    color.rgb = mix(color.rgb, scene.fogColor.rgb, fog);
    return color;
}

fragment float4 native_rw_model_fragment(NativeRWOut in [[stage_in]],
    texture2d<float> image [[texture(0)]], sampler imageSampler [[sampler(0)]],
    constant NativeRWUniforms &u [[buffer(1)]],
    constant NativeRWWorldEnvironment &scene [[buffer(4)]]) {
    return nativeRWScene(in, image, imageSampler, u, scene);
}

fragment float4 native_rw_ped_fragment(NativeRWOut in [[stage_in]],
    texture2d<float> image [[texture(0)]], sampler imageSampler [[sampler(0)]],
    constant NativeRWUniforms &u [[buffer(1)]],
    constant NativeRWWorldEnvironment &scene [[buffer(4)]]) {
    return nativeRWScene(in, image, imageSampler, u, scene);
}
