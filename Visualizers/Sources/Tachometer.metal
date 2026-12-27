//
//  Tachometer.metal
//  MUIE.Visualizers — Built-in theme-adaptive tachometer & VU meter faces and Metal 4 stitched host wrappers.
//

#include <metal_stdlib>
using namespace metal;

struct TachometerUniforms {
    float2 viewportSize;   // drawable size in pixels
    float  value;          // ballistic needle position, normalized 0 .. 1
    float  peak;           // peak-hold marker, normalized 0 .. 1
    float  timeSeconds;    // seconds since the first presented frame
    float  sweep;          // total needle sweep in radians (clockwise)
    int    majorTicks;     // number of major intervals across the sweep
    int    minorTicks;     // minor intervals per major interval
    float  warningStart;   // normalized start of the warning zone (> 1 disables)
    float  pad0;
    float  pad1;
    float  pad2;
    float4 backgroundColor;
    float4 faceColor;
    float4 bezelColor;
    float4 tickColor;
    float4 needleColor;
    float4 warningColor;
    float4 peakColor;
};

struct TachometerQuadOut {
    float4 position [[position]];
    float2 uv; // (0,0) = bottom-left, (1,1) = top-right
};

vertex TachometerQuadOut vs_tachometer_quad(uint vid [[vertex_id]]) {
    const float2 pos[3] = { float2(-1.0f, -1.0f), float2(3.0f, -1.0f), float2(-1.0f, 3.0f) };
    TachometerQuadOut out;
    out.position = float4(pos[vid], 0.0f, 1.0f);
    out.uv = 0.5f * (pos[vid] + 1.0f);
    return out;
}

// ---------------------------------------------------------------------------------------------
// Dial & VU Geometry Helpers
// ---------------------------------------------------------------------------------------------

// Dial space: origin at the pivot (viewport centre), y up, 1 = half the shorter side.
static inline float2 tach_dial_point(float2 uv, float2 viewport) {
    float halfSide = 0.5f * min(viewport.x, viewport.y);
    return (uv - 0.5f) * viewport / max(1.0f, halfSide);
}

// Clockwise angle from 12 o'clock in radians.
static inline float tach_theta(float2 p) { return atan2(p.x, p.y); }

// Normalized scale position of a dial angle (0 = start of sweep, 1 = end).
static inline float tach_normalized_angle(float theta, float sweep) { return theta / sweep + 0.5f; }

// Dial angle for a normalized scale position.
static inline float tach_needle_theta(float u, float sweep) { return (clamp(u, 0.0f, 1.0f) - 0.5f) * sweep; }

static inline float2 tach_direction(float theta) {
    float c;
    float s = sincos(theta, c);
    return float2(s, c);
}

static inline float tach_segment(float2 p, float2 a, float2 b) {
    float2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(1.0e-6f, dot(ba, ba)), 0.0f, 1.0f);
    return length(pa - ba * h);
}

// Antialiased radial tick marks: `divisions` intervals across the sweep, radial band
// [r0, r1], half width in dial units.
static inline float tach_ticks(float2 p, float sweep, int divisions, float r0, float r1, float halfWidth) {
    if (divisions <= 0) return 0.0f;
    float r = length(p);
    float aa = max(fwidth(r), 1.0e-4f);
    float u = tach_normalized_angle(tach_theta(p), sweep);
    if (u < -0.01f || u > 1.01f) return 0.0f;
    float k = u * float(divisions);
    float d = abs(k - round(k)) / float(divisions) * sweep * r;
    float line = 1.0f - smoothstep(halfWidth - aa, halfWidth + aa, d);
    float band = smoothstep(r0 - aa, r0 + aa, r) * (1.0f - smoothstep(r1 - aa, r1 + aa, r));
    return line * band;
}

// Antialiased annular sector covering normalized scale positions [u0, u1].
static inline float tach_arc(float2 p, float sweep, float u0, float u1, float r0, float r1) {
    if (u1 - u0 <= 1.0e-4f) return 0.0f;
    float r = length(p);
    float aa = max(fwidth(r), 1.0e-4f);
    float u = tach_normalized_angle(tach_theta(p), sweep);
    float ua = clamp(fwidth(u), 1.0e-5f, 0.01f);
    float ang = smoothstep(u0 - ua, u0 + ua, u) * (1.0f - smoothstep(u1 - ua, u1 + ua, u));
    float band = smoothstep(r0 - aa, r0 + aa, r) * (1.0f - smoothstep(r1 - aa, r1 + aa, r));
    return ang * band;
}

// VU meter constants (`VUMeterGeometry` in VUMeter.swift mirrors these for SwiftUI scale labels).
static constant float VU_PIVOT_Y = -1.62f;   // needle pivot, below the visible window
static constant float VU_SCALE_R = 2.14f;    // radius of the printed scale baseline from the pivot

