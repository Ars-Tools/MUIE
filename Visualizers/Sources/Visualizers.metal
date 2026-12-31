//
//  Visualizers.metal
//  MUIE.Visualizers — Lightweight High-Customizability Metal Shaders for Waveform, Spectrum & Spectrogram
//

#include <metal_stdlib>
using namespace metal;

struct VisQuadOut {
    float4 position [[position]];
    float2 uv; // (0,0) = bottom-left, (1,1) = top-right
};

vertex VisQuadOut vs_visualizer_quad(uint vid [[vertex_id]]) {
    float2 pos[3] = {
        float2(-1.0f, -1.0f),
        float2( 3.0f, -1.0f),
        float2(-1.0f,  3.0f)
    };
    VisQuadOut out;
    out.position = float4(pos[vid], 0.0f, 1.0f);
    out.uv = 0.5f * (pos[vid] + 1.0f);
    return out;
}

struct WaveformUniforms {
    float2 viewportSize;
    float  gain;
    float  lineThicknessPx;
    float  glowIntensity;
    int    sampleCount;
    int    showGrid;
    int    pad0;
    float4 bgColor;
    float4 gridColor;
    float4 traceColor;
    float4 fillColor;
};

// ============================================================================
// 1. Anti-Aliased Time-Domain Waveform Oscilloscope
// ============================================================================

fragment float4 fs_waveform(
    VisQuadOut in [[stage_in]],
    constant WaveformUniforms &u [[buffer(0)]],
    texture2d<float, access::read> waveTex [[texture(0)]]
) {
    float2 uv = in.uv;
    float3 col = u.bgColor.rgb;
    float pxY = 1.0f / max(64.0f, u.viewportSize.y);
    float pxX = 1.0f / max(64.0f, u.viewportSize.x);

    if (u.showGrid != 0) {
        float gx = abs(fract(uv.x * 8.0f + 0.5f) - 0.5f) / 8.0f;
        float gy = abs(fract(uv.y * 4.0f + 0.5f) - 0.5f) / 4.0f;
        float gMask = smoothstep(1.3f * pxX, 0.0f, gx) + smoothstep(1.3f * pxY, 0.0f, gy);
        col = mix(col, u.gridColor.rgb, clamp(gMask, 0.0f, 1.0f) * u.gridColor.a);

        float zeroAxis = smoothstep(1.4f * pxY, 0.0f, abs(uv.y - 0.5f));
        col = mix(col, u.gridColor.rgb, zeroAxis * min(1.0f, u.gridColor.a * 2.2f));
    }

    int N = max(2, u.sampleCount);
    float fIdx = uv.x * float(N - 1);
    int i0 = clamp(int(floor(fIdx)), 0, N - 1);
    int i1 = clamp(i0 + 1, 0, N - 1);
    float frac = fIdx - float(i0);

    float s0 = waveTex.read(uint2(uint(i0), 0)).r * u.gain;
    float s1 = waveTex.read(uint2(uint(i1), 0)).r * u.gain;
    float yVal = 0.5f + 0.46f * clamp(mix(s0, s1, frac), -1.05f, 1.05f);

    float dy = 0.46f * (s1 - s0) * float(N - 1) * (pxX / max(1e-6f, pxY));
    float slopeNorm = min(4.5f, sqrt(1.0f + dy * dy));
    float distPx = abs(uv.y - yVal) / (pxY * slopeNorm);
    float glowDistPx = abs(uv.y - yVal) / (pxY * min(2.0f, slopeNorm));

    float minB = min(0.5f, yVal);
    float maxB = max(0.5f, yVal);
    if (uv.y >= minB && uv.y <= maxB) {
        col = mix(col, u.fillColor.rgb, u.fillColor.a);
    }

    if (u.glowIntensity > 0.01f) {
        float glow = exp(-max(0.0f, glowDistPx) * 0.28f) * u.glowIntensity;
        col += u.traceColor.rgb * glow * 0.42f;
    }
    float halfThick = max(0.75f, 0.5f * u.lineThicknessPx);
    float lineAlpha = smoothstep(halfThick + 0.9f, halfThick - 0.5f, distPx);
    col = mix(col, u.traceColor.rgb, lineAlpha * u.traceColor.a);

    return float4(clamp(col, 0.0f, 1.0f), 1.0f);
}

// ============================================================================
// 2. Logarithmic-Frequency Real-Time FFT Spectrum Analyzer + Peak Hold
// ============================================================================

