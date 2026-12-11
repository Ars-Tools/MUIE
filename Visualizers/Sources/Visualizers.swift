//
//  Visualizers.swift
//  MUIE.Visualizers — Metal-Accelerated Time Waveform, FFT Spectrum & 2D Spectrogram SwiftUI Views
//

import CoreGraphics
import Foundation
import Metal
import MetalKit
import Style
import SwiftUI
import simd
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// MARK: - Customizable Spectrogram Colormap

public enum SpectrogramColormap: Sendable {
    /// Automatically derives a 5-stop LUT from the active `@Environment(\.instrumentTheme)`
    case themeAdaptive
    /// Obsidian -> Deep Rosewood -> Warm Amber -> Gilded Brass -> Ivory White
    case obsidianGold
    /// Deep Space -> Indigo -> Magenta -> Coral -> Solar Yellow
    case magma
    /// Abyssal Navy -> Teal -> Cyan -> Mint -> Ice White
    case cyanIce
    /// Explicit 5-stop RGBA gradient (`[0] = silence .. [4] = 0 dBFS`)
    case custom(SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)

    public func resolveStops(surface: SurfaceStyle) -> (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) {
        switch self {
        case .themeAdaptive:
            let c0 = surface.recessedWell.srgbFloat4
            let c2 = surface.tertiaryAccent.srgbFloat4
            let c3 = surface.primaryAccent.srgbFloat4
            let c4 = surface.highlightBright.srgbFloat4
            let c1 = 0.65 * c0 + 0.35 * c2
            return (c0, c1, c2, c3, c4)
        case .obsidianGold:
            return (
                SIMD4<Float>(0.024, 0.025, 0.032, 1),
                SIMD4<Float>(0.220, 0.085, 0.060, 1),
                SIMD4<Float>(0.720, 0.360, 0.140, 1),
                SIMD4<Float>(0.920, 0.740, 0.340, 1),
                SIMD4<Float>(0.990, 0.960, 0.880, 1)
            )
        case .magma:
            return (
                SIMD4<Float>(0.020, 0.015, 0.055, 1),
                SIMD4<Float>(0.280, 0.065, 0.380, 1),
                SIMD4<Float>(0.680, 0.165, 0.420, 1),
                SIMD4<Float>(0.950, 0.480, 0.240, 1),
                SIMD4<Float>(0.990, 0.940, 0.650, 1)
            )
        case .cyanIce:
            return (
                SIMD4<Float>(0.020, 0.030, 0.050, 1),
                SIMD4<Float>(0.050, 0.200, 0.360, 1),
                SIMD4<Float>(0.120, 0.540, 0.760, 1),
                SIMD4<Float>(0.420, 0.880, 0.960, 1),
                SIMD4<Float>(0.940, 0.990, 1.000, 1)
            )
        case .custom(let s0, let s1, let s2, let s3, let s4):
            return (s0, s1, s2, s3, s4)
        }
    }
}

extension Color {
    var srgbFloat4: SIMD4<Float> {
        #if canImport(AppKit)
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return SIMD4<Float>(Float(ns.redComponent), Float(ns.greenComponent), Float(ns.blueComponent), Float(ns.alphaComponent))
        #elseif canImport(UIKit)
        var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1, a: CGFloat = 1
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return SIMD4<Float>(Float(r), Float(g), Float(b), Float(a))
        #else
        return SIMD4<Float>(0.8, 0.8, 0.8, 1.0)
        #endif
    }
}

// MARK: - Metal Uniforms Matching `Visualizers.metal`

private struct WaveformUniformsSwift {
    var viewportSize: SIMD2<Float>
    var gain: Float
    var lineThicknessPx: Float
    var glowIntensity: Float
    var sampleCount: Int32
    var showGrid: Int32
    var pad0: Int32 = 0
    var bgColor: SIMD4<Float>
    var gridColor: SIMD4<Float>
    var traceColor: SIMD4<Float>
    var fillColor: SIMD4<Float>
}

