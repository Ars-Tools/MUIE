//
//  SignalTap.swift
//  MUIE.Visualizers — Lock-Free Real-Time Audio Tap & Vectorized FFT Spectrum Engine
//

import Accelerate
private import AltVec
private import Auxiliary
import Foundation
import Synchronization

public enum TriggerMode: Sendable, Equatable {
    case freeRun
    case risingZeroCrossing
}

public enum SpectrogramOrientation: Int32, Sendable, CaseIterable {
    /// Time scrolls left-to-right (X = time, Y = log frequency 20 Hz .. 20 kHz)
    case horizontalTimeX = 0
    /// Waterfall scrolls top-to-bottom (X = log frequency 20 Hz .. 20 kHz, Y = time)
    case verticalWaterfallY = 1
}

/// Frame-rate-independent linear-power attack/release and peak-hold ballistics for spectrum analyzers.
public struct SpectrumBallistics: Sendable, Equatable {
    public var attackSeconds: Float
    public var releaseSeconds: Float
    public var peakHoldSeconds: Float
    public var peakFallDBPerSecond: Float

    public init(
        attackSeconds: Float = 0.018,
        releaseSeconds: Float = 0.140,
        peakHoldSeconds: Float = 0.45,
        peakFallDBPerSecond: Float = 24.0
    ) {
        self.attackSeconds = max(1.0e-4, attackSeconds)
        self.releaseSeconds = max(1.0e-4, releaseSeconds)
        self.peakHoldSeconds = max(0.0, peakHoldSeconds)
        self.peakFallDBPerSecond = max(0.0, peakFallDBPerSecond)
    }

    public static let analyzer = SpectrumBallistics()
    public static let spectrogram = SpectrumBallistics(
        attackSeconds: 0.008,
        releaseSeconds: 0.035,
        peakHoldSeconds: 0.0,
        peakFallDBPerSecond: 60.0
    )
}

/// Lock-free Single-Producer / Multi-Consumer audio ring buffer + vectorized FFT analyzer.
/// `pushMono`, `pushStereo`, and `pushChannels` are 100% real-time safe (zero heap allocations, zero locks, zero ARC).
///
/// With `maxChannels == 1` (default) multi-channel pushes are downmixed to one ring.
/// With `maxChannels > 1` every channel keeps its own ring: the spectrum is the mean of the
/// per-channel power spectra (no inter-channel phase cancellation) and the waveform is the downmix.
///
/// Multiple simultaneous visualizers (`SpectrumView`, `SpectrogramView`, `BodePlotView`) each own
/// an isolated `AudioTap.Analyzer` so ballistics and scratch buffers never collide across consumers.
public final class AudioTap: @unchecked Sendable {
    public static let silenceFloorDB: Float = -100.0
    public static let ceilingDB: Float = 6.0
    static let silenceFloorPower: Float = 1.0e-10
    static let ceilingPower: Float = 3.9810717 // 10^(+6 dB / 10)
    static let staleAudioTimeoutSeconds: Double = 0.10

    public let capacity: Int
    public let maxChannels: Int
    public let fftSize: Int

    private let mask: Int
    private let ringMemory: Autorelease.Memory
    private let ringPtr: UnsafeMutablePointer<Float>
    private let writeIndex = Atomic<Int64>(0)
    private let activeChannels = Atomic<Int>(1)
    private let defaultAnalyzer: Mutex<Analyzer>

    public var currentWriteIndex: Int64 {
        writeIndex.load(ordering: .acquiring)
    }

    public init(capacityPowerOfTwo: Int = 32_768, fftSize: Int = 2_048, maxChannels: Int = 1) {
        let cap = max(4_096, 1 << Int(ceil(log2(Double(max(4_096, capacityPowerOfTwo))))))
        let maxCh = max(1, maxChannels)
        let nFFT = max(256, 1 << Int(round(log2(Double(max(256, fftSize))))))

        self.capacity = cap
        self.maxChannels = maxCh
        self.fftSize = nFFT
        self.mask = cap - 1

        let mem = Autorelease.Memory(repeating: Float(0), count: cap * maxCh)
        self.ringMemory = mem
        self.ringPtr = mem.start.assumingMemoryBound(to: Float.self)
        self.defaultAnalyzer = Mutex(Analyzer(fftSize: nFFT))
    }

    /// Creates an isolated per-consumer FFT and ballistics state matching `fftSize`.
    public func makeAnalyzer() -> Analyzer {
        Analyzer(fftSize: fftSize)
    }

