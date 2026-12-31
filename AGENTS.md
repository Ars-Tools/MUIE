---
description: Modular target rules, unprefixed naming conventions, Swift 6 concurrency invariants, and Metal/SwiftUI conventions for MUIE.
---

# MUIE Agent Handoff & Engineering Rules

## 1. Modular Package Design & Naming (No Umbrella, No `MU` Prefix)
- Do **not** create an umbrella `MUIE/MUIE` target. Keep targets granular so synth/AUv3 apps import only what they use:
  - `Style` (`Style/Sources`) — `Theme`, `SurfaceStyle`, `AccentRole`, `.instrumentTheme(_:)`, `ValueMapping`, `ParameterSlot`, `ValueSlot`, `String.asciiUppercased`
  - `Controls` (`Controls/{Sources,Tests}`) — single-parameter interactive widgets (`Knob`, `KnobRotaryMath`, `Slider`, `Pedal`, `Wheel`, `TabButton`, `PushButton`, `MenuLabel`, `SignalMeter`, `.instrumentFocusRing`, `.touchHitSlop`)
  - `Panels` (`Panels/{Sources,Tests}`) — containers, keyboards, musical typing & modulation matrices (`Panel`, `Keyboard`, `KeyboardLayout`, `KeySlot`, `KeyCurveEditor`, `CabinetCheekblock`, `PerformanceDeck`, `QWERTYKeyboardMapper`, `.musicalKeyHandling`, `ModulationMatrixListView`, `MIDISourceChoicesView`, `MIDIMapBadge`, `XYNode`, `XYPad`, `BodeBandHandle`, `BodeOverlayCurve`, `BodePlotView`)
  - `Visualizers` (`Visualizers/{Sources,Tests}`) — Metal 4-accelerated `WaveformView`, `SpectrumView`, `SpectrogramView`, `SpectrogramColormap`, `SpectrumBallistics`, lock-free multi-consumer `AudioTap` + `AudioTap.Analyzer` (`Visualizers.metal`, backed by `MUCE.Auxiliary` + `Synchronization.Atomic` + `MUSE.Essentials`), and the `TachometerView` / `TachometerRenderer` needle gauge (`TachometerBallistics` needle + peak hold advanced from `frame.presentation`; host faces via `.tachometerStyle(TachometerStyle(id:shaderBundle:fragmentFunction:))` stitched via Metal 4 `MTL4StitchedFunctionDescriptor`, falling back to `Tachometer.metal`) plus the `VUMeterView` long-arc VU meter (`VUMeterScale` linear-in-voltage `-20 … +3 VU` scale with 300 ms needle integration, `VUMeterGeometry` mirroring `VU_PIVOT_Y` / `VU_SCALE_R` in `Tachometer.metal`; host faces via `.vuMeterStyle(_:)`), hosted on `MUGE.Viewport` (`Metal4Context` + `DisplayLink` + `MetalCanvas`).
- **Never prefix type, protocol, modifier, shader, or file names with `MU`, `MUI`, or `MUIE`**: the package/module namespace already scopes them (e.g., `Knob`, `Slider`, `Panel`, `WaveformView`).
- Always follow `<TargetName>/{Sources,Tests}` directory structure with `swift-tools-version: 6.4` and `.enableUpcomingFeature("ApproachableConcurrency")`, and keep every source file `< 50,000` bytes.

## 2. Core Invariants

1. **Zero `AudioToolbox` Dependency (`Style` / `Controls`)**:
   - Keep `Style` and `Controls` completely independent of `AudioToolbox` and `MUTE`. Continuous parameter controls (`Knob`, `Slider`) accept `Binding<Double>` or any `some ParameterSlot` (honoring `ParameterSlot.mapping`). `Panels` depends only on `MUTE.WSP` for instrument-agnostic MIDI modulation descriptors.

2. **Real-Time Audio Tap & Metal Visualizer Efficiency (`Visualizers`)**:
   - `AudioTap.pushMono`, `AudioTap.pushStereo` and `AudioTap.pushChannels` are called from real-time `AUInternalRenderBlock` threads: keep them **100% lock-free, allocation-free, and ARC-free** (`Synchronization.Atomic` `.releasing` / `.acquiring` over `Autorelease.Memory`).
   - `SpectrogramView` uses a 2D `r32Float` ring texture uploading scanlines advanced by `frame.presentation` time (`spectrogramRowInterval`) and scrolling via modulo row indexing in `Visualizers.metal`.
   - Keep SwiftUI visualizer `@State` storage lazy so parent `body` re-evaluations never allocate `Metal4Context` or `MTL4Compiler`.
   - Preserve `MetalVisualizerRenderer.renderOffscreenCGImage(width:height:)` so headless GPU unit tests in `VisualizerTests` can verify all Metal shaders without a window server.

3. **Theme Separation, Accessibility & Typography (`Style` / `Controls` / `Panels`)**:
   - Never hardcode instrument-specific colors inside `MUIE`; read all colors, corner radii, and font designs from `@Environment(\.instrumentTheme)`.
   - All built-in UI strings must be **English-only**.
   - Never call `.uppercased()` on strings that may contain SI/Greek symbols (`μ`, `ρ`, `β`); use `.asciiUppercased` instead.
   - Keep `+12 pt` outer `Canvas` padding on `Knob` so 270° strokes never clip at bounding edges, provide VoiceOver `accessibilityLabel`/`accessibilityValue`/`accessibilityAdjustableAction` on interactive controls, and replace bare `.focusEffectDisabled()` with `.instrumentFocusRing(...)`.

## 3. Verification Commands
```bash
swift test --package-path /Users/Kota/Sites/Ars/MUIE
swift test --package-path /Users/Kota/Sites/Ars/Forte
```