private struct SpectrumUniformsSwift {
    var viewportSize: SIMD2<Float>
    var sampleRate: Float
    var minFreqHz: Float
    var maxFreqHz: Float
    var minDB: Float
    var maxDB: Float
    var binCount: Int32
    var showPeakHold: Int32
    var showGrid: Int32
    var glowIntensity: Float
    var pad0: Float = 0
    var bgColor: SIMD4<Float>
    var gridColor: SIMD4<Float>
    var crestColor: SIMD4<Float>
    var fillTopColor: SIMD4<Float>
    var fillBottomColor: SIMD4<Float>
    var peakHoldColor: SIMD4<Float>
}

private struct SpectrogramUniformsSwift {
    var viewportSize: SIMD2<Float>
    var sampleRate: Float
    var minFreqHz: Float
    var maxFreqHz: Float
    var minDB: Float
    var maxDB: Float
    var binCount: Int32
    var historyRows: Int32
    var writeRow: Int32
    var orientation: Int32
    var pad0: Int32 = 0
    var colorStops: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
}

// MARK: - Unified Metal Visualizer Engine (Supports Live 60/120fps MTKView & Offscreen Snapshot)

public final class MetalVisualizerRenderer: NSObject, MTKViewDelegate, @unchecked Sendable {
    public enum Mode {
        case waveform
        case spectrum
        case spectrogram
    }

    public let mode: Mode
    public let device: MTLDevice
    public let commandQueue: MTLCommandQueue
    public var tap: AudioTap?