struct SpectrumUniforms {
    float2 viewportSize;
    float  sampleRate;
    float  minFreqHz;
    float  maxFreqHz;
    float  minDB;
    float  maxDB;
    int    binCount;
    int    showPeakHold;
    int    showGrid;
    float  glowIntensity;
    float  pad0;
    float4 bgColor;
    float4 gridColor;
    float4 crestColor;
    float4 fillTopColor;
    float4 fillBottomColor;
    float4 peakHoldColor;
};

// Sub-bin linear interpolation at low frequencies, transitioning smoothly to max-envelope
// pooling across the pixel's log-frequency footprint at high frequencies so narrowband upper
// harmonics (5–20 kHz) never fall between pixel centers or shimmer on resize.
static inline float sampleLogSpectrumEnvelope(
    texture2d<float, access::read> specTex,
    uint row,
    float uFreq,
    float duFreq,
    float minFreq,
    float maxFreq,
    float nyquist,
    int binCount
) {
    int safeBins = max(2, binCount);
    float maxBinF = float(safeBins - 1);
    float ratio = max(1.001f, maxFreq / max(1.0f, minFreq));
    float invNyq = maxBinF / max(1.0f, nyquist);

    float uLo = clamp(uFreq - 0.5f * duFreq, 0.0f, 1.0f);
    float uHi = clamp(uFreq + 0.5f * duFreq, 0.0f, 1.0f);
    float fBinLo = clamp(minFreq * pow(ratio, uLo) * invNyq, 0.0f, maxBinF);
    float fBinHi = clamp(minFreq * pow(ratio, uHi) * invNyq, 0.0f, maxBinF);

    if (fBinHi - fBinLo <= 1.25f) {
        float fCenter = clamp(minFreq * pow(ratio, clamp(uFreq, 0.0f, 1.0f)) * invNyq, 0.0f, maxBinF);
        int b0 = int(floor(fCenter));
        int b1 = min(safeBins - 1, b0 + 1);
        float t = fCenter - float(b0);
        float v0 = specTex.read(uint2(uint(b0), row)).r;
        float v1 = specTex.read(uint2(uint(b1), row)).r;
        return mix(v0, v1, t);
    }

    int loBin = clamp(int(floor(fBinLo)), 0, safeBins - 1);
    int hiBin = clamp(int(ceil(fBinHi)), loBin, min(safeBins - 1, loBin + 63));
    float peak = -200.0f;
    for (int b = loBin; b <= hiBin; ++b) {
        peak = max(peak, specTex.read(uint2(uint(b), row)).r);
    }
    return peak;
}

fragment float4 fs_spectrum(
    VisQuadOut in [[stage_in]],
    constant SpectrumUniforms &u [[buffer(0)]],
    texture2d<float, access::read> specTex [[texture(0)]]
) {
    float2 uv = in.uv;
    float3 col = u.bgColor.rgb;
    float pxX = 1.0f / max(64.0f, u.viewportSize.x);
    float pxY = 1.0f / max(64.0f, u.viewportSize.y);
    float nyquist = 0.5f * max(8000.0f, u.sampleRate);
    float logSpan = log(max(1.001f, u.maxFreqHz / u.minFreqHz));
    float dbSpan = max(1.0f, u.maxDB - u.minDB);

    if (u.showGrid != 0) {
        const float freqs[8] = { 50.0f, 100.0f, 200.0f, 500.0f, 1000.0f, 2000.0f, 5000.0f, 10000.0f };
        for (int i = 0; i < 8; i++) {
            float gx = log(freqs[i] / u.minFreqHz) / logSpan;
            float isMajor = (i == 1 || i == 4 || i == 7) ? 1.8f : 0.85f;
            float m = smoothstep(1.2f * pxX, 0.0f, abs(uv.x - gx));
            col = mix(col, u.gridColor.rgb, m * u.gridColor.a * isMajor);
        }
        for (int j = 1; j <= 4; j++) {
            float gy = 1.0f - float(j) * 0.20f;
            float m = smoothstep(1.2f * pxY, 0.0f, abs(uv.y - gy));
            col = mix(col, u.gridColor.rgb, m * u.gridColor.a);
        }
    }

    float liveDB = sampleLogSpectrumEnvelope(specTex, 0u, uv.x, pxX, u.minFreqHz, u.maxFreqHz, nyquist, u.binCount);
    float liveDBNext = sampleLogSpectrumEnvelope(specTex, 0u, min(1.0f, uv.x + pxX), pxX, u.minFreqHz, u.maxFreqHz, nyquist, u.binCount);

    float yCurve = clamp((liveDB - u.minDB) / dbSpan, 0.0f, 1.0f);
    float yNext  = clamp((liveDBNext - u.minDB) / dbSpan, 0.0f, 1.0f);

    if (uv.y <= yCurve) {
        float gradT = clamp(uv.y / max(0.02f, yCurve), 0.0f, 1.0f);
        float4 fill = mix(u.fillBottomColor, u.fillTopColor, gradT);
        col = mix(col, fill.rgb, fill.a);
    }

    float dy = (yNext - yCurve) / max(1e-6f, pxY);
    float slopeNorm = min(4.5f, sqrt(1.0f + dy * dy));
    float distPx = abs(uv.y - yCurve) / (pxY * slopeNorm);
    float glowDistPx = abs(uv.y - yCurve) / (pxY * min(2.0f, slopeNorm));
    if (u.glowIntensity > 0.01f) {
        col += u.crestColor.rgb * exp(-max(0.0f, glowDistPx) * 0.30f) * u.glowIntensity * 0.36f;
    }
    float crestMask = smoothstep(2.0f, 0.6f, distPx);
    col = mix(col, u.crestColor.rgb, crestMask * u.crestColor.a);

    if (u.showPeakHold != 0) {
        float pkDB = sampleLogSpectrumEnvelope(specTex, 1u, uv.x, pxX, u.minFreqHz, u.maxFreqHz, nyquist, u.binCount);
        float yPeak = clamp((pkDB - u.minDB) / dbSpan, 0.0f, 1.0f);
        float pkDistPx = abs(uv.y - yPeak) / pxY;
        float pkMask = smoothstep(1.6f, 0.3f, pkDistPx);
        col = mix(col, u.peakHoldColor.rgb, pkMask * u.peakHoldColor.a);
    }

    return float4(clamp(col, 0.0f, 1.0f), 1.0f);
}

