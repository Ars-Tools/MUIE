//
//  Panels.swift
//  MUIE.Panels — Themeable Section Cards, Multi-Node 2D XY Pad, and Interactive Bode Curve
//

import Controls
import Style
import SwiftUI

// MARK: - Themeable Hardware Section Card

public struct Panel<Content: View>: View {
    public let title: String
    public var accent: Color?
    public var accentRole: AccentRole
    @ViewBuilder public let content: Content

    @Environment(\.instrumentTheme) private var theme

    public init(
        title: String = "",
        accent: Color? = nil,
        accentRole: AccentRole = .primary,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.accent = accent
        self.accentRole = accentRole
        self.content = content()
    }

    public var body: some View {
        let s = theme.surface
        let dotColor = accent ?? s.color(for: accentRole)
        VStack(alignment: .leading, spacing: 9) {
            if !title.isEmpty {
                HStack(spacing: 6) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 5, height: 5)
                        .shadow(color: dotColor.opacity(0.75), radius: 3)

                    Text(title.asciiUppercased)
                        .font(.system(size: 9.5, weight: .bold, design: s.headerFontDesign))
                        .tracking(1.3)
                        .foregroundStyle(s.primaryAccent)
                        .lineLimit(1)

                    Spacer(minLength: 0)
                }
            }

            content
        }
        .padding(11)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: s.panelCornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [s.panelTop, s.panelBottom],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                RoundedRectangle(cornerRadius: s.panelCornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [s.specularHighlight, .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: s.panelCornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            s.primaryAccent.opacity(0.48),
                            s.borderHairline,
                            s.primaryAccent.opacity(0.22),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
        )
        .shadow(color: .black.opacity(0.55), radius: 7, x: 0, y: 4)
    }
}

// MARK: - Multi-Node 2D Spatial / XY Pad (1..N Microphones, Morph Targets, Filter XY)

public struct XYNode: Identifiable, Equatable, Sendable {
    public var id: String
    public var label: String
    public var x: Double
    public var y: Double
    public var accentRole: AccentRole
    public var customColor: Color?

    public init(
        id: String,
        label: String,
        x: Double,
        y: Double,
        accentRole: AccentRole = .secondary,
        customColor: Color? = nil
    ) {
        self.id = id
        self.label = label
        self.x = x
        self.y = y
        self.accentRole = accentRole
        self.customColor = customColor
    }
}

public struct XYPad: View {
    @Binding public var nodes: [XYNode]
    public let xRange: ClosedRange<Double>
    public let yRange: ClosedRange<Double>
    public var gridStep: Double
    public var connectNodes: Bool
    public var customOverlaySilhouette: ((CGSize) -> Path)?
    public var onBeginEdit: (() -> Void)?
    public var onEndEdit: (() -> Void)?

    @Environment(\.instrumentTheme) private var theme
    @State private var draggingIndex: Int?

    public init(
        nodes: Binding<[XYNode]>,
        xRange: ClosedRange<Double>,
        yRange: ClosedRange<Double>,
        gridStep: Double = 0.5,
        connectNodes: Bool = true,
        customOverlaySilhouette: ((CGSize) -> Path)? = nil,
        onBeginEdit: (() -> Void)? = nil,
        onEndEdit: (() -> Void)? = nil
    ) {
        self._nodes = nodes
        self.xRange = xRange
        self.yRange = yRange
        self.gridStep = max(0.05, gridStep)
        self.connectNodes = connectNodes
        self.customOverlaySilhouette = customOverlaySilhouette
        self.onBeginEdit = onBeginEdit
        self.onEndEdit = onEndEdit
    }