    public var sampleRate: Double = 48_000.0
    public var waveformWindowSamples: Int = 1_024
    public var triggerMode: TriggerMode = .risingZeroCrossing
    public var waveformGain: Float = 1.0
    public var lineThicknessPx: Float = 2.0
    public var glowIntensity: Float = 0.65
    public var showGrid: Bool = true
    public var showPeakHold: Bool = true
    public var minFreqHz: Float = 20.0
    public var maxFreqHz: Float = 20_000.0
    public var minDB: Float = -90.0
    public var maxDB: Float = 0.0
    public var spectrogramOrientation: SpectrogramOrientation = .horizontalTimeX
    public var colormapStops: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) = (
        SIMD4<Float>(0.02, 0.02, 0.03, 1),
        SIMD4<Float>(0.22, 0.09, 0.06, 1),
        SIMD4<Float>(0.72, 0.36, 0.14, 1),
        SIMD4<Float>(0.92, 0.74, 0.34, 1),
        SIMD4<Float>(0.99, 0.96, 0.88, 1)
    )

    public var bgColor = SIMD4<Float>(0.025, 0.026, 0.032, 1.0)
    public var gridColor = SIMD4<Float>(0.82, 0.68, 0.36, 0.12)
    public var traceColor = SIMD4<Float>(0.46, 0.78, 0.92, 1.0)
    public var fillTopColor = SIMD4<Float>(0.46, 0.78, 0.92, 0.36)
    public var fillBottomColor = SIMD4<Float>(0.46, 0.78, 0.92, 0.03)
    public var peakHoldColor = SIMD4<Float>(0.95, 0.83, 0.54, 0.80)

    private let pipeline: MTLRenderPipelineState
    private var dataTexture: MTLTexture
    private var waveScratch: [Float] = []
    private let historyRows: Int = 256
    private var spectrogramWriteRow: Int = 0

    public init?(mode: Mode, device: MTLDevice? = MTLCreateSystemDefaultDevice(), tap: AudioTap? = nil) {
        guard let dev = device, let queue = dev.makeCommandQueue() else { return nil }
        self.mode = mode
        self.device = dev
        self.commandQueue = queue
        self.tap = tap

        let lib: MTLLibrary? = {
            if let url = Bundle.module.url(forResource: "Visualizers", withExtension: "metal"),
               let src = try? String(contentsOf: url, encoding: .utf8),
               let compiled = try? dev.makeLibrary(source: src, options: nil) {
                return compiled
            }
            return try? dev.makeDefaultLibrary(bundle: .module)
        }()

        let fragName: String = {
            switch mode {
            case .waveform:    return "fs_waveform"
            case .spectrum:    return "fs_spectrum"
            case .spectrogram: return "fs_spectrogram"
            }
        }()

        guard let library = lib,
              let vf = library.makeFunction(name: "vs_visualizer_quad"),
              let ff = library.makeFunction(name: fragName) else {
            return nil
        }

        let pDesc = MTLRenderPipelineDescriptor()
        pDesc.vertexFunction = vf
        pDesc.fragmentFunction = ff
        pDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let pso = try? dev.makeRenderPipelineState(descriptor: pDesc) else { return nil }
        self.pipeline = pso

        let texW: Int
        let texH: Int
        switch mode {
        case .waveform:
            texW = 1_024
            texH = 1
        case .spectrum:
            texW = (tap?.fftSize ?? 2_048) / 2
            texH = 2
        case .spectrogram:
            texW = (tap?.fftSize ?? 2_048) / 2
            texH = 256
        }

        let tDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r32Float,
            width: texW,
            height: texH,
            mipmapped: false
        )
        tDesc.usage = [.shaderRead]
        tDesc.storageMode = .shared
        guard let tex = dev.makeTexture(descriptor: tDesc) else { return nil }
        self.dataTexture = tex

        let initVal: Float = (mode == .waveform) ? 0.0 : -100.0
        let initBuf = [Float](repeating: initVal, count: texW * texH)
        initBuf.withUnsafeBytes { raw in
            tex.replace(
                region: MTLRegionMake2D(0, 0, texW, texH),
                mipmapLevel: 0,
                withBytes: raw.baseAddress!,
                bytesPerRow: texW * MemoryLayout<Float>.size
            )
        }

        super.init()
    }

    public func stepDataFromTap() {
        guard let tap else { return }
        switch mode {
        case .waveform:
            let w = max(64, min(4_096, waveformWindowSamples))
            if dataTexture.width != w {
                let tDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: w, height: 1, mipmapped: false)
                tDesc.usage = [.shaderRead]
                tDesc.storageMode = .shared
                if let newTex = device.makeTexture(descriptor: tDesc) {
                    dataTexture = newTex
                }
            }
            if waveScratch.count != dataTexture.width {
                waveScratch = [Float](repeating: 0, count: dataTexture.width)
            }
            tap.copyWaveform(into: &waveScratch, trigger: triggerMode)
            waveScratch.withUnsafeBytes { raw in
                dataTexture.replace(
                    region: MTLRegionMake2D(0, 0, dataTexture.width, 1),
                    mipmapLevel: 0,
                    withBytes: raw.baseAddress!,
                    bytesPerRow: dataTexture.width * MemoryLayout<Float>.size
                )
            }

        case .spectrum:
            let (liveDB, peakDB) = tap.computeSpectrumDB()
            let bins = min(dataTexture.width, liveDB.count)
            liveDB.withUnsafeBytes { raw in
                dataTexture.replace(
                    region: MTLRegionMake2D(0, 0, bins, 1),
                    mipmapLevel: 0,
                    withBytes: raw.baseAddress!,
                    bytesPerRow: bins * MemoryLayout<Float>.size
                )
            }
            peakDB.withUnsafeBytes { raw in
                dataTexture.replace(
                    region: MTLRegionMake2D(0, 1, bins, 1),
                    mipmapLevel: 0,
                    withBytes: raw.baseAddress!,
                    bytesPerRow: bins * MemoryLayout<Float>.size
                )
            }

        case .spectrogram:
            let (liveDB, _) = tap.computeSpectrumDB(smoothing: 0.35)
            let bins = min(dataTexture.width, liveDB.count)
            spectrogramWriteRow = (spectrogramWriteRow + 1) % historyRows
            liveDB.withUnsafeBytes { raw in
                dataTexture.replace(
                    region: MTLRegionMake2D(0, spectrogramWriteRow, bins, 1),
                    mipmapLevel: 0,
                    withBytes: raw.baseAddress!,
                    bytesPerRow: bins * MemoryLayout<Float>.size
                )
            }
        }
    }

    private func encodePass(into enc: MTLRenderCommandEncoder, viewport: SIMD2<Float>) {
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentTexture(dataTexture, index: 0)

        switch mode {
        case .waveform:
            var u = WaveformUniformsSwift(
                viewportSize: viewport,
                gain: waveformGain,
                lineThicknessPx: lineThicknessPx,
                glowIntensity: glowIntensity,
                sampleCount: Int32(dataTexture.width),
                showGrid: showGrid ? 1 : 0,
                bgColor: bgColor,
                gridColor: gridColor,
                traceColor: traceColor,
                fillColor: SIMD4<Float>(traceColor.x, traceColor.y, traceColor.z, 0.14)
            )
            enc.setFragmentBytes(&u, length: MemoryLayout<WaveformUniformsSwift>.stride, index: 0)

        case .spectrum:
            var u = SpectrumUniformsSwift(
                viewportSize: viewport,
                sampleRate: Float(sampleRate),
                minFreqHz: minFreqHz,
                maxFreqHz: maxFreqHz,
                minDB: minDB,
                maxDB: maxDB,
                binCount: Int32(dataTexture.width),
                showPeakHold: showPeakHold ? 1 : 0,
                showGrid: showGrid ? 1 : 0,
                glowIntensity: glowIntensity,
                bgColor: bgColor,
                gridColor: gridColor,
                crestColor: traceColor,
                fillTopColor: fillTopColor,
                fillBottomColor: fillBottomColor,
                peakHoldColor: peakHoldColor
            )
            enc.setFragmentBytes(&u, length: MemoryLayout<SpectrumUniformsSwift>.stride, index: 0)

        case .spectrogram:
            var u = SpectrogramUniformsSwift(
                viewportSize: viewport,
                sampleRate: Float(sampleRate),
                minFreqHz: minFreqHz,
                maxFreqHz: maxFreqHz,
                minDB: minDB,
                maxDB: maxDB,
                binCount: Int32(dataTexture.width),
                historyRows: Int32(historyRows),
                writeRow: Int32(spectrogramWriteRow),
                orientation: spectrogramOrientation.rawValue,
                colorStops: colormapStops
            )
            enc.setFragmentBytes(&u, length: MemoryLayout<SpectrogramUniformsSwift>.stride, index: 0)
        }

        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    public func draw(in view: MTKView) {
        stepDataFromTap()
        guard let drawable = view.currentDrawable,
              let pass = view.currentRenderPassDescriptor,
              let cmd = commandQueue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }

        encodePass(into: enc, viewport: SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height)))
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }

    public func renderOffscreenCGImage(width: Int, height: Int, stepTap: Bool = true) -> CGImage? {
        if stepTap {
            stepDataFromTap()
        }
        let w = max(16, width)
        let h = max(16, height)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc),
              let cmd = commandQueue.makeCommandBuffer() else { return nil }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = tex
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return nil }

        encodePass(into: enc, viewport: SIMD2<Float>(Float(w), Float(h)))
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()

        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&pixels, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let cs = CGColorSpaceCreateDeviceRGB()
        let bmp = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let prov = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: w,
            height: h,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGBitmapInfo(rawValue: bmp),
            provider: prov,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

