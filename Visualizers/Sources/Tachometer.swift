//
//  Tachometer.swift
//  MUIE.Visualizers — Metal 4 needle gauge with ballistic needle, peak hold and host-pluggable face shaders
//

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

// MARK: - Ballistics

/// Needle dynamics in seconds. Attack and release are first-order time constants.
public struct TachometerBallistics: Sendable, Equatable {
    public var attackSeconds: Double
    public var releaseSeconds: Double
    public var peakHoldSeconds: Double
    /// Peak marker fall rate in normalized scale units per second after the hold expires.
    public var peakFallPerSecond: Double

    public init(attackSeconds: Double = 0.010, releaseSeconds: Double = 0.300,
                peakHoldSeconds: Double = 1.5, peakFallPerSecond: Double = 0.35) {
        self.attackSeconds = max(1.0e-4, attackSeconds)
        self.releaseSeconds = max(1.0e-4, releaseSeconds)
        self.peakHoldSeconds = max(0, peakHoldSeconds)
        self.peakFallPerSecond = max(0, peakFallPerSecond)
    }

    public static let standard = TachometerBallistics()
}

/// Ballistic needle and peak-hold state in normalized scale units (`0 ... 1`).
public struct TachometerNeedle: Sendable, Equatable {
    public var position: Double
    public var peak: Double
    public var holdRemaining: Double

    public init(position: Double = 0, peak: Double = 0, holdRemaining: Double = 0) {
        self.position = position
        self.peak = peak
        self.holdRemaining = holdRemaining
    }

    public mutating func advance(toward target: Double, by dt: Double, ballistics: TachometerBallistics) {
        let goal = max(0, min(1, target))
        let step = max(0, dt)
        let tau = goal > position ? ballistics.attackSeconds : ballistics.releaseSeconds
        position += (goal - position) * (1 - exp(-step / tau))
        if goal >= peak {
            peak = goal
            holdRemaining = ballistics.peakHoldSeconds
        } else if holdRemaining > 0 {
            holdRemaining -= step
        } else {
            peak = max(goal, peak - ballistics.peakFallPerSecond * step)
        }
    }
}

// MARK: - Style

/// Optional colour overrides for the tachometer face. `nil` derives every colour from the theme.
public struct TachometerPalette: Sendable {
    public var background, face, bezel, tick, needle, warning, peak: Color

    public init(background: Color, face: Color, bezel: Color, tick: Color,
                needle: Color, warning: Color, peak: Color) {
        self.background = background
        self.face = face
        self.bezel = bezel
        self.tick = tick
        self.needle = needle
        self.warning = warning
        self.peak = peak
    }

    public static func derived(from s: SurfaceStyle, accent: Color? = nil) -> TachometerPalette {
        TachometerPalette(
            background: s.panelBottom, face: s.recessedWell, bezel: s.knobOuterTop,
            tick: s.secondaryText, needle: accent ?? s.knobPointer,
            warning: s.tertiaryAccent, peak: s.highlightBright
        )
    }
}

/// Host-pluggable tachometer look. A host supplies either a precompiled `shaderBundle` containing
/// `fragmentFunction` in its `default.metallib` or inline Metal `shaderSource` compiled against
/// `TachometerRenderer.sharedHeaderSource` (`TachometerShared.h`). Falls back to the built-in face on failure.
public struct TachometerStyle: Sendable {
    public var id: String
    public var shaderBundle: Bundle?
    public var shaderSource: String?
    public var fragmentFunction: String
    public var palette: TachometerPalette?
    public var sweepDegrees: Double
    public var showsLabels: Bool
    public var labelColor: Color?
    public var labelFontDesign: Font.Design?