    public var body: some View {
        let s = theme.surface
        GeometryReader { geo in
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(s.recessedWell))

                var gx = (xRange.lowerBound / gridStep).rounded(.up) * gridStep
                while gx <= xRange.upperBound {
                    let px = mapX(gx, width: size.width)
                    var p = Path()
                    p.move(to: CGPoint(x: px, y: 0))
                    p.addLine(to: CGPoint(x: px, y: size.height))
                    context.stroke(
                        p,
                        with: .color(s.primaryAccent.opacity(abs(gx) < 1e-4 ? 0.25 : 0.08)),
                        lineWidth: 0.7
                    )
                    gx += gridStep
                }

                var gy = (yRange.lowerBound / gridStep).rounded(.up) * gridStep
                while gy <= yRange.upperBound {
                    let py = mapY(gy, height: size.height)
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: py))
                    p.addLine(to: CGPoint(x: size.width, y: py))
                    context.stroke(
                        p,
                        with: .color(s.primaryAccent.opacity(abs(gy) < 1e-4 ? 0.25 : 0.08)),
                        lineWidth: 0.7
                    )
                    gy += gridStep
                }

                if let silhouette = customOverlaySilhouette?(size) {
                    context.fill(silhouette, with: .color(s.primaryAccent.opacity(0.18)))
                    context.stroke(silhouette, with: .color(s.highlightBright.opacity(0.75)), lineWidth: 1.3)
                }

                if connectNodes && nodes.count >= 2 {
                    var link = Path()
                    for (idx, n) in nodes.enumerated() {
                        let pt = mapPt(n.x, n.y, size: size)
                        if idx == 0 { link.move(to: pt) } else { link.addLine(to: pt) }
                    }
                    context.stroke(link, with: .color(.white.opacity(0.24)), style: StrokeStyle(lineWidth: 1.0, dash: [3, 3]))
                }

                for n in nodes {
                    let pt = mapPt(n.x, n.y, size: size)
                    let col = n.customColor ?? s.color(for: n.accentRole)
                    let halo = CGRect(x: pt.x - 11, y: pt.y - 11, width: 22, height: 22)
                    let core = CGRect(x: pt.x - 7, y: pt.y - 7, width: 14, height: 14)
                    context.fill(Path(ellipseIn: halo), with: .color(col.opacity(0.24)))
                    context.fill(Path(ellipseIn: core), with: .color(col))
                    context.draw(
                        Text(n.label).font(.system(size: 8.5, weight: .bold, design: .rounded)).foregroundStyle(.black),
                        at: pt,
                        anchor: .center
                    )
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        guard !nodes.isEmpty else { return }
                        if draggingIndex == nil {
                            onBeginEdit?()
                            var bestIdx = 0
                            var bestDist = CGFloat.greatestFiniteMagnitude
                            for (idx, n) in nodes.enumerated() {
                                let pt = mapPt(n.x, n.y, size: geo.size)
                                let d = hypot(val.startLocation.x - pt.x, val.startLocation.y - pt.y)
                                if d < bestDist {
                                    bestDist = d
                                    bestIdx = idx
                                }
                            }
                            draggingIndex = bestIdx
                        }
                        if let idx = draggingIndex, nodes.indices.contains(idx) {
                            nodes[idx].x = unmapX(val.location.x, width: geo.size.width)
                            nodes[idx].y = unmapY(val.location.y, height: geo.size.height)
                        }
                    }
                    .onEnded { _ in
                        draggingIndex = nil
                        onEndEdit?()
                    }
            )
            .clipShape(RoundedRectangle(cornerRadius: s.controlCornerRadius + 1))
            .overlay(
                RoundedRectangle(cornerRadius: s.controlCornerRadius + 1)
                    .strokeBorder(s.borderHairline, lineWidth: 0.8)
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("XY Pad")
            .accessibilityValue(
                nodes.map { "\($0.label): \(String(format: "%.2f, %.2f", $0.x, $0.y))" }
                    .joined(separator: "; ")
            )
        }
    }

    public func mapX(_ x: Double, width: CGFloat) -> CGFloat {
        let span = max(1e-9, xRange.upperBound - xRange.lowerBound)
        return CGFloat((x - xRange.lowerBound) / span) * width
    }

    public func mapY(_ y: Double, height: CGFloat) -> CGFloat {
        let span = max(1e-9, yRange.upperBound - yRange.lowerBound)
        return (1.0 - CGFloat((y - yRange.lowerBound) / span)) * height
    }

    private func mapPt(_ x: Double, _ y: Double, size: CGSize) -> CGPoint {
        CGPoint(x: mapX(x, width: size.width), y: mapY(y, height: size.height))
    }

    private func unmapX(_ px: CGFloat, width: CGFloat) -> Double {
        let u = Double(max(0.0, min(1.0, px / max(1.0, width))))
        return xRange.lowerBound + u * (xRange.upperBound - xRange.lowerBound)
    }

    private func unmapY(_ py: CGFloat, height: CGFloat) -> Double {
        let u = 1.0 - Double(max(0.0, min(1.0, py / max(1.0, height))))
        return yRange.lowerBound + u * (yRange.upperBound - yRange.lowerBound)
    }
}

