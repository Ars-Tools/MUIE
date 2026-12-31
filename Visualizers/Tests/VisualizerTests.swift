//
//  VisualizerTests.swift
//  MUIE VisualizerTests — Verification of Lock-Free AudioTap, vDSP FFT & Metal Waveform/Spectrum/Spectrogram
//

import CoreGraphics
import Foundation
import ImageIO
import Metal
import Style
import SwiftUI
import Testing
import UniformTypeIdentifiers
import Viewport
@testable import Visualizers

@Suite("MUIE Metal Signal Visualizers Tests")
struct VisualizerTests {

    @Test("Lock-Free AudioTap Zero-Crossing Trigger & vDSP Hann FFT Peak Accuracy")
    func audioTapAndSpectrumAccuracy() {
        let sampleRate = 48_000.0
        let tap = AudioTap(capacityPowerOfTwo: 16_384, fftSize: 2_048)

        let count = 4_096
        var samples = [Float](repeating: 0, count: count)
        for n in 0..<count {
            let t = Double(n) / sampleRate
            samples[n] = Float(0.85 * sin(2.0 * .pi * 1_000.0 * t) + 0.25 * sin(2.0 * .pi * 4_000.0 * t))
        }
        samples.withUnsafeBufferPointer { buf in
            tap.pushMono(buf.baseAddress!, count: count)
        }

        let wave = tap.copyWaveform(count: 512, trigger: .risingZeroCrossing)
        #expect(wave.count == 512)
        #expect(wave[0] <= 0.0 && wave[1] > 0.0)

        let (liveDB, peakDB) = tap.computeSpectrumDB(smoothing: 0.0)
        var maxBin = 0
        var maxVal: Float = -200.0
        for b in 1..<liveDB.count {
            if liveDB[b] > maxVal {
                maxVal = liveDB[b]
                maxBin = b
            }
        }
        #expect(abs(maxBin - 43) <= 1)
        #expect(maxVal > -4.0 && maxVal <= 0.0)
        #expect(peakDB[maxBin] >= liveDB[maxBin])
    }