    public init(id: String, shaderBundle: Bundle? = nil, shaderSource: String? = nil,
                fragmentFunction: String = "fs_tachometer",
                palette: TachometerPalette? = nil, sweepDegrees: Double = 240, showsLabels: Bool = true,
                labelColor: Color? = nil, labelFontDesign: Font.Design? = nil) {
        self.id = id
        self.shaderBundle = shaderBundle
        self.shaderSource = shaderSource
        self.fragmentFunction = fragmentFunction
        self.palette = palette
        self.sweepDegrees = max(30, min(340, sweepDegrees))
        self.showsLabels = showsLabels
        self.labelColor = labelColor
        self.labelFontDesign = labelFontDesign
    }

    public init(id: String, sweepDegrees: Double, shaderBundle: Bundle?,
                shaderSource: String? = nil, fragmentFunction: String = "fs_tachometer",
                palette: TachometerPalette? = nil, showsLabels: Bool = true,
                labelColor: Color? = nil, labelFontDesign: Font.Design? = nil) {
        self.init(id: id, shaderBundle: shaderBundle, shaderSource: shaderSource,
                  fragmentFunction: fragmentFunction, palette: palette,
                  sweepDegrees: sweepDegrees, showsLabels: showsLabels,
                  labelColor: labelColor, labelFontDesign: labelFontDesign)
    }

    public static let standard = TachometerStyle(id: "standard")
}

public extension EnvironmentValues {
    @Entry var tachometerStyle: TachometerStyle = .standard
}

public extension View {
    func tachometerStyle(_ style: TachometerStyle) -> some View {
        environment(\.tachometerStyle, style)
    }
}

// MARK: - Renderer

private struct TachometerUniformsSwift {
    var viewportSize: SIMD2<Float>
    var value: Float
    var peak: Float
    var timeSeconds: Float
    var sweep: Float
    var majorTicks: Int32
    var minorTicks: Int32
    var warningStart: Float
    var pad0: Float = 0
    var pad1: Float = 0
    var pad2: Float = 0
    var backgroundColor: SIMD4<Float>
    var faceColor: SIMD4<Float>
    var bezelColor: SIMD4<Float>
    var tickColor: SIMD4<Float>
    var needleColor: SIMD4<Float>
    var warningColor: SIMD4<Float>
    var peakColor: SIMD4<Float>
}

public final class TachometerRenderer: @unchecked Sendable {
    private static let uniformStride = Metal4Context.align256(MemoryLayout<TachometerUniformsSwift>.stride)

    public let metal4: Metal4Context
    public var device: any MTLDevice { metal4.device }
    public let styleID: String
    /// `true` when the host style's fragment compiled; `false` when the built-in face is active.
    public let usesCustomShader: Bool

    /// Polled once per display frame on the main actor. Must be cheap and lock-free.
    public var value: @Sendable () -> Double = { 0 }
    public var range: ClosedRange<Double> = 0...1
    public var majorTicks: Int = 6
    public var minorTicks: Int = 4
    /// Start of the warning zone in value units, or `nil` for none.
    public var warningStart: Double?
    public var sweepDegrees: Double
    public var ballistics: TachometerBallistics = .standard
    public var palette: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                         SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
    public private(set) var needle = TachometerNeedle()

    private let pipeline: any MTLRenderPipelineState
    private let uniformBuffer: any MTLBuffer
    private let argumentTable: any MTL4ArgumentTable
    private var origin: CMTime?
    private var lastPresentation: CMTime?

    private struct BundleLibraryKey: Hashable {
        let bundleID: String
        let deviceID: UInt64
    }

    private static let bundleLibraries = Mutex<[BundleLibraryKey: any MTLLibrary]>([:])

    static var moduleBundle: Bundle { .module }