// MARK: - Interactive Logarithmic Bode Response Plot (Ready for Parametric / Graphic EQ)

public struct BodeBandHandle: Identifiable, Equatable, Sendable {
    public var id: Int
    public var label: String
    public var frequencyHz: Double
    public var gainDB: Double
    public var isEnabled: Bool
    public var isSelected: Bool
    public var accentRole: AccentRole

    public init(
        id: Int,
        label: String,
        frequencyHz: Double,
        gainDB: Double,
        isEnabled: Bool = true,
        isSelected: Bool = false,
        accentRole: AccentRole = .primary
    ) {
        self.id = id
        self.label = label
        self.frequencyHz = frequencyHz
        self.gainDB = gainDB
        self.isEnabled = isEnabled
        self.isSelected = isSelected
        self.accentRole = accentRole
    }
}

/// A secondary magnitude response drawn underneath the editable curve (e.g. other channels of a rack).
public struct BodeOverlayCurve: Identifiable, Sendable {
    public var id: Int
    public var curveDB: [Double]
    public var color: Color
    public var isBypassed: Bool

    public init(id: Int, curveDB: [Double], color: Color, isBypassed: Bool = false) {
        self.id = id
        self.curveDB = curveDB
        self.color = color
        self.isBypassed = isBypassed
    }
}

public struct BodePlotView: View {
    public let responseCurveDB: [Double]
    public var overlayCurves: [BodeOverlayCurve]
    @Binding public var handles: [BodeBandHandle]
    public var dbRange: ClosedRange<Double>
    public var freqRange: ClosedRange<Double>
    public var spectrumCurveDB: [Double]?
    public var spectrumDBRange: ClosedRange<Double>
    public var isSpectrumActive: Bool
    public var isBypassed: Bool
    public var curveAccent: Color?
    public var onSelectHandle: ((Int) -> Void)?
    public var onBeginEdit: (() -> Void)?
    public var onEndEdit: (() -> Void)?

    @Environment(\.instrumentTheme) private var theme
    @State private var activeHandleIdx: Int?

    public init(
        responseCurveDB: [Double],
        handles: Binding<[BodeBandHandle]>,
        dbRange: ClosedRange<Double> = -18.0...18.0,
        freqRange: ClosedRange<Double> = 20.0...20_000.0,
        spectrumCurveDB: [Double]? = nil,
        spectrumDBRange: ClosedRange<Double> = -84.0 ... -6.0,
        isSpectrumActive: Bool = false,
        isBypassed: Bool = false,
        curveAccent: Color? = nil,
        onSelectHandle: ((Int) -> Void)? = nil,
        onBeginEdit: (() -> Void)? = nil,
        onEndEdit: (() -> Void)? = nil,
        overlayCurves: [BodeOverlayCurve] = []
    ) {
        self.responseCurveDB = responseCurveDB
        self.overlayCurves = overlayCurves
        self._handles = handles
        self.dbRange = dbRange
        self.freqRange = freqRange
        self.spectrumCurveDB = spectrumCurveDB
        self.spectrumDBRange = spectrumDBRange
        self.isSpectrumActive = isSpectrumActive
        self.isBypassed = isBypassed
        self.curveAccent = curveAccent
        self.onSelectHandle = onSelectHandle
        self.onBeginEdit = onBeginEdit
        self.onEndEdit = onEndEdit
    }

    private var freqMap: ValueMapping { .logarithmic(freqRange) }
    private var dbMap: ValueMapping { .linear(dbRange) }
    private var specMap: ValueMapping { .linear(spectrumDBRange) }

