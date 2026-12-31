//
//  Visualizers.swift
//  MUIE.Visualizers — Metal-Accelerated Time Waveform, FFT Spectrum & 2D Spectrogram SwiftUI Views
//

import Accelerate
import CoreGraphics
import CoreMedia
import Foundation
import Metal
import QuartzCore
import Style
import SwiftUI
import Synchronization
import Viewport
import simd
#if os(macOS)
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
        #if os(macOS)
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return SIMD4<Float>(Float(ns.redComponent), Float(ns.greenComponent), Float(ns.blueComponent), Float(ns.alphaComponent))
        #elseif canImport(UIKit)
        var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1, a: CGFloat = 1
        let ui = UIColor(self)
        if ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return SIMD4<Float>(Float(r), Float(g), Float(b), Float(a))
        }
        var w: CGFloat = 1
        if ui.getWhite(&w, alpha: &a) {
            return SIMD4<Float>(Float(w), Float(w), Float(w), Float(a))
        }
        return SIMD4<Float>(0.8, 0.8, 0.8, 1.0)
        #else
        return SIMD4<Float>(0.8, 0.8, 0.8, 1.0)
        #endif
    }
}

// MARK: - Metal Uniforms Matching `Visualizers.metal`

private struct WaveformUniformsSwift: Equatable {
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

private struct SpectrumUniformsSwift: Equatable {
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

private enum VisualizerPresentedSignature: Equatable {
    case waveform(WaveformUniformsSwift)
    case spectrum(SpectrumUniformsSwift)
    case spectrogram(
        viewportSize: SIMD2<Float>,
        sampleRate: Float,
        minFreqHz: Float,
        maxFreqHz: Float,
        minDB: Float,
        maxDB: Float,
        binCount: Int32,
        writeRow: Int32,
        orientation: Int32,
        s0: SIMD4<Float>,
        s1: SIMD4<Float>,
        s2: SIMD4<Float>,
        s3: SIMD4<Float>,
        s4: SIMD4<Float>
    )
}

// MARK: - Unified Metal 4 Visualizer Engine (Supports Live DisplayLink & Offscreen Snapshot)

public final class MetalVisualizerRenderer: @unchecked Sendable {
    public enum Mode {
        case waveform
        case spectrum
        case spectrogram
    }

    public let metal4: Metal4Context
    public var device: any MTLDevice { metal4.device }
    public let mode: Mode
    public var tap: AudioTap?
    public private(set) var lastPresentationTime: CMTime = .zero
    public var lastPresentationTimestamp: Double { lastPresentationTime.seconds }
    /// Count of actual Metal render passes encoded (exposed internally for idle-quiescence tests).
    package private(set) var encodedFrameCount: Int = 0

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
    public var ballistics: SpectrumBallistics
    /// Frame-rate-independent time interval per spectrogram scanline (`1/60 s` -> `4.27 s` across 256 rows on both 60 Hz and 120 Hz ProMotion).
    public var spectrogramRowInterval: Double = 1.0 / 60.0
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

    private static let uniformStride: Int = Metal4Context.align256(
        max(
            MemoryLayout<WaveformUniformsSwift>.stride,
            max(MemoryLayout<SpectrumUniformsSwift>.stride, MemoryLayout<SpectrogramUniformsSwift>.stride)
        )
    )

    private let pipeline: any MTLRenderPipelineState
    private let uniformBuffer: any MTLBuffer
    private let argumentTable: any MTL4ArgumentTable
    private var dataTexture: any MTLTexture
    package var currentDataTextureWidth: Int { dataTexture.width }

    private var analyzer: AudioTap.Analyzer?
    private var waveScratch: [Float] = []
    private var lastWaveformWriteIndex: Int64?
    private var waveformStaleSeconds: Double = 0.0
    private var waveformSilentSettled: Bool = false

    private let historyRows: Int = 256
    private var spectrogramWriteRow: Int = 0
    private var spectrogramRowAccumulator: Double = 0.0
    private var hasSteppedLiveSpectrogram: Bool = false
    private var spectrogramSilentRowsWritten: Int = 0

    private var previousFrameTime: CMTime?
    private var lastPresentedSignature: VisualizerPresentedSignature?

    private struct PackageLibraryKey: Hashable {
        let bundleID: String
        let deviceID: UInt64
    }

