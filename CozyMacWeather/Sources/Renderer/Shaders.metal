#include <metal_stdlib>
using namespace metal;

// Must match `Instance` / `Uniforms` in Swift.
// a: pos.xy, size (half height), rotation | b: stretch (width / height), alpha, phase, kind
// Drifts reuse b.y / b.z as the left / right top (0…1); a negative stretch mirrors a sprite.
struct Instance { float4 a; float4 b; };
struct Uniforms { float2 viewSize; float time; uint mode; };

// Instance kinds: 0…7 = WeatherMode.shaderID, then accumulation layers and toys.
constant uint kRain = 1, kBlossom = 2, kLeaves = 3, kFireflies = 4, kMeteors = 5, kFog = 6, kDandelions = 7,
              kSnowDrift = 8, kWaterFilm = 9, kSnowball = 10, kSnowman = 11, kPlow = 12, kTree = 13,
              kCabin = 14, kCable = 15, kCloud = 16, kSnowDriftSoft = 17, kConfetti = 19,
              kSpark = 20, kShamrock = 22;

struct VOut {
    float4 position [[position]];
    float2 uv;      // quad-local coords in [-1, 1]; x runs along the stretch axis
    float2 extent;  // half size of the quad in points, so sprites can be drawn in point units
    float alpha;
    float phase;
    float rot;
    float2 world;   // screen position in points (for textures that must run on seamlessly across pieces)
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
    o.extent = float2(abs(p.a.z * p.b.x), p.a.z);
    o.alpha = p.b.y;
    o.phase = p.b.z;
    o.rot = p.a.w;
    o.world = world;
    o.kind = uint(p.b.w);
    return o;
}

// MARK: - Helpers
// All outputs are premultiplied alpha. Returning alpha = 0 with non-zero rgb gives additive light.

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float vnoise(float2 p) {
    float2 i = floor(p), f = fract(p), u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + float2(1, 0)), u.x),
               mix(hash21(i + float2(0, 1)), hash21(i + float2(1, 1)), u.x), u.y);
}

static float fbm(float2 p) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 3; i++) { v += a * vnoise(p); p *= 2.03; a *= 0.5; }
    return v;
}

static float fillAA(float d, float aa) { return 1.0 - smoothstep(-aa, aa, d); }

/// Composites a layer of colour `col` with coverage `a` on top of `dst`.
static void over(thread float4 &dst, float3 col, float a) { dst = float4(col * a, a) + dst * (1.0 - a); }

