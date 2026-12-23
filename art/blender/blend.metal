// Santa's team in the style of an animated film: ray-marched models, rendered
// offline into sprites.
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
    float3 ba = b - a; float l2 = dot(ba, ba), rr = r1 - r2, a2 = l2 - rr * rr; if (a2 < 1e-3 * l2) return min(length(p - a) - r1, length(p - b) - r2); float unused = 0; float il2 = 1.0 / l2;
    float3 pa = p - a; float y = dot(pa, ba), z = y - l2; float3 q = pa * l2 - ba * y;
    float x2 = dot(q, q), y2 = y * y * l2, z2 = z * z * l2, k = sign(rr) * rr * rr * x2;
    if (sign(z) * a2 * z2 > k) return sqrt(x2 + z2) * il2 - r2;
    if (sign(y) * a2 * y2 < k) return sqrt(x2 + y2) * il2 - r1;
    return (sqrt(x2 * a2 * il2) + y * rr) * il2 - r1;
}
static float torus(float3 p, float3 c, float3 n, float R, float r) { p -= c; float h = dot(p, n); return length(float2(length(p - n * h) - R, h)) - r; }
#ifndef ONLY
#define ONLY 0
#endif
static bool mine(float2 v) { return int(floor(v.y + 0.02)) == ONLY; }
static float2 pick(float2 a, float2 b) { if (ONLY == 0) return a.x < b.x ? a : b; bool x = mine(a), y = mine(b); if (x && y) return a.x < b.x ? a : b; return x ? a : y ? b : float2(1e3, 0); }


enum { FUR = 1, ANTLER, HOOF, EYEBALL, NOSE, STRAP, GOLD, LACQUER, COAT, WHITEFUR, SKIN, BLACK, SACK, GIFT, RIBBON, BEARD, GIFT2, VELVET, GLOVE, BEAD, MOUTH, BOOT, GIFT3 };
// A material may carry a blend in its fraction (white socks on the legs).

// Catmull-Rom tube through points
template <int N> static float tube(float3 p, thread const float3 (&v)[N], float r0, float r1, int per) {
    float d = 1e3; float3 a = v[0]; float ra = r0; int total = (N - 1) * per;
    for (int k = 1; k <= total; k++) { float u = float(k) / per; int i = min(int(u), N - 2); float f = u - i;
        float3 p0 = v[max(i - 1, 0)], p1 = v[i], p2 = v[i + 1], p3 = v[min(i + 2, N - 1)];
        float3 b = 0.5 * (2 * p1 + (p2 - p0) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f + (3 * p1 - p0 - 3 * p2 + p3) * f * f * f);
        float rb = mix(r0, r1, float(k) / total); d = min(d, cone(p, a, b, ra, rb)); a = b; ra = rb; }
    return d;
}

