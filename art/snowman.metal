// The snowman, path traced: light bounces about in the snow as it really does.
// x is right, y up and z towards the camera; one unit is about a metre.
#include <metal_stdlib>
using namespace metal;

struct Args { float2 size; float2 centre; float width; float phase; int model; int samples; int y0; };

static float hash(float3 p) {
    uint3 q = uint3(int3(p) + 4096); uint n = q.x * 1597334677u ^ q.y * 3812015801u ^ q.z * 2798796415u;
    n = (n ^ (n >> 15)) * 2246822519u; n = (n ^ (n >> 13)) * 3266489917u; return float((n ^ (n >> 16)) >> 8) / 16777216.0;
}
static float noise(float3 x) {
    float3 i = floor(x), f = fract(x); f = f * f * (3 - 2 * f);
    return mix(mix(mix(hash(i), hash(i + float3(1,0,0)), f.x), mix(hash(i + float3(0,1,0)), hash(i + float3(1,1,0)), f.x), f.y),
               mix(mix(hash(i + float3(0,0,1)), hash(i + float3(1,0,1)), f.x), mix(hash(i + float3(0,1,1)), hash(i + float3(1,1,1)), f.x), f.y), f.z);
}
static float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
static float smax(float a, float b, float k) { return -smin(-a, -b, k); }
static float ball(float3 p, float3 c, float3 r) { p -= c; float k0 = length(p / r), k1 = length(p / (r * r)); return k0 * (k0 - 1.0) / max(k1, 1e-5); }
static float stick(float3 p, float3 a, float3 b, float ra, float rb) { float3 pa = p - a, ba = b - a; float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0); return length(pa - ba * h) - mix(ra, rb, h); }
static float disc(float3 p, float r, float h, float round_) { float2 d = float2(length(p.xz) - r, abs(p.y) - h) + round_; return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - round_; }
static float3 turn(float3 p, float a) { float c = cos(a), s = sin(a); return float3(c * p.x - s * p.z, p.y, s * p.x + c * p.z); }
static float3 tip(float3 p, float a) { float c = cos(a), s = sin(a); return float3(c * p.x - s * p.y, s * p.x + c * p.y, p.z); }

enum { SNOW = 1, COAL, CARROT, WOOL, FELT, BAND, WOOD, BERRY, LEAF };
struct Hit { float d; int m; };
static void put(thread Hit &h, float d, int m) { if (d < h.d) { h.d = d; h.m = m; } }

constant float3 HEAD = float3(0.0, 1.56, 0.02);
constant float3 CHEST = float3(0.0, 1.05, 0.0);

/// A point on one of the balls, looking from its middle; for eyes and buttons.
static float3 on(float3 c, float r, float side, float up) { return c + r * normalize(float3(sin(side) * cos(up), sin(up), cos(side) * cos(up))); }

static float lump(float3 p, float3 c, float r) { // a pebble of coal
    float3 q = p - c; float d = length(q) - r;
    if (d > 0.03) return d;
    return (d + (noise(p * 60 + c * 90) - 0.5) * r * 0.55 + (noise(p * 140) - 0.5) * r * 0.15) * 0.7;
}