static float sdBox(float2 p, float2 b) {
    float2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

static float sdRoundBox(float2 p, float2 b, float r) { return sdBox(p, b - r) - r; }

static float sdSegment(float2 p, float2 a, float2 b) {
    float2 pa = p - a, ba = b - a;
    return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
}

static float sdTriangle(float2 p, float2 p0, float2 p1, float2 p2) {
    float2 e0 = p1 - p0, e1 = p2 - p1, e2 = p0 - p2;
    float2 v0 = p - p0, v1 = p - p1, v2 = p - p2;
    float2 pq0 = v0 - e0 * clamp(dot(v0, e0) / dot(e0, e0), 0.0, 1.0);
    float2 pq1 = v1 - e1 * clamp(dot(v1, e1) / dot(e1, e1), 0.0, 1.0);
    float2 pq2 = v2 - e2 * clamp(dot(v2, e2) / dot(e2, e2), 0.0, 1.0);
    float s = sign(e0.x * e2.y - e0.y * e2.x);
    float2 d = min(min(float2(dot(pq0, pq0), s * (v0.x * e0.y - v0.y * e0.x)),
                       float2(dot(pq1, pq1), s * (v1.x * e1.y - v1.y * e1.x))),
                   float2(dot(pq2, pq2), s * (v2.x * e2.y - v2.y * e2.x)));
    return -sqrt(d.x) * sign(d.y);
}

/// Polynomial smooth minimum: merges two distance fields with a rounded seam of width k.
static float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

static float sdStar5(float2 p, float r, float rf) {
    const float2 k1 = float2(0.809016994375, -0.587785252292);
    const float2 k2 = float2(-k1.x, k1.y);
    p.x = abs(p.x);
    p -= 2.0 * max(dot(k1, p), 0.0) * k1;
    p -= 2.0 * max(dot(k2, p), 0.0) * k2;
    p.x = abs(p.x);
    p.y -= r;
    float2 ba = rf * float2(-k1.y, k1.x) - float2(0, 1);
    float h = clamp(dot(p, ba) / dot(ba, ba), 0.0, r);
    return length(p - ba * h) * sign(p.y * ba.x - p.x * ba.y);
}

/// Sprite-space position in points (origin at the quad centre, y up) and an anti-aliasing width.
static float2 spritePoint(VOut in) { return in.uv * in.extent; }
static float spriteAA(float2 p) { return length(fwidth(p)) * 0.7; }

/// Lit snow sphere. The light stays fixed on screen even when the sprite rotates.
static float3 snowShade(float2 p, float r, float rot) {
    float2 n = p / r;
    float nz = sqrt(max(1.0 - dot(n, n), 0.0));
    float c = cos(-rot), s = sin(-rot);
    float2 l = float2(-0.45, 0.55);
    l = float2(l.x * c - l.y * s, l.x * s + l.y * c);
    float3 n3 = float3(n, nz);
    // Wrapped light (snow scatters it round the shadow side), the shadow a cool blue.
    float wrap = clamp(dot(n3, normalize(float3(l, 0.7))) * 0.6 + 0.4, 0.0, 1.0);
    float3 col = mix(float3(0.62, 0.70, 0.85), float3(1.0, 0.995, 0.985), wrap * wrap * (3.0 - 2.0 * wrap));
    // Light bounced up from the snow below brightens the underside a little.
    float2 down = float2(s, -c); // screen-down turned into sprite space, like the light
    col += float3(0.07, 0.08, 0.10) * clamp(dot(n, down), 0.0, 1.0) * (1.0 - wrap);
    // A soft cool rim, so the ball reads as round against white.
    col = mix(col, float3(0.80, 0.86, 0.96), pow(1.0 - nz, 3.0) * 0.4);
    // Texture that turns with the ball (so rolling reads) and a few glints on the lit side.
    float grain = vnoise(p * 0.35) * 0.06 + vnoise(p * 1.1) * 0.025;
    float glint = step(0.985, hash21(floor(p * 0.9))) * smoothstep(0.55, 0.9, wrap) * 0.18;
    return min(col - grain + glint, float3(1.0));
}

/// The cool shadow a ball resting on another casts onto it, where they meet.
static float contactShade(float2 p, float2 c, float r) {
    return 1.0 - 0.22 * exp(-max(length(p - c) - r, 0.0) / max(r * 0.22, 0.5));
}

static void snowBall(thread float4 &o, float2 p, float2 c, float r, float rot, float aa) {
    float d = length(p - c) - r;
    over(o, float3(0.60, 0.67, 0.79), fillAA(d, aa));
    over(o, snowShade(p - c, r, rot), fillAA(d + 0.9, aa));
}

// MARK: - Weather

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

/// Squash factor that fakes a petal or leaf turning over in 3D.
static float flutter(VOut in, float t, float speed) {
    return cos(t * speed * (1.0 + fract(in.phase * 3.7)) + in.phase * 5.0);
}

static float4 blossom(VOut in, float t) {
    float f = flutter(in, t, 1.4);
    float2 p = float2(in.uv.x, in.uv.y / max(abs(f), 0.18));
    // Teardrop petal, narrow at the base, with the cherry-blossom notch at the tip.
    float body = length(float2(p.x / (0.42 + 0.22 * (p.y + 1.0)), p.y / 0.92));
    float a = fillAA(body - 1.0, 0.08) * smoothstep(0.20, 0.30, length(p - float2(0.0, 0.95)));
    float3 col = mix(float3(0.93, 0.52, 0.65), float3(1.0, 0.86, 0.91), smoothstep(-0.9, 0.5, p.y));
    col = mix(col, float3(0.86, 0.45, 0.58), smoothstep(0.75, 1.0, body) * 0.6); // darker rim for light backgrounds
    col *= f < 0.0 ? 0.88 : 1.0;                                                  // back side is a touch darker
    a *= in.alpha;
    return float4(col * a, a);
}

static float4 leaves(VOut in, float t) {
    float f = flutter(in, t, 1.8);
    float2 p = float2(in.uv.x / max(abs(f), 0.2), in.uv.y);
    // Pointed leaf along y with a stem at the bottom and a midrib vein.
    float width = 0.55 * pow(max(1.0 - p.y * p.y, 0.0), 0.8) * (1.0 + 0.25 * sin(p.y * 9.0 + in.phase));
    float leaf = fillAA(abs(p.x) - width, 0.06) * step(-0.95, p.y);
    float stem = fillAA(abs(p.x) - 0.05, 0.03) * step(-1.0, p.y) * step(p.y, -0.75);
    float a = max(leaf, stem);
    float pick = fract(in.phase * 1.7);
    float3 col = pick < 0.3 ? float3(0.93, 0.45, 0.10) : pick < 0.55 ? float3(0.80, 0.18, 0.10)
               : pick < 0.8 ? float3(0.95, 0.72, 0.15) : float3(0.58, 0.32, 0.12);
    col *= 0.85 + 0.15 * smoothstep(0.0, 0.5, width - abs(p.x));
    col = mix(col, col * 0.6, fillAA(abs(p.x) - 0.025, 0.02) * leaf); // vein
    col = mix(col, float3(0.40, 0.22, 0.08), stem);
    col *= f < 0.0 ? 0.85 : 1.0;
    a *= in.alpha;
    return float4(col * a, a);
}

/// A three-leaf clover tumbling down: three heart-shaped leaves round a little stem, sometimes a gold coin instead.
static float4 shamrock(VOut in, float t) {
    float f = flutter(in, t, 1.6);
    float2 p = float2(in.uv.x / max(abs(f), 0.25), in.uv.y);
    float pick = fract(in.phase * 2.3);
    if (pick > 0.88) { // a gold coin, glinting as it turns
        float d = length(p) - 0.8;
        float a = fillAA(d, 0.08);
        float3 col = mix(float3(0.85, 0.6, 0.1), float3(1.0, 0.86, 0.3), smoothstep(-0.8, 0.2, -length(p - float2(-0.25, 0.25))));
        col = mix(col, float3(0.6, 0.4, 0.05), fillAA(abs(d + 0.18) - 0.04, 0.04));
        col *= f < 0.0 ? 0.8 : 1.0;
        return float4(col * a * in.alpha, a * in.alpha);
    }
    float leaf = 0.0;
    for (int k = 0; k < 3; k++) {
        float ang = 1.5708 + float(k) * 2.0944;
        float2 dir = float2(cos(ang), sin(ang));
        float2 q = p - dir * 0.5;
        // a heart pointing at the middle: two lobes either side of the leaf's axis
        float2 side = float2(-dir.y, dir.x);
        float l1 = length(q - side * 0.16 + dir * 0.06) - 0.25;
        float l2 = length(q + side * 0.16 + dir * 0.06) - 0.25;
        leaf = max(leaf, fillAA(min(l1, l2), 0.06));
    }
    float stem = fillAA(abs(p.x - 0.1 * (p.y + 1.0)) - 0.06, 0.03) * step(-1.0, p.y) * step(p.y, -0.2);
    float a = max(leaf, stem);
    float3 col = mix(float3(0.16, 0.55, 0.22), float3(0.36, 0.78, 0.32), fract(in.phase * 5.1));
    col *= 0.85 + 0.15 * smoothstep(0.0, 0.6, 1.0 - length(p));
    col = mix(col, float3(0.12, 0.4, 0.16), stem);
    col *= f < 0.0 ? 0.82 : 1.0;
    a *= in.alpha;
    return float4(col * a, a);
}

static float4 fireflies(VOut in, float t) {
    float d = length(in.uv);
    float pulse = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * (1.5 + fract(in.phase * 5.0) * 2.0) + in.phase * 7.0));
    float core = smoothstep(0.2, 0.05, d) * pulse * in.alpha;
    float glow = exp(-d * d * 4.0) * 0.9 * pulse * in.alpha;
    // Additive halo for dark backgrounds, plus an opaque warm core so it still reads on light ones.
    float3 halo = float3(0.75, 0.95, 0.30) * glow, body = float3(0.95, 0.82, 0.25) * core;
    return float4(body + halo * (1.0 - core), core * 0.85);
}