    static func resource(_ name: String, ext: String = "metal", bundle: Bundle = .module) -> String? {
        guard let url = bundle.url(forResource: name, withExtension: ext) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Declarations every tachometer fragment compiles against (`TachometerShared.h`).
    public static var sharedHeaderSource: String? { resource("TachometerShared", ext: "h") }

    private static func stripSharedInclude(_ source: String) -> String {
        source
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .filter { line in
                let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
                if trimmed.hasPrefix("#pragma once") { return false }
                if trimmed.hasPrefix("#include") && trimmed.contains("TachometerShared.h") {
                    return false
                }
                return true
            }
            .joined(separator: "\n")
    }

    static func loadMUIELibrary(
        context: Metal4Context,
        bundle: Bundle = .module,
        compiler: any MTL4Compiler
    ) -> (any MTLLibrary)? {
        let key = BundleLibraryKey(
            bundleID: bundle.bundleIdentifier ?? bundle.bundlePath,
            deviceID: context.device.registryID
        )
        if let cached = bundleLibraries.withLock({ $0[key] }) {
            return cached
        }
        let resolved: (any MTLLibrary)? = {
            if let prebuilt = try? context.device.makeDefaultLibrary(bundle: bundle) {
                return prebuilt
            }
            guard let rawHeader = resource("TachometerShared", ext: "h", bundle: bundle),
                  let rawTach = resource("Tachometer", ext: "metal", bundle: bundle) else {
                return nil
            }
            let vuPart = resource("VUMeter", ext: "metal", bundle: bundle).map(stripSharedInclude) ?? ""
            let combined = stripSharedInclude(rawHeader) + "\n" + stripSharedInclude(rawTach) + "\n" + vuPart
            return context.makeLibrary(source: combined, name: "MUIE.Tachometer", compiler: compiler)
        }()
        guard let library = resolved else { return nil }
        return bundleLibraries.withLock { table in
            if let existing = table[key] { return existing }
            table[key] = library
            return library
        }
    }

    static func loadCustomBundleLibrary(
        context: Metal4Context,
        bundle: Bundle,
        fragmentFunction: String,
        compiler: any MTL4Compiler
    ) -> (any MTLLibrary)? {
        let key = BundleLibraryKey(
            bundleID: bundle.bundleIdentifier ?? bundle.bundlePath,
            deviceID: context.device.registryID
        )
        if let cached = bundleLibraries.withLock({ $0[key] }) {
            return cached.makeFunction(name: fragmentFunction) != nil ? cached : nil
        }
        if let prebuilt = try? context.device.makeDefaultLibrary(bundle: bundle) {
            let stored = bundleLibraries.withLock { table -> any MTLLibrary in
                if let existing = table[key] { return existing }
                table[key] = prebuilt
                return prebuilt
            }
            return stored.makeFunction(name: fragmentFunction) != nil ? stored : nil
        }
        guard let rawHeader = sharedHeaderSource,
              let urls = bundle.urls(forResourcesWithExtension: "metal", subdirectory: nil),
              !urls.isEmpty else {
            return nil
        }
        let header = stripSharedInclude(rawHeader)
        for url in urls {
            guard let rawSource = try? String(contentsOf: url, encoding: .utf8),
                  rawSource.contains(fragmentFunction) else {
                continue
            }
            let combined = header + "\n" + stripSharedInclude(rawSource)
            if let compiled = context.makeLibrary(
                source: combined,
                name: url.deletingPathExtension().lastPathComponent,
                compiler: compiler
            ), compiled.makeFunction(name: fragmentFunction) != nil {
                return compiled
            }
        }
        return nil
    }

    private static func makeQuadPipeline(
        context: Metal4Context,
        vertexLibrary: any MTLLibrary,
        fragmentLibrary: any MTLLibrary,
        fragment: String,
        compiler: any MTL4Compiler
    ) -> (any MTLRenderPipelineState)? {
        guard fragmentLibrary.makeFunction(name: fragment) != nil else { return nil }
        let vLib = (fragmentLibrary.makeFunction(name: "vs_tachometer_quad") != nil) ? fragmentLibrary : vertexLibrary
        guard vLib.makeFunction(name: "vs_tachometer_quad") != nil else { return nil }

        if (vLib as AnyObject) === (fragmentLibrary as AnyObject) {
            return context.makeRenderPipeline(
                library: fragmentLibrary,
                vertex: "vs_tachometer_quad",
                fragment: fragment,
                compiler: compiler
            )
        }

        let vf = MTL4LibraryFunctionDescriptor()
        vf.library = vLib
        vf.name = "vs_tachometer_quad"

        let ff = MTL4LibraryFunctionDescriptor()
        ff.library = fragmentLibrary
        ff.name = fragment

        let desc = MTL4RenderPipelineDescriptor()
        desc.vertexFunctionDescriptor = vf
        desc.fragmentFunctionDescriptor = ff
        desc.rasterSampleCount = 1

        guard let att = desc.colorAttachments[0] else { return nil }
        att.pixelFormat = .bgra8Unorm
        att.blendingState = .disabled
        return try? compiler.makeRenderPipelineState(descriptor: desc)
    }

    /// - Parameter builtIn: resource name and fragment of the built-in face used when the style's
    ///   shader is missing or fails to compile (`Tachometer` / `fs_tachometer`, or `VUMeter` / `fs_vu_meter`).
    public convenience init?(
        style: TachometerStyle = .standard,
        device: (any MTLDevice)? = MTLCreateSystemDefaultDevice(),
        builtIn: (resource: String, fragment: String) = ("Tachometer", "fs_tachometer")
    ) {
        self.init(style: style, device: device, builtIn: builtIn, compilerObserver: nil)
    }

    init?(
        style: TachometerStyle = .standard,
        device: (any MTLDevice)? = MTLCreateSystemDefaultDevice(),
        builtIn: (resource: String, fragment: String) = ("Tachometer", "fs_tachometer"),
        compilerObserver: ((any MTL4Compiler) -> Void)?
    ) {
        guard let ctx = Metal4Context(device: device, slotCount: 3, label: "MUIE.Tachometer") else { return nil }
        metal4 = ctx
        styleID = style.id
        sweepDegrees = style.sweepDegrees
        let zero = SIMD4<Float>(0, 0, 0, 1)
        palette = (zero, zero, zero, zero, zero, zero, zero)

        let resolved: (pso: any MTLRenderPipelineState, isCustom: Bool)? = autoreleasepool {
            guard let compiler = ctx.makeCompiler() else { return nil }
            compilerObserver?(compiler)
            guard let muieLib = Self.loadMUIELibrary(context: ctx, bundle: .module, compiler: compiler) else {
                return nil
            }

            if let sb = style.shaderBundle,
               let customLib = Self.loadCustomBundleLibrary(
                   context: ctx,
                   bundle: sb,
                   fragmentFunction: style.fragmentFunction,
                   compiler: compiler
               ),
               let customPSO = Self.makeQuadPipeline(
                   context: ctx,
                   vertexLibrary: muieLib,
                   fragmentLibrary: customLib,
                   fragment: style.fragmentFunction,
                   compiler: compiler
               ) {
                return (customPSO, true)
            }

            if let rawSource = style.shaderSource,
               let rawHeader = Self.sharedHeaderSource {
                let source = Self.stripSharedInclude(rawHeader) + "\n" + Self.stripSharedInclude(rawSource)
                if let customLib = ctx.makeLibrary(source: source, name: "MUIE.Tachometer.\(style.id)", compiler: compiler),
                   let customPSO = Self.makeQuadPipeline(
                       context: ctx,
                       vertexLibrary: muieLib,
                       fragmentLibrary: customLib,
                       fragment: style.fragmentFunction,
                       compiler: compiler
                   ) {
                    return (customPSO, true)
                }
            }

            if let builtInPSO = Self.makeQuadPipeline(
                context: ctx,
                vertexLibrary: muieLib,
                fragmentLibrary: muieLib,
                fragment: builtIn.fragment,
                compiler: compiler
            ) {
                return (builtInPSO, false)
            }

            if let rawHeader = Self.sharedHeaderSource,
               let rawBuiltIn = Self.resource(builtIn.resource) {
                let source = Self.stripSharedInclude(rawHeader) + "\n" + Self.stripSharedInclude(rawBuiltIn)
                if let fallbackLib = ctx.makeLibrary(
                    source: source,
                    name: "MUIE.Tachometer.\(builtIn.resource)",
                    compiler: compiler
                ),
                   let builtInPSO = Self.makeQuadPipeline(
                       context: ctx,
                       vertexLibrary: muieLib,
                       fragmentLibrary: fallbackLib,
                       fragment: builtIn.fragment,
                       compiler: compiler
                   ) {
                    return (builtInPSO, false)
                }
            }

            return nil
        }

        guard let built = resolved,
              let uBuf = ctx.device.makeBuffer(length: Self.uniformStride * ctx.slotCount, options: .storageModeShared),
              let table = ctx.makeArgumentTable(maxBufferCount: 1) else { return nil }
        usesCustomShader = built.isCustom
        pipeline = built.pso
        uniformBuffer = uBuf
        argumentTable = table
        ctx.addResidents([uBuf])
    }

    public func apply(palette p: TachometerPalette) {
        palette = (p.background.srgbFloat4, p.face.srgbFloat4, p.bezel.srgbFloat4, p.tick.srgbFloat4,
                   p.needle.srgbFloat4, p.warning.srgbFloat4, p.peak.srgbFloat4)
    }

    /// Maps a value in `range` onto the normalized scale.
    public func normalized(_ v: Double) -> Double {
        let span = range.upperBound - range.lowerBound
        guard span > 1.0e-12, v.isFinite else { return 0 }
        return max(0, min(1, (v - range.lowerBound) / span))
    }

    /// Needle angle in radians, clockwise from 12 o'clock, for a normalized position.
    public static func needleAngle(normalized u: Double, sweepDegrees: Double) -> Double {
        (max(0, min(1, u)) - 0.5) * sweepDegrees * .pi / 180
    }

    private func encode(into cmdBuf: any MTL4CommandBuffer, target: any MTLTexture, slot: Int, time: Double) -> Bool {
        let pass = MTL4RenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let enc = cmdBuf.makeRenderCommandEncoder(descriptor: pass) else { return false }
        let u = TachometerUniformsSwift(
            viewportSize: SIMD2(Float(target.width), Float(target.height)),
            value: Float(needle.position), peak: Float(needle.peak), timeSeconds: Float(time),
            sweep: Float(sweepDegrees * .pi / 180),
            majorTicks: Int32(max(0, majorTicks)), minorTicks: Int32(max(1, minorTicks)),
            warningStart: Float(warningStart.map(normalized) ?? 2),
            backgroundColor: palette.0, faceColor: palette.1, bezelColor: palette.2, tickColor: palette.3,
            needleColor: palette.4, warningColor: palette.5, peakColor: palette.6
        )
        let offset = (slot % metal4.slotCount) * Self.uniformStride
        uniformBuffer.contents().advanced(by: offset).storeBytes(of: u, as: TachometerUniformsSwift.self)
        argumentTable.setAddress(uniformBuffer.gpuAddress + UInt64(offset), index: 0)
        enc.setRenderPipelineState(pipeline)
        enc.setArgumentTable(argumentTable, stages: .fragment)
        enc.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        return true
    }

    @MainActor public func draw(_ frame: DisplayFrame) {
        let now = frame.presentation
        var dt = 0.0
        var elapsed = 0.0
        if now.isNumeric {
            if let last = lastPresentation, CMTimeCompare(now, last) >= 0 {
                dt = min(0.25, (now - last).seconds)
            }
            if origin == nil { origin = now }
            if let origin { elapsed = max(0, (now - origin).seconds) }
            lastPresentation = now
        }
        needle.advance(toward: normalized(value()), by: dt, ballistics: ballistics)
        let drawable = frame.drawable
        metal4.present(frame) { slot, cmdBuf in
            encode(into: cmdBuf, target: drawable.texture, slot: slot, time: elapsed)
        }
    }

    /// Headless snapshot with the needle and peak placed directly (no ballistics).
    public func renderOffscreenCGImage(width: Int, height: Int, value: Double, peak: Double? = nil) -> CGImage? {
        needle = TachometerNeedle(position: normalized(value), peak: normalized(peak ?? value))
        guard let tex = metal4.renderOffscreen(width: width, height: height, encode: { slot, cmdBuf, target in
            encode(into: cmdBuf, target: target, slot: slot, time: 0)
        }) else { return nil }
        return MetalOffscreen.makeCGImage(from: tex)
    }
}

// MARK: - SwiftUI View

/// Metal 4 needle gauge. `value` is polled per display frame, so the needle animates
/// without invalidating SwiftUI.
public struct TachometerView: View {
    private final class Storage {
        var renderer: TachometerRenderer?
        var failedStyleID: String?