static inline float2 vu_dial_point(float2 uv, float2 viewport) {
    return (uv - 0.5f) * viewport / max(1.0f, 0.5f * viewport.y);
}

// Standard VU scale: needle position is linear in RMS voltage, full scale = +3 VU (141 %).
static inline float vu_position(float vu_db) {
    return clamp(exp10(vu_db * 0.05f) / 1.4125375f, 0.0f, 1.0f);
}

// Antialiased radial mark at normalized scale position `u` between radii r0 .. r1 from the pivot.
static inline float vu_mark(float2 q, float sweep, float u, float r0, float r1, float halfWidth) {
    float2 d = tach_direction(tach_needle_theta(u, sweep));
    float dist = tach_segment(q, d * r0, d * r1);
    float aa = max(fwidth(dist), 1.0e-4f);
    return 1.0f - smoothstep(halfWidth - aa, halfWidth + aa, dist);
}

// The printed VU scale: major marks at -20 .. +3 VU, minor marks between, and the 0 .. 100 %
// voltage ticks below the baseline. Returns (marks, red-zone marks) coverage.
static inline float2 vu_scale_marks(float2 q, float sweep) {
    const float majors[11] = { -20.0f, -10.0f, -7.0f, -5.0f, -3.0f, -2.0f, -1.0f, 0.0f, 1.0f, 2.0f, 3.0f };
    const float minors[8] = { -15.0f, -8.5f, -6.0f, -4.0f, -2.5f, -1.5f, -0.5f, 0.5f };
    float black = 0.0f, red = 0.0f;
    for (int i = 0; i < 11; ++i) {
        float m = vu_mark(q, sweep, vu_position(majors[i]), VU_SCALE_R, VU_SCALE_R + 0.16f, 0.011f);
        if (majors[i] > 0.0f) red = max(red, m); else black = max(black, m);
    }
    for (int i = 0; i < 8; ++i) {
        float m = vu_mark(q, sweep, vu_position(minors[i]), VU_SCALE_R, VU_SCALE_R + 0.085f, 0.007f);
        if (minors[i] > 0.0f) red = max(red, m); else black = max(black, m);
    }
    for (int i = 0; i <= 5; ++i) {
        black = max(black, vu_mark(q, sweep, float(i) * 0.2f / 1.4125375f, VU_SCALE_R - 0.10f, VU_SCALE_R, 0.008f));
    }
    return float2(black, red);
}

// ---------------------------------------------------------------------------------------------
// Built-in Faces (`fs_tachometer`, `fs_vu_meter`)
// ---------------------------------------------------------------------------------------------

fragment float4 fs_tachometer(TachometerQuadOut in [[stage_in]],
                              constant TachometerUniforms &u [[buffer(0)]]) {
    float2 p = tach_dial_point(in.uv, u.viewportSize);
    float r = length(p);
    float aa = max(fwidth(r), 1.0e-4f);

    float3 col = u.backgroundColor.rgb;
    float bezel = 1.0f - smoothstep(0.985f - aa, 0.985f + aa, r);
    col = mix(col, u.bezelColor.rgb * (0.86f + 0.14f * p.y), bezel);
    float face = 1.0f - smoothstep(0.90f - aa, 0.90f + aa, r);
    col = mix(col, u.faceColor.rgb * (1.0f - 0.16f * r * r), face);

    col = mix(col, u.warningColor.rgb, 0.85f * tach_arc(p, u.sweep, u.warningStart, 1.0f, 0.70f, 0.76f));
    col = mix(col, u.needleColor.rgb, 0.55f * tach_arc(p, u.sweep, 0.0f, u.value, 0.79f, 0.82f));
    col = mix(col, u.tickColor.rgb, tach_ticks(p, u.sweep, u.majorTicks, 0.70f, 0.86f, 0.016f));
    col = mix(col, u.tickColor.rgb, 0.7f * tach_ticks(p, u.sweep, u.majorTicks * max(1, u.minorTicks), 0.79f, 0.86f, 0.007f));

    float2 pd = tach_direction(tach_needle_theta(u.peak, u.sweep));
    float peak = 1.0f - smoothstep(0.022f - aa, 0.022f + aa, tach_segment(p, pd * 0.80f, pd * 0.88f));
    col = mix(col, u.peakColor.rgb, peak * step(0.002f, u.peak));

    float2 nd = tach_direction(tach_needle_theta(u.value, u.sweep));
    float needle = 1.0f - smoothstep(0.016f - aa, 0.016f + aa, tach_segment(p, -nd * 0.12f, nd * 0.84f));
    col = mix(col, u.needleColor.rgb, needle);
    float hub = 1.0f - smoothstep(0.07f - aa, 0.07f + aa, r);
    col = mix(col, u.bezelColor.rgb * 1.25f, hub);
    return float4(saturate(col), 1.0f);
}