static float4 meteors(VOut in) {
    float along = in.uv.x * 0.5 + 0.5;                                // 0 = tail, 1 = head
    float across = abs(in.uv.y) / (0.15 + 0.85 * along);
    float trail = exp(-across * across * 6.0) * pow(along, 2.2);
    float head = exp(-((in.uv.x - 0.92) * (in.uv.x - 0.92) * 120.0 + in.uv.y * in.uv.y * 4.0));
    float linearLight = (trail + head * 1.8) * in.alpha;              // summed in linear space…
    float3 col = float3(0.78, 0.87, 1.0) * sqrt(min(linearLight, 1.5)); // …then roughly gamma-encoded
    return float4(col, linearLight * 0.04);
}

static float4 fog(VOut in, float t) {
    float d = length(in.uv);
    float n = fbm(in.uv * 1.6 + in.phase * 3.0 + float2(t * 0.03, t * 0.01));
    float a = exp(-d * d * 3.0) * smoothstep(1.0, 0.75, d) * (0.45 + 0.55 * n) * in.alpha;
    return float4(float3(0.88, 0.90, 0.93) * a, a);
}

static float4 dandelions(VOut in) {
    float2 p = in.uv;
    float4 o = float4(0.0);
    float stem = fillAA(abs(p.x) - 0.035, 0.03) * step(-0.78, p.y) * step(p.y, 0.1);
    over(o, float3(0.62, 0.60, 0.55), stem * 0.9);
    float seed = fillAA(length((p - float2(0.0, -0.84)) / float2(0.07, 0.13)) - 1.0, 0.15);
    over(o, float3(0.45, 0.36, 0.25), seed);

    // Pappus: thin rays fanning upward from the top of the stem, tipped with a soft halo.
    float2 q = p - float2(0.0, 0.1);
    float r = length(q), angle = atan2(q.x, q.y);
    float fan = step(abs(angle), 1.35) * step(r, 0.85);
    float rays = 14.0, k = angle / 2.7 * rays;
    float ray = fillAA(abs(fract(k + 0.5) - 0.5) * (2.7 / rays) * r - 0.012, 0.012) * fan;
    float halo = exp(-pow((r - 0.8) / 0.09, 2.0)) * step(abs(angle), 1.45) * 0.55;
    over(o, float3(1.0), max(ray * 0.85, halo));
    return o * in.alpha;
}

/// The party's colours: gold, silver, red, blue, green, pink, violet.
static float3 confettiColor(float k) {
    int i = int(fract(k) * 7.0);
    switch (i) {
        case 0: return float3(1.00, 0.80, 0.28);
        case 1: return float3(0.86, 0.89, 0.96);
        case 2: return float3(0.96, 0.26, 0.32);
        case 3: return float3(0.30, 0.56, 1.00);
        case 4: return float3(0.30, 0.86, 0.50);
        case 5: return float3(1.00, 0.46, 0.76);
        default: return float3(0.68, 0.45, 1.00);
    }
}