    public var body: some View {
        let s = theme.surface
        GeometryReader { geo in
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(s.recessedWell))

                for f in [50.0, 100.0, 200.0, 500.0, 1_000.0, 2_000.0, 5_000.0, 10_000.0] {
                    let x = CGFloat(freqMap.toNormalized(f)) * size.width
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: size.height))
                    let isDecade = (f == 100.0 || f == 1_000.0 || f == 10_000.0)
                    context.stroke(p, with: .color(s.primaryAccent.opacity(isDecade ? 0.20 : 0.07)), lineWidth: 0.7)
                }

                for db in [-12.0, -6.0, 0.0, 6.0, 12.0] where dbRange.contains(db) {
                    let y = (1.0 - CGFloat(dbMap.toNormalized(db))) * size.height
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(p, with: .color(s.primaryAccent.opacity(db == 0.0 ? 0.34 : 0.08)), lineWidth: db == 0.0 ? 1.0 : 0.6)
                }

                if let spectrum = spectrumCurveDB, spectrum.count >= 2,
                   spectrum.contains(where: { $0 > spectrumDBRange.lowerBound + 0.5 })
                {
                    var specCurve = Path()
                    var specFill = Path()
                    for (i, db) in spectrum.enumerated() {
                        let x = CGFloat(i) / CGFloat(spectrum.count - 1) * size.width
                        let u = max(0.0, min(1.0, specMap.toNormalized(db)))
                        let y = (1.0 - CGFloat(u)) * size.height
                        if i == 0 {
                            specCurve.move(to: CGPoint(x: x, y: y))
                            specFill.move(to: CGPoint(x: x, y: size.height))
                            specFill.addLine(to: CGPoint(x: x, y: y))
                        } else {
                            specCurve.addLine(to: CGPoint(x: x, y: y))
                            specFill.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                    specFill.addLine(to: CGPoint(x: size.width, y: size.height))
                    specFill.closeSubpath()
                    let specColor = curveAccent ?? s.secondaryAccent
                    if isSpectrumActive {
                        context.fill(
                            specFill,
                            with: .linearGradient(
                                Gradient(colors: [
                                    specColor.opacity(0.30),
                                    specColor.opacity(0.04),
                                ]),
                                startPoint: CGPoint(x: 0, y: 0),
                                endPoint: CGPoint(x: 0, y: size.height)
                            )
                        )
                        context.stroke(specCurve, with: .color(specColor.opacity(0.75)), lineWidth: 1.25)
                    } else {
                        context.fill(specFill, with: .color(s.secondaryText.opacity(0.09)))
                        context.stroke(specCurve, with: .color(s.secondaryText.opacity(0.32)), lineWidth: 1.0)
                    }
                }

                for overlay in overlayCurves where overlay.curveDB.count >= 2 {
                    var path = Path()
                    for (i, db) in overlay.curveDB.enumerated() {
                        let point = CGPoint(
                            x: CGFloat(i) / CGFloat(overlay.curveDB.count - 1) * size.width,
                            y: (1.0 - CGFloat(dbMap.toNormalized(db))) * size.height
                        )
                        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    let dash: [CGFloat] = overlay.isBypassed ? [3, 3] : []
                    context.stroke(path, with: .color(overlay.color.opacity(overlay.isBypassed ? 0.35 : 0.70)),
                                   style: StrokeStyle(lineWidth: 1.1, dash: dash))
                }

                if responseCurveDB.count >= 2 {
                    let zeroY = (1.0 - CGFloat(dbMap.toNormalized(0.0))) * size.height
                    var curve = Path()
                    var fill = Path()
                    for (i, db) in responseCurveDB.enumerated() {
                        let x = CGFloat(i) / CGFloat(responseCurveDB.count - 1) * size.width
                        let y = (1.0 - CGFloat(dbMap.toNormalized(db))) * size.height
                        if i == 0 {
                            curve.move(to: CGPoint(x: x, y: y))
                            fill.move(to: CGPoint(x: x, y: zeroY))
                            fill.addLine(to: CGPoint(x: x, y: y))
                        } else {
                            curve.addLine(to: CGPoint(x: x, y: y))
                            fill.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                    fill.addLine(to: CGPoint(x: size.width, y: zeroY))
                    fill.closeSubpath()
                    let activeCurveColor = curveAccent ?? s.highlightBright
                    let activeFillColor = curveAccent ?? s.primaryAccent
                    if isBypassed {
                        context.fill(fill, with: .color(activeFillColor.opacity(0.05)))
                        context.stroke(
                            curve,
                            with: .color(s.secondaryText.opacity(0.40)),
                            style: StrokeStyle(lineWidth: 1.15, dash: [4, 3])
                        )
                    } else {
                        context.fill(fill, with: .color(activeFillColor.opacity(0.16)))
                        context.stroke(curve, with: .color(activeCurveColor), lineWidth: 1.6)
                    }
                }

                let handleOpacity = isBypassed ? 0.45 : 1.0
                for h in handles {
                    let x = CGFloat(freqMap.toNormalized(h.frequencyHz)) * size.width
                    let y = (1.0 - CGFloat(dbMap.toNormalized(h.gainDB))) * size.height
                    let col = (curveAccent ?? s.color(for: h.accentRole)).opacity(handleOpacity)

                    if h.isSelected {
                        let halo = CGRect(x: x - 10.5, y: y - 10.5, width: 21, height: 21)
                        context.fill(Path(ellipseIn: halo), with: .color(col.opacity(0.22)))
                        context.stroke(Path(ellipseIn: halo), with: .color(col.opacity(0.90)), lineWidth: 1.1)
                    }

                    let core = CGRect(x: x - 6.5, y: y - 6.5, width: 13, height: 13)
                    if h.isEnabled {
                        context.fill(Path(ellipseIn: core), with: .color(col))
                        context.draw(
                            Text(h.label).font(.system(size: 8, weight: .bold)).foregroundStyle(.black),
                            at: CGPoint(x: x, y: y),
                            anchor: .center
                        )
                    } else {
                        context.fill(Path(ellipseIn: core), with: .color(s.recessedWell.opacity(0.92)))
                        context.stroke(
                            Path(ellipseIn: core),
                            with: .color(col.opacity(0.55)),
                            style: StrokeStyle(lineWidth: 1.1, dash: [2, 1.5])
                        )
                        context.draw(
                            Text(h.label).font(.system(size: 8, weight: .bold)).foregroundStyle(col.opacity(0.78)),
                            at: CGPoint(x: x, y: y),
                            anchor: .center
                        )
                    }
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        guard !handles.isEmpty else { return }
                        if activeHandleIdx == nil {
                            onBeginEdit?()
                            var best: Int?
                            var bestD = CGFloat.greatestFiniteMagnitude
                            for (idx, h) in handles.enumerated() {
                                let x = CGFloat(freqMap.toNormalized(h.frequencyHz)) * geo.size.width
                                let y = (1.0 - CGFloat(dbMap.toNormalized(h.gainDB))) * geo.size.height
                                let d = hypot(val.startLocation.x - x, val.startLocation.y - y)
                                if d < bestD {
                                    bestD = d
                                    best = idx
                                }
                            }
                            activeHandleIdx = best
                            if let best {
                                onSelectHandle?(best)
                            }
                        }
                        if let idx = activeHandleIdx, handles.indices.contains(idx) {
                            let dragDist = hypot(val.translation.width, val.translation.height)
                            if dragDist > 2.5 && !handles[idx].isEnabled {
                                handles[idx].isEnabled = true
                            }
                            let ux = Double(max(0.0, min(1.0, val.location.x / max(1.0, geo.size.width))))
                            let uy = 1.0 - Double(max(0.0, min(1.0, val.location.y / max(1.0, geo.size.height))))
                            handles[idx].frequencyHz = freqMap.fromNormalized(ux)
                            handles[idx].gainDB = dbMap.fromNormalized(uy)
                        }
                    }
                    .onEnded { _ in
                        activeHandleIdx = nil
                        onEndEdit?()
                    }
            )
            .clipShape(RoundedRectangle(cornerRadius: s.controlCornerRadius + 1))
            .overlay(
                RoundedRectangle(cornerRadius: s.controlCornerRadius + 1)
                    .strokeBorder(s.borderHairline, lineWidth: 0.8)
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Frequency Response")
            .accessibilityValue(isBypassed ? "Bypassed" : "\(handles.filter(\.isEnabled).count) active bands")
        }
    }
}
