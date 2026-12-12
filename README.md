# MUIE — Modular Audio Instrument & Effector UI Packages

`MUIE` provides standalone, individually importable Swift 6.4 (`ApproachableConcurrency`) libraries for synthesizers, physical-modeling instruments, VST-style consoles, and AUv3 audio plugins on **macOS 14+** and **iOS 17+**.

There is **no umbrella module** and **no `MU` / `MUIE` prefix on type names** — host apps import only the exact targets they need (`Style`, `Controls`, `Panels`, `Visualizers`).

---

## Products & Targets

| SwiftPM Product | `import` Module | Path | Contents |
| :--- | :--- | :--- | :--- |
| **`MUIE.Style`** | `import Style` | `Style/Sources` | `Theme` protocol, `SurfaceStyle`, `AccentRole`, `.instrumentTheme(_:)` modifier, `ValueMapping` (linear / logarithmic / power), and `AudioToolbox`-free `ParameterSlot` protocol + `ValueSlot` (AUv3 `AUParameterStore` / `AUParameterSlot` live in `MUTE.ASP` / `AUv3`) |
| **`MUIE.Controls`** | `import Controls` | `Controls/Sources` | Tactile input widgets: `Knob` (unipolar & bipolar center-zero, non-clipping 270° arc), `Slider`, `TabButton`, `PushButton`, `MenuLabel`, `Pedal`, `Wheel` (spring-return Pitch Bend / Mod Wheel), `SignalMeter` |
| **`MUIE.Panels`** | `import Panels` | `Panels/Sources` | Composite surfaces: `Panel` (theme-adaptive section frame), `Keyboard` & `KeyboardLayout` (3D sculpted playable piano keyboard for any MIDI range), `KeyCurveEditor` (1:1 key-grid-aligned per-key parameter curve editor), `XYPad` (`1..N` multi-node 2D spatial/morph pad + custom silhouette overlay), `BodePlotView` (`20 Hz – 20 kHz` interactive EQ transfer curve & band handles) |
| **`MUIE.Visualizers`** | `import Visualizers` | `Visualizers/Sources` | Lightweight **Metal + Accelerate (`vDSP`)** real-time signal visualizers:<br>• `AudioTap`: Lock-free zero-allocation ring buffer (`pushMono` / `pushStereo`) + rising zero-crossing trigger & Hann-windowed `vDSP` FFT<br>• `WaveformView`: Anti-aliased SDF time-domain oscilloscope<br>• `SpectrumView`: Log-frequency `20 Hz – 20 kHz` real-time FFT analyzer with peak hold<br>• `SpectrogramView`: O(1) single-row ring-texture 2D scrolling spectrogram with customizable 5-stop LUT colormaps (`.themeAdaptive`, `.obsidianGold`, `.magma`, `.cyanIce`, `.custom`) |

---

## Building & Testing

```bash
swift test
```
