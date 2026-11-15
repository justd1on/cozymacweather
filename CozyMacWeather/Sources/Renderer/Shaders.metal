#include <metal_stdlib>
using namespace metal;

// Must match `Instance` / `Uniforms` in Swift.
// a: pos.xy, size, rotation | b: stretch, alpha, phase, kind   (drifts: b.y / b.z = left / right top, 0…1)
struct Instance { float4 a; float4 b; };
struct Uniforms { float2 viewSize; float time; uint mode; };

// Instance kinds: 0…7 = WeatherMode.shaderID, plus accumulation layers.
constant uint kRain = 1, kSnowDrift = 8, kWaterFilm = 9;

struct VOut {
    float4 position [[position]];
    float2 uv;      // quad-local coords in [-1, 1]; x runs along the stretch axis
    float alpha;
    float phase;
    uint kind [[flat]];
};

vertex VOut particleVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                           const device Instance *instances [[buffer(0)]],
                           constant Uniforms &u [[buffer(1)]]) {
    Instance p = instances[iid];
    float2 c = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);
    float2 local = c * float2(p.a.z * p.b.x, p.a.z);
    float s = sin(p.a.w), co = cos(p.a.w);
    float2 world = p.a.xy + float2(local.x * co - local.y * s, local.x * s + local.y * co);

    VOut o;
    o.position = float4(world / u.viewSize * 2.0 - 1.0, 0.0, 1.0);
    o.uv = c;
    o.alpha = p.b.y;
    o.phase = p.b.z;
    o.kind = uint(p.b.w);
    return o;
}

// All outputs are premultiplied alpha. Returning alpha = 0 with non-zero rgb gives additive light.

static float4 snow(VOut in) {
    float d = length(in.uv);
    float a = smoothstep(1.0, 0.2, d) * in.alpha;
    // Cool grey rim keeps flakes visible over white windows, bright core reads on dark wallpapers.
    float3 col = mix(float3(0.72, 0.79, 0.90), float3(1.0), smoothstep(0.85, 0.15, d));
    return float4(col * a, a);
}

static float4 rain(VOut in) {
    float body = smoothstep(1.0, 0.0, abs(in.uv.y)) * smoothstep(1.0, 0.75, abs(in.uv.x));
    float tail = smoothstep(-1.0, 0.8, in.uv.x); // brightest at the leading edge
    float a = body * tail * in.alpha;
    // Wet-glass look: specular highlight on one side, refraction shadow on the other.
    float3 col = mix(float3(0.10, 0.14, 0.20), float3(0.93, 0.97, 1.0), smoothstep(-0.8, 0.5, in.uv.y));
    return float4(col * a, a);
}

/// One height-map column whose top slopes from the left to the right neighbour average.
static float4 drift(VOut in, float3 low, float3 high, float3 rim, float opacity) {
    float top = mix(in.alpha, in.phase, in.uv.x * 0.5 + 0.5) * 2.0 - 1.0;
    float aa = fwidth(in.uv.y) * 1.2;
    float a = (1.0 - smoothstep(top - aa, top + aa, in.uv.y)) * opacity;
    float edge = smoothstep(top - aa * 4.0, top - aa, in.uv.y); // thin rim for contrast on white windows
    float3 col = mix(mix(low, high, in.uv.y * 0.5 + 0.5), rim, edge * 0.6);
    return float4(col * a, a);
}

fragment float4 particleFragment(VOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    switch (in.kind) {
        case kRain: return rain(in);
        case kSnowDrift: return drift(in, float3(0.80, 0.86, 0.95), float3(1.0), float3(0.68, 0.75, 0.87), 1.0);
        case kWaterFilm: return drift(in, float3(0.12, 0.18, 0.26), float3(0.70, 0.80, 0.92), float3(0.95, 0.98, 1.0), 0.55);
        default: return snow(in);
    }
}