fragment float4 fs_vu_meter(TachometerQuadOut in [[stage_in]],
                            constant TachometerUniforms &u [[buffer(0)]]) {
    float2 p = vu_dial_point(in.uv, u.viewportSize);
    float2 q = p - float2(0.0f, VU_PIVOT_Y);
    float r = length(q);
    float aa = max(fwidth(r), 1.0e-4f);
    float halfW = 0.5f * u.viewportSize.x / max(1.0f, 0.5f * u.viewportSize.y);

    float2 edge = float2(halfW, 1.0f) - abs(p);
    float inset = min(edge.x, edge.y);
    float window = smoothstep(0.075f - aa, 0.075f + aa, inset);
    float3 col = u.bezelColor.rgb * (0.86f + 0.10f * p.y);
    float3 face = u.faceColor.rgb * (1.0f - 0.10f * dot(p, p) / (halfW * halfW + 1.0f));

    face = mix(face, u.warningColor.rgb, 0.85f * tach_arc(q, u.sweep, u.warningStart, 1.0f, VU_SCALE_R, VU_SCALE_R + 0.05f));
    face = mix(face, u.tickColor.rgb, tach_arc(q, u.sweep, 0.0f, u.warningStart, VU_SCALE_R - 0.006f, VU_SCALE_R + 0.010f));
    float2 marks = vu_scale_marks(q, u.sweep);
    face = mix(face, u.tickColor.rgb, marks.x);
    face = mix(face, u.warningColor.rgb, marks.y);

    float2 nd = tach_direction(tach_needle_theta(u.value, u.sweep));
    float2 a = nd * 0.70f, b = nd * (VU_SCALE_R + 0.19f);
    float shadow = tach_segment(q - float2(0.03f, -0.045f), a, b);
    face *= 1.0f - 0.22f * (1.0f - smoothstep(0.0f, 0.06f, shadow));
    float needle = 1.0f - smoothstep(0.011f - aa, 0.011f + aa, tach_segment(q, a, b));
    face = mix(face, u.needleColor.rgb, needle);

    col = mix(col, face, window);
    return float4(saturate(col), 1.0f);
}

// ---------------------------------------------------------------------------------------------
// Metal 4 Stitched Host Face Entry Points
// ---------------------------------------------------------------------------------------------

[[visible]] float4 muie_stitched_tachometer_face(float4 dial, float4 scale, float4 needles, float4 params);

fragment float4 fs_tachometer_stitched(TachometerQuadOut in [[stage_in]],
                                       constant TachometerUniforms &u [[buffer(0)]]) {
    float2 p = tach_dial_point(in.uv, u.viewportSize);
    float r = length(p);
    float uAngle = tach_normalized_angle(tach_theta(p), u.sweep);
    bool inSweep = (uAngle >= -0.01f && uAngle <= 1.01f);
    int majDiv = u.majorTicks;
    int minDiv = u.majorTicks * max(1, u.minorTicks);
    float majDist = (majDiv > 0 && inSweep)
        ? (abs(uAngle * float(majDiv) - round(uAngle * float(majDiv))) / float(majDiv) * u.sweep * r)
        : 1.0e6f;
    float minDist = (minDiv > 0 && inSweep)
        ? (abs(uAngle * float(minDiv) - round(uAngle * float(minDiv))) / float(minDiv) * u.sweep * r)
        : 1.0e6f;
    float2 nd = tach_direction(tach_needle_theta(u.value, u.sweep));
    float2 pd = tach_direction(tach_needle_theta(u.peak, u.sweep));
    return muie_stitched_tachometer_face(
        float4(p, in.position.xy),
        float4(uAngle, u.sweep, majDist, minDist),
        float4(nd, pd),
        float4(u.value, u.peak, u.warningStart, u.timeSeconds)
    );
}

[[visible]] float4 muie_stitched_vu_face(float4 coords, float4 frame, float4 marks, float4 needle);

fragment float4 fs_vu_meter_stitched(TachometerQuadOut in [[stage_in]],
                                     constant TachometerUniforms &u [[buffer(0)]]) {
    float2 p = vu_dial_point(in.uv, u.viewportSize);
    float2 q = p - float2(0.0f, VU_PIVOT_Y);
    float halfW = 0.5f * u.viewportSize.x / max(1.0f, 0.5f * u.viewportSize.y);
    float2 m = vu_scale_marks(q, u.sweep);
    float uAngle = tach_normalized_angle(tach_theta(q), u.sweep);
    float2 nd = tach_direction(tach_needle_theta(u.value, u.sweep));
    return muie_stitched_vu_face(
        float4(p, q),
        float4(halfW, VU_SCALE_R, in.position.xy),
        float4(m.x, m.y, uAngle, u.warningStart),
        float4(nd, u.value, u.sweep)
    );
}

[[stitchable]] float4 fs_muie_test_green_face(float4 a, float4 b, float4 c, float4 d) {
    (void)a;
    (void)b;
    (void)c;
    (void)d;
    return float4(0.0f, 1.0f, 0.0f, 1.0f);
}