static Hit scene(float3 w) {
    Hit h = { 1e3, 0 };
    float3 p = turn(w, -0.42); // facing a little to the left, towards the screen
    // ── Snow
    float s = ball(p, float3(0, 0.44, 0), float3(0.53, 0.48, 0.52));
    s = smin(s, ball(p, CHEST, float3(0.385, 0.355, 0.375)), 0.07);
    s = smin(s, ball(p, HEAD, float3(0.285, 0.275, 0.28)), 0.045);
    s = smin(s, ball(p, float3(0.02, -0.06, 0.02), float3(0.92, 0.17, 0.74)), 0.16); // the drift he stands in
    if (s < 0.09) { // patted by hand: broad dents, clumps, then grains
        s += (noise(p * 5.2 + 3) - 0.5) * 0.050 + (noise(p * 13.0) - 0.5) * 0.020;
        float c = noise(p * 27.0 + 9); s += (0.5 - c) * 0.011 * smoothstep(0.3, 0.8, c);
        s += (noise(p * 75.0) - 0.5) * 0.0042 + (noise(p * 170.0) - 0.5) * 0.0018;
        s *= 0.80;
    }
    put(h, s, SNOW);
    // ── Face
    put(h, lump(p, on(HEAD, 0.272, -0.36, 0.20), 0.030), COAL);
    put(h, lump(p, on(HEAD, 0.272, 0.36, 0.22), 0.031), COAL);
    for (int i = -2; i <= 2; i++) put(h, lump(p, on(HEAD, 0.268, i * 0.205, -0.47 + 0.055 * i * i), 0.0165 + 0.002 * (i & 1)), COAL);
    float3 n0 = HEAD + float3(0, 0.0, 0.24), n1 = HEAD + float3(-0.035, -0.022, 0.62);
    float along = clamp(dot(p - n0, n1 - n0) / dot(n1 - n0, n1 - n0), 0.0, 1.0);
    float car = stick(p, n0, n1, 0.050, 0.009);
    if (car < 0.03) car = (car - 0.0035 * pow(noise(float3(along * 26, 2, atan2(p.y - HEAD.y, p.x) * 1.2)), 3.0) * 2 + 0.002 * sin(along * 70 + noise(p * 20) * 5)) * 0.75;
    put(h, car, CARROT);
    // ── Buttons
    put(h, lump(p, on(CHEST, 0.372, 0.02, 0.20), 0.030), COAL);
    put(h, lump(p, on(CHEST, 0.378, 0.03, -0.16), 0.031), COAL);
    put(h, lump(p, on(CHEST, 0.372, 0.0, -0.52), 0.029), COAL);
    // ── Scarf: once round the neck, one end hanging down the front
    {
        float3 q = p - float3(0, 1.325, 0.01); q.y += 0.030 * q.z / 0.25 - 0.018 * sin(atan2(q.z, q.x) * 2.0 + 0.6);
        float a = atan2(q.z, q.x), R = length(q.xz) - 0.262;
        float2 k = float2(R, q.y) / float2(0.062, 0.080); float d = (length(k) - 1) * 0.062;
        if (d < 0.05) d += -0.0075 * abs(sin(a * 46 + q.y * 0)) * (0.6 + 0.4 * abs(sin(q.y * 95 + a * 23))) - 0.010 * (noise(float3(a * 3, q.y * 14, R * 10)) - 0.5);
        // The end follows the chest.
        float3 t = p - float3(0.155, 0, 0); float y = clamp(t.y, 0.80, 1.33);
        float zc = sqrt(max(0.0, 0.150 - (y - 1.05) * (y - 1.05) * 1.05)) + 0.018 - 0.05 * smoothstep(1.2, 1.36, y);
        t.x += 0.10 * (y - 1.3); float3 e = float3(t.x, t.y - 1.095, t.z - zc + 0.35 * t.x * t.x * 3 + 0.05 * t.x);
        float3 b = abs(e) - float3(0.074, 0.235, 0.017) + 0.014; float end_ = length(max(b, 0.0)) + min(max(b.x, max(b.y, b.z)), 0.0) - 0.014;
        if (end_ < 0.05) end_ += -0.0065 * abs(sin(e.x * 105)) * (0.6 + 0.4 * abs(sin(e.y * 95 + e.x * 60)));
        for (int i = 0; i < 9; i++) { // fringe
            float x = -0.064 + i * 0.016, j = hash(float3(i, 3, 7)) - 0.5;
            end_ = min(end_, stick(e, float3(x, -0.228, 0.004), float3(x + j * 0.022, -0.300 - 0.012 * j, 0.022 + 0.012 * j), 0.0072, 0.0055));
        }
        float knot = ball(p, float3(0.165, 1.305, 0.262), float3(0.072, 0.066, 0.052));
        if (knot < 0.04) knot -= 0.006 * abs(sin(p.x * 95 + p.y * 40));
        put(h, min(d, min(end_, knot)) * 0.62, WOOL);
    }
    // ── Hat, a little to one side
    {
        float3 q = tip(p - float3(0.018, 1.765, -0.012), 0.11);
        float bend = 0.16 * dot(q.xz, q.xz) - 0.10 * q.x * q.x * 2.0;
        float brim = disc(q - float3(0, bend * 0.8, 0), 0.325, 0.013, 0.012);
        float side = 0.205 + 0.018 * smoothstep(0.05, 0.33, q.y) - 0.010 * sin(clamp(q.y, 0.0, 0.33) * 9.5);
        float crown = disc(q - float3(0, 0.165, 0), side, 0.170, 0.028);
        crown = smax(crown, -ball(q, float3(0, 0.385, 0), float3(0.19, 0.055, 0.17)), 0.04); // a dented top
        float f = smin(brim, crown, 0.030);
        if (f < 0.03) f += (noise(p * 9) - 0.5) * 0.008 + (noise(p * 210) - 0.5) * 0.0016;
        put(h, f * 0.8, FELT);
        float band = disc(q - float3(0, 0.066, 0), side + 0.0075, 0.036, 0.006);
        if (band < 0.02) band += 0.0008 * sin(q.y * 700);
        put(h, band * 0.8, BAND);
        // Snow caught on the brim and the crown.
        float cap = ball(q, float3(0.03, 0.334, -0.01), float3(0.185, 0.034, 0.165));
        cap = smin(cap, ball(q, float3(-0.19, 0.030, 0.165), float3(0.085, 0.022, 0.055)), 0.03);
        cap = smin(cap, ball(q, float3(0.255, 0.032, 0.02), float3(0.045, 0.022, 0.12)), 0.03);
        if (cap < 0.04) cap += (noise(p * 24) - 0.5) * 0.022 + (noise(p * 80) - 0.5) * 0.005;
        put(h, cap * 0.7, SNOW);
        // Holly
        float3 o = float3(-0.105, 0.075, 0.192);
        put(h, length(q - o - float3(0, 0, 0.012)) - 0.0165, BERRY);
        put(h, length(q - o - float3(0.026, 0.014, 0.004)) - 0.0155, BERRY);
        put(h, length(q - o - float3(0.012, -0.022, 0.010)) - 0.0150, BERRY);
        for (int i = 0; i < 2; i++) {
            float3 l = q - o - (i ? float3(0.075, 0.034, -0.020) : float3(-0.062, 0.030, -0.028)); l = tip(l, i ? -0.45 : 0.55); l = turn(l, i ? 0.35 : -0.55);
            float w_ = 0.030 * (1 - pow(abs(l.x) / 0.062, 2.0)) * (0.80 + 0.32 * abs(cos(l.x * 95)));
            float3 b = float3(abs(l.x) - 0.060, abs(l.y) - max(w_, 0.001), abs(l.z + 5 * l.y * l.y - 0.006) - 0.0022);
            put(h, (length(max(b, 0.0)) + min(max(b.x, max(b.y, b.z)), 0.0) - 0.001) * 0.55, LEAF);
        }
    }
    // ── Arms: two forked twigs
    {
        float3 q = p + (float3(noise(p * 9), noise(p * 9 + 20), noise(p * 9 + 40)) - 0.5) * 0.035;
        float d = stick(q, float3(-0.30, 1.12, 0.05), float3(-0.62, 1.30, 0.12), 0.021, 0.016);
        d = min(d, stick(q, float3(-0.62, 1.30, 0.12), float3(-0.83, 1.55, 0.15), 0.016, 0.008));
        d = min(d, stick(q, float3(-0.66, 1.35, 0.125), float3(-0.88, 1.40, 0.19), 0.011, 0.005));
        d = min(d, stick(q, float3(-0.73, 1.43, 0.135), float3(-0.71, 1.61, 0.17), 0.009, 0.004));
        d = min(d, stick(q, float3(-0.47, 1.215, 0.09), float3(-0.52, 1.33, 0.12), 0.009, 0.005));
        d = min(d, stick(q, float3(0.31, 1.13, 0.04), float3(0.62, 1.17, 0.10), 0.021, 0.015));
        d = min(d, stick(q, float3(0.62, 1.17, 0.10), float3(0.86, 1.36, 0.14), 0.015, 0.007));
        d = min(d, stick(q, float3(0.66, 1.20, 0.105), float3(0.90, 1.18, 0.17), 0.010, 0.005));
        d = min(d, stick(q, float3(0.72, 1.25, 0.115), float3(0.74, 1.42, 0.10), 0.009, 0.004));
        if (d < 0.03) d += (noise(p * float3(60, 60, 60)) - 0.5) * 0.007;
        put(h, d * 0.72, WOOD);
    }
    return h;
}