    // MARK: - Real-Time Audio Thread Producers (Zero-Alloc, Lock-Free, Acquire/Release Ordered)

    @inline(__always)
    public func pushMono(_ samples: UnsafePointer<Float>, count: Int) {
        guard count > 0 else { return }
        var w = writeIndex.load(ordering: .relaxed)
        for i in 0..<count {
            ringPtr[Int(w) & mask] = samples[i]
            w &+= 1
        }
        activeChannels.store(1, ordering: .relaxed)
        writeIndex.store(w, ordering: .releasing)
    }

    @inline(__always)
    public func pushStereo(left: UnsafePointer<Float>, right: UnsafePointer<Float>, count: Int) {
        guard count > 0 else { return }
        var w = writeIndex.load(ordering: .relaxed)
        if maxChannels >= 2 {
            let r = ringPtr.advanced(by: capacity)
            for i in 0..<count {
                let slot = Int(w) & mask
                ringPtr[slot] = left[i]
                r[slot] = right[i]
                w &+= 1
            }
            activeChannels.store(2, ordering: .relaxed)
        } else {
            for i in 0..<count {
                ringPtr[Int(w) & mask] = 0.5 * (left[i] + right[i])
                w &+= 1
            }
            activeChannels.store(1, ordering: .relaxed)
        }
        writeIndex.store(w, ordering: .releasing)
    }

    @inline(__always)
    public func pushChannels(_ channels: UnsafeBufferPointer<UnsafeMutablePointer<Float>>, count: Int) {
        guard count > 0, !channels.isEmpty else { return }
        if channels.count == 1 {
            pushMono(UnsafePointer(channels[0]), count: count)
            return
        }
        if channels.count == 2 {
            pushStereo(left: UnsafePointer(channels[0]), right: UnsafePointer(channels[1]), count: count)
            return
        }
        if maxChannels >= 2 {
            let n = min(channels.count, maxChannels)
            let w0 = writeIndex.load(ordering: .relaxed)
            for ch in 0..<n {
                let src = channels[ch]
                let ring = ringPtr.advanced(by: ch * capacity)
                var w = w0
                for i in 0..<count {
                    ring[Int(w) & mask] = src[i]
                    w &+= 1
                }
            }
            activeChannels.store(n, ordering: .relaxed)
            writeIndex.store(w0 &+ Int64(count), ordering: .releasing)
            return
        }
        let invCh = 1.0 / Float(channels.count)
        var w = writeIndex.load(ordering: .relaxed)
        for i in 0..<count {
            var sum: Float = 0.0
            for ch in 0..<channels.count {
                sum += channels[ch][i]
            }
            ringPtr[Int(w) & mask] = sum * invCh
            w &+= 1
        }
        activeChannels.store(1, ordering: .relaxed)
        writeIndex.store(w, ordering: .releasing)
    }

    // MARK: - Lock-Free Ring Snapshot Helpers

    @inline(__always)
    fileprivate func snapshotCursor() -> (writeIndex: Int64, activeChannels: Int) {
        let w = writeIndex.load(ordering: .acquiring)
        let active = min(maxChannels, max(1, activeChannels.load(ordering: .relaxed)))
        return (w, active)
    }

    @inline(__always)
    private func downmixedSample(_ index: Int64, channels: Int) -> Float {
        let slot = Int(index) & mask
        if channels <= 1 {
            let v = ringPtr[slot]
            return v.isFinite ? v : 0.0
        }
        var sum: Float = 0
        for ch in 0..<channels {
            let v = ringPtr[ch * capacity + slot]
            if v.isFinite { sum += v }
        }
        return sum / Float(channels)
    }

    fileprivate func copyChannelWindow(
        channel: Int,
        endingAt writePos: Int64,
        into destination: inout [Float]
    ) {
        let count = destination.count
        guard count > 0 else { return }
        let ring = ringPtr.advanced(by: min(maxChannels - 1, max(0, channel)) * capacity)
        let start = writePos - Int64(count)
        for i in 0..<count {
            let v = ring[Int(start + Int64(i)) & mask]
            destination[i] = v.isFinite ? v : 0.0
        }
    }

    // MARK: - Waveform Consumer Snapshots

    public func copyWaveform(count frameCount: Int, trigger: TriggerMode = .risingZeroCrossing) -> [Float] {
        let n = max(32, min(capacity / 2, frameCount))
        var out = [Float](repeating: 0, count: n)
        copyWaveform(into: &out, trigger: trigger)
        return out
    }