// ── Reindeer ───────────────────────────────────────────────────────────────
static float leg(float3 p, float3 hip, float swing, float knee, float3 L, float fat, thread float &hoof) {
    float a = swing, b = a - knee, c = b + knee * 0.40 - 0.12;
    float3 k = hip + L.x * float3(sin(a), -cos(a), 0), f = k + L.y * float3(sin(b), -cos(b), 0), t = f + L.z * float3(sin(c), -cos(c), 0);
    float d = cone(p, hip, mix(hip, k, 0.6), 0.128 * fat, 0.070 * fat);
    d = smin(d, cone(p, mix(hip, k, 0.5), k, 0.076 * fat, 0.047), 0.07);
    d = smin(d, cone(p, k, f, 0.047, 0.034), 0.035);
    d = smin(d, cone(p, f, t, 0.036, 0.047), 0.03); // fluffy above the hoof
    float3 dir = normalize(t - f), side = float3(-dir.y, dir.x, 0); float3 q = p - t;
    float h = cone(p, t + dir * 0.012, t + dir * 0.062 + side * 0.012, 0.042, 0.052);
    h = max(h, dot(q, dir) - 0.083); h = smax(h, -(length(float2(q.z, min(0.0, dot(q, side) - 0.02))) - 0.008), 0.012); // cloven
    hoof = min(hoof, h);
    return d;
}
static float antler(float3 p, float s) {
    p.z *= s;
    float3 a[6] = { {0.835,1.76,0.050}, {0.775,1.87,0.125}, {0.700,2.03,0.225}, {0.690,2.20,0.300}, {0.765,2.35,0.325}, {0.875,2.455,0.305} };
    float d = tube(p, a, 0.036, 0.015, 4);
    float3 b[3] = { {0.800,1.84,0.095}, {0.945,1.905,0.135}, {1.010,2.030,0.140} }; d = smin(d, tube(p, b, 0.027, 0.013, 4), 0.035);
    float3 c[3] = { {0.700,2.045,0.235}, {0.840,2.125,0.265}, {0.925,2.250,0.262} }; d = smin(d, tube(p, c, 0.024, 0.012, 4), 0.032);
    float3 e[3] = { {0.695,2.225,0.305}, {0.600,2.320,0.360}, {0.575,2.430,0.372} }; d = smin(d, tube(p, e, 0.020, 0.011, 4), 0.03);
    return d;
}
constant float HK = 1.16;
static float3 deerHead(float3 p, float ph) { // where the head is, undone: nodding, enlarged, muzzle shortened
    float w = ph * 2 * M_PI_F; p.y -= 0.028 * sin(w + p.x * 1.7); p.y -= 0.035 * sin(w + 0.6) * smoothstep(0.35, 0.9, p.x);
    p = (p - float3(0.80, 1.58, 0)) / HK + float3(0.80, 1.60, 0); if (p.x > 0.98) p.x = 0.98 + (p.x - 0.98) * 1.24; return p;
}
static float2 deer(float3 p, float ph) {
    float bound = length(p - float3(0.25, 1.2, 0)) - 1.7; if (bound > 0.5) return float2(bound, 0);
    float w = ph * 2 * M_PI_F, nod = 0.035 * sin(w + 0.6);
    float3 q = p; q.y -= 0.028 * sin(w + p.x * 1.7);
    float3 m = float3(q.x, q.y, abs(q.z));
    // Body: deep chest, tucked waist
    float d = ball(q, float3(0.27, 1.02, 0), float3(0.33, 0.285, 0.205));
    d = smin(d, ball(q, float3(-0.10, 1.045, 0), float3(0.44, 0.225, 0.195)), 0.14);
    d = smin(d, ball(q, float3(-0.44, 1.07, 0), float3(0.265, 0.235, 0.185)), 0.13);
    d = smin(d, ball(m, float3(0.32, 0.97, 0.095), float3(0.15, 0.22, 0.105)), 0.10);
    d = smin(d, ball(m, float3(-0.46, 1.00, 0.095), float3(0.185, 0.23, 0.10)), 0.10);
    // A long neck and a soft white bib
    float3 h = q; h.y -= nod * smoothstep(0.35, 0.9, q.x);
    d = smin(d, cone(h, float3(0.40, 1.12, 0), float3(0.78, 1.54, 0), 0.195, 0.118), 0.15);
    d = smin(d, ball(h, float3(0.55, 1.12, 0), float3(0.155, 0.24, 0.125)), 0.12);
    float trunk = d;
    // Head, larger than life
    float3 body_ = h; h = deerHead(p, ph); float3 z = float3(h.x, h.y, abs(h.z));
    float hd = ball(h, float3(0.860, 1.650, 0), float3(0.140, 0.128, 0.118));
    hd = smin(hd, cone(h, float3(0.93, 1.610, 0), float3(1.165, 1.520, 0), 0.093, 0.064), 0.07);
    hd = smin(hd, ball(h, float3(1.185, 1.512, 0), float3(0.074, 0.062, 0.070)), 0.04);
    hd = smin(hd, ball(z, float3(0.965, 1.575, 0.055), float3(0.090, 0.062, 0.052)), 0.05); // cheeks
    float3 ec = float3(0.968, 1.662, 0.074);
    hd = smax(hd, -(length(z - (ec + float3(0.012, -0.004, 0.016))) - 0.044), 0.014);
    float lid = length(z - ec - float3(-0.006, 0.004, -0.010)) - 0.0560; hd = smin(hd, max(lid, -(length(z - (ec + float3(0.012, -0.002, 0.018))) - 0.0520)), 0.012); // a soft rim round a wide-open eye
    float3 sm[4] = { {1.235,1.470,0.0}, {1.200,1.468,0.045}, {1.130,1.488,0.074}, {1.075,1.524,0.083} }; // a smile
    hd = smax(hd, -tube(z, sm, 0.0055, 0.0045, 4), 0.010);
    d = smin(d, hd * HK * 0.86, 0.08);
    // Ears: broad, soft, out to the sides
    float3 e = z - float3(0.795, 1.720, 0.085); float3 ax = normalize(float3(-0.42, 0.40, 0.82)), fr = normalize(cross(ax, float3(0.1, 1, 0.1))), up = cross(fr, ax);
    float3 el = float3(dot(e, ax), dot(e, up), dot(e, fr)); if (fr.x < 0) el.z = -el.z;
    float ear = ball(el, float3(0.105, 0, 0), float3(0.130, 0.058, 0.026));
    float inner = ball(el, float3(0.110, 0, 0.022), float3(0.100, 0.036, 0.017)); ear = smax(ear, -inner, 0.018);
    d = smin(d, ear * HK, 0.03);
    // Tail, held up
    d = smin(d, cone(q, float3(-0.655, 1.20, 0), float3(-0.755, 1.315 + 0.02 * sin(w * 2), 0), 0.058, 0.036), 0.05);
    // Legs
    float hoof = 1e3; float3 LF = float3(0.36, 0.33, 0.085), LH = float3(0.36, 0.37, 0.09);
    #define ST(o) sin(w + (o))
    #define FO(o) max(0.0, sin(w + (o) + 1.35))
    float l = leg(q, float3(0.34, 0.92, 0.105), 0.28 + 0.70 * ST(0.0), 0.10 + 1.50 * FO(0.0), LF, 0.86, hoof);
    l = min(l, leg(q, float3(0.34, 0.92, -0.105), 0.28 + 0.70 * ST(-0.75), 0.10 + 1.50 * FO(-0.75), LF, 0.86, hoof));
    l = min(l, leg(q, float3(-0.47, 0.96, 0.10), 0.08 + 0.64 * ST(2.7), 0.28 + 0.95 * FO(2.5), LH, 1.05, hoof));
    l = min(l, leg(q, float3(-0.47, 0.96, -0.10), 0.08 + 0.64 * ST(2.05), 0.28 + 0.95 * FO(1.85), LH, 1.05, hoof));
    d = smin(d, l, 0.06);
    float sock = 1 - smoothstep(0.035, 0.125, hoof + 0.02 * (noise(q * 40) - 0.5));
    float2 r = float2(d, FUR + 0.45 * sock);
    r = pick(r, float2(hoof, HOOF));
    r = pick(r, float2(min(antler(h, 1), antler(h, -1)) * HK, ANTLER));
    r = pick(r, float2((length(z - ec) - 0.0510) * HK, EYEBALL));
    float nose = ball(h, float3(1.252, 1.545, 0), float3(0.040, 0.037, 0.052)); nose = smax(nose, -(length(z - float3(1.285, 1.535, 0.027)) - 0.010), 0.010);
    r = pick(r, float2(nose * HK * 0.8, NOSE));
    // Harness: a wide studded collar with a medallion, girth and traces
    float3 cn = normalize(float3(0.76, 0.65, 0)); float along = dot(q - float3(0.47, 1.09, 0), cn);
    float collar = max(trunk - 0.018, abs(along) - 0.036), girth = max(trunk - 0.014, abs(q.x - 0.10 + (q.y - 1.0) * 0.08) - 0.030);
    float tr = max(trunk - 0.013, max(abs(q.y - 1.045 + 0.05 * q.x) - 0.024, max(q.x - 0.50, -q.x - 0.60)));
    r = pick(r, float2(min(min(collar, girth), tr), STRAP));
    float g = 1e3; for (int i = 1; i <= 4; i++) { float t = i * 0.46; float3 c = float3(0.47, 1.09, 0) + float3(0.65, -0.76, 0) * 0.300 * cos(t) + float3(0, 0, 0.207 * sin(t)); g = min(g, ball(m, c, float3(0.019))); }
    float3 mc = float3(0.47, 1.09, 0) + float3(0.65, -0.76, 0) * 0.318; float3 mq = q - mc; float3 mn = normalize(float3(0.72, -0.69, 0)); float mh = dot(mq, mn), mr = length(mq - mn * mh);
    g = min(g, max(mr - 0.062, abs(mh) - 0.014) - 0.006); g = min(g, length(float2(mr - 0.040, mh - 0.022)) - 0.009); g = min(g, length(mq - mn * 0.022) - 0.017);
    float3 bk = m - float3(0.105, 1.045, 0.200); float buckle = max(box(bk, float3(0.044, 0.040, 0.020), 0.010), -box(bk, float3(0.025, 0.021, 0.06), 0.006)); g = min(g, buckle);
    g = min(g, torus(q, float3(0.09, 1.300, 0), float3(1, 0, 0), 0.028, 0.0085));
    return pick(r, float2(g, GOLD));
}

