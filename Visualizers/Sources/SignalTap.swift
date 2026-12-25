//
//  SignalTap.swift
//  MUIE.Visualizers — Lock-Free Real-Time Audio Tap & Accelerate vDSP FFT Spectrum Engine
//

import Accelerate
import Foundation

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

/// Lock-free Single-Producer / Multi-Consumer audio ring buffer + cached vDSP FFT analyzer.
/// `pushMono` / `pushStereo` are 100% real-time safe (zero heap allocations, zero locks, zero ARC).
///
/// With `maxChannels == 1` (default) multi-channel pushes are downmixed to one ring.
/// With `maxChannels > 1` every channel keeps its own ring: the spectrum is the mean of the
/// per-channel power spectra (no inter-channel phase cancellation) and the waveform is the downmix.
public final class AudioTap: @unchecked Sendable {
    public let capacity: Int
    public let maxChannels: Int
    private let mask: Int
    private let ringPtr: UnsafeMutablePointer<Float>
    private let writeIndexPtr: UnsafeMutablePointer<Int64>
    /// Channel rings written by the latest push (`1 ... maxChannels`).
    private let activeChannelsPtr: UnsafeMutablePointer<Int>

    public let fftSize: Int
    private let halfFFT: Int
    private let log2n: vDSP_Length
    private let fftSetup: FFTSetup?
    private var hannWindow: [Float]
    private var timeScratch: [Float]
    private var splitReal: [Float]
    private var splitImag: [Float]
    private var magScratch: [Float]
    private var powerScratch: [Float]
    private var smoothedDB: [Float]
    private var peakHoldDB: [Float]

    public init(capacityPowerOfTwo: Int = 32_768, fftSize: Int = 2_048, maxChannels: Int = 1) {
        let cap = max(4_096, 1 << Int(ceil(log2(Double(max(4_096, capacityPowerOfTwo))))))
        self.capacity = cap
        self.maxChannels = max(1, maxChannels)
        self.mask = cap - 1
        self.ringPtr = .allocate(capacity: cap * self.maxChannels)
        self.ringPtr.initialize(repeating: 0.0, count: cap * self.maxChannels)
        self.writeIndexPtr = .allocate(capacity: 1)
        self.writeIndexPtr.initialize(to: 0)
        self.activeChannelsPtr = .allocate(capacity: 1)
        self.activeChannelsPtr.initialize(to: 1)

        let nFFT = max(256, 1 << Int(round(log2(Double(max(256, fftSize))))))
        self.fftSize = nFFT
        self.halfFFT = nFFT / 2
        self.log2n = vDSP_Length(round(log2(Double(nFFT))))
        self.fftSetup = vDSP_create_fftsetup(self.log2n, FFTRadix(kFFTRadix2))

        var win = [Float](repeating: 0, count: nFFT)
        vDSP_hann_window(&win, vDSP_Length(nFFT), Int32(vDSP_HANN_DENORM))
        self.hannWindow = win
        self.timeScratch = [Float](repeating: 0, count: nFFT)
        self.splitReal = [Float](repeating: 0, count: nFFT / 2)
        self.splitImag = [Float](repeating: 0, count: nFFT / 2)
        self.magScratch = [Float](repeating: 0, count: nFFT / 2)
        self.powerScratch = [Float](repeating: 0, count: nFFT / 2)
        self.smoothedDB = [Float](repeating: -100.0, count: nFFT / 2)
        self.peakHoldDB = [Float](repeating: -100.0, count: nFFT / 2)
    }

    deinit {
        if let setup = fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
        ringPtr.deallocate()
        writeIndexPtr.deallocate()
        activeChannelsPtr.deallocate()
    }

    // MARK: - Real-Time Audio Thread Producers (Zero-Alloc, Lock-Free)

    @inline(__always)
    public func pushMono(_ samples: UnsafePointer<Float>, count: Int) {
        guard count > 0 else { return }
        var w = writeIndexPtr.pointee
        for i in 0..<count {
            ringPtr[Int(w) & mask] = samples[i]
            w &+= 1
        }
        activeChannelsPtr.pointee = 1
        OSMemoryBarrier()
        writeIndexPtr.pointee = w
    }