    public func copyWaveform(into destination: inout [Float], trigger: TriggerMode = .risingZeroCrossing) {
        let n = destination.count
        guard n > 0 else { return }
        let (w, active) = snapshotCursor()

        if trigger == .freeRun {
            let start = w - Int64(n)
            for i in 0..<n {
                destination[i] = downmixedSample(start + Int64(i), channels: active)
            }
            return
        }

        let searchSpan = min(n, 1_024)
        let baseStart = w - Int64(n + searchSpan)
        var triggerOffset = searchSpan
        for offset in stride(from: searchSpan - 1, through: 1, by: -1) {
            let s0 = downmixedSample(baseStart + Int64(offset - 1), channels: active)
            let s1 = downmixedSample(baseStart + Int64(offset), channels: active)
            if s0 <= 0.0 && s1 > 0.0 {
                triggerOffset = offset - 1
                break
            }
        }

        let start = baseStart + Int64(triggerOffset)
        for i in 0..<n {
            destination[i] = downmixedSample(start + Int64(i), channels: active)
        }
    }

    // MARK: - Isolated Per-Consumer FFT & Linear-Power Ballistics Engine

    public final class Analyzer: @unchecked Sendable {
        public let fftSize: Int
        public let halfFFT: Int
        private let log2n: vDSP_Length
        private let fftSetup: Autorelease.Opaque?
        private let hannWindow: [Float]

        private var timeScratch: [Float]
        private var splitReal: [Float]
        private var splitImag: [Float]
        private var magScratch: [Float]
        private var powerScratch: [Float]
        private var instPower: [Float]
        private var smoothedPower: [Float]
        private var peakHoldRemaining: [Float]

        public private(set) var liveDB: [Float]
        public private(set) var peakDB: [Float]
        public private(set) var isSettledAtFloor: Bool = false

        private var hasInitializedPower: Bool = false
        private var lastWriteIndex: Int64?
        private var unchangedElapsedSeconds: Double = 0.0

        public init(fftSize: Int) {
            let nFFT = max(256, 1 << Int(round(log2(Double(max(256, fftSize))))))
            let half = nFFT / 2
            let l2 = vDSP_Length(round(log2(Double(nFFT))))

            self.fftSize = nFFT
            self.halfFFT = half
            self.log2n = l2
            if let rawSetup = vDSP_create_fftsetup(l2, FFTRadix(kFFTRadix2)) {
                self.fftSetup = Autorelease.Opaque(pointer: rawSetup) { ptr in
                    vDSP_destroy_fftsetup(ptr)
                }
            } else {
                self.fftSetup = nil
            }

            var win = [Float](repeating: 0, count: nFFT)
            vDSP_hann_window(&win, vDSP_Length(nFFT), Int32(vDSP_HANN_DENORM))
            self.hannWindow = win

            self.timeScratch = [Float](repeating: 0, count: nFFT)
            self.splitReal = [Float](repeating: 0, count: half)
            self.splitImag = [Float](repeating: 0, count: half)
            self.magScratch = [Float](repeating: 0, count: half)
            self.powerScratch = [Float](repeating: 0, count: half)
            self.instPower = [Float](repeating: AudioTap.silenceFloorPower, count: half)
            self.smoothedPower = [Float](repeating: AudioTap.silenceFloorPower, count: half)
            self.peakHoldRemaining = [Float](repeating: 0, count: half)
            self.liveDB = [Float](repeating: AudioTap.silenceFloorDB, count: half)
            self.peakDB = [Float](repeating: AudioTap.silenceFloorDB, count: half)
        }