// ── Sleigh ─────────────────────────────────────────────────────────────────
constant float2 hull[168] = { {-1.0000,1.6300}, {-1.0194,1.6285}, {-1.0386,1.6238}, {-1.0569,1.6158}, {-1.0739,1.6046}, {-1.0888,1.5899}, {-1.1010,1.5717}, {-1.1100,1.5500}, {-1.1151,1.5235}, {-1.1168,1.4918}, {-1.1157,1.4563}, {-1.1127,1.4182}, {-1.1085,1.3786}, {-1.1041,1.3388}, {-1.1000,1.3000}, {-1.0960,1.2616}, {-1.0913,1.2222}, {-1.0860,1.1821}, {-1.0801,1.1416}, {-1.0738,1.1009}, {-1.0670,1.0603}, {-1.0600,1.0200}, {-1.0532,0.9794}, {-1.0466,0.9380}, {-1.0399,0.8963}, {-1.0324,0.8551}, {-1.0236,0.8149}, {-1.0129,0.7763}, {-1.0000,0.7400}, {-0.9852,0.7053}, {-0.9693,0.6715}, {-0.9519,0.6391}, {-0.9326,0.6083}, {-0.9111,0.5796}, {-0.8870,0.5534}, {-0.8600,0.5300}, {-0.8308,0.5097}, {-0.8000,0.4921}, {-0.7669,0.4770}, {-0.7310,0.4641}, {-0.6916,0.4530}, {-0.6482,0.4434}, {-0.6000,0.4350}, {-0.5457,0.4285}, {-0.4853,0.4244}, {-0.4204,0.4222}, {-0.3528,0.4212}, {-0.2841,0.4209}, {-0.2159,0.4207}, {-0.1500,0.4200}, {-0.0846,0.4188}, {-0.0176,0.4174}, {0.0497,0.4163}, {0.1162,0.4157}, {0.1809,0.4159}, {0.2425,0.4172}, {0.3000,0.4200}, {0.3538,0.4238}, {0.4050,0.4283}, {0.4536,0.4337}, {0.4995,0.4403}, {0.5426,0.4484}, {0.5828,0.4582}, {0.6200,0.4700}, {0.6539,0.4836}, {0.6845,0.4987}, {0.7122,0.5154}, {0.7372,0.5338}, {0.7599,0.5540}, {0.7808,0.5760}, {0.8000,0.6000}, {0.8170,0.6269}, {0.8313,0.6569}, {0.8434,0.6890}, {0.8538,0.7224}, {0.8630,0.7560}, {0.8715,0.7888}, {0.8800,0.8200}, {0.8885,0.8501}, {0.8967,0.8803}, {0.9041,0.9103}, {0.9106,0.9395}, {0.9156,0.9678}, {0.9188,0.9948}, {0.9200,1.0200}, {0.9192,1.0446}, {0.9167,1.0693}, {0.9127,1.0931}, {0.9069,1.1150}, {0.8996,1.1341}, {0.8906,1.1494}, {0.8800,1.1600}, {0.8669,1.1659}, {0.8511,1.1679}, {0.8334,1.1664}, {0.8146,1.1616}, {0.7955,1.1537}, {0.7771,1.1431}, {0.7600,1.1300}, {0.7442,1.1134}, {0.7289,1.0928}, {0.7140,1.0690}, {0.6992,1.0430}, {0.6846,1.0156}, {0.6699,0.9876}, {0.6550,0.9600}, {0.6407,0.9314}, {0.6275,0.9007}, {0.6145,0.8689}, {0.6009,0.8369}, {0.5862,0.8057}, {0.5695,0.7764}, {0.5500,0.7500}, {0.5279,0.7259}, {0.5040,0.7029}, {0.4782,0.6814}, {0.4508,0.6616}, {0.4219,0.6437}, {0.3916,0.6281}, {0.3600,0.6150}, {0.3264,0.6043}, {0.2902,0.5957}, {0.2524,0.5893}, {0.2137,0.5850}, {0.1749,0.5829}, {0.1367,0.5829}, {0.1000,0.5850}, {0.0642,0.5892}, {0.0285,0.5954}, {-0.0069,0.6038}, {-0.0417,0.6143}, {-0.0757,0.6271}, {-0.1085,0.6423}, {-0.1400,0.6600}, {-0.1700,0.6808}, {-0.1988,0.7047}, {-0.2265,0.7313}, {-0.2533,0.7597}, {-0.2794,0.7894}, {-0.3049,0.8198}, {-0.3300,0.8500}, {-0.3543,0.8806}, {-0.3776,0.9122}, {-0.4001,0.9447}, {-0.4223,0.9779}, {-0.4444,1.0117}, {-0.4669,1.0457}, {-0.4900,1.0800}, {-0.5137,1.1149}, {-0.5376,1.1508}, {-0.5616,1.1873}, {-0.5859,1.2239}, {-0.6104,1.2602}, {-0.6351,1.2957}, {-0.6600,1.3300}, {-0.6854,1.3642}, {-0.7113,1.3991}, {-0.7375,1.4337}, {-0.7637,1.4671}, {-0.7897,1.4982}, {-0.8152,1.5262}, {-0.8400,1.5500}, {-0.8643,1.5702}, {-0.8886,1.5877}, {-0.9126,1.6025}, {-0.9360,1.6143}, {-0.9585,1.6229}, {-0.9799,1.6282} };
constant float2 track[113] = { {-1.5000,0.3600}, {-1.5105,0.3536}, {-1.5258,0.3457}, {-1.5441,0.3364}, {-1.5637,0.3256}, {-1.5829,0.3136}, {-1.5998,0.3002}, {-1.6128,0.2857}, {-1.6200,0.2700}, {-1.6232,0.2517}, {-1.6247,0.2302}, {-1.6239,0.2066}, {-1.6200,0.1822}, {-1.6124,0.1581}, {-1.6003,0.1356}, {-1.5831,0.1158}, {-1.5600,0.1000}, {-1.5324,0.0881}, {-1.5014,0.0790}, {-1.4663,0.0722}, {-1.4263,0.0672}, {-1.3804,0.0635}, {-1.3280,0.0605}, {-1.2681,0.0579}, {-1.2000,0.0550}, {-1.1211,0.0524}, {-1.0309,0.0507}, {-0.9322,0.0498}, {-0.8275,0.0494}, {-0.7193,0.0494}, {-0.6103,0.0496}, {-0.5030,0.0499}, {-0.4000,0.0500}, {-0.2977,0.0500}, {-0.1920,0.0502}, {-0.0851,0.0505}, {0.0212,0.0509}, {0.1249,0.0516}, {0.2239,0.0525}, {0.3163,0.0536}, {0.4000,0.0550}, {0.4751,0.0563}, {0.5436,0.0574}, {0.6062,0.0585}, {0.6638,0.0600}, {0.7171,0.0621}, {0.7670,0.0651}, {0.8144,0.0693}, {0.8600,0.0750}, {0.9028,0.0819}, {0.9416,0.0895}, {0.9770,0.0979}, {1.0094,0.1075}, {1.0393,0.1183}, {1.0674,0.1305}, {1.0941,0.1444}, {1.1200,0.1600}, {1.1450,0.1777}, {1.1688,0.1976}, {1.1909,0.2192}, {1.2113,0.2422}, {1.2296,0.2661}, {1.2456,0.2907}, {1.2592,0.3154}, {1.2700,0.3400}, {1.2781,0.3655}, {1.2838,0.3927}, {1.2871,0.4209}, {1.2881,0.4494}, {1.2868,0.4773}, {1.2834,0.5038}, {1.2777,0.5283}, {1.2700,0.5500}, {1.2592,0.5697}, {1.2448,0.5885}, {1.2278,0.6060}, {1.2087,0.6219}, {1.1887,0.6356}, {1.1683,0.6468}, {1.1485,0.6551}, {1.1300,0.6600}, {1.1116,0.6611}, {1.0920,0.6586}, {1.0718,0.6530}, {1.0519,0.6450}, {1.0330,0.6351}, {1.0159,0.6239}, {1.0013,0.6120}, {0.9900,0.6000}, {0.9818,0.5866}, {0.9758,0.5705}, {0.9719,0.5529}, {0.9700,0.5344}, {0.9700,0.5160}, {0.9717,0.4985}, {0.9751,0.4829}, {0.9800,0.4700}, {0.9875,0.4591}, {0.9982,0.4491}, {1.0112,0.4401}, {1.0256,0.4325}, {1.0406,0.4264}, {1.0552,0.4222}, {1.0687,0.4200}, {1.0800,0.4200}, {1.0898,0.4235}, {1.0992,0.4307}, {1.1081,0.4405}, {1.1162,0.4519}, {1.1237,0.4636}, {1.1302,0.4746}, {1.1356,0.4838}, {1.1400,0.4900} };
static float profile(float2 p) {
    float d = 1e3, s = 1;
    for (int i = 0, j = 168 - 1; i < 168; j = i, i++) { float2 e = hull[j] - hull[i], w = p - hull[i], b = w - e * saturate(dot(w, e) / dot(e, e)); d = min(d, dot(b, b));
        bool3 c = bool3(p.y >= hull[i].y, p.y < hull[j].y, e.x * w.y > e.y * w.x); if (all(c) || all(!c)) s = -s; }
    return s * sqrt(d);
}
static float curlArc(float2 p, float2 c, float r, float turn, float dir, float w) { // a scroll that winds in to a bead
    p -= c; p.x *= dir; float a = atan2(p.y, p.x) - turn; a -= 2 * M_PI_F * floor(a / (2 * M_PI_F)); float R = length(p), d = length(p) - w * 1.9;
    for (int k = 0; k < 2; k++) { float t = (a + 2 * M_PI_F * k) / (2 * M_PI_F); if (t < 1.35) d = min(d, abs(R - r * (0.30 + 0.62 * t)) - w * (0.55 + 0.45 * t)); }
    return d;
}
static float leaf(float2 p, float2 a, float2 b, float w) { float2 e = b - a; float t = saturate(dot(p - a, e) / dot(e, e)); return length(p - a - e * t) - w * sin(M_PI_F * (0.12 + 0.86 * t)); }
static float ornament(float2 p) { // a gilded spray, mirrored about its stem
    p.x = abs(p.x);
    float d = leaf(p, float2(0, -0.17), float2(0, 0.20), 0.020);
    d = min(d, curlArc(p, float2(0.072, 0.045), 0.056, 2.6, 1, 0.0085)); d = min(d, curlArc(p, float2(0.064, -0.090), 0.046, -2.4, 1, 0.0080));
    d = min(d, leaf(p, float2(0.01, 0.06), float2(0.085, 0.165), 0.017)); d = min(d, leaf(p, float2(0.01, -0.03), float2(0.135, -0.015), 0.014)); d = min(d, leaf(p, float2(0.0, -0.13), float2(0.055, -0.185), 0.013));
    return min(d, length(p - float2(0, 0.0)) - 0.026);
}
static float2 gift(float3 p, float3 c, float3 b, float turn, float tilt, int id) {
    p -= c; float cs = cos(turn), sn = sin(turn); p.xz = float2(cs * p.x - sn * p.z, sn * p.x + cs * p.z); cs = cos(tilt); sn = sin(tilt); p.xy = float2(cs * p.x - sn * p.y, sn * p.x + cs * p.y);
    float d = box(p, b, 0.014), band = min(abs(p.x), abs(p.z)) - 0.022; float2 r = pick(float2(d, id), float2(max(d - 0.006, band), RIBBON));
    float3 q = float3(abs(p.x), p.y - b.y - 0.034, p.z); return pick(r, float2(min(torus(q, float3(0.045, 0.006, 0), normalize(float3(0, 0.3, 1)), 0.034, 0.013), length(p - float3(0, b.y + 0.02, 0)) - 0.021), RIBBON));
}
static float3 headSpace(float3 p) { float3 h = (p - float3(-0.215, 2.005, 0)) / 1.22; float c = cos(0.60), s = sin(0.60), t = 0.05; h = float3(c * h.x - s * h.z, h.y, s * h.x + c * h.z); return float3(cos(t) * h.x - sin(t) * h.y, sin(t) * h.x + cos(t) * h.y, h.z); }
static float crease(float3 p) { // cloth gathering in soft, slanting folds
    float3 q = p + 0.10 * float3(noise(p * 3.1), noise(p * 3.3 + 7), noise(p * 2.9 + 3)); float a = 1 - abs(2 * noise(float3(q.x * 5 + q.y * 3, q.y * 10 - q.x * 4, q.z * 5)) - 1), b = 1 - abs(2 * noise(float3(q.x * 9 - q.y * 5, q.y * 15 + q.x * 4, q.z * 8) + 11) - 1);
    return 0.009 * pow(a, 4.0) + 0.003 * pow(b, 5.0); }