    private static let packageLibraries = Mutex<[PackageLibraryKey: any MTLLibrary]>([:])

    static func loadPackageLibrary(
        context: Metal4Context,
        bundle: Bundle = .module
    ) -> (any MTLLibrary)? {
        let key = PackageLibraryKey(
            bundleID: bundle.bundleIdentifier ?? bundle.bundlePath,
            deviceID: context.device.registryID
        )
        if let cached = packageLibraries.withLock({ $0[key] }) {
            return cached
        }
        guard let library = try? context.device.makeDefaultLibrary(bundle: bundle) else {
            return nil
        }
        return packageLibraries.withLock { table in
            if let existing = table[key] { return existing }
            table[key] = library
            return library
        }
    }

    static func withScopedCompiler<R>(
        context: Metal4Context,
        provided: (any MTL4Compiler)? = nil,
        observer: ((any MTL4Compiler) -> Void)? = nil,
        _ body: (any MTL4Compiler) -> R?
    ) -> R? {
        if let provided {
            observer?(provided)
            return body(provided)
        }
        return autoreleasepool {
            guard let transient = context.makeCompiler() else { return nil }
            observer?(transient)
            return body(transient)
        }
    }

    public convenience init?(
        mode: Mode,
        device: (any MTLDevice)? = MTLCreateSystemDefaultDevice(),
        tap: AudioTap? = nil,
        compiler: (any MTL4Compiler)? = nil
    ) {
        self.init(mode: mode, device: device, tap: tap, compiler: compiler, compilerObserver: nil)
    }

    init?(
        mode: Mode,
        device: (any MTLDevice)? = MTLCreateSystemDefaultDevice(),
        tap: AudioTap? = nil,
        compiler: (any MTL4Compiler)? = nil,
        compilerObserver: ((any MTL4Compiler) -> Void)? = nil
    ) {
        guard let ctx = Metal4Context(device: device, slotCount: 3, label: "MUIE.Visualizers") else { return nil }
        self.metal4 = ctx
        self.mode = mode
        self.tap = tap
        self.ballistics = (mode == .spectrogram) ? .spectrogram : .analyzer
        if let tap, mode != .waveform {
            self.analyzer = tap.makeAnalyzer()
        }

        let fragName: String = switch mode {
        case .waveform:    "fs_waveform"
        case .spectrum:    "fs_spectrum"
        case .spectrogram: "fs_spectrogram"
        }

        guard let pso = Self.withScopedCompiler(
            context: ctx,
            provided: compiler,
            observer: compilerObserver,
            { comp -> (any MTLRenderPipelineState)? in
                guard let library = Self.loadPackageLibrary(context: ctx, bundle: .module) else {
                    return nil
                }
                return ctx.makeRenderPipeline(
                    library: library,
                    vertex: "vs_visualizer_quad",
                    fragment: fragName,
                    pixelFormat: .bgra8Unorm,
                    sampleCount: 1,
                    alphaBlend: false,
                    compiler: comp
                )
            }
        ),
              let uBuf = ctx.device.makeBuffer(length: Self.uniformStride * ctx.slotCount, options: .storageModeShared),
              let argTable = ctx.makeArgumentTable(maxBufferCount: 1, maxTextureCount: 1) else {
            return nil
        }
        self.pipeline = pso
        self.uniformBuffer = uBuf
        self.argumentTable = argTable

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
            texH = historyRows
        }

        guard let tex = Self.makeDataTexture(
            device: ctx.device,
            width: texW,
            height: texH,
            initValue: (mode == .waveform) ? 0.0 : AudioTap.silenceFloorDB
        ) else { return nil }
        self.dataTexture = tex
        ctx.addResidents([uBuf, tex])
    }