        private func computeInstantaneousPower(from tap: AudioTap, writePos: Int64, activeChannels: Int) {
            let half = vDSP_Length(halfFFT)
            guard let setup = fftSetup?.pointer else {
                var floorVal = AudioTap.silenceFloorPower
                vDSP_vfill(&floorVal, &instPower, 1, half)
                return
            }

            vDSP_vclr(&powerScratch, 1, half)
            var anyNonSilent = false

            for ch in 0..<activeChannels {
                tap.copyChannelWindow(channel: ch, endingAt: writePos, into: &timeScratch)
                var maxAbs: Float = 0.0
                vDSP_maxmgv(timeScratch, 1, &maxAbs, vDSP_Length(fftSize))
                guard maxAbs >= 1.0e-7 else { continue }
                anyNonSilent = true

                vDSP_vmul(timeScratch, 1, hannWindow, 1, &timeScratch, 1, vDSP_Length(fftSize))
                splitReal.withUnsafeMutableBufferPointer { rBuf in
                    splitImag.withUnsafeMutableBufferPointer { iBuf in
                        var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                        timeScratch.withUnsafeBytes { rawBytes in
                            let cPtr = rawBytes.bindMemory(to: DSPComplex.self).baseAddress!
                            vDSP_ctoz(cPtr, 2, &split, 1, half)
                        }
                        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
                        // Unpacked DC bin has no negative-frequency conjugate mirror: scale amplitude by 0.5
                        // (0.25 in squared power) so DC offset matches interior bin calibration, and zero packed Nyquist.
                        split.realp[0] *= 0.5
                        split.imagp[0] = 0.0
                        vDSP_zvmags(&split, 1, &magScratch, 1, half)
                    }
                }
                vDSP_vadd(powerScratch, 1, magScratch, 1, &powerScratch, 1, half)
            }

            guard anyNonSilent else {
                var floorVal = AudioTap.silenceFloorPower
                vDSP_vfill(&floorVal, &instPower, 1, half)
                return
            }

            let normScale = powf(2.0 / Float(fftSize), 2.0) / Float(max(1, activeChannels))
            var scale = normScale
            vDSP_vsmul(powerScratch, 1, &scale, &instPower, 1, half)

            var loP = AudioTap.silenceFloorPower
            var hiP = AudioTap.ceilingPower
            vDSP_vclip(instPower, 1, &loP, &hiP, &instPower, 1, half)
        }

        private func convertSmoothedPowerToDB() {
            let half = vDSP_Length(halfFFT)
            var loP = AudioTap.silenceFloorPower
            var hiP = AudioTap.ceilingPower
            vDSP_vclip(smoothedPower, 1, &loP, &hiP, &smoothedPower, 1, half)

            var zeroRef: Float = 1.0
            vDSP_vdbcon(smoothedPower, 1, &zeroRef, &liveDB, 1, half, 0)

            var loDB = AudioTap.silenceFloorDB
            var hiDB = AudioTap.ceilingDB
            vDSP_vclip(liveDB, 1, &loDB, &hiDB, &liveDB, 1, half)
        }

        /// Advances the analyzer using frame-rate-independent `dt` (in seconds), returning `false`
        /// once the input stream is idle and both live & peak-hold traces have settled at the silence floor.
        @discardableResult
        public func step(
            from tap: AudioTap,
            dt: Double,
            ballistics: SpectrumBallistics = .analyzer
        ) -> Bool {
            let stepDT = dt.isFinite ? max(0.0, min(0.25, dt)) : 0.0
            let (w, active) = tap.snapshotCursor()
            let half = vDSP_Length(halfFFT)

            if lastWriteIndex != w {
                lastWriteIndex = w
                unchangedElapsedSeconds = 0.0
                isSettledAtFloor = false
                computeInstantaneousPower(from: tap, writePos: w, activeChannels: active)
            } else {
                unchangedElapsedSeconds += stepDT
                if isSettledAtFloor {
                    return false
                }
                if unchangedElapsedSeconds >= AudioTap.staleAudioTimeoutSeconds {
                    var floorVal = AudioTap.silenceFloorPower
                    vDSP_vfill(&floorVal, &instPower, 1, half)
                }
            }

            if !hasInitializedPower || stepDT <= 0.0 {
                hasInitializedPower = true
                smoothedPower = instPower
            } else {
                let aAtk = 1.0 - expf(-Float(stepDT) / ballistics.attackSeconds)
                let aRel = 1.0 - expf(-Float(stepDT) / ballistics.releaseSeconds)
                for k in 0..<halfFFT {
                    let target = instPower[k]
                    let prev = smoothedPower[k]
                    let alpha = target > prev ? aAtk : aRel
                    smoothedPower[k] = prev + alpha * (target - prev)
                }
            }

            convertSmoothedPowerToDB()

            let dtF = Float(stepDT)
            let fallStep = ballistics.peakFallDBPerSecond * dtF
            for k in 0..<halfFFT {
                let s = liveDB[k]
                if s >= peakDB[k] {
                    peakDB[k] = s
                    peakHoldRemaining[k] = ballistics.peakHoldSeconds
                } else if peakHoldRemaining[k] > 0.0 {
                    peakHoldRemaining[k] = max(0.0, peakHoldRemaining[k] - dtF)
                } else {
                    peakDB[k] = max(s, peakDB[k] - fallStep)
                }
            }

            var maxLive: Float = AudioTap.silenceFloorDB
            var maxPeak: Float = AudioTap.silenceFloorDB
            vDSP_maxv(liveDB, 1, &maxLive, half)
            vDSP_maxv(peakDB, 1, &maxPeak, half)

            let streamIdle = (unchangedElapsedSeconds >= AudioTap.staleAudioTimeoutSeconds)
                || (maxLive <= AudioTap.silenceFloorDB + 0.05 && maxPeak <= AudioTap.silenceFloorDB + 0.05)
            if streamIdle && maxLive <= AudioTap.silenceFloorDB + 0.05 && maxPeak <= AudioTap.silenceFloorDB + 0.05 {
                isSettledAtFloor = true
            }
            return true
        }

