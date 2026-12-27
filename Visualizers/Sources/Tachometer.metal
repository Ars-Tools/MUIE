//
//  Tachometer.metal
//  MUIE.Visualizers — Built-in theme-adaptive tachometer face and shared fullscreen quad vertex stage.
//  All colours arrive through `TachometerUniforms`.
//

#include "TachometerShared.h"

vertex TachometerQuadOut vs_tachometer_quad(uint vid [[vertex_id]]) {
    const float2 pos[3] = { float2(-1.0f, -1.0f), float2(3.0f, -1.0f), float2(-1.0f, 3.0f) };
    TachometerQuadOut out;
    out.position = float4(pos[vid], 0.0f, 1.0f);
    out.uv = 0.5f * (pos[vid] + 1.0f);
    return out;
}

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