static float3 normal(float3 p, float e) {
    float2 k = float2(1, -1);
    return normalize(k.xyy * scene(p + k.xyy * e).d + k.yyx * scene(p + k.yyx * e).d + k.yxy * scene(p + k.yxy * e).d + k.xxx * scene(p + k.xxx * e).d);
}
static Hit march(float3 o, float3 d, float far, thread float &t) {
    Hit h = { 0, 0 };
    for (int i = 0; i < 150 && t < far; i++) { h = scene(o + d * t); if (h.d < 0.0006) return h; t += h.d; }
    h.m = 0; return h;
}
static uint next(thread uint &s) { s ^= s << 13; s ^= s >> 17; s ^= s << 5; return s; }
static float rnd(thread uint &s) { return float(next(s) >> 8) / 16777216.0; }
static float3 sphere(thread uint &s) { float z = rnd(s) * 2 - 1, a = rnd(s) * 2 * M_PI_F, r = sqrt(max(0.0, 1 - z * z)); return float3(r * cos(a), r * sin(a), z); }

static float3 sky(float3 d) { // warm ground, cool sky, like the light on the sleigh and the tree
    float u = d.y * 0.5 + 0.5;
    float3 c = mix(float3(0.16, 0.12, 0.11), float3(0.42, 0.40, 0.44), smoothstep(0.28, 0.52, u));
    return mix(c, float3(0.62, 0.76, 1.0), smoothstep(0.52, 0.85, u)) * 0.44;
}
struct Lamp { float3 dir; float3 col; float soft; };
constant Lamp LAMPS[4] = {
    { float3(-0.62, 0.80, 0.62), float3(1.00, 0.89, 0.75) * 1.38, 0.22 }, // key, upper left
    { float3(0.95, 0.25, 0.50), float3(0.60, 0.76, 1.00) * 0.42, 0.40 },
    { float3(0.45, 0.60, -0.85), float3(0.78, 0.89, 1.00) * 1.35, 0.22 }, // rim
    { float3(-0.90, 0.25, -0.60), float3(1.00, 0.80, 0.60) * 0.60, 0.25 },
};