        fileprivate func stepLegacy(
            from tap: AudioTap,
            smoothing: Float,
            peakDecayDBPerFrame: Float
        ) -> (liveDB: [Float], peakDB: [Float]) {
            let (w, active) = tap.snapshotCursor()
            lastWriteIndex = w
            computeInstantaneousPower(from: tap, writePos: w, activeChannels: active)

            let alpha = smoothing.isFinite ? max(0.0, min(0.96, smoothing)) : 0.0
            if !hasInitializedPower || alpha <= 0.0 {
                hasInitializedPower = true
                smoothedPower = instPower
            } else {
                let half = vDSP_Length(halfFFT)
                var a = alpha
                var oneMinusA = 1.0 - alpha
                vDSP_vsmsma(smoothedPower, 1, &a, instPower, 1, &oneMinusA, &smoothedPower, 1, half)
            }

            convertSmoothedPowerToDB()

            let decay = peakDecayDBPerFrame.isFinite ? max(0.0, peakDecayDBPerFrame) : 0.45
            for k in 0..<halfFFT {
                peakDB[k] = max(liveDB[k], peakDB[k] - decay)
            }
            return (liveDB, peakDB)
        }
    }

    // MARK: - Thread-Safe Convenience Spectrum Queries

    public func computeSpectrumDB(
        smoothing: Float = 0.68,
        peakDecayDBPerFrame: Float = 0.45
    ) -> (liveDB: [Float], peakDB: [Float]) {
        defaultAnalyzer.withLock { analyzer in
            analyzer.stepLegacy(from: self, smoothing: smoothing, peakDecayDBPerFrame: peakDecayDBPerFrame)
        }
    }

    /// Computes a logarithmically spaced spectrum curve in dBFS (`columns` points across `freqRange`)
    /// suitable for real-time overlay inside logarithmic EQ / Bode plots.
    public func computeLogSpectrumDB(
        columns: Int = 160,
        freqRange: ClosedRange<Double> = 20.0...20_000.0,
        sampleRate: Double = 48_000.0,
        smoothing: Float = 0.70
    ) -> [Double] {
        let nCols = max(2, columns)
        let (live, _) = computeSpectrumDB(smoothing: smoothing, peakDecayDBPerFrame: 0.45)
        guard live.count > 2 else {
            return [Double](repeating: Double(Self.silenceFloorDB), count: nCols)
        }
        let sr = max(8_000.0, sampleRate)
        let binHz = sr / Double(fftSize)
        let maxBin = live.count - 1
        let fLo = max(1.0, freqRange.lowerBound)
        let fHi = max(fLo * 1.01, freqRange.upperBound)
        let logRatio = log(fHi / fLo)

        var out = [Double](repeating: Double(Self.silenceFloorDB), count: nCols)
        for c in 0..<nCols {
            let u = Double(c) / Double(nCols - 1)
            let u0 = max(0.0, (Double(c) - 0.5) / Double(nCols - 1))
            let u1 = min(1.0, (Double(c) + 0.5) / Double(nCols - 1))
            let fc = fLo * exp(logRatio * u)
            let f0 = fLo * exp(logRatio * u0)
            let f1 = fLo * exp(logRatio * u1)

            let b0 = f0 / binHz
            let b1 = f1 / binHz
            if b1 - b0 <= 1.25 {
                let exact = min(Double(maxBin), max(1.0, fc / binHz))
                let i0 = Int(floor(exact))
                let i1 = min(maxBin, i0 + 1)
                let frac = Float(exact - Double(i0))
                let interp = (1.0 - frac) * live[i0] + frac * live[i1]
                out[c] = Double(interp)
            } else {
                let loBin = min(maxBin, max(1, Int(floor(b0))))
                let hiBin = min(maxBin, max(loBin, Int(ceil(b1))))
                var peak: Float = Self.silenceFloorDB
                for b in loBin...hiBin {
                    if live[b] > peak {
                        peak = live[b]
                    }
                }
                out[c] = Double(peak)
            }
        }
        return out
    }
}