// MARK: - Platform MTKView Representable

#if os(macOS)
private struct MetalSurfaceRepresentable: NSViewRepresentable {
    let renderer: MetalVisualizerRenderer?
    let fps: Int

    func makeNSView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: renderer?.device)
        v.colorPixelFormat = .bgra8Unorm
        v.preferredFramesPerSecond = fps
        v.isPaused = (renderer == nil)
        v.enableSetNeedsDisplay = false
        v.delegate = renderer
        return v
    }

    func updateNSView(_ nsView: MTKView, context: Context) {
        nsView.preferredFramesPerSecond = fps
        nsView.delegate = renderer
    }
}
#else
private struct MetalSurfaceRepresentable: UIViewRepresentable {
    let renderer: MetalVisualizerRenderer?
    let fps: Int

    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: renderer?.device)
        v.colorPixelFormat = .bgra8Unorm
        v.preferredFramesPerSecond = fps
        v.isPaused = (renderer == nil)
        v.enableSetNeedsDisplay = false
        v.delegate = renderer
        return v
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        uiView.preferredFramesPerSecond = fps
        uiView.delegate = renderer
    }
}
#endif

// MARK: - Public SwiftUI Views (1: Time Waveform, 2: FFT Spectrum, 3: 2D Spectrogram)

public struct WaveformView: View {
    public let tap: AudioTap
    public var windowSamples: Int
    public var trigger: TriggerMode
    public var gain: Float
    public var accentRole: AccentRole
    public var customTraceColor: Color?
    public var showGrid: Bool
    public var preferredFPS: Int