    @inline(__always)
    public func pushStereo(left: UnsafePointer<Float>, right: UnsafePointer<Float>, count: Int) {
        guard count > 0 else { return }
        var w = writeIndexPtr.pointee
        if maxChannels >= 2 {
            let r = ringPtr.advanced(by: capacity)
            for i in 0..<count {
                ringPtr[Int(w) & mask] = left[i]
                r[Int(w) & mask] = right[i]
                w &+= 1
            }
            activeChannelsPtr.pointee = 2
        } else {
            for i in 0..<count {
                ringPtr[Int(w) & mask] = 0.5 * (left[i] + right[i])
                w &+= 1
            }
            activeChannelsPtr.pointee = 1
        }
        OSMemoryBarrier()
        writeIndexPtr.pointee = w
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
            let w0 = writeIndexPtr.pointee
            for ch in 0..<n {
                let src = channels[ch]
                let ring = ringPtr.advanced(by: ch * capacity)
                var w = w0
                for i in 0..<count {
                    ring[Int(w) & mask] = src[i]
                    w &+= 1
                }
            }
            activeChannelsPtr.pointee = n
            OSMemoryBarrier()
            writeIndexPtr.pointee = w0 &+ Int64(count)
            return
        }
        let invCh = 1.0 / Float(channels.count)
        var w = writeIndexPtr.pointee
        for i in 0..<count {
            var sum: Float = 0.0
            for ch in 0..<channels.count {
                sum += channels[ch][i]
            }
            ringPtr[Int(w) & mask] = sum * invCh
            w &+= 1
        }
        OSMemoryBarrier()
        writeIndexPtr.pointee = w
    }

    // MARK: - UI / Metal Consumer Snapshots

    /// Downmixed sample at absolute ring position `index` across the active channel rings.
    @inline(__always)
    private func sample(_ index: Int64, channels: Int) -> Float {
        let slot = Int(index) & mask
        guard channels > 1 else { return ringPtr[slot] }
        var sum: Float = 0
        for ch in 0..<channels { sum += ringPtr[ch * capacity + slot] }
        return sum / Float(channels)
    }

    public func copyWaveform(count frameCount: Int, trigger: TriggerMode = .risingZeroCrossing) -> [Float] {
        let n = max(32, min(capacity / 2, frameCount))
        var out = [Float](repeating: 0, count: n)
        copyWaveform(into: &out, trigger: trigger)
        return out
    }

    public func copyWaveform(into destination: inout [Float], trigger: TriggerMode = .risingZeroCrossing) {
        let n = destination.count
        guard n > 0 else { return }
        OSMemoryBarrier()
        let w = writeIndexPtr.pointee
        let active = min(maxChannels, max(1, activeChannelsPtr.pointee))

        if trigger == .freeRun {
            let start = w - Int64(n)
            for i in 0..<n {
                destination[i] = sample(start + Int64(i), channels: active)
            }
            return
        }

        let searchSpan = min(n, 1_024)
        let baseStart = w - Int64(n + searchSpan)
        var triggerOffset = searchSpan
        for offset in stride(from: searchSpan - 1, through: 1, by: -1) {
            let s0 = sample(baseStart + Int64(offset - 1), channels: active)
            let s1 = sample(baseStart + Int64(offset), channels: active)
            if s0 <= 0.0 && s1 > 0.0 {
                triggerOffset = offset - 1
                break
            }
        }

        let start = baseStart + Int64(triggerOffset)
        for i in 0..<n {
            destination[i] = sample(start + Int64(i), channels: active)
        }
    }

    public func computeSpectrumDB(
        smoothing: Float = 0.68,
        peakDecayDBPerFrame: Float = 0.45
    ) -> (liveDB: [Float], peakDB: [Float]) {
        guard let setup = fftSetup else {
            return (smoothedDB, peakHoldDB)
        }

        OSMemoryBarrier()
        let w = writeIndexPtr.pointee
        let active = min(maxChannels, max(1, activeChannelsPtr.pointee))
        let start = w - Int64(fftSize)
        let half = vDSP_Length(halfFFT)
        vDSP_vclr(&powerScratch, 1, half)
        for ch in 0..<active {
            let ring = ringPtr.advanced(by: ch * capacity)
            for i in 0..<fftSize {
                timeScratch[i] = ring[Int(start + Int64(i)) & mask]
            }
            vDSP_vmul(timeScratch, 1, hannWindow, 1, &timeScratch, 1, vDSP_Length(fftSize))
            splitReal.withUnsafeMutableBufferPointer { rBuf in
                splitImag.withUnsafeMutableBufferPointer { iBuf in
                    var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                    timeScratch.withUnsafeBytes { rawBytes in
                        let cPtr = rawBytes.bindMemory(to: DSPComplex.self).baseAddress!
                        vDSP_ctoz(cPtr, 2, &split, 1, half)
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
                    split.imagp[0] = 0.0
                    vDSP_zvmags(&split, 1, &magScratch, 1, half)
                }
            }
            vDSP_vadd(powerScratch, 1, magScratch, 1, &powerScratch, 1, half)
        }
        // Mean of the per-channel power spectra.
        var invActive = 1.0 / Float(active)
        vDSP_vsmul(powerScratch, 1, &invActive, &magScratch, 1, half)

        let normScale = powf(2.0 / Float(fftSize), 2.0)
        let floorPower: Float = 1.0e-10
        let alpha = max(0.0, min(0.96, smoothing))

        for k in 0..<halfFFT {
            let p = max(floorPower, magScratch[k] * normScale)
            let db = max(-100.0, min(6.0, 10.0 * log10f(p)))
            smoothedDB[k] = alpha * smoothedDB[k] + (1.0 - alpha) * db
            peakHoldDB[k] = max(smoothedDB[k], peakHoldDB[k] - peakDecayDBPerFrame)
        }

        return (smoothedDB, peakHoldDB)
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
            return [Double](repeating: -100.0, count: nCols)
        }
        let sr = max(8_000.0, sampleRate)
        let binHz = sr / Double(fftSize)
        let maxBin = live.count - 1
        let fLo = max(1.0, freqRange.lowerBound)
        let fHi = max(fLo * 1.01, freqRange.upperBound)
        let logRatio = log(fHi / fLo)

        var out = [Double](repeating: -100.0, count: nCols)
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
                var peak: Float = -100.0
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