/// A paper rectangle tumbling down: it flips over (seen edge-on now and then), its back a little darker.
static float4 confetti(VOut in, float t) {
    float flip = cos(t * (3.5 + fract(in.phase * 7.31) * 5.0) + in.phase * 11.0);
    float w = max(abs(flip), 0.06);
    float aa = fwidth(in.uv.x) * 1.5;
    float a = (1.0 - smoothstep(w - aa, w + aa, abs(in.uv.x))) * (1.0 - smoothstep(1.0 - aa, 1.0, abs(in.uv.y)));
    float3 col = confettiColor(in.phase * 0.1591) * (flip > 0.0 ? 1.0 : 0.72);
    col += 0.25 * smoothstep(0.75, 1.0, flip); // catches the light as it turns flat
    a *= in.alpha;
    return float4(col * a, a);
}

/// A firework spark: a hot white core in its colour's glow. Mostly real cover (so it shows over a white window too)
/// with a little extra light added on top.
static float4 spark(VOut in) {
    float d = length(in.uv);
    float core = smoothstep(0.4, 0.0, d), glow = smoothstep(1.0, 0.1, d);
    float a = clamp(core + glow * 0.55, 0.0, 1.0) * in.alpha;
    float3 col = mix(confettiColor(in.phase), float3(1.0), core * 0.8);
    return float4(col * a * 1.15, a);
}

// MARK: - Accumulation