static void look(int m, float3 p, thread float3 &col, thread float &rough, thread float &shine) {
    float3 q = turn(p, -0.42); rough = 0.5; shine = 0.04;
    if (m == SNOW) { col = float3(0.915, 0.940, 0.968); shine = 0.02; rough = 0.45; }
    else if (m == COAL) { col = float3(0.018, 0.018, 0.021) * (0.6 + noise(q * 90)); rough = 0.28; shine = 0.07; }
    else if (m == CARROT) { col = mix(float3(0.88, 0.22, 0.020), float3(0.72, 0.13, 0.012), noise(q * float3(18, 18, 45))); rough = 0.38; shine = 0.045; }
    else if (m == WOOL) { float a = noise(q * 160); col = float3(0.50, 0.010, 0.020) * (0.62 + 0.6 * a); if (abs(fract((q.y - 0.835) / 0.115) - 0.5) < 0.13 && q.y < 1.055 && q.z > 0.2) col = float3(0.86, 0.80, 0.70) * (0.72 + 0.35 * a); rough = 0.95; shine = 0.03; }
    else if (m == FELT) { col = float3(0.030, 0.030, 0.036) * (0.7 + 0.6 * noise(q * 260)); rough = 0.8; shine = 0.05; }
    else if (m == BAND) { col = float3(0.46, 0.009, 0.018); rough = 0.42; shine = 0.06; }
    else if (m == WOOD) { col = mix(float3(0.13, 0.070, 0.038), float3(0.045, 0.024, 0.015), noise(q * float3(40, 90, 40))); rough = 0.8; shine = 0.03; }
    else if (m == BERRY) { col = float3(0.62, 0.008, 0.012); rough = 0.12; shine = 0.06; }
    else { col = float3(0.016, 0.115, 0.032) * (0.7 + 0.6 * noise(q * 80)); rough = 0.24; shine = 0.06; }
}

