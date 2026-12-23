// Ray-marched models for Santa's team, rendered offline into sprites.
#include <metal_stdlib>
using namespace metal;

struct Args { float2 size; float2 centre; float width; float phase; int model; int samples; int y0; };

static float hash(float3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
static float noise(float3 x) {
    float3 i = floor(x), f = fract(x); f = f * f * (3 - 2 * f);
    return mix(mix(mix(hash(i), hash(i + float3(1,0,0)), f.x), mix(hash(i + float3(0,1,0)), hash(i + float3(1,1,0)), f.x), f.y),
               mix(mix(hash(i + float3(0,0,1)), hash(i + float3(1,0,1)), f.x), mix(hash(i + float3(0,1,1)), hash(i + float3(1,1,1)), f.x), f.y), f.z);
}
static float fbm(float3 p) { return 0.5 * noise(p) + 0.25 * noise(p * 2.03) + 0.125 * noise(p * 4.1) + 0.0625 * noise(p * 8.2); }
static float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
static float smax(float a, float b, float k) { return -smin(-a, -b, k); }
static float ball(float3 p, float3 c, float3 r) { p -= c; float k0 = length(p / r), k1 = length(p / (r * r)); return k0 * (k0 - 1.0) / k1; }
static float box(float3 p, float3 b, float r) { float3 q = abs(p) - b + r; return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r; }
static float cone(float3 p, float3 a, float3 b, float r1, float r2) { // round cone
    float3 ba = b - a; float l2 = dot(ba, ba), rr = r1 - r2, a2 = l2 - rr * rr, il2 = 1.0 / l2;
    float3 pa = p - a; float y = dot(pa, ba), z = y - l2; float3 q = pa * l2 - ba * y;
    float x2 = dot(q, q), y2 = y * y * l2, z2 = z * z * l2, k = sign(rr) * rr * rr * x2;
    if (sign(z) * a2 * z2 > k) return sqrt(x2 + z2) * il2 - r2;
    if (sign(y) * a2 * y2 < k) return sqrt(x2 + y2) * il2 - r1;
    return (sqrt(x2 * a2 * il2) + y * rr) * il2 - r1;
}
static float torus(float3 p, float3 c, float3 n, float R, float r) { p -= c; float h = dot(p, n); return length(float2(length(p - n * h) - R, h)) - r; }
static float2 pick(float2 a, float2 b) { return a.x < b.x ? a : b; }

enum { FUR = 1, ANTLER, HOOF, EYE, NOSE, STRAP, GOLD, LACQUER, COAT, WHITEFUR, SKIN, BLACK, SACK, GIFT, RIBBON, BEARD, GIFT2, WOOD };

// ── Reindeer ───────────────────────────────────────────────────────────────
static float leg(float3 p, float3 hip, float swing, float knee, float3 L, float fat, float bend, thread float &hoof) {
    // swing: angle from straight down, + is forward. knee folds back (bend -1) or forward.
    float a = swing, b = a - bend * knee, c = b + bend * knee * 0.35 - 0.15;
    float3 k = hip + L.x * float3(sin(a), -cos(a), 0), f = k + L.y * float3(sin(b), -cos(b), 0), t = f + L.z * float3(sin(c), -cos(c), 0);
    float d = cone(p, hip, mix(hip, k, 0.55), 0.135 * fat, 0.082 * fat);
    d = smin(d, cone(p, mix(hip, k, 0.45), k, 0.088 * fat, 0.05), 0.06);
    d = smin(d, length(p - k) - 0.053, 0.03);
    d = smin(d, cone(p, k, f, 0.044, 0.031), 0.025);
    d = smin(d, length(p - f) - 0.039, 0.025);
    d = smin(d, cone(p, f, t, 0.033, 0.036), 0.02);
    float3 dir = normalize(t - f);
    hoof = min(hoof, max(cone(p, t, t + dir * 0.062, 0.041, 0.05), dot(p - t, dir) - 0.068));
    return d;
}

static float antler(float3 p, float s) {
    p.z *= s;
    // Main beam: back, then a long sweep up and forward.
    float3 v[7] = { {0.86,1.56,0.055}, {0.74,1.68,0.13}, {0.62,1.84,0.22}, {0.60,2.02,0.29}, {0.68,2.19,0.31}, {0.80,2.31,0.29}, {0.93,2.37,0.26} };
    float r[7] = { 0.031, 0.027, 0.025, 0.023, 0.021, 0.018, 0.009 };
    float d = 1e3;
    float3 a = v[0]; float ra = r[0];
    for (int k = 1; k <= 18; k++) { // a smooth curve through the points
        float u = k / 3.0; int i = min(int(u), 5); float f = u - i;
        float3 p0 = v[max(i - 1, 0)], p1 = v[i], p2 = v[i + 1], p3 = v[min(i + 2, 6)];
        float3 b = 0.5 * (2 * p1 + (p2 - p0) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f + (3 * p1 - p0 - 3 * p2 + p3) * f * f * f);
        float rb = mix(r[i], r[i + 1], f);
        d = min(d, cone(p, a, b, ra, rb)); a = b; ra = rb;
    }
    // Brow tine, reaching over the face, with its small paddle.
    d = smin(d, cone(p, v[0] + float3(0,0.03,0), float3(1.03,1.69,0.05), 0.02, 0.016), 0.015);
    d = smin(d, cone(p, float3(1.03,1.69,0.05), float3(1.14,1.79,0.045), 0.016, 0.006), 0.02);
    d = smin(d, cone(p, float3(1.02,1.69,0.05), float3(1.15,1.70,0.045), 0.014, 0.006), 0.02);
    // Bez tine.
    d = smin(d, cone(p, v[1], float3(0.88,1.86,0.20), 0.019, 0.013), 0.015);
    d = smin(d, cone(p, float3(0.88,1.86,0.20), float3(0.99,1.95,0.19), 0.013, 0.005), 0.012);
    d = smin(d, cone(p, float3(0.87,1.85,0.20), float3(0.90,2.00,0.22), 0.012, 0.005), 0.012);
    // Back tine and the crown.
    d = smin(d, cone(p, v[3], float3(0.46,2.09,0.33), 0.015, 0.005), 0.015);
    d = smin(d, cone(p, v[4], float3(0.60,2.36,0.36), 0.016, 0.005), 0.015);
    d = smin(d, cone(p, v[5], float3(0.76,2.48,0.32), 0.015, 0.005), 0.015);
    d = smin(d, cone(p, mix(v[5], v[6], 0.5), float3(0.89,2.49,0.28), 0.012, 0.004), 0.015);
    return d;
}

static float2 deer(float3 p, float ph) {
    float bound = length(p - float3(0.3, 1.15, 0)) - 1.75;
    if (bound > 0.5) return float2(bound, 0);
    float sway = 0.05 * sin(ph * 2 * M_PI_F);
    // The back flexes as it gallops.
    float3 q = p; q.y -= 0.035 * sin(ph * 2 * M_PI_F + p.x * 1.7);
    float az = abs(q.z);
    float3 m = float3(q.x, q.y, az);
    // Torso
    float d = ball(q, float3(0.30, 1.00, 0), float3(0.36, 0.285, 0.215));
    d = smin(d, ball(q, float3(-0.10, 0.985, 0), float3(0.46, 0.265, 0.225)), 0.12);
    d = smin(d, ball(q, float3(-0.47, 1.04, 0), float3(0.29, 0.255, 0.19)), 0.12);
    d = smin(d, ball(m, float3(0.36, 0.95, 0.10), float3(0.17, 0.25, 0.115)), 0.08);   // shoulder
    d = smin(d, ball(m, float3(-0.50, 0.96, 0.10), float3(0.20, 0.25, 0.105)), 0.08);  // haunch
    d = smin(d, ball(q, float3(0.30, 1.20, 0), float3(0.20, 0.10, 0.09)), 0.10);       // withers
    // Neck, with the shaggy winter mane beneath
    float3 h = q; h.y -= sway * smoothstep(0.4, 1.0, q.x);
    d = smin(d, cone(h, float3(0.44, 1.08, 0), float3(0.84, 1.40, 0), 0.205, 0.112), 0.12);
    d = smin(d, ball(h, float3(0.62, 1.06, 0), float3(0.17, 0.24, 0.115)), 0.12);
    d = smin(d, ball(h, float3(0.74, 1.17, 0), float3(0.12, 0.20, 0.085)), 0.08);
    // Head
    float3 hz = float3(h.x, h.y, abs(h.z));
    float hd = cone(h, float3(0.88, 1.475, 0), float3(1.05, 1.405, 0), 0.105, 0.077);
    hd = smin(hd, cone(h, float3(1.03, 1.41, 0), float3(1.235, 1.315, 0), 0.071, 0.058), 0.05);
    hd = smin(hd, ball(h, float3(1.255, 1.305, 0), float3(0.056, 0.052, 0.055)), 0.03);
    hd = smin(hd, cone(h, float3(0.98, 1.375, 0), float3(1.20, 1.265, 0), 0.055, 0.034), 0.04);          // jaw
    hd = smin(hd, length(hz - float3(0.985, 1.485, 0.062)) - 0.030, 0.035);                               // brow
    hd = smax(hd, -(length(hz - float3(1.012, 1.462, 0.093)) - 0.021), 0.018);                            // socket
    hd = smax(hd, -cone(h, float3(1.21, 1.268, -0.07), float3(1.21, 1.268, 0.07), 0.006, 0.006), 0.01);   // mouth
    hd = smax(hd, -(length(hz - float3(1.293, 1.318, 0.028)) - 0.013), 0.012);                            // nostril
    d = smin(d, hd, 0.06);
    // Ears
    float3 e = hz - float3(0.845, 1.535, 0.085); float ca = 0.55, sa = 0.835;
    float3 er = float3(e.x * 0.86 + e.z * 0.5, e.y, 0); (void)er;
    float3 el = float3(e.x + 0.02, e.y * ca + e.z * sa, -e.y * sa + e.z * ca);
    float ear = ball(el, float3(-0.02, 0.085, 0), float3(0.038, 0.105, 0.02));
    ear = smax(ear, -ball(el, float3(0.012, 0.09, 0.0), float3(0.026, 0.075, 0.016)), 0.012);
    d = smin(d, ear, 0.025);
    // Tail
    d = smin(d, cone(q, float3(-0.74, 1.13, 0), float3(-0.84, 1.10 + 0.02 * sin(ph * 12.566), 0), 0.055, 0.035), 0.05);
    // Legs: a gallop, hind pair and fore pair out of step
    float trunk = d;
    float hoof = 1e3, w = ph * 2 * M_PI_F;
    #define STRIDE(o) sin(w + (o))
    #define FOLD(o) max(0.0, sin(w + (o) + 1.35))
    float3 LF = float3(0.37, 0.33, 0.085), LH = float3(0.36, 0.38, 0.09);
    float l1 = leg(q, float3(0.38, 0.90, 0.115), 0.30 + 0.72 * STRIDE(0.0), 0.12 + 1.45 * FOLD(0.0), LF, 0.92, 1, hoof);
    float l2 = leg(q, float3(0.38, 0.90, -0.115), 0.30 + 0.72 * STRIDE(-0.75), 0.12 + 1.45 * FOLD(-0.75), LF, 0.92, 1, hoof);
    // Hind legs: thigh forward, hock folding the other way
    float l3 = leg(q, float3(-0.50, 0.93, 0.105), 0.10 + 0.66 * STRIDE(2.7), 0.30 + 0.95 * FOLD(2.5), LH, 1.12, 1, hoof);
    float l4 = leg(q, float3(-0.50, 0.93, -0.105), 0.10 + 0.66 * STRIDE(2.05), 0.30 + 0.95 * FOLD(1.85), LH, 1.12, 1, hoof);
    d = smin(d, min(min(l1, l2), min(l3, l4)), 0.055);
    float smoothd = d;
    if (d < 0.08) { // coat: long on the neck and belly, short on the face and legs
        float longh = smoothstep(1.02, 0.72, h.x) * smoothstep(0.35, 0.62, h.x) + 0.35 * smoothstep(0.62, 0.8, q.y) * smoothstep(0.95, 0.7, h.x);
        d -= (fbm(float3(q.x * 26 + q.y * 14, q.y * 9 - q.x * 5, q.z * 26)) - 0.45) * 0.030 * longh + (noise(q * float3(60, 34, 60)) - 0.5) * 0.004;
    }
    float2 res = float2(d, FUR);
    res = pick(res, float2(hoof, HOOF));
    res = pick(res, float2(min(antler(h, 1), antler(h, -1)), ANTLER));
    res = pick(res, float2(length(hz - float3(1.010, 1.462, 0.074)) - 0.0215, EYE));
    res = pick(res, float2(ball(h, float3(1.297, 1.325, 0), float3(0.022, 0.026, 0.036)), NOSE));
    // Harness: girth, breast collar, bridle and bells
    float girth = max(trunk - 0.014, abs(q.x - 0.13 + (q.y - 1.0) * 0.10) - 0.024);
    float3 cn = normalize(float3(0.80, 0.60, 0)); float along = dot(q - float3(0.50, 1.06, 0), cn);
    float collar = max(trunk - 0.020, abs(along) - 0.030);
    float trace_ = max(trunk - 0.013, max(abs(q.y - 0.985 - 0.04 * q.x) - 0.014, max(q.x - 0.44, -q.x - 0.62)));
    float bridle = max(hd - 0.007, abs(dot(h - float3(1.13, 1.37, 0), normalize(float3(0.9, -0.43, 0)))) - 0.010);
    bridle = min(bridle, max(hd - 0.007, abs(dot(h - float3(0.93, 1.47, 0), normalize(float3(0.95, -0.30, 0)))) - 0.010));
    res = pick(res, float2(min(min(girth, collar), min(trace_, bridle)), STRAP));
    float bells = 1e3;
    for (int i = -3; i <= 3; i++) {
        float t = float(i) * 0.36; // around the collar
        float3 c = float3(0.50, 1.06, 0) + float3(0.60 * -cos(t), -0.80 * -cos(t), 0) * -0.315 + float3(0, 0, sin(t) * 0.225);
        bells = min(bells, length(q - c) - 0.030);
    }
    bells = min(bells, torus(q, float3(0.13, 1.275, 0), float3(1, 0, 0), 0.028, 0.008));
    return pick(res, float2(bells, GOLD));
}
// ── Santa and the sleigh ───────────────────────────────────────────────────
constant float2 hull[66] = { {-1.0200,1.4200}, {-1.0730,1.4244}, {-1.1093,1.3978}, {-1.1300,1.3600}, {-1.1326,1.3148}, {-1.1196,1.2585}, {-1.1000,1.2000}, {-1.0733,1.1415}, {-1.0400,1.0807}, {-1.0100,1.0200}, {-0.9885,0.9600}, {-0.9704,0.9000}, {-0.9500,0.8400}, {-0.9267,0.7789}, {-0.9011,0.7178}, {-0.8700,0.6600}, {-0.8337,0.6052}, {-0.7919,0.5537}, {-0.7400,0.5100}, {-0.6807,0.4763}, {-0.6115,0.4504}, {-0.5200,0.4300}, {-0.3941,0.4150}, {-0.2459,0.4056}, {-0.1000,0.4000}, {0.0378,0.3972}, {0.1733,0.3983}, {0.3000,0.4050}, {0.4159,0.4165}, {0.5230,0.4335}, {0.6200,0.4600}, {0.7070,0.4981}, {0.7841,0.5457}, {0.8500,0.6000}, {0.9019,0.6626}, {0.9426,0.7319}, {0.9800,0.8000}, {1.0178,0.8663}, {1.0522,0.9315}, {1.0800,0.9900}, {1.1026,1.0404}, {1.1185,1.0841}, {1.1200,1.1200}, {1.1011,1.1511}, {1.0678,1.1744}, {1.0300,1.1800}, {0.9922,1.1604}, {0.9500,1.1230}, {0.9000,1.0800}, {0.8422,1.0311}, {0.7767,0.9767}, {0.7000,0.9300}, {0.6104,0.8948}, {0.5096,0.8674}, {0.4000,0.8500}, {0.2807,0.8426}, {0.1526,0.8452}, {0.0200,0.8600}, {-0.1193,0.8881}, {-0.2630,0.9285}, {-0.4000,0.9800}, {-0.5281,1.0459}, {-0.6496,1.1230}, {-0.7600,1.2000}, {-0.8596,1.2837}, {-0.9481,1.3674} };
constant float2 track[45] = { {-1.1800,0.1700}, {-1.1442,0.1541}, {-1.0962,0.1309}, {-1.0202,0.1073}, {-0.9000,0.0900}, {-0.7144,0.0811}, {-0.4775,0.0769}, {-0.2269,0.0755}, {0.0000,0.0750}, {0.2018,0.0742}, {0.3956,0.0744}, {0.5716,0.0773}, {0.7200,0.0850}, {0.8323,0.0967}, {0.9156,0.1119}, {0.9837,0.1323}, {1.0500,0.1600}, {1.1178,0.1962}, {1.1800,0.2397}, {1.2347,0.2883}, {1.2800,0.3400}, {1.3168,0.3965}, {1.3456,0.4581}, {1.3641,0.5207}, {1.3700,0.5800}, {1.3602,0.6393}, {1.3369,0.6994}, {1.3051,0.7523}, {1.2700,0.7900}, {1.2280,0.8101}, {1.1781,0.8169}, {1.1291,0.8127}, {1.0900,0.8000}, {1.0608,0.7741}, {1.0375,0.7356}, {1.0230,0.6943}, {1.0200,0.6600}, {1.0340,0.6320}, {1.0619,0.6062}, {1.0938,0.5873}, {1.1200,0.5800}, {1.1392,0.5906}, {1.1562,0.6150}, {1.1702,0.6419}, {1.1800,0.6600} };
static float profile(float2 p) {
    float d = dot(p - hull[0], p - hull[0]), s = 1;
    for (int i = 0, j = 65; i < 66; j = i, i++) {
        float2 e = hull[j] - hull[i], w = p - hull[i], b = w - e * saturate(dot(w, e) / dot(e, e));
        d = min(d, dot(b, b));
        bool3 c = bool3(p.y >= hull[i].y, p.y < hull[j].y, e.x * w.y > e.y * w.x);
        if (all(c) || all(!c)) s = -s;
    }
    return s * sqrt(d);
}
static float2 gift(float3 p, float3 c, float3 b, float turn, float tilt, int id) {
    p -= c; float cs = cos(turn), sn = sin(turn); p.xz = float2(cs * p.x - sn * p.z, sn * p.x + cs * p.z);
    cs = cos(tilt); sn = sin(tilt); p.xy = float2(cs * p.x - sn * p.y, sn * p.x + cs * p.y);
    float d = box(p, b, 0.012), band = min(abs(p.x), abs(p.z)) - 0.022;
    float2 r = pick(float2(d, id), float2(max(d - 0.005, band), RIBBON));
    float3 q = float3(abs(p.x), p.y - b.y - 0.035, p.z);
    float bow = max(torus(q, float3(0.045, 0.005, 0), normalize(float3(0, 0.25, 1)), 0.035, 0.012), -1.0);
    return pick(r, float2(min(bow, length(p - float3(0, b.y + 0.02, 0)) - 0.02), RIBBON));
}
static float3 headSpace(float3 p) { // his head turned to look at us
    float3 h = p - float3(-0.10, 1.805, 0); float c = cos(0.62), s = sin(0.62), t = 0.07;
    h = float3(c * h.x - s * h.z, h.y, s * h.x + c * h.z);
    return float3(cos(t) * h.x - sin(t) * h.y, sin(t) * h.x + cos(t) * h.y, h.z);
}
static float2 santa(float3 p) {
    float3 m = float3(p.x, p.y, abs(p.z));
    float fold = (fbm(p * float3(7, 9, 7)) - 0.45) * 0.05, fluff = (fbm(p * 64) - 0.45) * 0.026 + (fbm(p * 18) - 0.45) * 0.022;
    // Coat
    float body = ball(p, float3(-0.15, 1.14, 0), float3(0.33, 0.32, 0.32));
    body = smin(body, ball(p, float3(-0.20, 1.40, 0), float3(0.25, 0.25, 0.27)), 0.14);
    body = smin(body, cone(m, float3(-0.14, 0.92, 0.12), float3(0.36, 0.90, 0.17), 0.17, 0.13), 0.12); // lap
    float arm = cone(m, float3(-0.19, 1.51, 0.23), float3(0.01, 1.22, 0.37), 0.125, 0.105);
    arm = smin(arm, cone(m, float3(0.01, 1.22, 0.37), float3(0.33, 1.27, 0.23), 0.105, 0.085), 0.05);
    float coat = smin(body, arm, 0.05) + fold;
    float2 r = float2(coat, COAT);
    // Fur trim: front, hem of the sleeves, collar
    float strip = max(body - 0.028 - fluff, max(abs(p.z) - 0.048, -(p.x + 0.12))) ;
    float3 wd = normalize(float3(0.32, 0.05, -0.14));
    float cuff = torus(m, float3(0.32, 1.268, 0.235), wd, 0.070, 0.042) - fluff;
    float neck = torus(p, float3(-0.15, 1.585, 0), normalize(float3(0.25, 1, 0)), 0.155, 0.062) - fluff;
    r = pick(r, float2(min(strip, min(cuff, neck)), WHITEFUR));
    // Belt and buckle
    float by = p.y - 1.085 - 0.10 * (p.x + 0.15);
    r = pick(r, float2(max(body - 0.024, abs(by) - 0.048), BLACK));
    float3 bk = p - float3(0.195, 1.118, 0); float buckle = max(box(bk, float3(0.022, 0.070, 0.082), 0.012), -box(bk, float3(0.1, 0.040, 0.050), 0.01));
    r = pick(r, float2(buckle, GOLD));
    // Mittens, closed on the reins
    float mitt = smin(ball(m, float3(0.425, 1.285, 0.19), float3(0.080, 0.066, 0.060)), ball(m, float3(0.405, 1.345, 0.165), float3(0.045, 0.030, 0.028)), 0.03);
    r = pick(r, float2(mitt, BLACK));
    // Face
    float3 h = headSpace(p), hm = float3(h.x, h.y, abs(h.z));
    float face = ball(h, float3(0), float3(0.142, 0.162, 0.132));
    face = smin(face, ball(hm, float3(0.098, -0.026, 0.058), float3(0.046, 0.040, 0.042)), 0.03);      // cheeks
    face = smin(face, ball(hm, float3(0.112, 0.064, 0.050), float3(0.036, 0.020, 0.044)), 0.03);       // brow
    face = smax(face, -(length(hm - float3(0.142, 0.030, 0.050)) - 0.020), 0.02);
    face = smin(face, cone(h, float3(0.135, 0.020, 0), float3(0.166, -0.022, 0), 0.016, 0.029), 0.018); // nose
    face = smin(face, ball(hm, float3(0.155, -0.026, 0.020), float3(0.018, 0.016, 0.016)), 0.012);
    r = pick(r, float2(face, SKIN));
    r = pick(r, float2(length(hm - float3(0.118, 0.026, 0.049)) - 0.0205, EYE));
    float lock_ = (noise(float3(h.x * 58, h.y * 10 + h.x * 9, h.z * 58)) - 0.5) * 0.022 + (fbm(p * 17) - 0.45) * 0.040;
    float beard = ball(h, float3(0.070, -0.185, 0), float3(0.120, 0.165, 0.140));
    beard = smin(beard, ball(h, float3(0.085, -0.320, 0), float3(0.085, 0.140, 0.085)), 0.08);
    beard = smin(beard, ball(hm, float3(0.020, -0.050, 0.115), float3(0.072, 0.110, 0.034)), 0.05);    // sideburns
    beard = smin(beard, ball(h, float3(-0.075, -0.02, 0), float3(0.115, 0.150, 0.142)), 0.05);         // hair behind
    float tash = cone(hm, float3(0.158, -0.066, 0.012), float3(0.118, -0.108, 0.098), 0.029, 0.013);
    beard = min(beard, tash);
    beard = min(beard, cone(hm, float3(0.142, 0.077, 0.026), float3(0.118, 0.080, 0.085), 0.013, 0.008)); // eyebrows
    r = pick(r, float2(beard + lock_ * 0.8, BEARD));
    // Hat, streaming behind him
    float hat = cone(h, float3(-0.030, 0.115, 0), float3(-0.130, 0.270, 0.01), 0.148, 0.098);
    hat = smin(hat, cone(h, float3(-0.130, 0.270, 0.01), float3(-0.330, 0.300, 0.03), 0.098, 0.058), 0.05);
    hat = smin(hat, cone(h, float3(-0.330, 0.300, 0.03), float3(-0.470, 0.215, 0.04), 0.058, 0.026), 0.04);
    r = pick(r, float2(hat + fold * 0.5, COAT));
    r = pick(r, float2(torus(h, float3(-0.010, 0.105, 0), normalize(float3(0.22, 1, 0)), 0.132, 0.042) - fluff, WHITEFUR));
    return pick(r, float2(length(h - float3(-0.510, 0.180, 0.045)) - 0.062 - fluff, WHITEFUR));
}
static float2 sleigh(float3 p) {
    float az = abs(p.z);
    float side = profile(p.xy);
    float2 e = float2(side + 0.02, az - 0.43); float solid = min(max(e.x, e.y), 0.0) + length(max(e, 0.0)) - 0.02;
    float2 ie = float2(profile(p.xy - float2(0, 0.085)) + 0.045, az - 0.385); float hollow = min(max(ie.x, ie.y), 0.0) + length(max(ie, 0.0));
    float2 r = float2(max(solid, -hollow), LACQUER);
    // Gilded edges, an inlaid line and a row of scrolls
    float trim = length(float2(side, az - 0.445)) - 0.021;
    float inlay = max(abs(side + 0.085) - 0.0075, abs(az - 0.452) - 0.006);
    float2 g = float2(p.x + 0.05, p.y - 0.66); float cell = clamp(round(g.x / 0.26), -2.0, 2.0); float2 c = float2(g.x - cell * 0.26, g.y);
    float ang = atan2(c.y, c.x * (fmod(abs(cell), 2.0) > 0.5 ? -1 : 1)), rad = length(c);
    float swirl = max(abs(rad - (0.030 + 0.0115 * (ang + M_PI_F))) - 0.0085, rad - 0.105);
    swirl = max(min(swirl, rad - 0.020), abs(az - 0.452) - 0.007);
    float curl = min(length(float3(p.x + 1.055, p.y - 1.335, max(az - 0.44, 0.0))) - 0.058, length(float3(p.x - 1.035, p.y - 1.10, max(az - 0.44, 0.0))) - 0.052);
    r = pick(r, float2(min(min(trim, inlay), min(swirl, curl)), GOLD));
    // Runners
    float3 m = float3(p.x, p.y, az - 0.35); float run = 1e3;
    for (int i = 0; i < 44; i++) run = min(run, cone(m, float3(track[i], 0), float3(track[i + 1], 0), 0.030 - 0.00025 * i, 0.030 - 0.00025 * i));
    for (int i = 0; i < 3; i++) { float x = -0.62 + 0.56 * i; run = min(run, cone(m, float3(x, 0.09, 0), float3(x + 0.06, 0.43, -0.03), 0.019, 0.024)); run = min(run, length(m - float3(x + 0.03, 0.26, -0.015)) - 0.036); }
    run = min(run, cone(m, float3(0.88, 0.60, 0.03), float3(1.08, 0.62, 0.0), 0.018, 0.018));
    r = pick(r, float2(run, GOLD));
    // Seat back and the sack of presents
    r = pick(r, float2(box(p - float3(-0.50, 0.98, 0), float3(0.05, 0.30, 0.37), 0.04), WOOD));
    float cloth = (fbm(p * float3(6, 3.5, 6)) - 0.45) * 0.10;
    float sack = smin(ball(p, float3(-0.76, 1.14, 0), float3(0.25, 0.42, 0.34)), ball(p, float3(-0.72, 1.42, 0.02), float3(0.24, 0.22, 0.29)), 0.12);
    sack = max(sack, p.y - 1.56 - 0.03 * sin(p.z * 14)); 
    r = pick(r, float2(min(sack + cloth, torus(p, float3(-0.72, 1.555, 0.02), float3(0, 1, 0), 0.215, 0.035) + cloth * 0.6), SACK));
    if (p.y > 1.3 && p.x < -0.2) {
        r = pick(r, gift(p, float3(-0.64, 1.64, -0.12), float3(0.105, 0.115, 0.105), 0.5, 0.22, GIFT));
        r = pick(r, gift(p, float3(-0.86, 1.66, 0.03), float3(0.090, 0.140, 0.090), -0.3, -0.20, GIFT2));
        r = pick(r, gift(p, float3(-0.63, 1.62, 0.17), float3(0.085, 0.090, 0.085), 0.2, -0.1, STRAP));
    }
    return pick(r, santa(p));
}
//END

static float2 map(float3 p, constant Args &a) { return a.model == 0 ? deer(p, a.phase) : sleigh(p); }

static float3 normalAt(float3 p, constant Args &a) {
    float2 e = float2(1, -1) * 0.0012;
    return normalize(e.xyy * map(p + e.xyy, a).x + e.yyx * map(p + e.yyx, a).x + e.yxy * map(p + e.yxy, a).x + e.xxx * map(p + e.xxx, a).x);
}
static float shadow(float3 p, float3 l, constant Args &a) {
    float r = 1, t = 0.025;
    for (int i = 0; i < 40 && t < 2.6; i++) { float d = map(p + l * t, a).x; r = min(r, 14 * d / t); if (r < 0.01) break; t += clamp(d, 0.012, 0.16); }
    r = saturate(r); return r * r * (3 - 2 * r);
}
static float occlusion(float3 p, float3 n, constant Args &a) {
    float o = 0, s = 1;
    for (int i = 1; i <= 5; i++) { float h = 0.028 * i * i * 0.5 + 0.01; o += (h - map(p + n * h, a).x) * s; s *= 0.72; }
    return saturate(1 - 2.6 * o);
}

struct Mat { float3 c; float gloss; float spec; float metal; float soft; };
static Mat matFor(int id, float3 p, float3 n) {
    Mat m = { float3(0.5), 20, 0.05, 0, 0 };
    switch (id) {
    case FUR: {
        float3 back = float3(0.105, 0.062, 0.038), side = float3(0.215, 0.135, 0.083), cream = float3(0.60, 0.52, 0.42), dark = float3(0.060, 0.038, 0.026);
        float v = fbm(p * float3(5, 5, 5)) ;
        float3 c = mix(side, back, smoothstep(1.02, 1.24, p.y + v * 0.10) * smoothstep(0.75, 0.35, p.x));
        c = mix(c, cream * 0.80, smoothstep(0.90, 0.74, p.y + v * 0.08) * smoothstep(0.52, 0.72, p.y) * step(abs(p.x + 0.05), 0.42)); // belly
        c = mix(c, dark, smoothstep(0.78, 0.52, p.y + v * 0.10));                                   // legs
        float neck = smoothstep(0.36, 0.56, p.x + v * 0.14) * smoothstep(1.00, 0.80, p.x + v * 0.05) * smoothstep(0.70, 0.86, p.y);
        c = mix(c, cream, neck * 0.92);
        float face = smoothstep(0.86, 1.0, p.x); c = mix(c, float3(0.125, 0.078, 0.05), face);
        c = mix(c, cream * 0.85, smoothstep(1.175, 1.25, p.x + v * 0.03));                          // pale muzzle
        c = mix(c, cream, smoothstep(-0.66, -0.76, p.x + v * 0.05) * smoothstep(0.84, 0.95, p.y));  // rump
        float strand = noise(float3(p.x * 70 + p.y * 45, p.y * 24 - p.x * 14, p.z * 70)), fleck = noise(p * 130);
        c *= 0.66 + 0.52 * strand + 0.16 * fleck;
        m.c = c; m.gloss = 14; m.spec = 0.05; m.soft = 0.55; break; }
    case ANTLER: { float t = smoothstep(1.55, 2.45, p.y); m.c = mix(float3(0.13, 0.082, 0.05), float3(0.52, 0.41, 0.28), t) * (0.72 + 0.5 * fbm(p * float3(30, 12, 30))); m.gloss = 26; m.spec = 0.14; break; }
    case HOOF: m.c = float3(0.035, 0.03, 0.03); m.gloss = 40; m.spec = 0.25; break;
    case EYE: m.c = float3(0.012, 0.008, 0.006); m.gloss = 220; m.spec = 1.6; break;
    case NOSE: m.c = float3(0.05, 0.035, 0.035); m.gloss = 50; m.spec = 0.5; break;
    case STRAP: m.c = float3(0.30, 0.010, 0.016) * (0.85 + 0.3 * noise(p * 60)); m.gloss = 34; m.spec = 0.28; break;
    case GOLD: m.c = float3(0.90, 0.50, 0.12); m.gloss = 60; m.spec = 1.2; m.metal = 1; break;
    case LACQUER: m.c = float3(0.30, 0.004, 0.012); m.gloss = 140; m.spec = 1.0; break;
    case COAT: m.c = float3(0.36, 0.008, 0.014) * (0.66 + 0.6 * fbm(p * 40)); m.gloss = 9; m.spec = 0.04; m.soft = 0.7; break;
    case WHITEFUR: m.c = float3(0.86, 0.85, 0.83) * (0.72 + 0.42 * fbm(p * 62)); m.gloss = 8; m.spec = 0.02; m.soft = 0.8; break;
    case BEARD: m.c = float3(0.88, 0.87, 0.85) * (0.60 + 0.62 * noise(float3(p.x * 85, p.y * 15, p.z * 85))); m.gloss = 14; m.spec = 0.08; m.soft = 0.6; break;
    case SKIN: { float3 h = headSpace(p); float rosy = smoothstep(0.075, 0.02, length(float3(h.x - 0.12, h.y + 0.026, abs(h.z) - 0.068))) + smoothstep(0.05, 0.02, length(h - float3(0.17, -0.025, 0))); m.c = mix(float3(0.66, 0.36, 0.25), float3(0.70, 0.18, 0.13), 0.75 * saturate(rosy)); } m.gloss = 26; m.spec = 0.12; m.soft = 0.45; break;
    case BLACK: m.c = float3(0.022, 0.02, 0.022); m.gloss = 60; m.spec = 0.4; break;
    case SACK: m.c = float3(0.20, 0.115, 0.055) * (0.66 + 0.5 * fbm(p * 22) + 0.12 * sin(p.y * 260) * sin((p.x + p.z) * 260)); m.gloss = 8; m.spec = 0.03; m.soft = 0.4; break;
    case GIFT: m.c = float3(0.012, 0.13, 0.055); m.gloss = 50; m.spec = 0.35; break;
    case GIFT2: m.c = float3(0.02, 0.055, 0.24); m.gloss = 50; m.spec = 0.35; break;
    case RIBBON: m.c = float3(0.80, 0.50, 0.14); m.gloss = 60; m.spec = 0.7; m.metal = 0.5; break;
    case WOOD: m.c = float3(0.20, 0.10, 0.05) * (0.7 + 0.6 * noise(float3(p.x * 8, p.y * 60, p.z * 60))); m.gloss = 30; m.spec = 0.2; break;
    }
    return m;
}

static float3 sky(float3 d) { // what shiny things reflect: moonlit clouds, dark below
    float up = d.y * 0.5 + 0.5; float3 c = mix(float3(0.05, 0.06, 0.10), float3(0.46, 0.56, 0.78), smoothstep(0.25, 1.0, up));
    return c + float3(1.0, 0.86, 0.62) * 0.55 * smoothstep(0.55, 0.0, abs(d.y - 0.10)) * smoothstep(-0.2, 0.9, d.x);
}

static float4 shade(float2 uv, constant Args &a) {
    float yaw = 0.42, pitch = 0.10;
    float3 d = normalize(float3(-sin(yaw), -sin(pitch), cos(yaw))), r = normalize(cross(d, float3(0, 1, 0))), u = cross(r, d);
    float3 o = float3(a.centre.x, a.centre.y, 0) + r * uv.x * a.width + u * uv.y * a.width - d * 5;
    float t = 2.5; float2 h = 0; bool hit = false;
    for (int i = 0; i < 200; i++) { h = map(o + d * t, a); if (h.x < 0.0007) { hit = true; break; } t += h.x * 0.72; if (t > 8) break; }
    if (!hit) return 0;
    float3 p = o + d * t, n = normalAt(p, a); Mat m = matFor(int(h.y + 0.5), p, n);
    float3 key = normalize(float3(0.52, 0.72, -0.62)), fill = normalize(float3(-0.75, 0.15, -0.6)), rimL = normalize(float3(-0.45, 0.55, 0.75));
    float ao = occlusion(p, n, a), sh = shadow(p + n * 0.004, key, a);
    float nk = dot(n, key), wrap = m.soft * 0.45, dk = saturate((nk + wrap) / (1 + wrap)) * mix(sh, 1, m.soft * 0.12);
    float3 light = float3(1.0, 0.93, 0.82) * 1.75 * dk + float3(0.42, 0.55, 0.85) * 0.55 * saturate(dot(n, fill) * 0.6 + 0.4) * ao
                 + mix(float3(0.10, 0.09, 0.10), float3(0.36, 0.44, 0.62), n.y * 0.5 + 0.5) * 0.62 * ao;
    float3 c = m.c * light * (1 - 0.75 * m.metal);
    float3 hv = normalize(key - d); float fres = pow(1 - saturate(dot(n, -d)), 4.0);
    c += mix(float3(1), m.c, m.metal) * m.spec * pow(saturate(dot(n, hv)), m.gloss) * sh * 1.6;
    c += sky(reflect(d, n)) * mix(float3(m.spec * (0.12 + 0.9 * fres)), m.c * 1.25, m.metal) * ao;
    float rim = pow(1 - saturate(dot(n, -d)), 2.6) * saturate(dot(n, rimL) * 0.7 + 0.45);
    c += mix(float3(0.62, 0.74, 1.0), m.c, 0.35) * rim * (0.42 + 0.55 * m.soft) * ao;
    c *= 0.80; c = mix(float3(dot(c, float3(0.3, 0.59, 0.11))), c, 1.12);
    c = max(c, 0.0); c = c * (2.51 * c + 0.03) / (c * (2.43 * c + 0.59) + 0.14); // filmic
    return float4(pow(saturate(c), 1 / 2.2), 1);
}

kernel void render(texture2d<float, access::write> out [[texture(0)]], constant Args &a [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    uint2 id = uint2(g.x, g.y + a.y0); float4 sum = 0; int s = a.samples;
    for (int j = 0; j < s; j++) for (int i = 0; i < s; i++) {
        float2 px = (float2(id) + (float2(i, j) + 0.5) / s - a.size * 0.5) / a.size.x; px.y = -px.y;
        float4 c = shade(px, a); sum += float4(c.rgb * c.a, c.a);
    }
    out.write(sum / float(s * s), id);
}