    @Environment(\.instrumentTheme) private var theme
    @State private var renderer = MetalVisualizerRenderer(mode: .waveform)

    public init(
        tap: AudioTap,
        windowSamples: Int = 1_024,
        trigger: TriggerMode = .risingZeroCrossing,
        gain: Float = 1.0,
        accentRole: AccentRole = .secondary,
        customTraceColor: Color? = nil,
        showGrid: Bool = true,
        preferredFPS: Int = 60
    ) {
        self.tap = tap
        self.windowSamples = windowSamples
        self.trigger = trigger
        self.gain = gain
        self.accentRole = accentRole
        self.customTraceColor = customTraceColor
        self.showGrid = showGrid
        self.preferredFPS = preferredFPS
    }

    public var body: some View {
        let s = theme.surface
        let trace = (customTraceColor ?? s.color(for: accentRole)).srgbFloat4
        let _ = {
            renderer?.tap = tap
            renderer?.waveformWindowSamples = windowSamples
            renderer?.triggerMode = trigger
            renderer?.waveformGain = gain
            renderer?.showGrid = showGrid
            renderer?.bgColor = s.recessedWell.srgbFloat4
            var gc = s.primaryAccent.srgbFloat4
            gc.w = 0.11
            renderer?.gridColor = gc
            renderer?.traceColor = trace
        }()

        MetalSurfaceRepresentable(renderer: renderer, fps: preferredFPS)
            .clipShape(RoundedRectangle(cornerRadius: s.controlCornerRadius + 1))
            .overlay(
                RoundedRectangle(cornerRadius: s.controlCornerRadius + 1)
                    .strokeBorder(s.borderHairline, lineWidth: 0.8)
            )
    }
}

public struct SpectrumView: View {
    public let tap: AudioTap
    public var sampleRate: Double
    public var minFreqHz: Float
    public var maxFreqHz: Float
    public var dbRange: ClosedRange<Float>
    public var showPeakHold: Bool
    public var showGrid: Bool
    public var accentRole: AccentRole
    public var customCrestColor: Color?
    public var preferredFPS: Int

    @Environment(\.instrumentTheme) private var theme
    @State private var renderer = MetalVisualizerRenderer(mode: .spectrum)

    public init(
        tap: AudioTap,
        sampleRate: Double = 48_000.0,
        minFreqHz: Float = 20.0,
        maxFreqHz: Float = 20_000.0,
        dbRange: ClosedRange<Float> = -90.0...0.0,
        showPeakHold: Bool = true,
        showGrid: Bool = true,
        accentRole: AccentRole = .primary,
        customCrestColor: Color? = nil,
        preferredFPS: Int = 60
    ) {
        self.tap = tap
        self.sampleRate = sampleRate
        self.minFreqHz = minFreqHz
        self.maxFreqHz = maxFreqHz
        self.dbRange = dbRange
        self.showPeakHold = showPeakHold
        self.showGrid = showGrid
        self.accentRole = accentRole
        self.customCrestColor = customCrestColor
        self.preferredFPS = preferredFPS
    }