/// Lying snow, one height-map column of it (its top slopes from the left to the right neighbour average). Shaded
/// like a real drift rather than a flat band: a bright crust that catches the light, cool blue deeper in, slopes
/// facing the light a touch brighter, a fine grain with the odd twinkle, a soft shadow where it meets the edge,
/// and a slightly uneven top line. Everything is computed in screen points, so it runs on seamlessly from one
/// column to the next.
static float4 snowDrift(VOut in, float3 rim, float time) {
    float h = max(in.extent.y, 0.01);
    float top = mix(in.alpha, in.phase, in.uv.x * 0.5 + 0.5) * 2.0 - 1.0;
    float rough = (vnoise(float2(in.world.x * 0.45, 7.3)) - 0.5) * 0.7 + (vnoise(float2(in.world.x * 1.7, 2.1)) - 0.5) * 0.22;
    top += rough / h * smoothstep(0.0, 3.0, (top + 1.0) * h); // (thin snow keeps its exact line)
    float aa = fwidth(in.uv.y) * 1.2;
    float a = 1.0 - smoothstep(top - aa, top + aa, in.uv.y);
    if (a <= 0.0) return float4(0.0);
    float depth = (top - in.uv.y) * h;          // points below the snow's surface
    float fromEdge = (in.uv.y + 1.0) * h;       // points above the edge it lies on
    float slope = (in.phase - in.alpha) * h / max(in.extent.x, 0.01); // rise per point
    float lit = clamp(0.5 + slope * 0.7, 0.0, 1.0); // light from the upper left

    float3 crust = float3(1.0), inner = float3(0.83, 0.88, 0.97);
    float3 col = mix(crust, inner, smoothstep(1.5, 11.0, depth));
    col *= mix(0.95, 1.03, lit);
    float grain = vnoise(in.world * 1.4) * 0.6 + vnoise(in.world * 3.3) * 0.4;
    col *= 0.97 + grain * 0.04;
    float2 cell = floor(in.world / 2.5);
    float r = hash21(cell);
    float twinkle = step(0.988, r) * (0.55 + 0.45 * sin(time * 2.6 + r * 80.0)) * smoothstep(5.0, 0.6, depth);
    col = mix(col, float3(1.0), twinkle * 0.8);
    col *= mix(0.84, 1.0, smoothstep(0.0, 2.2, fromEdge)); // contact shadow on the edge
    // A thin cool line along the very top keeps it readable on a white window.
    float line = smoothstep(top - aa * 3.5, top - aa * 0.8, in.uv.y);
    col = mix(col, rim, line * 0.55);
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

// MARK: - Toys (drawn in point units; base of the sprite is at y = -extent.y)

static float4 snowballSprite(VOut in) {
    float2 p = spritePoint(in);
    float4 o = float4(0.0);
    snowBall(o, p, float2(0.0), in.extent.y - 1.0, in.rot, spriteAA(p));
    return o * in.alpha;
}

static float4 snowmanSprite(VOut in) {
    float2 p = spritePoint(in);
    float aa = spriteAA(p);
    // The three balls as they were rolled (sizes from phase); each sinks 36 % of its radius into the one below.
    float a = floor(in.phase) / 100.0, b = fract(in.phase);
    float r1 = 2.0 * in.extent.y / (2.0 + 1.64 * a + 1.64 * b + 0.25 * b), r2 = r1 * a, r3 = r1 * b, base = -in.extent.y;
    float2 c1 = float2(0, base + r1), c2 = float2(0, c1.y + r1 + 0.64 * r2), c3 = float2(0, c2.y + r2 + 0.64 * r3);
    float4 o = float4(0.0);

    // Stick arms: a twig each side with a little fork.
    float3 wood = float3(0.40, 0.25, 0.13);
    float w = max(r1 * 0.05, 0.9);
    for (int s = -1; s <= 1; s += 2) {
        float2 root = c2 + float2(s * r2 * 0.8, r2 * 0.15), tip = c2 + float2(s * (r2 + r1 * 0.95), r2 * 0.85);
        float2 fork = mix(root, tip, 0.68);
        float d = min(sdSegment(p, root, tip), sdSegment(p, fork, fork + float2(s * r1 * 0.12, r1 * 0.3)));
        d = min(d, sdSegment(p, tip, tip + float2(s * r1 * 0.2, -r1 * 0.02)));
        over(o, wood, fillAA(d - w, aa));
    }

    snowBall(o, p, c1, r1, in.rot, aa);
    o.rgb *= contactShade(p, c2, r2);
    snowBall(o, p, c2, r2, in.rot, aa);
    o.rgb *= contactShade(p, c3, r3);
    snowBall(o, p, c3, r3, in.rot, aa);

    for (int k = 0; k < 3; k++) { // coal buttons down the middle ball (and one on the bottom)
        over(o, float3(0.10), fillAA(length(p - c2 - float2(0, r2 * (0.42 - 0.42 * k))) - max(r2 * 0.1, 1.0), aa));
    }
    over(o, float3(0.10), fillAA(length(p - c1 - float2(0, r1 * 0.35)) - max(r1 * 0.08, 1.0), aa));
    for (int s = -1; s <= 1; s += 2) { // coal eyes
        over(o, float3(0.08), fillAA(length(p - c3 - float2(s * r3 * 0.34, r3 * 0.25)) - max(r3 * 0.13, 0.9), aa));
    }
    over(o, float3(0.97, 0.52, 0.13), // carrot nose
         fillAA(sdTriangle(p, c3 + float2(0.02, 0.08) * r3, c3 + float2(1.0, -0.06) * r3, c3 + float2(0.02, -0.18) * r3), aa));
    // Scarf round the neck, its end hanging down one side.
    float3 red = float3(0.82, 0.13, 0.15);
    float2 neck = c3 - float2(0, r3 * 0.86);
    over(o, red * 0.82, fillAA(sdRoundBox(p - neck - float2(r3 * 0.55, -r3 * 0.7), float2(r3 * 0.2, r3 * 0.55), r3 * 0.08), aa));
    over(o, red, fillAA(sdRoundBox(p - neck, float2(r3 * 1.05, r3 * 0.22), r3 * 0.14), aa));
    over(o, float3(0.95, 0.85, 0.85), fillAA(sdBox(p - neck - float2(r3 * 0.55, -r3 * 1.18), float2(r3 * 0.2, r3 * 0.04)), aa));
    return o * in.alpha;
}

static float4 plowSprite(VOut in, float t) {
    float2 p = spritePoint(in);
    float aa = spriteAA(p);
    float4 o = float4(0.0);
    float3 yellow = float3(0.98, 0.74, 0.10), trim = yellow * 0.7;
    over(o, trim, fillAA(sdRoundBox(p - float2(-4, -3), float2(23, 8.5), 3.0), aa));
    over(o, yellow, fillAA(sdRoundBox(p - float2(-4, -3), float2(22, 7.5), 2.5), aa));
    over(o, trim, fillAA(sdRoundBox(p - float2(-13, 8), float2(9.5, 8.5), 2.5), aa));
    over(o, yellow, fillAA(sdRoundBox(p - float2(-13, 8), float2(8.5, 7.5), 2.0), aa));
    over(o, float3(0.70, 0.85, 0.97), fillAA(sdRoundBox(p - float2(-11, 9), float2(5, 4.5), 1.5), aa));
    float blink = 0.5 + 0.5 * sin(t * 9.0);
    over(o, mix(float3(0.6, 0.25, 0.0), float3(1.0, 0.6, 0.1), blink), fillAA(length(p - float2(-13, 17.3)) - 2.6, aa));
    over(o, float3(0.45, 0.47, 0.50), fillAA(sdBox(p - float2(22, -7), float2(3, 2.5)), aa));
    over(o, float3(0.95, 0.42, 0.08), fillAA(sdRoundBox(p - float2(30, -8), float2(4, 11), 1.5), aa));
    over(o, float3(0.15), fillAA(sdBox(p - float2(30, -8), float2(4, 1.2)), aa) * 0.8);
    for (int w = 0; w < 2; w++) {
        float2 c = float2(w == 0 ? -20.0 : 10.0, -13.0);
        over(o, float3(0.12), fillAA(length(p - c) - 6.5, aa));
        over(o, float3(0.55), fillAA(length(p - c) - 2.5, aa));
    }
    return o * in.alpha;
}

static float4 treeSprite(VOut in, float t) {
    float2 p = spritePoint(in);
    float aa = spriteAA(p);
    float4 o = float4(0.0);
    over(o, float3(0.42, 0.25, 0.12), fillAA(sdBox(p - float2(0, -22), float2(3, 4)), aa));
    float3 green = float3(0.10, 0.45, 0.20), dark = float3(0.05, 0.28, 0.12);
    float tiers[3][3] = {{-18, 17, -1}, {-8, 13.5, 8.5}, {1, 10, 16.5}}; // base y, half width, apex y
    for (int i = 0; i < 3; i++) {
        float d = sdTriangle(p, float2(-tiers[i][1], tiers[i][0]), float2(tiers[i][1], tiers[i][0]), float2(0, tiers[i][2]));
        over(o, dark, fillAA(d, aa));
        over(o, green * (1.0 + 0.12 * i), fillAA(d + 1.0, aa));
        over(o, float3(0.95, 0.97, 1.0), fillAA(d + 1.0, aa) * smoothstep(tiers[i][0] + 3.5, tiers[i][0] + 1.5, p.y) * 0.85); // snow on the branch tips
    }
    float2 baubles[7] = {float2(-9, -14), float2(7, -13), float2(-2, -8), float2(6, -3), float2(-6, 1), float2(2, 6), float2(-3, 11)};
    float3 colors[4] = {float3(0.9, 0.15, 0.15), float3(1.0, 0.8, 0.2), float3(0.3, 0.55, 1.0), float3(0.95, 0.45, 0.75)};
    for (int i = 0; i < 7; i++) {
        float twinkle = 0.65 + 0.35 * sin(t * 3.0 + i * 1.7 + in.phase);
        over(o, colors[i % 4] * twinkle, fillAA(length(p - baubles[i]) - 1.9, aa));
    }
    float star = sdStar5(p - float2(0, 19.5), 5.5, 0.45);
    over(o, float3(1.0, 0.85, 0.25), exp(-max(star, 0.0) * 0.5) * 0.35 * (0.7 + 0.3 * sin(t * 2.0)));
    over(o, float3(1.0, 0.85, 0.25), fillAA(star, aa));
    return o * in.alpha;
}

static float4 cabinSprite(VOut in) {
    float2 p = spritePoint(in);
    float aa = spriteAA(p);
    float4 o = float4(0.0);
    over(o, float3(0.5), fillAA(sdBox(p - float2(0, 9), float2(1, 6)), aa));
    over(o, float3(0.2), fillAA(length(p - float2(0, 16)) - 3.2, aa));
    over(o, float3(0.6), fillAA(length(p - float2(0, 16)) - 1.2, aa));
    float3 red = float3(0.85, 0.15, 0.15);
    over(o, red * 0.6, fillAA(sdRoundBox(p - float2(0, -6), float2(14.5, 12.5), 4.0), aa));
    over(o, red, fillAA(sdRoundBox(p - float2(0, -6), float2(13.5, 11.5), 3.5), aa));
    over(o, red * 0.7, fillAA(sdBox(p - float2(0, 3), float2(13.5, 1.5)), aa));
    over(o, float3(0.95), fillAA(sdBox(p - float2(0, -14.5), float2(13.5, 1.2)), aa));
    for (int s = -1; s <= 1; s += 2) {
        over(o, float3(0.72, 0.87, 1.0), fillAA(sdRoundBox(p - float2(s * 6.5, -4), float2(4.5, 4), 1.5), aa));
        over(o, float3(1.0), fillAA(sdBox(p - float2(s * 6.5 - 2, -2), float2(0.8, 1.6)), aa) * 0.6);
    }
    return o * in.alpha;
}

static float4 cableSprite(VOut in) {
    float a = (1.0 - smoothstep(0.35, 1.0, abs(in.uv.y))) * in.alpha;
    return float4(float3(0.42, 0.44, 0.48) * a, a);
}

/// User-drawn cloud: a flat-bottomed body plus five gently bobbing puffs. Darker = heavier snowfall.
/// phase = puff seed (integer part) + intensity (fraction).
static float4 cloudSprite(VOut in, float t) {
    float2 p = spritePoint(in), e = in.extent;
    float aa = spriteAA(p);
    float seed = floor(in.phase), intensity = fract(in.phase);
    float d = sdRoundBox(p - float2(0, -e.y * 0.35), float2(e.x * 0.92, e.y * 0.42), e.y * 0.4);
    for (int i = 0; i < 5; i++) {
        float u = (i + 0.5) / 5.0 * 2.0 - 1.0;
        float r = e.y * (0.36 + 0.2 * (1.0 - u * u) + 0.05 * sin(seed * 3.1 + i * 1.9));
        float2 c = float2(u * e.x * 0.66, -e.y * 0.08 + 0.26 * e.y * (1.0 - u * u) + sin(t * 0.7 + i * 1.3 + seed) * e.y * 0.025);
        d = smin(d, length(p - c) - r, e.y * 0.18);
    }
    float3 top = mix(float3(1.0), float3(0.80, 0.82, 0.87), intensity);
    float3 bottom = mix(float3(0.82, 0.85, 0.91), float3(0.50, 0.53, 0.60), intensity);
    float3 col = mix(bottom, top, smoothstep(-e.y * 0.8, e.y * 0.5, p.y));
    col += 0.05 * smoothstep(0.0, e.y * 0.3, -d); // soft inner glow
    float4 o = float4(0.0);
    over(o, bottom * 0.8, fillAA(d, aa));        // rim keeps it readable on white windows
    over(o, col, fillAA(d + 1.2, aa));
    return o * in.alpha;
}

fragment float4 particleFragment(VOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
    float t = u.time;
    switch (in.kind) {
        case kRain: return rain(in);
        case kBlossom: return blossom(in, t);
        case kLeaves: return leaves(in, t);
        case kFireflies: return fireflies(in, t);
        case kMeteors: return meteors(in);
        case kFog: return fog(in, t);
        case kDandelions: return dandelions(in);
        case kSnowDrift: return snowDrift(in, float3(0.66, 0.74, 0.88), t);
        case kSnowDriftSoft: return snowDrift(in, float3(0.86, 0.90, 0.97), t);
        case kWaterFilm: return drift(in, float3(0.12, 0.18, 0.26), float3(0.70, 0.80, 0.92), float3(0.95, 0.98, 1.0), 0.55);
        case kSnowball: return snowballSprite(in);
        case kSnowman: return snowmanSprite(in);
        case kPlow: return plowSprite(in, t);
        case kTree: return treeSprite(in, t);
        case kCabin: return cabinSprite(in);
        case kCable: return cableSprite(in);
        case kCloud: return cloudSprite(in, t);
        case kConfetti: return confetti(in, t);
        case kSpark: return spark(in);
        case kShamrock: return shamrock(in, t);
        default: return snow(in);
    }
}

// MARK: - Snow blast
// Santa lands in the snow: it bursts out of that spot and buries the whole screen, then a big snowplow scrapes it
// away layer by layer from the top. One full-screen pass in its own window above everything (see SnowBlast.swift).

/// Must match `SnowBlast.Uniforms`.
struct BlastUniforms {
    float2 view;      // the screen in points
    float2 origin;    // where it burst out (points, y up)
    float scale;      // drawable pixels per point
    float time;       // seconds since the landing
    float reach;      // how far the burst's front gets (past the farthest corner)
    float level0;     // top of the snow ahead of the plow
    float level1;     // top of the snow it leaves behind
    float blade;      // x of the blade's face
    float dir;        // which way the plow drives (+1 right)
    float plow;       // points per plow unit (0: no plow)
    float heap;       // height of the snow piled against the blade
    float wheel;      // how far the wheels have turned (radians)
    float alpha;
    uint clumps;
};

struct BlastOut { float4 pos [[position]]; };

vertex BlastOut blastVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2); // one triangle that covers the screen
    BlastOut o;
    o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0);
    return o;
}