        func renderer(for style: TachometerStyle) -> TachometerRenderer? {
            if let renderer, renderer.styleID == style.id { return renderer }
            guard failedStyleID != style.id else { return nil }
            renderer = TachometerRenderer(style: style)
            if renderer == nil { failedStyleID = style.id }
            return renderer
        }
    }

    private let value: @Sendable () -> Double
    private let range: ClosedRange<Double>
    private let majorTicks: Int
    private let minorTicks: Int
    private let warningStart: Double?
    private let labels: [String]?
    private let title: String?
    private let accent: Color?
    private let ballistics: TachometerBallistics
    private let preferredFPS: Int

    @Environment(\.instrumentTheme) private var theme
    @Environment(\.tachometerStyle) private var style
    @State private var storage = Storage()

    public init(value: @escaping @Sendable () -> Double, range: ClosedRange<Double> = 0...1,
                majorTicks: Int = 6, minorTicks: Int = 4, warningStart: Double? = nil,
                labels: [String]? = nil, title: String? = nil, accent: Color? = nil,
                ballistics: TachometerBallistics = .standard, preferredFPS: Int = 60) {
        self.value = value
        self.range = range
        self.majorTicks = max(1, majorTicks)
        self.minorTicks = max(1, minorTicks)
        self.warningStart = warningStart
        self.labels = labels
        self.title = title
        self.accent = accent
        self.ballistics = ballistics
        self.preferredFPS = preferredFPS
    }

