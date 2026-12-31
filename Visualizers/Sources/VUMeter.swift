//
//  VUMeter.swift
//  MUIE.Visualizers — Metal 4 VU meter: long-arc needle behind a wide window, standard VU scale
//  (linear in RMS voltage, -20 ... +3 VU) and host-pluggable faces through `TachometerStyle`.
//

import Foundation
import SwiftUI
import Style
import Viewport

/// Standard VU scale mapping. `0 VU` sits at 70.8 % of the sweep, `+3 VU` at full scale.
public enum VUMeterScale {
    /// Full-scale RMS voltage ratio (`+3 VU`).
    public static let fullScale = 1.4125375446227544

    /// Printed major marks in VU.
    public static let majorMarks: [Double] = [-20, -10, -7, -5, -3, -2, -1, 0, 1, 2, 3]

    /// Needle position (`0 ... 1`) for a level in VU (dB relative to the 0 VU reference).
    public static func position(vu: Double) -> Double {
        guard vu.isFinite else { return vu > 0 ? 1 : 0 }
        return max(0, min(1, pow(10, vu / 20) / fullScale))
    }

    /// Ballistics of an IEC 60268-17 VU needle: 99 % of a step in 300 ms, both directions.
    public static let ballistics = TachometerBallistics(attackSeconds: 0.065, releaseSeconds: 0.065,
                                                       peakHoldSeconds: 0, peakFallPerSecond: 0)
}

/// Dial geometry shared with `Tachometer.metal` (`VU_PIVOT_Y`, `VU_SCALE_R`).
/// Units: origin at the window centre, y up, 1 = half the window height.
public enum VUMeterGeometry {
    public static let pivotY = -1.62
    public static let scaleRadius = 2.14
    /// Default needle sweep; the window is about `aspectRatio` wide to frame it.
    public static let sweepDegrees = 90.0
    public static let aspectRatio = 1.85

    /// View-space point for a normalized scale position at `radius` from the pivot.
    public static func point(normalized u: Double, radius: Double, sweepDegrees: Double, in size: CGSize) -> CGPoint {
        let theta = TachometerRenderer.needleAngle(normalized: u, sweepDegrees: sweepDegrees)
        let half = size.height / 2
        let x = sin(theta) * radius
        let y = pivotY + cos(theta) * radius
        return CGPoint(x: size.width / 2 + x * half, y: half - y * half)
    }
}

public extension TachometerStyle {
    /// Built-in theme-adaptive VU face (`fs_vu_meter` in `Tachometer.metal`).
    static let vuStandard = TachometerStyle(id: "vu.standard", fragmentFunction: "fs_vu_meter",
                                            sweepDegrees: VUMeterGeometry.sweepDegrees)
}

public extension EnvironmentValues {
    /// Face used by every `VUMeterView` below this point; separate from `tachometerStyle`.
    @Entry var vuMeterStyle: TachometerStyle = .vuStandard
}

public extension View {
    func vuMeterStyle(_ style: TachometerStyle) -> some View {
        environment(\.vuMeterStyle, style)
    }
}

public extension TachometerRenderer {
    /// A renderer for VU faces that falls back to the built-in `fs_vu_meter`.
    static func vuMeter(style: TachometerStyle = .vuStandard,
                        device: (any MTLDevice)? = MTLCreateSystemDefaultDevice()) -> TachometerRenderer? {
        let r = TachometerRenderer(style: style, device: device, builtIn: ("VUMeter", "fs_vu_meter"))
        r?.range = 0...1
        r?.warningStart = VUMeterScale.position(vu: 0)
        r?.ballistics = VUMeterScale.ballistics
        return r
    }
}

/// Metal 4 VU meter. `vu` is polled per display frame and returns the level in VU
/// (dB relative to the 0 VU reference; e.g. `-gainReductionDB` for a gain-reduction meter).
public struct VUMeterView: View {
    private final class Storage {
        var renderer: TachometerRenderer?
        var failedStyleID: String?

        func renderer(for style: TachometerStyle) -> TachometerRenderer? {
            if let renderer, renderer.styleID == style.id { return renderer }
            guard failedStyleID != style.id else { return nil }
            renderer = TachometerRenderer.vuMeter(style: style)
            if renderer == nil { failedStyleID = style.id }
            return renderer
        }
    }

    private let vu: @Sendable () -> Double
    private let title: String?
    private let accent: Color?
    private let showsScaleLabels: Bool
    private let preferredFPS: Int

    @Environment(\.instrumentTheme) private var theme
    @Environment(\.vuMeterStyle) private var style
    @State private var storage = Storage()

    public init(vu: @escaping @Sendable () -> Double, title: String? = nil, accent: Color? = nil,
                showsScaleLabels: Bool = true, preferredFPS: Int = 60) {
        self.vu = vu
        self.title = title
        self.accent = accent
        self.showsScaleLabels = showsScaleLabels
        self.preferredFPS = preferredFPS
    }

    public var body: some View {
        let s = theme.surface
        let renderer = storage.renderer(for: style)
        let source = vu
        let _ = renderer.map { r in
            r.value = { VUMeterScale.position(vu: source()) }
            r.sweepDegrees = style.sweepDegrees
            r.apply(palette: style.palette ?? .derived(from: s, accent: accent))
        }
        ZStack {
            if let renderer {
                MetalCanvas(device: renderer.device, preferredFramesPerSecond: preferredFPS) { frame in
                    renderer.draw(frame)
                }
            } else {
                RoundedRectangle(cornerRadius: 4).fill(s.recessedWell)
            }
            GeometryReader { geometry in
                labels(in: geometry.size, surface: s)
            }
            .allowsHitTesting(false)
        }
        .aspectRatio(VUMeterGeometry.aspectRatio, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title ?? "VU Meter")
        .accessibilityValue({
            let v = vu()
            return v.isFinite ? String(format: "%+.1f VU", v) : "-∞ VU"
        }())
    }

    @ViewBuilder
    private func labels(in size: CGSize, surface s: SurfaceStyle) -> some View {
        let resolvedPalette = style.palette ?? .derived(from: s, accent: accent)
        let color = style.labelColor ?? s.secondaryText
        let warningColor = resolvedPalette.warning
        let design = style.labelFontDesign ?? s.readoutFontDesign
        let fontSize = max(6.5, size.height * 0.10)
        if style.showsLabels && showsScaleLabels {
            ForEach(VUMeterScale.majorMarks, id: \.self) { mark in
                let point = VUMeterGeometry.point(normalized: VUMeterScale.position(vu: mark),
                                                  radius: VUMeterGeometry.scaleRadius + 0.26,
                                                  sweepDegrees: style.sweepDegrees, in: size)
                Text(String(format: "%.0f", abs(mark)))
                    .font(.system(size: fontSize, weight: .medium, design: design))
                    .foregroundStyle(mark > 0 ? warningColor : color)
                    .position(point)
            }
            Text("−").font(.system(size: fontSize * 1.2, weight: .bold, design: design)).foregroundStyle(color)
                .position(x: size.width * 0.075, y: size.height * 0.62)
            Text("+").font(.system(size: fontSize * 1.2, weight: .bold, design: design))
                .foregroundStyle(warningColor)
                .position(x: size.width * 0.925, y: size.height * 0.62)
        }
        if let title {
            Text(title)
                .font(.system(size: max(6, size.height * 0.105), weight: .semibold, design: design))
                .tracking(0.6)
                .foregroundStyle(color)
                .position(x: size.width / 2, y: size.height * 0.74)
        }
    }
}