static float2 santa(float3 p) {
    float3 m = float3(p.x, p.y, abs(p.z)); float fold = (fbm(p * float3(5, 6.5, 5)) - 0.45) * 0.045 + crease(p), fluff = -0.012 + (fbm(p * 14) - 0.45) * 0.020;
    // Round tummy, big shoulders, coat flaring over his lap
    float body = ball(p, float3(-0.265, 1.290, 0), float3(0.335, 0.300, 0.330)); body = smin(body, ball(p, float3(-0.315, 1.560, 0), float3(0.270, 0.260, 0.300)), 0.16);
    float skirt = smin(body, ball(p, float3(-0.235, 1.065, 0), float3(0.385, 0.150, 0.350)), 0.10);
    float leg_ = cone(m, float3(-0.20, 1.010, 0.165), float3(0.185, 1.020, 0.200), 0.165, 0.135); leg_ = smin(leg_, cone(m, float3(0.185, 1.020, 0.200), float3(0.255, 0.760, 0.205), 0.135, 0.110), 0.07);
    float arm = cone(m, float3(-0.310, 1.665, 0.265), float3(-0.105, 1.375, 0.385), 0.145, 0.118); arm = smin(arm, cone(m, float3(-0.105, 1.375, 0.385), float3(0.165, 1.422, 0.305), 0.118, 0.078), 0.06);
    float drape = smin(skirt, leg_ - 0.006, 0.07), edge = dot(p - float3(0.100, 1.100, 0), normalize(float3(0.86, -0.50, 0)));
    float2 r = float2(min(min(smin(skirt, arm, 0.05), smin(leg_, skirt, 0.03)), max(drape - 0.014, edge)) + fold, COAT);
    // White fur: down the front, hem, cuffs, collar, boot tops
    float strip = max(body - 0.032 - fluff, max(abs(p.z) - 0.060, -(p.x + 0.20)));
    strip = min(strip, max(drape - 0.036 - fluff, max(abs(p.z) - 0.055, max(edge, 0.02 - p.x))));
    float hem = length(max(float2(abs(drape - 0.014) - 0.022, abs(edge) - 0.026), 0.0)) - 0.024 - fluff;
    float cuff = torus(m, float3(0.186, 1.426, 0.297), normalize(float3(0.32, 0.05, -0.060)), 0.062, 0.041) - fluff, neck = torus(p, float3(-0.275, 1.775, 0), normalize(float3(0.25, 1, 0)), 0.170, 0.075) - fluff;
    float knee = torus(m, float3(0.257, 0.735, 0.205), normalize(float3(-0.26, 1, 0)), 0.098, 0.044) - fluff;
    r = pick(r, float2(min(min(strip, hem), min(min(cuff, neck), knee)), WHITEFUR));
    // Boots
    float boot = cone(m, float3(0.262, 0.70, 0.205), float3(0.275, 0.560, 0.205), 0.095, 0.088); boot = smin(boot, cone(m, float3(0.280, 0.545, 0.205), float3(0.420, 0.530, 0.212), 0.082, 0.072), 0.05); r = pick(r, float2(max(boot, 0.470 - p.y), BOOT));
    // Belt
    r = pick(r, float2(max(body - 0.026, abs(p.y - 1.215 - 0.08 * (p.x + 0.2)) - 0.055), BLACK));
    float3 bk = p - float3(0.082, 1.238, 0); r = pick(r, float2(max(box(bk, float3(0.024, 0.084, 0.098), 0.016), -box(bk, float3(0.1, 0.050, 0.062), 0.012)), GOLD));
    // White gloves closed round the reins
    // Each finger bends at two knuckles and comes back round to the palm, thumb on top.
    float gl = ball(m, float3(0.292, 1.446, 0.246), float3(0.070, 0.074, 0.050)); gl = smin(gl, cone(m, float3(0.170, 1.424, 0.296), float3(0.265, 1.442, 0.258), 0.060, 0.056), 0.03);
    float fingers = 1e3;
    for (int i = 0; i < 4; i++) { float y = 1.494 - 0.0345 * i, s = i == 3 ? 0.88 : i == 1 ? 1.05 : 1.0, dy = -0.004 * i; float3 k0 = float3(0.312, y, 0.262), k1 = float3(0.312 + 0.066 * s, y + dy, 0.246), k2 = float3(0.312 + 0.074 * s, y + dy * 1.6, 0.196), k3 = float3(0.318, y + dy * 1.8, 0.186);
        float f = cone(m, k0, k1, 0.0235, 0.0225); f = smin(f, cone(m, k1, k2, 0.0225, 0.0205), 0.006); f = smin(f, cone(m, k2, k3, 0.0205, 0.0185), 0.006); fingers = i == 0 ? f : smin(fingers, f, 0.0045); }
    gl = smin(gl, fingers, 0.010);
    float th = cone(m, float3(0.255, 1.490, 0.222), float3(0.322, 1.526, 0.206), 0.030, 0.0255); th = smin(th, cone(m, float3(0.322, 1.526, 0.206), float3(0.372, 1.522, 0.216), 0.0255, 0.0205), 0.008); gl = smin(gl, th, 0.010);
    for (int i = 0; i < 3; i++) { float y = 1.477 - 0.030 * i; gl = smin(gl, cone(m, float3(0.245, y, 0.302 - 0.004 * i), float3(0.305, y, 0.290), 0.0045, 0.0035), 0.008); } // stitched ribs on the back
    r = pick(r, float2(gl, GLOVE));
    // ── Head, in its own space (scaled up)
    float3 h = headSpace(p), z = float3(h.x, h.y, abs(h.z)); const float K = 1.22;
    if (length(h - float3(0, 0.02, 0)) > 0.75) return r;
    float face = ball(h, float3(0, 0.005, 0), float3(0.146, 0.160, 0.142));
    face = smin(face, ball(z, float3(0.104, -0.016, 0.070), float3(0.056, 0.047, 0.054)), 0.035); // apple cheeks
    face = smin(face, ball(z, float3(0.106, 0.066, 0.052), float3(0.038, 0.018, 0.046)), 0.03);
    face = smax(face, -(length((z - float3(0.150, 0.022, 0.056)) * float3(1, 1.02, 1)) - 0.028), 0.014); face = smin(face, max(length(z - float3(0.124, 0.022, 0.054)) - 0.0355, dot(z - float3(0.124, 0.022, 0.054), normalize(float3(0.05, -1.0, 0.0))) + 0.022), 0.008); face = smin(face, max(length(z - float3(0.124, 0.022, 0.054)) - 0.0365, dot(z - float3(0.124, 0.022, 0.054), normalize(float3(0.10, 1.0, -0.12))) + 0.0195), 0.010);
    face = smin(face, ball(h, float3(0.168, -0.010, 0), float3(0.043, 0.035, 0.040)), 0.016);      // button nose
    face = smin(face, ball(z, float3(-0.015, -0.005, 0.145), float3(0.026, 0.040, 0.016)), 0.015);
    r = pick(r, float2(face * K, SKIN)); r = pick(r, float2((length(z - float3(0.124, 0.022, 0.054)) - 0.0305) * K, BEAD));
    // Beard: overlapping locks that curl at the ends
    float beard = ball(h, float3(0.050, -0.165, 0), float3(0.125, 0.135, 0.150)); beard = smin(beard, ball(h, float3(-0.080, -0.030, 0), float3(0.110, 0.155, 0.150)), 0.05); beard = smin(beard, ball(z, float3(0.015, -0.045, 0.128), float3(0.060, 0.115, 0.034)), 0.04);
    for (int j = 0; j < 3; j++) for (int i = -3; i <= 3; i++) { float u = i / 3.0 + (j & 1 ? 0.16 : 0.0), a = u * 1.15, len = (0.300 - 0.085 * j) * (1 - 0.30 * u * u), R = 0.118 - 0.012 * j;
        float3 s0 = float3(R * cos(a) * 0.95 + 0.012 * j, -0.105, R * sin(a) * 1.05), s1 = s0 + float3(0.050 * cos(a) + 0.014 * j, -len * 0.60, 0.030 * sin(a)), s2 = s0 + float3(0.018 * cos(a) + 0.018 * j, -len, 0.012 * sin(a) + 0.030 * (i & 1 ? 1 : -1));
        beard = smin(beard, cone(h, s0, s1, 0.040, 0.043), 0.014); beard = smin(beard, cone(h, s1, s2, 0.043, 0.016), 0.012); }
    float3 mu[4] = { {0.166,-0.052,0.004}, {0.172,-0.070,0.050}, {0.140,-0.070,0.104}, {0.100,-0.024,0.138} };
    float tash = cone(z, float3(0.163, -0.056, 0.0), float3(0.166, -0.070, 0.045), 0.027, 0.031); tash = smin(tash, cone(z, float3(0.166, -0.070, 0.045), float3(0.138, -0.076, 0.098), 0.031, 0.024), 0.012); tash = smin(tash, cone(z, float3(0.138, -0.076, 0.098), float3(0.104, -0.036, 0.142), 0.024, 0.010), 0.012); float smile = ball(float3(h.x, h.y - 9.0 * h.z * h.z, h.z), float3(0.154, -0.130, 0), float3(0.040, 0.038, 0.068));
    beard = smax(beard, -(smile - 0.004), 0.010); beard = min(beard, tash); beard = min(beard, tube(z, (float3[3]){ {0.160,0.097,0.026}, {0.152,0.106,0.064}, {0.118,0.074,0.110} }, 0.021, 0.012, 4));
    beard += 0.006; beard = max(beard, max(h.x - 0.212, h.y - 0.145)); 
    r = pick(r, float2(beard * K, BEARD)); r = pick(r, float2((smile + 0.013) * K, MOUTH));
    // Hat with a plump band, tail falling behind
    h.y -= 0.020; h.x += 0.010;
    float hat = cone(h, float3(-0.020, 0.140, 0), float3(-0.055, 0.250, -0.012), 0.164, 0.124);
    float3 ht[4] = { {-0.055,0.250,-0.012}, {-0.105,0.330,-0.105}, {-0.135,0.265,-0.225}, {-0.120,0.110,-0.265} }; hat = smin(hat, tube(h, ht, 0.118, 0.036, 5), 0.05);
    if (length(h.xz) < 0.195) hat = max(hat, -dot(h - float3(-0.012, 0.135, 0), normalize(float3(-0.16, 1, 0))));
    r = pick(r, float2((hat + fold * 0.55) * K, COAT));
    r = pick(r, float2((torus(h, float3(-0.012, 0.135, 0), normalize(float3(-0.16, 1, 0)), 0.152, 0.046) - fluff * 0.8) * K, WHITEFUR));
    return pick(r, float2((length(h - float3(-0.112, 0.050, -0.272)) - 0.064 - fluff * 0.8) * K, WHITEFUR));
}
static float2 sleigh(float3 p) {
    float az = abs(p.z), side = profile(p.xy);
    float2 e = float2(side + 0.03, az - 0.455); float solid = min(max(e.x, e.y), 0.0) + length(max(e, 0.0)) - 0.03;
    float2 ie = float2(profile(p.xy - float2(0, 0.10)) + 0.050, az - 0.415); float hollow = min(max(ie.x, ie.y), 0.0) + length(max(ie, 0.0));
    float2 r = float2(max(solid, -hollow), LACQUER);
    // Heavy gilded edge and carved sprays
    float trim = length(float2(side * 0.9, az - 0.470)) - 0.030;
    float2 a = float2(p.x + 0.700, p.y - 0.815), b = float2(p.x - 0.735, p.y - 0.800); float cs = cos(0.22), sn = sin(0.22); a = float2(cs * a.x - sn * a.y, sn * a.x + cs * a.y) / 1.05;
    float orn = min(ornament(a) * 1.05, ornament(b / 0.62) * 0.62); orn = min(orn, curlArc(p.xy, float2(-0.27, 0.545), 0.060, 0.2, 1, 0.009)); orn = min(orn, curlArc(p.xy, float2(0.33, 0.530), 0.055, 0.2, -1, 0.009)); orn = min(orn, leaf(p.xy, float2(-0.21, 0.525), float2(0.27, 0.515), 0.012));
    float relief = length(max(float2(orn + 0.006, abs(az - 0.485) - 0.006), 0.0)) - 0.007 + min(max(orn + 0.006, abs(az - 0.485) - 0.006), 0.0);
    float scroll = max(curlArc(p.xy, float2(-1.045, 1.560), 0.105, 0.4, 1, 0.020), az - 0.500); scroll = min(scroll, max(curlArc(p.xy, float2(0.850, 1.120), 0.100, 2.6, -1, 0.020), az - 0.500)); scroll = max(scroll, 0.400 - az) - 0.004;
    r = pick(r, float2(min(min(trim, relief), scroll), GOLD));
    // Crest over the seat back
    float3 c = p - float3(-1.03, 1.66, 0); float cr = 1e3; for (int i = 0; i <= 3; i++) { float t = i * 0.42; float3 tip = float3(-0.02, 0.215 * cos(t), 0.300 * sin(t)); float3 cz = float3(c.x, c.y, abs(c.z)); cr = min(cr, cone(cz, float3(0, -0.02, 0.05 * i), tip, 0.016, 0.026 - 0.002 * i)); cr = min(cr, length(cz - tip * 1.06) - 0.042 + 0.004 * i); cr = min(cr, torus(cz, float3(0, 0.03, 0), float3(1, 0, 0), 0.115, 0.014)); }
    r = pick(r, float2(min(cr, cone(float3(c.x, c.y, az), float3(0, -0.04, 0), float3(0, -0.06, 0.42), 0.036, 0.030)), GOLD));
    // Padded velvet
    float3 v = p - float3(-0.80, 1.300, 0); float pad = box(float3(v.x + 0.42 * v.y, v.y, v.z), float3(0.075, 0.36, 0.385), 0.07); float2 tuft = float2(v.y / 0.17, p.z / 0.17); tuft = abs(tuft - round(tuft)); pad += 0.018 * exp(-dot(tuft, tuft) * 26);
    r = pick(r, float2(min(pad, box(p - float3(-0.40, 0.830, 0), float3(0.36, 0.085, 0.395), 0.06)), VELVET));
    // Runners
    float3 m = float3(p.x, p.y, az - 0.385); float run = 1e3;
    for (int i = 0; i < 113 - 1; i++) { float3 A = float3(track[i], 0), B = float3(track[i + 1], 0), ba = B - A, pa = m - A; float t = saturate(dot(pa, ba) / dot(ba, ba)); float3 q = pa - ba * t; float2 f = float2(length(q.xy) - 0.026, abs(q.z) - 0.034); run = min(run, length(max(f, 0.0)) + min(max(f.x, f.y), 0.0) - 0.010); }
    for (int i = 0; i < 4; i++) { float x = -0.80 + 0.44 * i; run = min(run, cone(m, float3(x - 0.05, 0.10, 0), float3(x + 0.04, 0.46, 0), 0.024, 0.030)); }
    run = min(run, cone(float3(p.x, p.y, az), float3(1.02, 0.36, 0), float3(1.02, 0.36, 0.385), 0.022, 0.022));
    run = min(run, box(p - float3(-1.32, 0.42, 0), float3(0.27, 0.022, 0.36), 0.015));
    r = pick(r, float2(run, GOLD));
    // The sack rides behind
    if (p.x < -0.75) { float cl = (fbm(p * float3(5, 3, 5)) - 0.45) * 0.09; float s = smin(ball(p, float3(-1.420, 0.800, -0.04), float3(0.300, 0.370, 0.350)), ball(p, float3(-1.420, 1.090, -0.04), float3(0.255, 0.210, 0.290)), 0.12); s = max(s, p.y - 1.215 - 0.02 * sin(p.z * 13));
        r = pick(r, float2(min(s + cl, torus(p, float3(-1.420, 1.205, -0.04), float3(0, 1, 0), 0.232, 0.038) + cl * 0.5), SACK));
        r = pick(r, gift(p, float3(-1.270, 1.300, -0.120), float3(0.105, 0.115, 0.105), 0.5, 0.18, GIFT)); r = pick(r, gift(p, float3(-1.450, 1.310, 0.020), float3(0.088, 0.140, 0.088), -0.3, -0.18, GIFT2)); r = pick(r, gift(p, float3(-1.275, 1.290, 0.150), float3(0.085, 0.095, 0.085), 0.2, -0.1, GIFT3)); }
    return pick(r, santa(p));
}
static float2 map(float3 p, constant Args &a) { return a.model == 0 ? deer(p, a.phase) : sleigh(p); }