    private static func makeDataTexture(
        device: any MTLDevice,
        width: Int,
        height: Int,
        initValue: Float
    ) -> (any MTLTexture)? {
        let tDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r32Float,
            width: max(2, width),
            height: max(1, height),
            mipmapped: false
        )
        tDesc.usage = [.shaderRead]
        tDesc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: tDesc) else { return nil }
        let initBuf = [Float](repeating: initValue, count: tex.width * tex.height)
        initBuf.withUnsafeBytes { raw in
            tex.replace(
                region: MTLRegionMake2D(0, 0, tex.width, tex.height),
                mipmapLevel: 0,
                withBytes: raw.baseAddress!,
                bytesPerRow: tex.width * MemoryLayout<Float>.size
            )
        }
        return tex
    }

    private func ensureDataTextureSize(width: Int, height: Int, initValue: Float, retiringSlot: Int) {
        let w = max(2, width)
        let h = max(1, height)
        guard dataTexture.width != w || dataTexture.height != h else { return }
        guard let newTex = Self.makeDataTexture(device: metal4.device, width: w, height: h, initValue: initValue) else {
            return
        }
        metal4.swapResident(old: dataTexture, new: newTex, retiringSlot: retiringSlot)
        dataTexture = newTex
        lastPresentedSignature = nil
    }

    private func resolvedAnalyzer(for tap: AudioTap) -> AudioTap.Analyzer {
        if let analyzer, analyzer.fftSize == tap.fftSize {
            return analyzer
        }
        let fresh = tap.makeAnalyzer()
        analyzer = fresh
        return fresh
    }

    public func stepDataFromTap(retiringSlot: Int = 0) {
        _ = stepDataFromTapInternal(retiringSlot: retiringSlot, liveDT: nil)
    }

    @discardableResult
    private func stepDataFromTapInternal(retiringSlot: Int, liveDT: Double?) -> Bool {
        guard let tap else { return false }

        switch mode {
        case .waveform:
            let w = max(64, min(4_096, waveformWindowSamples))
            ensureDataTextureSize(width: w, height: 1, initValue: 0.0, retiringSlot: retiringSlot)

            let writePos = tap.currentWriteIndex
            if let dt = liveDT {
                if lastWaveformWriteIndex == writePos {
                    waveformStaleSeconds += dt
                    if waveformStaleSeconds >= AudioTap.staleAudioTimeoutSeconds && waveformSilentSettled {
                        return false
                    }
                } else {
                    lastWaveformWriteIndex = writePos
                    waveformStaleSeconds = 0.0
                    waveformSilentSettled = false
                }
            } else {
                lastWaveformWriteIndex = writePos
            }

            if waveScratch.count != dataTexture.width {
                waveScratch = [Float](repeating: 0, count: dataTexture.width)
            }
            if liveDT != nil && waveformStaleSeconds >= AudioTap.staleAudioTimeoutSeconds {
                vDSP_vclr(&waveScratch, 1, vDSP_Length(waveScratch.count))
                waveformSilentSettled = true
            } else {
                tap.copyWaveform(into: &waveScratch, trigger: triggerMode)
                var maxAbs: Float = 0.0
                vDSP_maxmgv(waveScratch, 1, &maxAbs, vDSP_Length(waveScratch.count))
                if maxAbs < 1.0e-6 && waveformStaleSeconds >= AudioTap.staleAudioTimeoutSeconds {
                    waveformSilentSettled = true
                }
            }

            waveScratch.withUnsafeBytes { raw in
                dataTexture.replace(
                    region: MTLRegionMake2D(0, 0, dataTexture.width, 1),
                    mipmapLevel: 0,
                    withBytes: raw.baseAddress!,
                    bytesPerRow: dataTexture.width * MemoryLayout<Float>.size
                )
            }
            return true

        case .spectrum:
            let requiredBins = max(2, tap.fftSize / 2)
            ensureDataTextureSize(
                width: requiredBins,
                height: 2,
                initValue: AudioTap.silenceFloorDB,
                retiringSlot: retiringSlot
            )
            let specAnalyzer = resolvedAnalyzer(for: tap)
            let dt = liveDT ?? (1.0 / 60.0)
            let changed = specAnalyzer.step(from: tap, dt: liveDT == nil ? 0.0 : dt, ballistics: ballistics)
            guard changed || liveDT == nil else { return false }

            let bins = min(dataTexture.width, specAnalyzer.liveDB.count)
            specAnalyzer.liveDB.withUnsafeBytes { raw in
                dataTexture.replace(
                    region: MTLRegionMake2D(0, 0, bins, 1),
                    mipmapLevel: 0,
                    withBytes: raw.baseAddress!,
                    bytesPerRow: bins * MemoryLayout<Float>.size
                )
            }
            specAnalyzer.peakDB.withUnsafeBytes { raw in
                dataTexture.replace(
                    region: MTLRegionMake2D(0, 1, bins, 1),
                    mipmapLevel: 0,
                    withBytes: raw.baseAddress!,
                    bytesPerRow: bins * MemoryLayout<Float>.size
                )
            }
            return true

        case .spectrogram:
            let requiredBins = max(2, tap.fftSize / 2)
            if dataTexture.width != requiredBins || dataTexture.height != historyRows {
                spectrogramWriteRow = 0
                spectrogramRowAccumulator = 0.0
                hasSteppedLiveSpectrogram = false
                spectrogramSilentRowsWritten = 0
                ensureDataTextureSize(
                    width: requiredBins,
                    height: historyRows,
                    initValue: AudioTap.silenceFloorDB,
                    retiringSlot: retiringSlot
                )
            }

            let gramAnalyzer = resolvedAnalyzer(for: tap)
            let rowsToAdvance: Int
            if let dt = liveDT {
                let active = gramAnalyzer.step(from: tap, dt: dt, ballistics: ballistics)
                if !active && spectrogramSilentRowsWritten >= historyRows {
                    return false
                }
                if !hasSteppedLiveSpectrogram {
                    hasSteppedLiveSpectrogram = true
                    spectrogramRowAccumulator = 0.0
                    rowsToAdvance = 1
                } else {
                    let interval = max(1.0e-3, spectrogramRowInterval)
                    spectrogramRowAccumulator += dt
                    let steps = min(8, Int(spectrogramRowAccumulator / interval))
                    if steps <= 0 {
                        return false
                    }
                    spectrogramRowAccumulator -= Double(steps) * interval
                    rowsToAdvance = steps
                }
            } else {
                _ = gramAnalyzer.step(from: tap, dt: 1.0 / 60.0, ballistics: ballistics)
                rowsToAdvance = 1
            }

            let bins = min(dataTexture.width, gramAnalyzer.liveDB.count)
            gramAnalyzer.liveDB.withUnsafeBytes { raw in
                for _ in 0..<rowsToAdvance {
                    spectrogramWriteRow = (spectrogramWriteRow + 1) % historyRows
                    dataTexture.replace(
                        region: MTLRegionMake2D(0, spectrogramWriteRow, bins, 1),
                        mipmapLevel: 0,
                        withBytes: raw.baseAddress!,
                        bytesPerRow: bins * MemoryLayout<Float>.size
                    )
                }
            }

            if gramAnalyzer.isSettledAtFloor {
                spectrogramSilentRowsWritten = min(historyRows, spectrogramSilentRowsWritten + rowsToAdvance)
            } else {
                spectrogramSilentRowsWritten = 0
            }
            return true
        }
    }

    private func makeSignature(viewport: SIMD2<Float>) -> VisualizerPresentedSignature {
        switch mode {
        case .waveform:
            return .waveform(
                WaveformUniformsSwift(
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
            )
        case .spectrum:
            return .spectrum(
                SpectrumUniformsSwift(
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
            )
        case .spectrogram:
            return .spectrogram(
                viewportSize: viewport,
                sampleRate: Float(sampleRate),
                minFreqHz: minFreqHz,
                maxFreqHz: maxFreqHz,
                minDB: minDB,
                maxDB: maxDB,
                binCount: Int32(dataTexture.width),
                writeRow: Int32(spectrogramWriteRow),
                orientation: spectrogramOrientation.rawValue,
                s0: colormapStops.0,
                s1: colormapStops.1,
                s2: colormapStops.2,
                s3: colormapStops.3,
                s4: colormapStops.4
            )
        }
    }

    private func encodePass(
        into enc: any MTL4RenderCommandEncoder,
        slot: Int,
        signature: VisualizerPresentedSignature
    ) {
        let slotOffset = (slot % metal4.slotCount) * Self.uniformStride
        let raw = uniformBuffer.contents().advanced(by: slotOffset)

        switch signature {
        case .waveform(let u):
            raw.storeBytes(of: u, as: WaveformUniformsSwift.self)
        case .spectrum(let u):
            raw.storeBytes(of: u, as: SpectrumUniformsSwift.self)
        case let .spectrogram(viewport, sr, fMin, fMax, dbMin, dbMax, bins, wRow, orient, s0, s1, s2, s3, s4):
            let u = SpectrogramUniformsSwift(
                viewportSize: viewport,
                sampleRate: sr,
                minFreqHz: fMin,
                maxFreqHz: fMax,
                minDB: dbMin,
                maxDB: dbMax,
                binCount: bins,
                historyRows: Int32(historyRows),
                writeRow: wRow,
                orientation: orient,
                colorStops: (s0, s1, s2, s3, s4)
            )
            raw.storeBytes(of: u, as: SpectrogramUniformsSwift.self)
        }

        argumentTable.setAddress(uniformBuffer.gpuAddress + UInt64(slotOffset), index: 0)
        argumentTable.setTexture(dataTexture.gpuResourceID, index: 0)
        enc.setRenderPipelineState(pipeline)
        enc.setArgumentTable(argumentTable, stages: .fragment)
        enc.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        encodedFrameCount &+= 1
    }

    @MainActor public func draw(_ frame: DisplayFrame) {
        let now = frame.presentation
        var dt = 1.0 / 60.0
        if now.isNumeric {
            if let prev = previousFrameTime, CMTimeCompare(now, prev) >= 0 {
                dt = min(0.25, (now - prev).seconds)
            } else {
                dt = 0.0
            }
            previousFrameTime = now
        }
        lastPresentationTime = now

        let drawable = frame.drawable
        let viewport = SIMD2<Float>(Float(drawable.texture.width), Float(drawable.texture.height))

        metal4.present(frame) { slot, cmdBuf in
            let dataChanged = stepDataFromTapInternal(retiringSlot: slot, liveDT: dt)
            let sig = makeSignature(viewport: viewport)
            if !dataChanged && lastPresentedSignature == sig {
                return false
            }
            let pass = MTL4RenderPassDescriptor()
            pass.colorAttachments[0].texture = drawable.texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            guard let enc = cmdBuf.makeRenderCommandEncoder(descriptor: pass) else { return false }
            encodePass(into: enc, slot: slot, signature: sig)
            enc.endEncoding()
            lastPresentedSignature = sig
            return true
        }
    }

    public func renderOffscreenCGImage(width: Int, height: Int, stepTap: Bool = true) -> CGImage? {
        if stepTap {
            stepDataFromTap(retiringSlot: 0)
        }
        let w = max(16, width)
        let h = max(16, height)
        let sig = makeSignature(viewport: SIMD2<Float>(Float(w), Float(h)))
        guard let tex = metal4.renderOffscreen(width: w, height: h, encode: { slot, cmdBuf, target in
            let pass = MTL4RenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            guard let enc = cmdBuf.makeRenderCommandEncoder(descriptor: pass) else { return false }
            encodePass(into: enc, slot: slot, signature: sig)
            enc.endEncoding()
            return true
        }) else {
            return nil
        }
        return MetalOffscreen.makeCGImage(from: tex)
    }
}

// MARK: - Lazy SwiftUI Storage (Prevents Eager Metal4Context Allocation on Parent Re-Render)

private final class VisualizerViewStorage {
    var renderer: MetalVisualizerRenderer?
    private var didAttemptInit = false

    func resolve(mode: MetalVisualizerRenderer.Mode, tap: AudioTap) -> MetalVisualizerRenderer? {
        if let renderer { return renderer }
        guard !didAttemptInit else { return nil }
        didAttemptInit = true
        renderer = MetalVisualizerRenderer(mode: mode, tap: tap)
        return renderer
    }
}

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
    @State private var storage = VisualizerViewStorage()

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
        let renderer = storage.resolve(mode: .waveform, tap: tap)
        let _ = renderer.map { r in
            r.tap = tap
            r.waveformWindowSamples = windowSamples
            r.triggerMode = trigger
            r.waveformGain = gain
            r.showGrid = showGrid
            r.bgColor = s.recessedWell.srgbFloat4
            var gc = s.primaryAccent.srgbFloat4
            gc.w = 0.11
            r.gridColor = gc
            r.traceColor = trace
        }

        MetalCanvas(device: renderer?.device, preferredFramesPerSecond: preferredFPS) { frame in
            renderer?.draw(frame)
        }
        .clipShape(RoundedRectangle(cornerRadius: s.controlCornerRadius + 1))
        .overlay(
            RoundedRectangle(cornerRadius: s.controlCornerRadius + 1)
                .strokeBorder(s.borderHairline, lineWidth: 0.8)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Waveform Oscilloscope")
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
    public var ballistics: SpectrumBallistics
    public var preferredFPS: Int

    @Environment(\.instrumentTheme) private var theme
    @State private var storage = VisualizerViewStorage()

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
        ballistics: SpectrumBallistics = .analyzer,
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
        self.ballistics = ballistics
        self.preferredFPS = preferredFPS
    }

    public var body: some View {
        let s = theme.surface
        let crest = (customCrestColor ?? s.color(for: accentRole)).srgbFloat4
        let renderer = storage.resolve(mode: .spectrum, tap: tap)
        let _ = renderer.map { r in
            r.tap = tap
            r.sampleRate = sampleRate
            r.minFreqHz = minFreqHz
            r.maxFreqHz = maxFreqHz
            r.minDB = dbRange.lowerBound
            r.maxDB = dbRange.upperBound
            r.showPeakHold = showPeakHold
            r.showGrid = showGrid
            r.ballistics = ballistics
            r.bgColor = s.recessedWell.srgbFloat4
            var gc = s.primaryAccent.srgbFloat4
            gc.w = 0.11
            r.gridColor = gc
            r.traceColor = crest
            r.fillTopColor = SIMD4<Float>(crest.x, crest.y, crest.z, 0.38)
            r.fillBottomColor = SIMD4<Float>(crest.x, crest.y, crest.z, 0.03)
            var pk = s.highlightBright.srgbFloat4
            pk.w = 0.78
            r.peakHoldColor = pk
        }

        MetalCanvas(device: renderer?.device, preferredFramesPerSecond: preferredFPS) { frame in
            renderer?.draw(frame)
        }
        .clipShape(RoundedRectangle(cornerRadius: s.controlCornerRadius + 1))
        .overlay(
            RoundedRectangle(cornerRadius: s.controlCornerRadius + 1)
                .strokeBorder(s.borderHairline, lineWidth: 0.8)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Spectrum Analyzer")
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
    public var rowIntervalSeconds: Double
    public var preferredFPS: Int

    @Environment(\.instrumentTheme) private var theme
    @State private var storage = VisualizerViewStorage()

    public init(
        tap: AudioTap,
        sampleRate: Double = 48_000.0,
        minFreqHz: Float = 20.0,
        maxFreqHz: Float = 20_000.0,
        dbRange: ClosedRange<Float> = -88.0...0.0,
        orientation: SpectrogramOrientation = .horizontalTimeX,
        colormap: SpectrogramColormap = .themeAdaptive,
        rowIntervalSeconds: Double = 1.0 / 60.0,
        preferredFPS: Int = 60
    ) {
        self.tap = tap
        self.sampleRate = sampleRate
        self.minFreqHz = minFreqHz
        self.maxFreqHz = maxFreqHz
        self.dbRange = dbRange
        self.orientation = orientation
        self.colormap = colormap
        self.rowIntervalSeconds = rowIntervalSeconds
        self.preferredFPS = preferredFPS
    }

    public var body: some View {
        let s = theme.surface
        let stops = colormap.resolveStops(surface: s)
        let renderer = storage.resolve(mode: .spectrogram, tap: tap)
        let _ = renderer.map { r in
            r.tap = tap
            r.sampleRate = sampleRate
            r.minFreqHz = minFreqHz
            r.maxFreqHz = maxFreqHz
            r.minDB = dbRange.lowerBound
            r.maxDB = dbRange.upperBound
            r.spectrogramOrientation = orientation
            r.spectrogramRowInterval = rowIntervalSeconds
            r.colormapStops = stops
        }

        MetalCanvas(device: renderer?.device, preferredFramesPerSecond: preferredFPS) { frame in
            renderer?.draw(frame)
        }
        .clipShape(RoundedRectangle(cornerRadius: s.controlCornerRadius + 1))
        .overlay(
            RoundedRectangle(cornerRadius: s.controlCornerRadius + 1)
                .strokeBorder(s.borderHairline, lineWidth: 0.8)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Spectrogram")
    }
}
