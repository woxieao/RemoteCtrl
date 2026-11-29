#include <metal_stdlib>
using namespace metal;

struct ViewportUniforms {
    float4 uvRect;      // (originX, originY, width, height) in normalized [0, 1]
    float4 cursorRect;  // (originX, originY, width, height) in view NDC [0, 1]
    uint hasCursor;
    uint padding0;
    uint padding1;
    uint padding2;
};

struct VertexOut {
    float4 position [[position]];
    float2 viewUV;
    float2 desktopUV;
};

vertex VertexOut viewportVertexShader(
    uint vertexID [[vertex_id]],
    constant ViewportUniforms &uniforms [[buffer(0)]]
) {
    constexpr float2 positions[4] = {
        float2(-1.0,  1.0),
        float2(-1.0, -1.0),
        float2( 1.0,  1.0),
        float2( 1.0, -1.0)
    };
    constexpr float2 uvs[4] = {
        float2(0.0, 0.0),
        float2(0.0, 1.0),
        float2(1.0, 0.0),
        float2(1.0, 1.0)
    };

    VertexOut out;
    out.position = float4(positions[vertexID], 0.0, 1.0);
    out.viewUV = uvs[vertexID];
    out.desktopUV = uniforms.uvRect.xy + uvs[vertexID] * uniforms.uvRect.zw;
    return out;
}

fragment float4 viewportFragmentShader(
    VertexOut in [[stage_in]],
    texture2d<float> desktopTex [[texture(0)]],
    texture2d<float> cursorTex [[texture(1)]],
    constant ViewportUniforms &uniforms [[buffer(0)]]
) {
    constexpr sampler linearSampler(mag_filter::linear, min_filter::linear, address::clamp_to_edge);

    float4 color = float4(0.04, 0.04, 0.06, 1.0);
    if (in.desktopUV.x >= 0.0 && in.desktopUV.x <= 1.0 &&
        in.desktopUV.y >= 0.0 && in.desktopUV.y <= 1.0) {
        color = desktopTex.sample(linearSampler, in.desktopUV);
        color.a = 1.0;
    }

    if (uniforms.hasCursor != 0) {
        float2 rel = (in.viewUV - uniforms.cursorRect.xy) / max(uniforms.cursorRect.zw, float2(1e-5));
        if (rel.x >= 0.0 && rel.x <= 1.0 && rel.y >= 0.0 && rel.y <= 1.0) {
            float4 cur = cursorTex.sample(linearSampler, rel);
            color.rgb = mix(color.rgb, cur.rgb, cur.a);
        }
    }

    return color;
}

// Compute shader for 1/4 downsampled frame diff bounding box detection
struct DiffBounds {
    atomic_uint minX;
    atomic_uint minY;
    atomic_uint maxX;
    atomic_uint maxY;
    atomic_uint changedCount;
};

kernel void frameDiffKernel(
    texture2d<float, access::read> prevTex [[texture(0)]],
    texture2d<float, access::read> currTex [[texture(1)]],
    device DiffBounds &bounds [[buffer(0)]],
    constant uint &stride [[buffer(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint2 px = gid * stride;
    if (px.x >= currTex.get_width() || px.y >= currTex.get_height()) {
        return;
    }

    float4 a = prevTex.read(px);
    float4 b = currTex.read(px);
    float3 delta = abs(a.rgb - b.rgb);
    float diff = max(delta.r, max(delta.g, delta.b));

    if (diff > 0.06) {
        atomic_fetch_min_explicit(&bounds.minX, px.x, memory_order_relaxed);
        atomic_fetch_min_explicit(&bounds.minY, px.y, memory_order_relaxed);
        atomic_fetch_max_explicit(&bounds.maxX, px.x, memory_order_relaxed);
        atomic_fetch_max_explicit(&bounds.maxY, px.y, memory_order_relaxed);
        atomic_fetch_add_explicit(&bounds.changedCount, 1u, memory_order_relaxed);
    }
}