static float3 normalAt(float3 p, constant Args &a) { float2 e = float2(1, -1) * 0.0011; return normalize(e.xyy * map(p + e.xyy, a).x + e.yyx * map(p + e.yyx, a).x + e.yxy * map(p + e.yxy, a).x + e.xxx * map(p + e.xxx, a).x); }
static float shadow(float3 p, float3 l, constant Args &a) { float r = 1, t = 0.02; for (int i = 0; i < 44 && t < 2.8; i++) { float d = map(p + l * t, a).x; r = min(r, 7.5 * d / t); if (r < 0.01) break; t += clamp(d, 0.012, 0.16); } r = saturate(r); return r * r * (3 - 2 * r); }
static float occlusion(float3 p, float3 n, constant Args &a) { float o = 0, s = 1; for (int i = 1; i <= 6; i++) { float h = 0.012 + 0.012 * i * i * 0.62; o += (h - map(p + n * h, a).x) * s; s *= 0.76; } return saturate(1 - 2.0 * o); }

struct Mat { float3 c; float gloss, spec, metal, soft; };
static Mat matFor(float id_, float3 p, float phase) {
    int id = int(floor(id_ + 0.02)); float f = saturate((id_ - id) / 0.45); Mat m = { float3(0.5), 20, 0.05, 0, 0 };
    switch (id) {
    case FUR: {
        float3 brown = float3(0.150, 0.078, 0.046), deep = float3(0.078, 0.041, 0.026), white = float3(0.78, 0.73, 0.66); float v = fbm(p * 6);
        float3 c = mix(brown, deep, smoothstep(1.05, 1.28, p.y + v * 0.08) * smoothstep(0.55, 0.25, p.x));
        c = mix(c, white, smoothstep(0.93, 0.84, p.y + v * 0.05) * smoothstep(0.72, 0.80, p.y) * smoothstep(0.42, 0.30, abs(p.x + 0.08)) * 0.85);
        // White from throat to chest; brown runs down the back of the neck
        float front = dot(p - float3(0.40, 1.12, 0), normalize(float3(0.76, -0.65, 0))); float neck = smoothstep(-0.050, 0.035, front + (v - 0.45) * 0.10) * smoothstep(0.38, 0.47, p.x + v * 0.05) * smoothstep(0.76, 0.86, p.y) * smoothstep(1.66, 1.50, p.y + p.x * 0.06);
        float3 hh = deerHead(p, phase); neck *= 1 - smoothstep(-0.035, 0.035, hh.y - 1.500 + (v - 0.45) * 0.05) * smoothstep(0.70, 0.76, hh.x); // stops at the jaw
        c = mix(c, white, neck);
        float3 z = float3(hh.x, hh.y, abs(hh.z)); c = mix(c, white * float3(0.92, 0.84, 0.76), smoothstep(0.066, 0.040, length((z - float3(1.17, 1.470, 0.02)) * float3(0.42, 1, 0.75)))); // pale chin
        { float3 e = z - float3(0.795, 1.720, 0.085); float3 ax = normalize(float3(-0.42, 0.40, 0.82)), fr = normalize(cross(ax, float3(0.1, 1, 0.1))), up = cross(fr, ax); float3 el = float3(dot(e, ax), dot(e, up), dot(e, fr)); if (fr.x < 0) el.z = -el.z;
          c = mix(c, float3(0.70, 0.40, 0.31), smoothstep(1.10, 0.80, length(float2((el.x - 0.110) / 0.100, el.y / 0.036))) * step(0.0, el.z + 0.004) * step(0.02, el.x)); }
        c = mix(c, white, smoothstep(-0.625, -0.665, p.x) * smoothstep(1.02, 1.12, p.y)); c = mix(c, deep, smoothstep(0.62, 0.45, p.y) * 0.45); c = mix(c, white, f);
        float strand = noise(float3(p.x * 85 + p.y * 40, p.y * 26 - p.x * 12, p.z * 85)); c *= 0.80 + 0.34 * strand; m.c = c; m.gloss = 12; m.spec = 0.05; m.soft = 0.75; break; }
    case ANTLER: { float t = smoothstep(1.80, 2.42, p.y); m.c = mix(float3(0.145, 0.078, 0.042), float3(0.52, 0.36, 0.22), t * t) * (0.84 + 0.30 * noise(p * float3(26, 8, 26))); m.gloss = 34; m.spec = 0.22; m.soft = 0.25; break; }
    case HOOF: m.c = float3(0.022, 0.017, 0.016); m.gloss = 60; m.spec = 0.45; break;
    case EYEBALL: { float3 z = deerHead(p, phase); z.z = abs(z.z); z -= float3(0.968, 1.662, 0.074); float3 look = normalize(float3(0.56, -0.02, 0.83)); float a = acos(clamp(dot(normalize(z), look), -1.0, 1.0));
        m.c = mix(float3(0.88, 0.86, 0.83), float3(0.17, 0.075, 0.030), smoothstep(1.12, 1.06, a)); m.c = mix(m.c, float3(0.040, 0.016, 0.007), smoothstep(0.76, 0.98, a) * smoothstep(1.13, 1.07, a)); m.c = mix(m.c, float3(0.004), smoothstep(0.64, 0.56, a));  m.gloss = 380; m.spec = 1.8; break; }
    case BEAD: { float3 h = headSpace(p); float3 e = float3(h.x, h.y, abs(h.z)) - float3(0.124, 0.022, 0.054); float a = acos(clamp(dot(normalize(e), normalize(float3(1, -0.02, 0.05))), -1.0, 1.0)); m.c = mix(float3(0.86, 0.84, 0.82), float3(0.10, 0.045, 0.020), smoothstep(1.00, 0.94, a)); m.c = mix(m.c, float3(0.003), smoothstep(0.64, 0.58, a)); } m.gloss = 320; m.spec = 2.0; break;
    case NOSE: m.c = float3(0.030, 0.020, 0.019); m.gloss = 70; m.spec = 0.9; break;
    case STRAP: m.c = float3(0.36, 0.010, 0.016); m.gloss = 46; m.spec = 0.38; break;
    case GOLD: m.c = float3(1.00, 0.55, 0.15); m.gloss = 60; m.spec = 1.3; m.metal = 1; break;
    case LACQUER: m.c = float3(0.27, 0.005, 0.012); m.gloss = 90; m.spec = 0.7; break;
    case VELVET: m.c = float3(0.17, 0.005, 0.011); m.gloss = 8; m.spec = 0.05; m.soft = 0.7; break;
    case COAT: m.c = float3(0.45, 0.010, 0.014) ; m.gloss = 9; m.spec = 0.05; m.soft = 0.8; break;
    case WHITEFUR: m.c = float3(0.88, 0.86, 0.83) ; m.gloss = 8; m.spec = 0.02; m.soft = 1.0; break;
    case GLOVE: m.c = float3(0.86, 0.84, 0.81); m.gloss = 12; m.spec = 0.05; m.soft = 0.8; break;
    case BEARD: m.c = float3(0.90, 0.885, 0.86) ; m.gloss = 18; m.spec = 0.07; m.soft = 0.9; break;
    case SKIN: { float3 h = headSpace(p); float rosy = smoothstep(0.080, 0.015, length(float3(h.x - 0.125, h.y + 0.022, abs(h.z) - 0.082))) + smoothstep(0.050, 0.015, length(h - float3(0.180, -0.008, 0))); m.c = mix(float3(0.74, 0.40, 0.27), float3(0.78, 0.17, 0.12), 0.72 * saturate(rosy)); m.gloss = 26; m.spec = 0.13; m.soft = 0.75; break; }
    case MOUTH: { float3 h = headSpace(p); float y = h.y - 9.0 * h.z * h.z; m.c = mix(float3(0.10, 0.006, 0.010), float3(0.62, 0.13, 0.13), smoothstep(-0.140, -0.147, y) * smoothstep(0.048, 0.036, abs(h.z))); m.c = mix(m.c, float3(0.88, 0.85, 0.79), smoothstep(-0.1195, -0.1165, y)); } m.gloss = 40; m.spec = 0.2; break;
    case BLACK: m.c = float3(0.020, 0.018, 0.019); m.gloss = 60; m.spec = 0.5; break;
    case BOOT: m.c = float3(0.016, 0.014, 0.015); m.gloss = 90; m.spec = 0.8; break;
    case SACK: m.c = float3(0.25, 0.145, 0.070) * (0.74 + 0.4 * fbm(p * 20) + 0.08 * sin(p.y * 220) * sin((p.x + p.z) * 220)); m.gloss = 8; m.spec = 0.03; m.soft = 0.5; break;
    case GIFT: m.c = float3(0.012, 0.16, 0.065); m.gloss = 50; m.spec = 0.35; break;
    case GIFT2: m.c = float3(0.02, 0.07, 0.30); m.gloss = 50; m.spec = 0.35; break;
    case GIFT3: m.c = float3(0.40, 0.012, 0.02); m.gloss = 50; m.spec = 0.35; break;
    case RIBBON: m.c = float3(0.95, 0.62, 0.20); m.gloss = 60; m.spec = 0.8; m.metal = 0.6; break;
    }
    return m;
}
static float3 studio(float3 d) { // big soft lamps for the gold and lacquer to reflect
    float up = d.y * 0.5 + 0.5; float3 c = mix(float3(0.10, 0.055, 0.035), float3(0.30, 0.30, 0.36), smoothstep(0.2, 1.0, up));
    c += float3(1.0, 0.92, 0.80) * 1.9 * smoothstep(0.62, 0.90, dot(d, normalize(float3(0.45, 0.70, -0.62)))); c += float3(0.60, 0.72, 1.0) * 0.8 * smoothstep(0.70, 0.95, dot(d, normalize(float3(-0.75, 0.35, -0.35))));
    return c + float3(1.0, 0.75, 0.5) * 0.35 * smoothstep(0.30, 0.0, abs(d.y + 0.05));
}
static float4 shade(float2 uv, constant Args &a) {
    float yaw = 0.60, pitch = 0.13; float3 d = normalize(float3(-sin(yaw), -sin(pitch), cos(yaw))), r = normalize(cross(d, float3(0, 1, 0))), u = cross(r, d);
    float3 o = float3(a.centre.x, a.centre.y, 0) + r * uv.x * a.width + u * uv.y * a.width - d * 5; float t = 2.3; float2 h = 0; bool hit = false;
    for (int i = 0; i < 220; i++) { h = map(o + d * t, a); if (h.x < 0.0007) { hit = true; break; } t += h.x * 0.68; if (t > 8.2) break; }
    if (!hit) return 0;
    float3 p = o + d * t, n = normalAt(p, a); Mat m = matFor(h.y, p, a.phase);
    float3 key = normalize(float3(0.42, 0.74, -0.70)), fill = normalize(float3(-0.70, 0.22, -0.65)), rimL = normalize(float3(-0.35, 0.60, 0.75));
    float ao = occlusion(p, n, a), sh = shadow(p + n * 0.004, key, a), wrap = m.soft * 0.42, nk = dot(n, key);
    float dk = saturate((nk + wrap) / (1 + wrap)) * mix(sh, 1, m.soft * 0.16);
    float3 light = float3(1.0, 0.925, 0.82) * 1.95 * dk + float3(0.55, 0.66, 0.92) * 0.42 * saturate(dot(n, fill) * 0.6 + 0.4) * ao + mix(float3(0.20, 0.145, 0.115), float3(0.40, 0.44, 0.54), n.y * 0.5 + 0.5) * 0.78 * ao;
    light = mix(light, light * (1 + 0.25 * m.c), m.soft); // colour bouncing in soft things
    float3 c = m.c * light * (1 - 0.80 * m.metal); float3 hv = normalize(key - d); float fres = pow(1 - saturate(dot(n, -d)), 4.0);
    c += mix(float3(1), m.c, m.metal) * m.spec * pow(saturate(dot(n, hv)), m.gloss) * sh * 1.4;
    c += studio(reflect(d, n)) * mix(float3(m.spec * (0.07 + 0.65 * fres)), m.c * 0.95, m.metal) * mix(ao, 1, 0.25);
    c += mix(float3(0.75, 0.84, 1.0), m.c * 1.6, 0.45) * pow(1 - saturate(dot(n, -d)), 2.4) * (0.10 + 0.36 * saturate(dot(n, rimL) * 0.7 + 0.4)) * (0.4 + 0.8 * m.soft) * ao; // peach fuzz
    c = max(c * 0.66, 0.0); c = max(mix(float3(dot(c, float3(0.3, 0.59, 0.11))), c, 1.10), 0.0); c = c * (2.51 * c + 0.03) / (c * (2.43 * c + 0.59) + 0.14); return float4(pow(saturate(c), 1 / 2.2), 1);
}
struct Grid { float4 origin; int4 n; float voxel; float phase; int model; int z0; };
kernel void grid(device float *out [[buffer(0)]], constant Grid &g [[buffer(1)]], uint3 i [[thread_position_in_grid]]) {
    Args a; a.model = g.model; a.phase = g.phase; float3 p = g.origin.xyz + (float3(i) + float3(0, 0, g.z0)) * g.voxel; float2 r = a.model == 0 ? deer(p, a.phase) : a.model == 2 ? santa(p) : sleigh(p);
    out[(int(i.x) * g.n.y + int(i.y)) * g.n.z + int(i.z) + g.z0] = mine(r) ? clamp(r.x, -0.2, 0.2) : 0.2; }
kernel void paint(device packed_float3 *pt [[buffer(0)]], constant Grid &g [[buffer(1)]], uint i [[thread_position_in_grid]]) {
    float3 p = pt[i]; float2 r = g.model == 0 ? deer(p, g.phase) : g.model == 2 ? santa(p) : sleigh(p); pt[i] = matFor(mine(r) ? r.y : float(ONLY), p, g.phase).c; }