    public var body: some View {
        let s = theme.surface
        let renderer = storage.renderer(for: style)
        let _ = renderer.map { r in
            r.value = value
            r.range = range
            r.majorTicks = majorTicks
            r.minorTicks = minorTicks
            r.warningStart = warningStart
            r.sweepDegrees = style.sweepDegrees
            r.ballistics = ballistics
            r.apply(palette: style.palette ?? .derived(from: s, accent: accent))
        }
        ZStack {
            if let renderer {
                MetalCanvas(device: renderer.device, preferredFramesPerSecond: preferredFPS) { frame in
                    renderer.draw(frame)
                }
            } else {
                Circle().fill(s.recessedWell)
            }
            GeometryReader { geometry in
                let side = min(geometry.size.width, geometry.size.height)
                let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
                let color = style.labelColor ?? s.secondaryText
                let design = style.labelFontDesign ?? s.readoutFontDesign
                if style.showsLabels, let labels {
                    ForEach(Array(labels.prefix(majorTicks + 1).enumerated()), id: \.offset) { i, label in
                        let theta = TachometerRenderer.needleAngle(
                            normalized: Double(i) / Double(majorTicks), sweepDegrees: style.sweepDegrees)
                        let radius = side * 0.5 * 0.55
                        Text(label)
                            .font(.system(size: max(7, side * 0.075), weight: .semibold, design: design))
                            .foregroundStyle(color)
                            .position(x: center.x + CGFloat(sin(theta)) * radius,
                                      y: center.y - CGFloat(cos(theta)) * radius)
                    }
                }
                if let title {
                    Text(title)
                        .font(.system(size: max(6, side * 0.062), weight: .bold, design: s.labelFontDesign))
                        .foregroundStyle(color)
                        .position(x: center.x, y: center.y + side * 0.5 * 0.42)
                }
            }
            .allowsHitTesting(false)
        }
        .clipShape(Circle())
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title ?? "Meter")
    }
}