/// Packed snow: a white crust going cool blue-white deeper down, soft lit lumps, fine grain and a few twinkles.
static float3 packColor(float2 p, float depth, float t) {
    float3 col = mix(float3(1.0), float3(0.84, 0.89, 0.97), smoothstep(4.0, 90.0, depth));
    float b1 = fbm(p * 0.012), b2 = fbm((p + float2(4.0, -4.0)) * 0.012); // lumps lit from the upper left
    float b3 = vnoise(p * 0.004 + 7.0);
    col *= 0.965 + 0.035 * b1 + 1.1 * (b1 - b2) - 0.03 * b3;
    col *= 0.982 + 0.022 * (vnoise(p * 1.2) * 0.6 + vnoise(p * 2.9) * 0.4);
    float h = hash21(floor(p / 3.0));
    col = mix(col, float3(1.0), step(0.993, h) * (0.55 + 0.45 * sin(t * 5.0 + h * 90.0)));
    return min(col, float3(1.0));
}

/// The cut top of the snow: a little uneven, the same along x whichever layer it is.
static float packTop(float x, float level) {
    return level + (vnoise(float2(x * 0.045, 3.1)) - 0.5) * 3.0 + (vnoise(float2(x * 0.17, 8.4)) - 0.5) * 1.2;
}