// ============================================================================
// 3. O(1) Ring-Scrolling 2D Time-Frequency Spectrogram (5-Stop LUT Colormap)
// ============================================================================

struct SpectrogramUniforms {
    float2 viewportSize;
    float  sampleRate;
    float  minFreqHz;
    float  maxFreqHz;
    float  minDB;
    float  maxDB;
    int    binCount;
    int    historyRows;
    int    writeRow;
    int    orientation;
    int    pad0;
    float4 colorStops[5];
};

static inline float3 evalSpectrogramLUT(float t, constant float4 *stops) {
    float u = clamp(t, 0.0f, 1.0f) * 4.0f;
    int idx = clamp(int(floor(u)), 0, 3);
    float f = u - float(idx);
    return mix(stops[idx].rgb, stops[idx + 1].rgb, smoothstep(0.0f, 1.0f, f));
}

fragment float4 fs_spectrogram(
    VisQuadOut in [[stage_in]],
    constant SpectrogramUniforms &u [[buffer(0)]],
    texture2d<float, access::read> gramTex [[texture(0)]]
) {
    float freq01;
    float age01;
    float duFreq;
    if (u.orientation == 0) {
        age01  = 1.0f - in.uv.x;
        freq01 = in.uv.y;
        duFreq = 1.0f / max(64.0f, u.viewportSize.y);
    } else {
        freq01 = in.uv.x;
        age01  = 1.0f - in.uv.y;
        duFreq = 1.0f / max(64.0f, u.viewportSize.x);
    }

    float nyquist = 0.5f * max(8000.0f, u.sampleRate);

    int H = max(2, u.historyRows);
    float rowOffset = age01 * float(H - 1);
    int rAge0 = int(floor(rowOffset));
    int rAge1 = min(H - 1, rAge0 + 1);
    float fr = rowOffset - float(rAge0);

    int row0 = (u.writeRow - rAge0 + H * 2) % H;
    int row1 = (u.writeRow - rAge1 + H * 2) % H;

    float d0 = sampleLogSpectrumEnvelope(gramTex, uint(row0), freq01, duFreq, u.minFreqHz, u.maxFreqHz, nyquist, u.binCount);
    float d1 = sampleLogSpectrumEnvelope(gramTex, uint(row1), freq01, duFreq, u.minFreqHz, u.maxFreqHz, nyquist, u.binCount);
    float db = mix(d0, d1, fr);

    float norm = clamp((db - u.minDB) / max(1.0f, u.maxDB - u.minDB), 0.0f, 1.0f);
    float shaped = pow(norm, 0.85f);
    float3 col = evalSpectrogramLUT(shaped, u.colorStops);
    return float4(col, 1.0f);
}