    @Test("Offscreen Metal GPU Rendering of Waveform, FFT Spectrum, and 2D Spectrogram")
    func offscreenMetalVisualizersRender() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            return
        }

        let tap = AudioTap(capacityPowerOfTwo: 16_384, fftSize: 2_048)
        for frame in 0..<40 {
            var block = [Float](repeating: 0, count: 512)
            let sweep = 1.0 + 0.04 * Double(frame)
            for n in 0..<block.count {
                let t = Double(frame * 512 + n) / 48_000.0
                let env = exp(-t * 1.4)
                block[n] = Float(
                    env * (
                        0.48 * sin(2.0 * .pi * 220.0 * sweep * t) +
                        0.30 * sin(2.0 * .pi * 440.0 * sweep * t) +
                        0.22 * sin(2.0 * .pi * 880.0 * sweep * t) +
                        0.15 * sin(2.0 * .pi * 2_640.0 * sweep * t) +
                        0.08 * sin(2.0 * .pi * 6_160.0 * sweep * t)
                    )
                )
            }
            block.withUnsafeBufferPointer { buf in
                tap.pushMono(buf.baseAddress!, count: block.count)
            }
        }

        for (name, mode): (String, MetalVisualizerRenderer.Mode) in [
            ("waveform", .waveform),
            ("spectrum", .spectrum),
            ("spectrogram", .spectrogram),
        ] {
            let renderer = try #require(MetalVisualizerRenderer(mode: mode, device: device, tap: tap))
            if mode == .spectrogram {
                for step in 0..<256 {
                    var slice = [Float](repeating: 0, count: 2_048)
                    let f0 = 180.0 * pow(8.0, Double(step) / 255.0)
                    for n in 0..<slice.count {
                        let t = Double(n) / 48_000.0
                        slice[n] = Float(
                            0.50 * sin(2.0 * .pi * f0 * t) +
                            0.28 * sin(2.0 * .pi * (f0 * 2.0) * t) +
                            0.16 * sin(2.0 * .pi * (f0 * 3.0) * t)
                        )
                    }
                    slice.withUnsafeBufferPointer { tap.pushMono($0.baseAddress!, count: slice.count) }
                    renderer.stepDataFromTap()
                }
            }
            let cgImg = try #require(renderer.renderOffscreenCGImage(width: 900, height: 300, stepTap: mode != .spectrogram))
            #expect(cgImg.width == 900 && cgImg.height == 300)

            if let outDir = ProcessInfo.processInfo.environment["MUIE_SAVE_PREVIEW_DIR"] {
                let url = URL(fileURLWithPath: outDir).appendingPathComponent("muie_\(name).png")
                if let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) {
                    CGImageDestinationAddImage(dest, cgImg, nil)
                    CGImageDestinationFinalize(dest)
                }
            }

            let cfData = try #require(cgImg.dataProvider?.data)
            let bytes = CFDataGetBytePtr(cfData)!
            let totalBytes = CFDataGetLength(cfData)

            var litPixels = 0
            for i in stride(from: 0, to: totalBytes - 4, by: 16) {
                let b = Int(bytes[i])
                let g = Int(bytes[i + 1])
                let r = Int(bytes[i + 2])
                if r > 35 || g > 35 || b > 45 {
                    litPixels += 1
                }
            }
            #expect(litPixels > 150)
        }
    }

    @Test("AudioTap pushChannels & computeLogSpectrumDB Peak Mapping")
    func pushChannelsAndLogSpectrum() {
        let sr = 48_000.0
        let tap = AudioTap(capacityPowerOfTwo: 16_384, fftSize: 4_096)
        let n = 4_096
        var left = [Float](repeating: 0, count: n)
        var right = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / sr
            left[i] = Float(0.60 * sin(2.0 * .pi * 1_000.0 * t))
            right[i] = Float(0.60 * sin(2.0 * .pi * 1_000.0 * t))
        }
        left.withUnsafeMutableBufferPointer { lBuf in
            right.withUnsafeMutableBufferPointer { rBuf in
                let ptrs: [UnsafeMutablePointer<Float>] = [lBuf.baseAddress!, rBuf.baseAddress!]
                ptrs.withUnsafeBufferPointer { chBuf in
                    tap.pushChannels(chBuf, count: n)
                }
            }
        }
        let cols = 161
        let spec = tap.computeLogSpectrumDB(columns: cols, freqRange: 20.0...20_000.0, sampleRate: sr, smoothing: 0.0)
        #expect(spec.count == cols)
        let expectedCol = Int(round(log(1_000.0 / 20.0) / log(20_000.0 / 20.0) * Double(cols - 1)))
        var maxIdx = 0
        var maxVal = -200.0
        for (i, v) in spec.enumerated() where v > maxVal {
            maxVal = v
            maxIdx = i
        }
        #expect(abs(maxIdx - expectedCol) <= 2)
        #expect(maxVal > -8.0 && maxVal < 0.0)
    }

    @Test("Multi-channel AudioTap averages per-channel power: antiphase mics do not cancel")
    func multiChannelPowerAverage() {
        let sr = 48_000.0
        let n = 4_096
        let a = (0..<n).map { Float(0.5 * sin(2.0 * .pi * 1_000.0 * Double($0) / sr)) }
        let b = a.map { -$0 }
        func peakDB(_ tap: AudioTap) -> Double {
            var x = a, y = b, z = a
            x.withUnsafeMutableBufferPointer { p0 in
                y.withUnsafeMutableBufferPointer { p1 in
                    z.withUnsafeMutableBufferPointer { p2 in
                        let ptrs = [p0.baseAddress!, p1.baseAddress!, p2.baseAddress!]
                        ptrs.withUnsafeBufferPointer { tap.pushChannels($0, count: n) }
                    }
                }
            }
            return tap.computeLogSpectrumDB(columns: 161, sampleRate: sr, smoothing: 0).max() ?? -200
        }
        let downmix = peakDB(AudioTap(capacityPowerOfTwo: 16_384, fftSize: 4_096))
        let power = peakDB(AudioTap(capacityPowerOfTwo: 16_384, fftSize: 4_096, maxChannels: 4))
        // Downmix (a - a + a) / 3 is one third of the amplitude (-9.5 dB); power average keeps the full level.
        #expect(abs(power - downmix - 20 * log10(3.0)) < 0.5)
        let mono = AudioTap(capacityPowerOfTwo: 16_384, fftSize: 4_096, maxChannels: 4)
        a.withUnsafeBufferPointer { mono.pushMono($0.baseAddress!, count: n) }
        let monoPeak = mono.computeLogSpectrumDB(columns: 161, sampleRate: sr, smoothing: 0).max() ?? -200
        #expect(abs(monoPeak - power) < 0.5)
        // Waveform stays the downmix.
        #expect(abs(mono.copyWaveform(count: 64, trigger: .freeRun)[10] - a[n - 64 + 10]) < 1e-6)
    }

    @Test("Tachometer needle ballistics: fast attack, slow release, peak hold then fall")
    func tachometerBallistics() {
        let b = TachometerBallistics(attackSeconds: 0.01, releaseSeconds: 0.3, peakHoldSeconds: 0.5, peakFallPerSecond: 1)
        var needle = TachometerNeedle()
        needle.advance(toward: 1, by: 0.01, ballistics: b)
        #expect(abs(needle.position - (1 - exp(-1))) < 1e-9)
        #expect(needle.peak == 1)
        let top = needle.position
        needle.advance(toward: 0, by: 0.01, ballistics: b)
        #expect(top - needle.position < 0.05 * top)
        needle.advance(toward: 0, by: 0.6, ballistics: b)
        #expect(needle.peak == 1)
        needle.advance(toward: 0, by: 0.25, ballistics: b)
        #expect(abs(needle.peak - 0.75) < 1e-9)
        #expect(abs(TachometerRenderer.needleAngle(normalized: 0.5, sweepDegrees: 240)) < 1e-12)
        #expect(abs(TachometerRenderer.needleAngle(normalized: 1, sweepDegrees: 240) - 2 * .pi / 3) < 1e-12)
    }

    @Test("Offscreen tachometer places the needle at the mapped angle and falls back from a broken style")
    func tachometerOffscreenNeedle() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let broken = TachometerStyle(
            id: "broken",
            shaderBundle: TachometerRenderer.moduleBundle,
            fragmentFunction: "fs_none"
        )
        let renderer = try #require(TachometerRenderer(style: broken, device: device))
        #expect(!renderer.usesCustomShader)
        renderer.range = 0...24
        renderer.apply(palette: TachometerPalette(
            background: .black, face: .black, bezel: .black, tick: .black,
            needle: Color(red: 1, green: 0, blue: 0), warning: .black, peak: .black))

        func redAtTip(_ value: Double) throws -> Bool {
            let size = 256
            let image = try #require(renderer.renderOffscreenCGImage(width: size, height: size, value: value))
            let data = try #require(image.dataProvider?.data)
            let bytes = try #require(CFDataGetBytePtr(data))
            let theta = TachometerRenderer.needleAngle(normalized: renderer.normalized(value), sweepDegrees: 240)
            let half = Double(size) / 2
            let x = Int(half + sin(theta) * 0.6 * half)
            let y = Int(half - cos(theta) * 0.6 * half)
            let i = (y * image.bytesPerRow) + x * 4
            return bytes[i + 2] > 160 && bytes[i + 1] < 60
        }
        #expect(try redAtTip(18))
        #expect(try redAtTip(3))
        let image = try #require(renderer.renderOffscreenCGImage(width: 256, height: 256, value: 18))
        let data = try #require(image.dataProvider?.data)
        let bytes = try #require(CFDataGetBytePtr(data))
        // Value 3 points to the lower left; with the needle at 18 that pixel stays dark.
        let theta = TachometerRenderer.needleAngle(normalized: 3.0 / 24.0, sweepDegrees: 240)
        let x = Int(128 + sin(theta) * 0.6 * 128), y = Int(128 - cos(theta) * 0.6 * 128)
        #expect(bytes[y * image.bytesPerRow + x * 4 + 2] < 60)
    }

    @Test("VU scale is linear in RMS voltage with 0 VU at 70.8 % and 300 ms needle integration")
    func vuMeterScaleAndBallistics() {
        #expect(abs(VUMeterScale.position(vu: 3) - 1) < 1e-12)
        #expect(abs(VUMeterScale.position(vu: 0) - 1 / VUMeterScale.fullScale) < 1e-12)
        #expect(abs(VUMeterScale.position(vu: -20) - 0.1 / VUMeterScale.fullScale) < 1e-12)
        #expect(VUMeterScale.position(vu: -.infinity) == 0)
        #expect(VUMeterScale.position(vu: 12) == 1)
        var needle = TachometerNeedle()
        needle.advance(toward: 1, by: 0.3, ballistics: VUMeterScale.ballistics)
        #expect(needle.position > 0.98 && needle.position < 0.995)
    }

    @Test("Offscreen VU meter draws the needle from the hidden pivot and falls back from a broken style")
    func vuMeterOffscreenNeedle() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let broken = TachometerStyle(
            id: "vu.broken",
            shaderBundle: TachometerRenderer.moduleBundle,
            fragmentFunction: "fs_none",
            sweepDegrees: VUMeterGeometry.sweepDegrees
        )
        let renderer = try #require(TachometerRenderer.vuMeter(style: broken, device: device))
        #expect(!renderer.usesCustomShader)
        renderer.apply(palette: TachometerPalette(
            background: .black, face: .black, bezel: .black, tick: .black,
            needle: Color(red: 1, green: 0, blue: 0), warning: .black, peak: .black))
        let size = CGSize(width: 370, height: 200)

        func red(at vu: Double, needleAt needleVU: Double) throws -> Bool {
            let image = try #require(renderer.renderOffscreenCGImage(
                width: Int(size.width), height: Int(size.height), value: VUMeterScale.position(vu: needleVU)))
            let data = try #require(image.dataProvider?.data)
            let bytes = try #require(CFDataGetBytePtr(data))
            let pt = VUMeterGeometry.point(normalized: VUMeterScale.position(vu: vu), radius: 1.9,
                                           sweepDegrees: VUMeterGeometry.sweepDegrees, in: size)
            let i = Int(pt.y) * image.bytesPerRow + Int(pt.x) * 4
            return bytes[i + 2] > 160 && bytes[i + 1] < 60
        }
        #expect(try red(at: 0, needleAt: 0))
        #expect(try red(at: -10, needleAt: -10))
        #expect(try !red(at: -10, needleAt: 0))
    }

    @Test("MetalVisualizerRenderer caches package MTLLibrary and releases transient MTL4Compiler immediately")
    func visualizerRendererCachesPackageLibraryAndReleasesTransientCompiler() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }

        weak var weakCompiler: AnyObject?
        let renderer: MetalVisualizerRenderer? = autoreleasepool {
            MetalVisualizerRenderer(
                mode: .waveform,
                device: device,
                compilerObserver: { weakCompiler = $0 }
            )
        }
        let viz = try #require(renderer)
        #expect(weakCompiler == nil, "Transient MTL4Compiler must be released immediately on autoreleasepool scope exit")

        weak var secondCompiler: AnyObject?
        var libA: (any MTLLibrary)?
        var libB: (any MTLLibrary)?
        let secondRenderer: MetalVisualizerRenderer? = autoreleasepool {
            MetalVisualizerRenderer.withScopedCompiler(context: viz.metal4) { compiler in
                secondCompiler = compiler
                libA = MetalVisualizerRenderer.loadPackageLibrary(context: viz.metal4)
                libB = MetalVisualizerRenderer.loadPackageLibrary(context: viz.metal4)
                return MetalVisualizerRenderer(mode: .spectrum, device: device, compiler: compiler)
            }
        }
        let viz2 = try #require(secondRenderer)
        #expect(secondCompiler == nil, "Scoped transient MTL4Compiler must be released immediately on autoreleasepool scope exit")
        let resolvedA = try #require(libA)
        let resolvedB = try #require(libB)
        #expect((resolvedA as AnyObject) === (resolvedB as AnyObject))

        let img1 = try #require(viz.renderOffscreenCGImage(width: 64, height: 64))
        let img2 = try #require(viz2.renderOffscreenCGImage(width: 64, height: 64))
        #expect(img1.width == 64 && img2.width == 64)
    }

    @Test("TachometerRenderer stitches [[stitchable]] face via Metal 4 and releases transient compiler")
    func tachometerShaderBundleAndCrossLibraryPipeline() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }

        // 1. Stitched [[stitchable]] tachometer face via Metal 4 MTL4StitchedFunctionDescriptor
        weak var tachCompiler: AnyObject?
        let stitchedTachStyle = TachometerStyle(
            id: "stitched.tach.green",
            sweepDegrees: 240,
            shaderBundle: TachometerRenderer.moduleBundle,
            fragmentFunction: "fs_muie_test_green_face"
        )
        let tachRenderer: TachometerRenderer? = autoreleasepool {
            TachometerRenderer(style: stitchedTachStyle, device: device, compilerObserver: { tachCompiler = $0 })
        }
        let greenTach = try #require(tachRenderer)
        #expect(greenTach.usesCustomShader)
        #expect(tachCompiler == nil, "Transient MTL4Compiler must be released immediately after TachometerRenderer init")

        let tachImg = try #require(greenTach.renderOffscreenCGImage(width: 32, height: 32, value: 0.5))
        let tachData = try #require(tachImg.dataProvider?.data)
        let tachBytes = try #require(CFDataGetBytePtr(tachData))
        #expect(tachBytes[0] == 0 && tachBytes[1] == 255 && tachBytes[2] == 0)

        // 2. Stitched [[stitchable]] VU meter face via fs_vu_meter_stitched + muie_stitched_vu_face
        weak var vuCompiler: AnyObject?
        let stitchedVUStyle = TachometerStyle(
            id: "stitched.vu.green",
            shaderBundle: TachometerRenderer.moduleBundle,
            fragmentFunction: "fs_muie_test_green_face",
            sweepDegrees: VUMeterGeometry.sweepDegrees
        )
        let vuRenderer: TachometerRenderer? = autoreleasepool {
            TachometerRenderer(
                style: stitchedVUStyle,
                device: device,
                builtIn: ("VUMeter", "fs_vu_meter"),
                compilerObserver: { vuCompiler = $0 }
            )
        }
        let greenVU = try #require(vuRenderer)
        #expect(greenVU.usesCustomShader)
        #expect(vuCompiler == nil, "Transient MTL4Compiler must be released immediately after VU TachometerRenderer init")

        let vuImg = try #require(greenVU.renderOffscreenCGImage(width: 32, height: 32, value: 0.5))
        let vuData = try #require(vuImg.dataProvider?.data)
        let vuBytes = try #require(CFDataGetBytePtr(vuData))
        #expect(vuBytes[0] == 0 && vuBytes[1] == 255 && vuBytes[2] == 0)
    }

    @Test("AudioTap DC calibration, NaN resilience, multi-consumer isolation, ProMotion dt invariance, and 4096-FFT dynamic texture")
    func dcCalibrationMultiConsumerProMotionAndDynamicFFTWidth() throws {
        // 1. DC calibration: +0.5 constant level -> -6.02 dBFS (not +0.0 dBFS +6 dB error)
        let dcTap = AudioTap(capacityPowerOfTwo: 8_192, fftSize: 2_048)
        let dcSamples = [Float](repeating: 0.5, count: 2_048)
        dcSamples.withUnsafeBufferPointer { dcTap.pushMono($0.baseAddress!, count: $0.count) }
        let (dcSpec, _) = dcTap.computeSpectrumDB(smoothing: 0.0)
        #expect(abs(dcSpec[0] - (-6.0206)) < 0.25)

        // 2. Non-finite sample sanitization (NaN / Inf never poison waveform or spectrum)
        let nanTap = AudioTap(capacityPowerOfTwo: 8_192, fftSize: 1_024)
        var poisoned = [Float](repeating: 0.0, count: 1_024)
        poisoned[10] = .nan
        poisoned[11] = .infinity
        poisoned[12] = -.infinity
        poisoned.withUnsafeBufferPointer { nanTap.pushMono($0.baseAddress!, count: $0.count) }
        let safeWave = nanTap.copyWaveform(count: 128, trigger: .freeRun)
        #expect(safeWave.allSatisfy { $0.isFinite })
        let (safeLive, safePeak) = nanTap.computeSpectrumDB(smoothing: 0.5)
        #expect(safeLive.allSatisfy { $0.isFinite } && safePeak.allSatisfy { $0.isFinite })

        // 3. Multi-consumer isolation + 60 Hz vs 120 Hz ProMotion time-step invariance + idle quiescence
        let sr = 48_000.0
        let sharedTap = AudioTap(capacityPowerOfTwo: 16_384, fftSize: 2_048)
        let burst = (0..<2_048).map { Float(0.8 * sin(2.0 * .pi * 1_000.0 * Double($0) / sr)) }
        burst.withUnsafeBufferPointer { sharedTap.pushMono($0.baseAddress!, count: $0.count) }

        let consumer60 = sharedTap.makeAnalyzer()
        let consumer120 = sharedTap.makeAnalyzer()
        let ballistics = SpectrumBallistics(attackSeconds: 0.02, releaseSeconds: 0.15, peakHoldSeconds: 0.20, peakFallDBPerSecond: 30.0)

        // Initial active frame on both 60 Hz and 120 Hz consumers
        #expect(consumer60.step(from: sharedTap, dt: 0.0, ballistics: ballistics))
        #expect(consumer120.step(from: sharedTap, dt: 0.0, ballistics: ballistics))

        // Push silence and advance 0.50 s on both 60 Hz (30 steps) and 120 Hz (60 steps)
        let silence = [Float](repeating: 0.0, count: 2_048)
        silence.withUnsafeBufferPointer { sharedTap.pushMono($0.baseAddress!, count: $0.count) }
        for _ in 0..<30 {
            _ = consumer60.step(from: sharedTap, dt: 1.0 / 60.0, ballistics: ballistics)
        }
        for _ in 0..<60 {
            _ = consumer120.step(from: sharedTap, dt: 1.0 / 120.0, ballistics: ballistics)
        }
        #expect(abs(consumer60.liveDB[43] - consumer120.liveDB[43]) < 0.6)
        #expect(abs(consumer60.peakDB[43] - consumer120.peakDB[43]) < 0.6)

        // Advance until completely settled at floor -> step() returns false (idle quiescence)
        for _ in 0..<240 {
            _ = consumer60.step(from: sharedTap, dt: 1.0 / 60.0, ballistics: ballistics)
        }
        #expect(consumer60.isSettledAtFloor)
        #expect(!consumer60.step(from: sharedTap, dt: 1.0 / 60.0, ballistics: ballistics))

        // 4. Dynamic 4096-FFT texture resize & high-frequency (14 kHz) max-envelope visibility in narrow viewport
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let specRenderer = try #require(MetalVisualizerRenderer(mode: .spectrum, device: device, tap: nil))
        #expect(specRenderer.currentDataTextureWidth == 1_024)

        let hiTap = AudioTap(capacityPowerOfTwo: 16_384, fftSize: 4_096)
        let hiTone = (0..<4_096).map { Float(0.85 * sin(2.0 * .pi * 14_000.0 * Double($0) / sr)) }
        hiTone.withUnsafeBufferPointer { hiTap.pushMono($0.baseAddress!, count: $0.count) }

        specRenderer.tap = hiTap
        specRenderer.sampleRate = sr
        specRenderer.showGrid = false
        specRenderer.bgColor = SIMD4<Float>(0, 0, 0, 1)
        specRenderer.traceColor = SIMD4<Float>(1, 0, 0, 1)
        specRenderer.fillTopColor = SIMD4<Float>(1, 0, 0, 1)
        specRenderer.fillBottomColor = SIMD4<Float>(1, 0, 0, 1)
        specRenderer.peakHoldColor = SIMD4<Float>(1, 0, 0, 1)

        let width = 180
        let height = 120
        let img = try #require(specRenderer.renderOffscreenCGImage(width: width, height: height))
        #expect(specRenderer.currentDataTextureWidth == 2_048)

        let cfData = try #require(img.dataProvider?.data)
        let bytes = try #require(CFDataGetBytePtr(cfData))
        let targetU = log(14_000.0 / 20.0) / log(20_000.0 / 20.0)
        let targetX = Int(round(targetU * Double(width - 1)))
        // Near 14 kHz at -1.4 dBFS (top ~2% of -90...0 dB), check upper-quarter row (y = 20) within ±2 px
        var foundPeakColumn = false
        for dx in -2...2 {
            let x = min(width - 1, max(0, targetX + dx))
            let idx = 20 * img.bytesPerRow + x * 4
            if bytes[idx + 2] > 120 {
                foundPeakColumn = true
                break
            }
        }
        #expect(foundPeakColumn, "14 kHz narrowband harmonic must remain visible via GPU log-bin max pooling")
    }
}