static float3 trace(float3 o, float3 d, thread uint &s, thread float &alpha) {
    float3 sum = 0, through = 1; alpha = 1;
    for (int bounce = 0; bounce < 6; bounce++) {
        float t = bounce == 0 ? 0 : 0.004; Hit h = march(o, d, bounce == 0 ? 9.0 : 3.5, t);
        if (h.m == 0) { if (bounce == 0) { alpha = 0; return 0; } return sum + through * sky(d); }
        float3 p = o + d * t, n = normal(p, h.m == SNOW ? 0.0016 : 0.0009), col; float rough, shine;
        if (dot(n, d) > 0) n = -n;
        look(h.m, p, col, rough, shine);
        // Light sinks into snow and comes out nearby, which softens its grain.
        if (h.m == SNOW) { float3 wide = normal(p, 0.018); n = normalize(mix(n, wide, 0.45)); p += (sphere(s) * 0.012 + n * 0.012) * step(0.5, rnd(s)); }
        float f = shine + (1 - shine) * pow(1 - max(dot(n, -d), 0.0), 5.0) * (1 - rough) * 0.8;
        float3 start = p + n * 0.003;
        bool mirror = rnd(s) < f;
        float3 r = reflect(d, n);
        for (int i = 0; i < 4; i++) {
            float3 l = normalize(normalize(LAMPS[i].dir) + sphere(s) * LAMPS[i].soft); float k = dot(n, l);
            if (h.m == SNOW) k = (k + 0.18) / 1.18; // it glows a little past the edge of the light
            if (k <= 0) continue;
            float3 light = 0;
            if (mirror) { float a = max(rough * rough, 0.012), c = max(dot(r, l), 0.0), e = 2 / (a * a); light = LAMPS[i].col * pow(c, e) * (e + 2) * 0.10; }
            else light = LAMPS[i].col * col * k * 0.92;
            if (max(light.x, max(light.y, light.z)) < 0.002) continue;
            float u = 0.004; if (march(start, l, 3.0, u).m == 0) sum += through * light;
        }
        if (mirror) d = normalize(r + sphere(s) * rough * rough);
        else { through *= col; d = normalize(n + sphere(s) * 0.999); }
        if (dot(d, n) <= 0) d = normalize(d - 2 * dot(d, n) * n);
        o = start;
        if (bounce > 2) { float keep = max(through.x, max(through.y, through.z)); if (rnd(s) > keep) break; through /= keep; }
    }
    return sum;
}

static float3 tone(float3 c) { // keeps white snow from clipping
    c *= 0.80; float m = max(c.x, max(c.y, c.z)), start = 0.70;
    if (m > start) { float w = 1 - start, k = 1 - w * w / (m + w - start); c = mix(c * (k / m), float3(k), 0.12 * smoothstep(1.0, 3.0, m)); }
    return c;
}

kernel void render(texture2d<float, access::write> out [[texture(0)]], constant Args &a [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    uint2 at = uint2(g.x, g.y + a.y0); if (at.y >= uint(a.size.y)) return;
    uint s = (at.x * 1973 + at.y * 9277 + 26699) | 1; for (int i = 0; i < 4; i++) next(s);
    float3 sum = 0; float cover = 0;
    float pitch = 0.13; float3 d = float3(0, -sin(pitch), -cos(pitch)), up = float3(0, cos(pitch), -sin(pitch));
    for (int i = 0; i < a.samples; i++) {
        float2 u = (float2(at) + float2(rnd(s), rnd(s)) - a.size * 0.5) / a.size.x * a.width;
        float3 o = float3(a.centre.x + u.x, a.centre.y, 0) - up * u.y - d * 4; float k;
        float3 c = trace(o, d, s, k);
        sum += min(c, 6.0) * k; cover += k;
    }
    float3 c = cover > 0 ? tone(sum / cover) : 0; float alpha = cover / a.samples;
    c = select(1.055 * pow(max(c, 0.0), 1 / 2.4) - 0.055, c * 12.92, c < 0.0031308);
    // The drift thins out to nothing at its rim.
    float2 v = (float2(at) + 0.5) / a.size; float rim = smoothstep(0.0, 0.10, min(v.x, 1 - v.x)) ;
    alpha *= mix(rim, 1.0, smoothstep(0.93, 0.80, v.y));
    out.write(float4(clamp(c, 0.0, 1.0) * alpha, alpha), at);
}
