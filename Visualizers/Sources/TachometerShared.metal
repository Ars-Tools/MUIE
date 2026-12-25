//
//  TachometerShared.metal
//  MUIE.Visualizers — Shared header prepended to every tachometer fragment (built-in or host style).
//
//  Hosts supplying `TachometerStyle(shaderSource:fragmentFunction:)` compile against the
//  declarations below. Do not redeclare `TachometerUniforms` or `vs_tachometer_quad`.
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

// Dial space: origin at the pivot (viewport centre), y up, 1 = half the shorter side.
inline float2 tach_dial_point(float2 uv, float2 viewport) {
    float halfSide = 0.5f * min(viewport.x, viewport.y);
    return (uv - 0.5f) * viewport / max(1.0f, halfSide);
}

// Clockwise angle from 12 o'clock in radians.
inline float tach_theta(float2 p) { return atan2(p.x, p.y); }

// Normalized scale position of a dial angle (0 = start of sweep, 1 = end).
inline float tach_normalized_angle(float theta, float sweep) { return theta / sweep + 0.5f; }

// Dial angle for a normalized scale position.
inline float tach_needle_theta(float u, float sweep) { return (clamp(u, 0.0f, 1.0f) - 0.5f) * sweep; }

inline float2 tach_direction(float theta) {
    float c;
    float s = sincos(theta, c);
    return float2(s, c);
}

inline float tach_segment(float2 p, float2 a, float2 b) {
    float2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(1.0e-6f, dot(ba, ba)), 0.0f, 1.0f);
    return length(pa - ba * h);
}

// Antialiased radial tick marks: `divisions` intervals across the sweep, radial band
// [r0, r1], half width in dial units.
inline float tach_ticks(float2 p, float sweep, int divisions, float r0, float r1, float halfWidth) {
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
inline float tach_arc(float2 p, float sweep, float u0, float u1, float r0, float r1) {
    if (u1 - u0 <= 1.0e-4f) return 0.0f;
    float r = length(p);
    float aa = max(fwidth(r), 1.0e-4f);
    float u = tach_normalized_angle(tach_theta(p), sweep);
    float ua = clamp(fwidth(u), 1.0e-5f, 0.01f);
    float ang = smoothstep(u0 - ua, u0 + ua, u) * (1.0f - smoothstep(u1 - ua, u1 + ua, u));
    float band = smoothstep(r0 - aa, r0 + aa, r) * (1.0f - smoothstep(r1 - aa, r1 + aa, r));
    return ang * band;
}

// ---------------------------------------------------------------------------------------------
// VU meter helpers (`VUMeterView`). The face is a wide window onto a long arc whose pivot sits
// below the bottom edge. Dial space: origin at the viewport centre, y up, 1 = half the height.
// `VUMeterGeometry` in VUMeter.swift mirrors these constants for the SwiftUI scale labels.
// ---------------------------------------------------------------------------------------------

constant float VU_PIVOT_Y = -1.62f;   // needle pivot, below the visible window
constant float VU_SCALE_R = 2.14f;    // radius of the printed scale baseline from the pivot

inline float2 vu_dial_point(float2 uv, float2 viewport) {
    return (uv - 0.5f) * viewport / max(1.0f, 0.5f * viewport.y);
}

// Standard VU scale: needle position is linear in RMS voltage, full scale = +3 VU (141 %).
inline float vu_position(float vu_db) {
    return clamp(exp10(vu_db * 0.05f) / 1.4125375f, 0.0f, 1.0f);
}

// Antialiased radial mark at normalized scale position `u` between radii r0 .. r1 from the pivot.
inline float vu_mark(float2 q, float sweep, float u, float r0, float r1, float halfWidth) {
    float2 d = tach_direction(tach_needle_theta(u, sweep));
    float dist = tach_segment(q, d * r0, d * r1);
    float aa = max(fwidth(dist), 1.0e-4f);
    return 1.0f - smoothstep(halfWidth - aa, halfWidth + aa, dist);
}

// The printed VU scale: major marks at -20 .. +3 VU, minor marks between, and the 0 .. 100 %
// voltage ticks below the baseline. Returns (marks, red-zone marks) coverage.
inline float2 vu_scale_marks(float2 q, float sweep) {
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
