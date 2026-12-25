---
description: Modular target rules, unprefixed naming conventions, Swift 6 concurrency invariants, and Metal/SwiftUI conventions for MUIE.
---

# MUIE Agent Handoff & Engineering Rules

## 1. Modular Package Design & Naming (No Umbrella, No `MU` Prefix)
- Do **not** create an umbrella `MUIE/MUIE` target. Keep targets granular so synth/AUv3 apps import only what they use:
  - `Style` (`Style/Sources`) — `Theme`, `SurfaceStyle`, `AccentRole`, `.instrumentTheme(_:)`, `ValueMapping`, `ParameterSlot`, `ValueSlot`
  - `Controls` (`Controls/Sources`) — single-parameter interactive widgets (`Knob`, `Slider`, `Pedal`, `Wheel`, `TabButton`, `PushButton`, `MenuLabel`, `SignalMeter`)
  - `Panels` (`Panels/{Sources,Tests}`) — containers, keyboards & 2D editors (`Panel`, `Keyboard`, `KeyboardLayout`, `KeySlot`, `KeyCurveEditor`, `CabinetCheekblock`, `XYNode`, `XYPad`, `BodeBandHandle`, `BodeOverlayCurve`, `BodePlotView`)
  - `Visualizers` (`Visualizers/{Sources,Tests}`) — Metal 4-accelerated `WaveformView`, `SpectrumView`, `SpectrogramView`, `SpectrogramColormap`, lock-free `AudioTap` (`Visualizers.metal`; `maxChannels > 1` keeps one ring per channel so the spectrum is the mean of per-channel power spectra and the waveform the downmix, while the default `maxChannels: 1` downmixes on push), and the `TachometerView` / `TachometerRenderer` needle gauge (`TachometerBallistics` needle + peak hold advanced from `frame.presentation`; host faces via `.tachometerStyle(TachometerStyle(shaderSource:fragmentFunction:))` compiled after `TachometerShared.metal`, falling back to `Tachometer.metal`) plus the `VUMeterView` long-arc VU meter (`VUMeterScale` linear-in-voltage `-20 … +3 VU` scale with 300 ms needle integration, `VUMeterGeometry` mirroring `VU_PIVOT_Y` / `VU_SCALE_R` in `TachometerShared.metal`; host faces via `.vuMeterStyle(_:)`, falling back to `VUMeter.metal`), hosted on `MUGE.Viewport` (`Metal4Context` + `DisplayLink` + `MetalCanvas`). Pure SwiftUI widgets and static `[[ stitchable ]]` SwiftUI shader effects remain closed within `MUIE` without `MUGE`.
- **Never prefix type, protocol, modifier, shader, or file names with `MU`, `MUI`, or `MUIE`**: the package/module namespace already scopes them (e.g., `Knob`, `Slider`, `Panel`, `WaveformView`).
- Always follow `<TargetName>/{Sources,Tests}` directory structure with `swift-tools-version: 6.4` and `.enableUpcomingFeature("ApproachableConcurrency")`.

## 2. Core Invariants

1. **Zero `AudioToolbox` Dependency (`Style`)**:
   - Keep `MUIE` completely independent of `AudioToolbox` and `MUTE`. Continuous parameter controls (`Knob`, `Slider`) accept `Binding<Double>` or any `some ParameterSlot` (with `AUParameterStore` / `AUParameterSlot` hosted in `MUTE.ASP` and bridged in `AUv3`).

2. **Real-Time Audio Tap & Metal Visualizer Efficiency (`Visualizers`)**:
   - `AudioTap.pushMono`, `AudioTap.pushStereo` and `AudioTap.pushChannels` are called from real-time `AUInternalRenderBlock` threads: keep them **100% lock-free, allocation-free, and ARC-free**.
   - `SpectrogramView` uses a 2D `r32Float` ring texture uploading **only 1 scanline per frame** (`MTLRegionMake2D(0, writeRow, bins, 1)`) and scrolling via modulo row indexing in `Visualizers.metal`.
   - Preserve `MetalVisualizerRenderer.renderOffscreenCGImage(width:height:)` so headless GPU unit tests in `VisualizerTests` can verify all Metal shaders without a window server.

3. **Theme Separation & Typography (`Style` / `Controls` / `Panels`)**:
   - Never hardcode instrument-specific colors inside `MUIE`; read all colors, corner radii, and font designs from `@Environment(\.instrumentTheme)`.
   - All built-in UI strings must be **English-only**.
   - Never call `.uppercased()` on strings containing SI/Greek symbols (`μ`, `ρ`, `β`).
   - Keep `+12 pt` outer `Canvas` padding on `Knob` so 270° strokes never clip at bounding edges.

## 3. Verification Commands
```bash
swift test --package-path /Users/Kota/Sites/Ars/MUIE
swift test --package-path /Users/Kota/Sites/Ars/Forte
```
*(In sandboxed agent sessions, pass `--disable-sandbox --scratch-path /tmp/muie_build` / `/tmp/forte_build`.)*
