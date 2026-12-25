//
//  VUMeter.metal
//  MUIE.Visualizers — Built-in theme-adaptive VU meter face (`VUMeterView`).
//  Compiled after `TachometerShared.metal`; all colours arrive through `TachometerUniforms`.
//

fragment float4 fs_vu_meter(TachometerQuadOut in [[stage_in]],
                            constant TachometerUniforms &u [[buffer(0)]]) {
    float2 p = vu_dial_point(in.uv, u.viewportSize);
    float2 q = p - float2(0.0f, VU_PIVOT_Y);
    float r = length(q);
    float aa = max(fwidth(r), 1.0e-4f);
    float halfW = 0.5f * u.viewportSize.x / max(1.0f, 0.5f * u.viewportSize.y);

    // Rounded window inside the bezel.
    float2 edge = float2(halfW, 1.0f) - abs(p);
    float inset = min(edge.x, edge.y);
    float window = smoothstep(0.075f - aa, 0.075f + aa, inset);
    float3 col = u.bezelColor.rgb * (0.86f + 0.10f * p.y);
    float3 face = u.faceColor.rgb * (1.0f - 0.10f * dot(p, p) / (halfW * halfW + 1.0f));

    // Red zone band above the baseline from 0 VU to +3 VU, the baseline itself, then the marks.
    face = mix(face, u.warningColor.rgb, 0.85f * tach_arc(q, u.sweep, u.warningStart, 1.0f, VU_SCALE_R, VU_SCALE_R + 0.05f));
    face = mix(face, u.tickColor.rgb, tach_arc(q, u.sweep, 0.0f, u.warningStart, VU_SCALE_R - 0.006f, VU_SCALE_R + 0.010f));
    float2 marks = vu_scale_marks(q, u.sweep);
    face = mix(face, u.tickColor.rgb, marks.x);
    face = mix(face, u.warningColor.rgb, marks.y);

    // Needle from the hidden pivot, with a soft offset shadow.
    float2 nd = tach_direction(tach_needle_theta(u.value, u.sweep));
    float2 a = nd * 0.70f, b = nd * (VU_SCALE_R + 0.19f);
    float shadow = tach_segment(q - float2(0.03f, -0.045f), a, b);
    face *= 1.0f - 0.22f * (1.0f - smoothstep(0.0f, 0.06f, shadow));
    float needle = 1.0f - smoothstep(0.011f - aa, 0.011f + aa, tach_segment(q, a, b));
    face = mix(face, u.needleColor.rgb, needle);

    col = mix(col, face, window);
    return float4(saturate(col), 1.0f);
}