/// The plow's picture (PlowArt, drawn at exactly the size it's shown): `q` in plow units (72 x 40, origin in the
/// middle, y up). Inside each wheel the picture is read turned by how far the wheel has rolled.
static float4 plowPicture(texture2d<float> art, float2 q, float wheel) {
    constexpr sampler linear(filter::linear, address::clamp_to_zero);
    for (int w = 0; w < 2; w++) {
        float2 c = float2(w == 0 ? -20.0 : 10.0, -13.0);
        float2 r = q - c;
        if (dot(r, r) < 7.0 * 7.0) {
            float cw = cos(wheel), sw = sin(wheel);
            q = c + float2(cw * r.x - sw * r.y, sw * r.x + cw * r.y);
        }
    }
    float2 uv = float2((q.x + 36.0) / 72.0, 1.0 - (q.y + 20.0) / 40.0);
    return art.sample(linear, uv);
}

fragment float4 blastFragment(BlastOut in [[stage_in]], constant BlastUniforms &u [[buffer(0)]],
                              constant float4 *clumps [[buffer(1)]],
                              texture2d<float> plowLit [[texture(0)]], texture2d<float> plowDim [[texture(1)]]) {
    float2 px = in.pos.xy / u.scale;
    float2 p = float2(px.x, u.view.y - px.y);
    float aa = 0.8 / u.scale;
    float t = u.time;
    float4 o = float4(0.0);

    // The burst's front: a quick splat, then a swelling wave out to `reach`, its rim in big lobes and small puffs.
    float R = 150.0 * (1.0 - exp(-t * 11.0)) + u.reach * smoothstep(0.06, 1.3, t);
    float2 d = p - u.origin;
    float dist = length(d);
    float2 dn = dist > 0.001 ? d / dist : float2(0.0, 1.0);
    float lobes = fbm(dn * 2.3 + 11.0) - 0.5;
    float puffs = fbm(d / max(R, 60.0) * 7.0 + 3.0) - 0.5;
    // At first it splashes out in jets; they swell into billows as the wave grows.
    float jets = pow(vnoise(dn * 6.5 + 5.0), 2.5) + 0.4 * pow(vnoise(dn * 15.0 + 2.0), 3.0);
    float jetAmp = 0.9 * (1.0 - smoothstep(0.08, 0.85, t));
    float inside = R * (1.0 + 0.24 * lobes + jetAmp * jets) + R * 0.09 * puffs - dist;
    float feather = aa * 1.5 + 7.0 * jetAmp * jets; // the jets' tips are powdery
    float burst = smoothstep(-feather, feather, inside);

    // The snow that stays: everything under the top (ahead of the blade or behind it).
    float e = (p.x - u.blade) * u.dir; // > 0: ahead of the blade
    float top = packTop(p.x, e > 0.0 ? u.level0 : u.level1);
    float depth = top - p.y;
    float cover = burst * smoothstep(-aa, aa, depth);
    if (cover > 0.001) {
        // While it swells the texture swells with it (it settles as the front stops).
        float2 tp = u.origin + d * (u.reach / max(R, 60.0));
        // Below the plow's cut the snow is shaded the same on both sides of the blade (no seam under it).
        float cutTop = packTop(p.x, u.level1);
        float shadeDepth = (e > 0.0 && p.y <= cutTop) ? cutTop - p.y : depth;
        float3 col = packColor(mix(tp, p, smoothstep(1.0, 1.6, t)), shadeDepth, t);
        // The front's rim: puffs lit from the upper left, shaded blue on the other side, a fine edge line.
        float rim = 1.0 - smoothstep(0.0, 34.0, inside);
        float lit = dot(dn, normalize(float2(-0.6, 0.8)));
        col = mix(col, float3(0.70, 0.78, 0.92), rim * 0.42 * (0.5 - 0.5 * lit));
        col *= 1.0 - 0.14 * (1.0 - smoothstep(0.0, 2.5, inside));
        // The top crust: a cool line along it, scrape marks just under a freshly cut layer.
        col = mix(col, float3(0.74, 0.81, 0.93), (1.0 - smoothstep(0.0, 1.6, depth)) * 0.55);
        if (e < 0.0 && u.plow > 0.0) col *= 1.0 - 0.025 * (0.5 + 0.5 * sin(p.y * 1.9 + vnoise(float2(p.x * 0.02, 1.0)) * 6.0)) * (1.0 - smoothstep(0.0, 26.0, depth));
        // The plow's shadow on the snow under it.
        if (u.plow > 0.0) {
            float cx = u.blade - u.dir * 38.0 * u.plow;
            float sh = exp(-pow((p.x - cx) / (34.0 * u.plow), 4.0)) * (1.0 - smoothstep(0.0, 5.0 * u.plow, depth));
            col *= 1.0 - 0.16 * sh;
        }
        over(o, col, cover);
    }
    // Powder ahead of the front while it flies.
    float mist = (1.0 - smoothstep(0.0, 150.0, -inside)) * step(inside, 0.0) * (1.0 - smoothstep(0.7, 1.4, t));
    over(o, float3(1.0), mist * 0.38);

    if (u.plow > 0.0) {
        float s = u.plow;
        float2 at = float2(u.blade - u.dir * 34.0 * s, max(u.level1, 0.0) + 19.0 * s + abs(sin(t * 13.0)) * 0.5 * s);
        float2 q = (p - at) / s;
        q.x *= u.dir;
        if (abs(q.x) < 37.0 && abs(q.y) < 21.0) {
            float blink = smoothstep(0.2, 0.8, 0.5 + 0.5 * sin(t * 10.0)); // the beacon
            float4 c = mix(plowPicture(plowDim, q, u.wheel), plowPicture(plowLit, q, u.wheel), blink);
            o = c + o * (1.0 - c.a);
        }
        // The snow it pushes: a lumpy mound against the blade, churning as it rolls along.
        float L = 34.0 * s;
        if (u.heap > 0.5 && e > -1.5 * s && e < L) {
            float k = clamp(e / L, 0.0, 1.0);
            float lump = fbm(float2(e * 0.035 + u.wheel * 0.9, p.y * 0.03));
            // Rounded against the blade, sloping off in front (never a wall).
            float h = u.heap * (1.0 - smoothstep(0.0, 1.0, k)) * (0.8 + 0.4 * lump) * smoothstep(0.0, 0.12, 1.0 - k + 0.02);
            float hd = u.level0 + h - p.y;
            // Against the blade it fills down to the cut; further out it only adds on top of the snow there.
            float floorY = mix(u.level1 - 2.0, u.level0 - 3.0, smoothstep(0.0, 4.0 * s, e));
            float a = smoothstep(-aa, aa, hd) * smoothstep(floorY - 1.0, floorY + 1.0, p.y) * smoothstep(-1.5 * s, -0.5 * s, e);
            float3 col = packColor(p, hd, t);
            col *= 0.93 + 0.12 * lump;
            col = mix(col, float3(0.72, 0.80, 0.93), (1.0 - smoothstep(0.0, 1.8, hd)) * 0.6);
            over(o, col, a);
        }
    }

    // Flying clumps (from the CPU): lit lumps of snow, a little irregular.
    for (uint i = 0; i < u.clumps; i++) {
        float4 c = clumps[i];
        float2 cq = p - c.xy;
        float r = c.z;
        if (dot(cq, cq) > r * r * 1.5) continue;
        float ang = atan2(cq.y, cq.x);
        float rr = r * (1.0 + 0.07 * sin(ang * 3.0 + float(i) * 2.3) + 0.045 * sin(ang * 7.0 + float(i) * 1.7) + 0.025 * sin(ang * 11.0 + float(i)));
        float dc = length(cq) - rr;
        over(o, float3(0.62, 0.69, 0.81), fillAA(dc, aa) * c.w);
        over(o, snowShade(cq, r, 0.0), fillAA(dc + max(0.9, r * 0.08), aa) * c.w);
    }
    return o * u.alpha;
}