    public var body: some View {
        let s = theme.surface
        let crest = (customCrestColor ?? s.color(for: accentRole)).srgbFloat4
        let _ = {
            renderer?.tap = tap
            renderer?.sampleRate = sampleRate
            renderer?.minFreqHz = minFreqHz
            renderer?.maxFreqHz = maxFreqHz
            renderer?.minDB = dbRange.lowerBound
            renderer?.maxDB = dbRange.upperBound
            renderer?.showPeakHold = showPeakHold
            renderer?.showGrid = showGrid
            renderer?.bgColor = s.recessedWell.srgbFloat4
            var gc = s.primaryAccent.srgbFloat4
            gc.w = 0.11
            renderer?.gridColor = gc
            renderer?.traceColor = crest
            renderer?.fillTopColor = SIMD4<Float>(crest.x, crest.y, crest.z, 0.38)
            renderer?.fillBottomColor = SIMD4<Float>(crest.x, crest.y, crest.z, 0.03)
            var pk = s.highlightBright.srgbFloat4
            pk.w = 0.78
            renderer?.peakHoldColor = pk
        }()

        MetalSurfaceRepresentable(renderer: renderer, fps: preferredFPS)
            .clipShape(RoundedRectangle(cornerRadius: s.controlCornerRadius + 1))
            .overlay(
                RoundedRectangle(cornerRadius: s.controlCornerRadius + 1)
                    .strokeBorder(s.borderHairline, lineWidth: 0.8)
            )
    }
}

public struct SpectrogramView: View {
    public let tap: AudioTap
    public var sampleRate: Double
    public var minFreqHz: Float
    public var maxFreqHz: Float
    public var dbRange: ClosedRange<Float>
    public var orientation: SpectrogramOrientation
    public var colormap: SpectrogramColormap
    public var preferredFPS: Int

    @Environment(\.instrumentTheme) private var theme
    @State private var renderer = MetalVisualizerRenderer(mode: .spectrogram)

    public init(
        tap: AudioTap,
        sampleRate: Double = 48_000.0,
        minFreqHz: Float = 20.0,
        maxFreqHz: Float = 20_000.0,
        dbRange: ClosedRange<Float> = -88.0...0.0,
        orientation: SpectrogramOrientation = .horizontalTimeX,
        colormap: SpectrogramColormap = .themeAdaptive,
        preferredFPS: Int = 60
    ) {
        self.tap = tap
        self.sampleRate = sampleRate
        self.minFreqHz = minFreqHz
        self.maxFreqHz = maxFreqHz
        self.dbRange = dbRange
        self.orientation = orientation
        self.colormap = colormap
        self.preferredFPS = preferredFPS
    }

    public var body: some View {
        let s = theme.surface
        let stops = colormap.resolveStops(surface: s)
        let _ = {
            renderer?.tap = tap
            renderer?.sampleRate = sampleRate
            renderer?.minFreqHz = minFreqHz
            renderer?.maxFreqHz = maxFreqHz
            renderer?.minDB = dbRange.lowerBound
            renderer?.maxDB = dbRange.upperBound
            renderer?.spectrogramOrientation = orientation
            renderer?.colormapStops = stops
        }()

        MetalSurfaceRepresentable(renderer: renderer, fps: preferredFPS)
            .clipShape(RoundedRectangle(cornerRadius: s.controlCornerRadius + 1))
            .overlay(
                RoundedRectangle(cornerRadius: s.controlCornerRadius + 1)
                    .strokeBorder(s.borderHairline, lineWidth: 0.8)
            )
    }
}
