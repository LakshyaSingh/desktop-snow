// Ice growing on a cold pane: Kobayashi's phase-field model of dendritic
// crystals, many seeds along two edges, each with its own orientation.
#include <metal_stdlib>
using namespace metal;
struct P { int n; float dt; float cold; uint seed; int step; int variant; };

static float h1(uint x) { x ^= x >> 16; x *= 0x7feb352dU; x ^= x >> 15; x *= 0x846ca68bU; x ^= x >> 16; return float(x) / 4294967295.0; }
static float h2(int2 p, uint s) { return h1(uint(p.x) * 73856093U ^ uint(p.y) * 19349663U ^ s * 83492791U); }
static float vn(float2 p, uint s) { int2 i = int2(floor(p)); float2 f = fract(p); f = f*f*(3-2*f);
    return mix(mix(h2(i,s), h2(i+int2(1,0),s), f.x), mix(h2(i+int2(0,1),s), h2(i+int2(1,1),s), f.x), f.y); }
static float fb(float2 p, uint s) { return .5*vn(p,s)+.25*vn(p*2.03,s+1)+.125*vn(p*4.1,s+2)+.0625*vn(p*8.3,s+3); }

// The corner is at (0,0). How far ice may reach: a front hugging both edges.
static float limit(float2 u, uint s) { // 0 at the edge, 1 at the front
    float along = max(u.x, u.y), in = min(u.x, u.y);
    float reach = 0.045 + 0.50 * exp(-pow(along / 0.44, 2.0)) + 0.26 * (mix(vn(float2(along * 7, 9), s), vn(float2(along * 7, 3), s), smoothstep(-0.09, 0.09, u.x - u.y)) - 0.4) * smoothstep(1.0, 0.5, along);
    return in / max(reach, 0.012);
}
// state: phase, temperature, orientation, when it froze
kernel void seedIce(texture2d<float, access::write> o [[texture(0)]], constant P &a [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    float2 u = float2(g) / a.n; float th = 0, ph = 0;
    for (int e = 0; e < 2; e++) {
        float along = (e ? g.y : g.x), in = (e ? g.x : g.y); int cell = 84; int k = int(along) / cell;
        float r = h2(int2(k, e), a.seed), at = (k + 0.2 + 0.6 * h2(int2(k, e + 5), a.seed)) * cell;
        float keep = smoothstep(1.0, 0.55, along / a.n) ;
        if (r < 0.35 + 0.65 * keep && distance(float2(along, in), float2(at, 0)) < 5.0) {
            ph = 1; float tilt = (h2(int2(k, e + 9), a.seed) - 0.5) * 1.9; th = e ? tilt : M_PI_2_F + tilt;
        }
    }
    for (int k = 0; k < 16; k++) { // stray crystals that caught a speck of dust
        float2 at = float2(h2(int2(k, 60), a.seed), h2(int2(k, 61), a.seed)); at = pow(at, 1.35) * 0.52; float f = limit(at, a.seed);
        if (f > 0.45 && f < 1.02 && distance(u, at) * a.n < 4.5) { ph = 1; th = h2(int2(k, 62), a.seed) * 6.28; }
    }
    float T = a.cold + 0.85 * smoothstep(0.62, 1.12, limit(u, a.seed));
    o.write(float4(ph, T, th, ph > 0 ? 0 : -1), g);
}
kernel void grow(texture2d<float, access::read> s [[texture(0)]], texture2d<float, access::write> o [[texture(1)]], constant P &a [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    const float dx = 0.03, tau = 0.0003, eb = 0.0100, del = 0.050, J = 6, al = 0.9, gam = 10, K = 1.9;
    int2 c = int2(g); int m = a.n - 1;
    float4 v[3][3]; for (int j = 0; j < 3; j++) for (int i = 0; i < 3; i++) v[j][i] = s.read(uint2(clamp(c + int2(i - 1, j - 1), 0, m)));
    float4 q = v[1][1];
    // A freezing cell takes the lattice direction of the crystal it joins, which
    // slowly turns as the ice advances: that's what curls the feathers.
    float th = q.z;
    if (q.x < 0.02) { float best = 0.001; for (int j = 0; j < 3; j++) for (int i = 0; i < 3; i++) if (v[j][i].x > best) { best = v[j][i].x; th = v[j][i].z; }
        if (best > 0.001) th += (fb(float2(c) / 520.0, a.seed + 40) - 0.47) * 0.0072; }
    #define PH(i,j) v[j][i].x
    float lapP = (2*(PH(0,1)+PH(2,1)+PH(1,0)+PH(1,2)) + PH(0,0)+PH(2,0)+PH(0,2)+PH(2,2) - 12*PH(1,1)) / (3*dx*dx);
    float lapT = (2*(v[1][0].y+v[1][2].y+v[0][1].y+v[2][1].y) + v[0][0].y+v[0][2].y+v[2][0].y+v[2][2].y - 12*q.y) / (3*dx*dx);
    // Anisotropic surface tension, from the four cell faces
    float2 F[4]; float2 gr[4] = {
        float2(PH(2,1)-PH(1,1), 0.25*(PH(1,2)+PH(2,2)-PH(1,0)-PH(2,0))), float2(PH(1,1)-PH(0,1), 0.25*(PH(0,2)+PH(1,2)-PH(0,0)-PH(1,0))),
        float2(0.25*(PH(2,1)+PH(2,2)-PH(0,1)-PH(0,2)), PH(1,2)-PH(1,1)), float2(0.25*(PH(2,0)+PH(2,1)-PH(0,0)-PH(0,1)), PH(1,1)-PH(1,0)) };
    for (int k = 0; k < 4; k++) { float2 d = gr[k] / dx; float an = J * (atan2(d.y, d.x) - th), e = eb * (1 + del * cos(an)), ep = -eb * J * del * sin(an);
        if (dot(d, d) < 1e-9) { F[k] = 0; continue; } F[k] = float2(e*e*d.x - e*ep*d.y, e*e*d.y + e*ep*d.x); }
    float div = (F[0].x - F[1].x + F[2].y - F[3].y) / dx; (void)lapP;
    float mm = al / M_PI_F * atan(gam * (1 - q.y));
    float jitter = 0.05 * (h2(c, a.seed + uint(a.step) * 977U) - 0.5);
    float dp = (div + q.x * (1 - q.x) * (q.x - 0.5 + mm + jitter)) / tau;
    float p = clamp(q.x + a.dt * dp, 0.0, 1.0), T = q.y + a.dt * lapT + K * (p - q.x);
    float w = q.w < 0 && p > 0.5 ? float(a.step) : q.w;
    o.write(float4(p, T, th, w), g);
}
// Blurs, for thickness
kernel void soften(texture2d<float, access::read> s [[texture(0)]], texture2d<float, access::write> o [[texture(1)]], constant int2 &d [[buffer(1)]], constant P &a [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    int R = abs(d.x) + abs(d.y); int2 st = clamp(int2(d), -1, 1); float t = 0, w = 0;
    for (int i = -R * 2; i <= R * 2; i++) { int2 q = int2(g) + st * i; if (any(q < 0) || any(q >= a.n)) continue; float k = exp(-0.5 * float(i * i) / float(R * R)); t += s.read(uint2(q)).x * k; w += k; }
    o.write(float4(t / w), g);
}
kernel void lightIce(texture2d<float, access::read> s [[texture(0)]], texture2d<float, access::read> b1 [[texture(1)]], texture2d<float, access::read> b2 [[texture(2)]], texture2d<float, access::read> b3 [[texture(3)]],
                     texture2d<float, access::write> o [[texture(4)]], constant P &a [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    int n = a.n; int2 c = int2(g); float2 u = float2(c) / n, q = u * 900; // q: in finished pixels
    #define RD(t,i,j) t.read(uint2(clamp(c + int2(i,j), 0, n - 1))).r
    #define HT(i,j) (1.3*RD(s,i,j) + 4.0*RD(b1,i,j) + 6.0*RD(b2,i,j) + 5.0*RD(b3,i,j))
    float2 gr = float2(HT(2,0) - HT(-2,0), HT(0,2) - HT(0,-2)) + (float2(vn(q * 0.9, 7), vn(q * 0.9, 8)) - 0.5) * 0.5;
    float3 nn = normalize(float3(-gr * 0.85, 1)), L = normalize(float3(-0.55, -0.65, 0.55)), V = float3(0, 0, 1);
    float p = smoothstep(0.25, 0.75, s.read(g).x), body = b2.read(g).x, mass = b3.read(g).x, far = limit(u, a.seed);
    float diff = dot(nn, L), spec = pow(saturate(dot(normalize(L + V), nn)), 40.0), back = pow(saturate(dot(normalize(float3(0.6, 0.7, 0.4) + V), nn)), 16.0);
    // Rime: the granular white film packed against the frame
    float grain = vn(q / 0.9, 22) * 0.6 + vn(q / 2.3, 23) * 0.4;
    float rime = smoothstep(0.62, 0.0, far + 0.25 * (fb(q / 34, 21) - 0.45)) * (0.25 + 1.1 * grain * grain);
    // Condensation just ahead of the ice, with stray specks frozen in it
    float mist = smoothstep(1.5, 0.35, far) * (0.10 + 0.12 * fb(q / 46, 31));
    float2 dot_ = floor(q / 2.0); float speck = step(0.990, h2(int2(dot_), 51)) * smoothstep(0.9, 0.1, length(fract(q / 2.0) - 0.5) * 2) * smoothstep(1.6, 0.5, far) * h2(int2(dot_), 52) * 0.7;
    // Thin ice is nearly clear; it whitens where branches crowd together
    float ice = p * (0.17 + 0.24 * body + 0.34 * mass);
    float alpha = ice * (0.55 + 0.95 * saturate(diff)) + rime * 0.55 * (1 - 0.35 * p) + mist + speck + (0.75 * spec + 0.25 * back) * p;
    float3 deep = float3(0.36, 0.51, 0.71), pale = float3(0.88, 0.94, 1.0);
    float3 col = mix(deep, pale, saturate(0.34 + 0.85 * diff + rime * 0.55 + (1 - p) * 0.55)) + spec * 0.6 + back * float3(0.12, 0.18, 0.26) * p;
    alpha *= mix(1.0, 0.5, smoothstep(0.5, 1.05, far)); // thinnest at the growing tips
    col = min(col, 1.0); alpha = saturate(alpha * smoothstep(1.0, 0.82, max(u.x, u.y)));
    o.write(float4(col * alpha, alpha), g);
}
