//
//  Controls.swift
//  MUIE.Controls — Reusable Themeable Synth / VST / AUv3 Rotary Knob, Fader & Focus/Hit Helpers
//

import Style
import SwiftUI

// MARK: - Accessible Focus Ring & Platform Touch-Target Helpers

private struct InstrumentFocusRingModifier: ViewModifier {
    let cornerRadius: CGFloat
    let accent: Color?

    @FocusState private var isFocused: Bool
    @Environment(\.instrumentTheme) private var theme

    func body(content: Content) -> some View {
        let ringColor = accent ?? theme.surface.highlightBright
        content
            .focused($isFocused)
            .focusEffectDisabled()
            .overlay {
                if isFocused {
                    RoundedRectangle(cornerRadius: cornerRadius + 1.5, style: .continuous)
                        .strokeBorder(ringColor, lineWidth: 1.5)
                        .padding(-1.5)
                }
            }
    }
}

public extension View {
    /// Replaces the default system focus halo with a high-contrast theme-accent focus outline
    /// meeting Apple HIG, Material Design 3, and Fluent 2 keyboard-navigation contrast rules.
    func instrumentFocusRing(cornerRadius: CGFloat = 5, accent: Color? = nil) -> some View {
        modifier(InstrumentFocusRingModifier(cornerRadius: cornerRadius, accent: accent))
    }

    /// Expands interactive hit-test bounds on iOS/iPadOS so compact hardware controls meet
    /// the 44×44 pt minimum touch-target guideline without altering visual layout geometry.
    @ViewBuilder
    func touchHitSlop(horizontal: CGFloat = 0, vertical: CGFloat = 10) -> some View {
        #if os(iOS)
        self.contentShape(
            Rectangle().inset(
                by: -max(horizontal, vertical)
            )
        )
        #else
        self.contentShape(Rectangle())
        #endif
    }
}

// MARK: - Precision Non-Clipping Rotary Knob

/// Pure polar-angle mapping for `Knob`'s 270° clockwise sweep arc (7:30 min -> 12:00 mid -> 4:30 max).
public enum KnobRotaryMath: Sendable {
    /// Start angle in SwiftUI/Canvas screen degrees (`0°` = 3 o'clock, `+90°` = 6 o'clock) for normalized `0.0` (7:30).
    public static let startAngleDegrees: Double = 135.0
    /// Clockwise sweep angle in degrees from `0.0` (7:30) through 12 o'clock (`270°`) to `1.0` (4:30 / `405°`).
    public static let sweepAngleDegrees: Double = 270.0
    /// End angle in screen degrees (`405°` ≡ `45°`, 4:30) for normalized `1.0`.
    public static let endAngleDegrees: Double = startAngleDegrees + sweepAngleDegrees
    /// Default dead-zone radius in points around the dial center below which angular updates are ignored.
    public static let defaultCenterDeadZoneRadius: Double = 4.0

    /// Returns the screen-space angle in degrees (`135°...405°`) for a normalized value in `[0.0, 1.0]`.
    public static func angleDegrees(forNormalized normalized: Double) -> Double {
        guard !normalized.isNaN else { return startAngleDegrees }
        let clamped = min(1.0, max(0.0, normalized))
        return startAngleDegrees + sweepAngleDegrees * clamped
    }

    /// Maps a pointer position relative to `center` along `Knob`'s 270° clockwise sweep arc to `[0.0, 1.0]`.
    ///
    /// - Parameters:
    ///   - point: Pointer position in the dial's local coordinate space (`+x` right, `+y` down).
    ///   - center: Dial center in the same coordinate space.
    ///   - previousNormalized: Prior normalized value in `[0.0, 1.0]` used to preserve value inside the
    ///     center dead-zone and prevent 6 o'clock wraparound jumps during continuous drags.
    ///   - centerDeadZoneRadius: Radius in points around `center` inside which `previousNormalized` is preserved.
    ///   - enforceAntiWraparound: When `true` (default), crossing the bottom 6 o'clock dead-zone clamps smoothly
    ///     to `0.0` or `1.0` instead of teleporting between endpoints. Pass `false` on the initial arc engagement.
    public static func normalizedValue(
        for point: CGPoint,
        center: CGPoint,
        previousNormalized: Double,
        centerDeadZoneRadius: Double = defaultCenterDeadZoneRadius,
        enforceAntiWraparound: Bool = true
    ) -> Double {
        let safePrev = previousNormalized.isNaN ? 0.0 : previousNormalized
        let clampedPrev = min(1.0, max(0.0, safePrev))
        let dx = Double(point.x - center.x)
        let dy = Double(point.y - center.y)
        let distance = hypot(dx, dy)

        if distance < max(0.0, centerDeadZoneRadius) {
            return clampedPrev
        }

        let rawDeg = atan2(dy, dx) * (180.0 / .pi)
        var cwFromStart = (rawDeg - startAngleDegrees).truncatingRemainder(dividingBy: 360.0)
        if cwFromStart < 0.0 {
            cwFromStart += 360.0
        }
        if cwFromStart >= 360.0 - 1.0e-9 {
            cwFromStart = 0.0
        }

        let deadZoneMidpoint = sweepAngleDegrees + (360.0 - sweepAngleDegrees) * 0.5

        if cwFromStart > sweepAngleDegrees + 1.0e-9 {
            if enforceAntiWraparound {
                if clampedPrev > 0.5 { return 1.0 }
                if clampedPrev < 0.5 { return 0.0 }
            }
            return cwFromStart < deadZoneMidpoint ? 1.0 : 0.0
        }

        let candidate = min(1.0, max(0.0, cwFromStart / sweepAngleDegrees))

        if enforceAntiWraparound {
            // Shortest circular path crosses the bottom 6 o'clock gap iff active-arc angular separation > 180°.
            let wrapThreshold = 180.0 / sweepAngleDegrees
            if clampedPrev > 0.5 && (clampedPrev - candidate) > wrapThreshold {
                return 1.0
            }
            if clampedPrev < 0.5 && (candidate - clampedPrev) > wrapThreshold {
                return 0.0
            }
        }

        return candidate
    }
}

public struct Knob: View {
    public let label: String
    @Binding public var value: Double
    public let mapping: ValueMapping
    public let defaultValue: Double
    public let valueString: String
    public var accent: Color?
    public var accentRole: AccentRole
    public var size: CGFloat
    public var onBeginEdit: (() -> Void)?
    public var onEndEdit: (() -> Void)?

    @Environment(\.instrumentTheme) private var theme
    @State private var isDragging = false
    @State private var hasEngagedArc = false
    @State private var trackedNormalized: Double = 0.0

    public init(
        label: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        defaultValue: Double? = nil,
        valueString: String,
        accent: Color? = nil,
        accentRole: AccentRole = .primary,
        size: CGFloat = 38,
        onBeginEdit: (() -> Void)? = nil,
        onEndEdit: (() -> Void)? = nil
    ) {
        self.label = label
        self._value = value
        self.mapping = .linear(range)
        self.defaultValue = defaultValue ?? value.wrappedValue
        self.valueString = valueString
        self.accent = accent
        self.accentRole = accentRole
        self.size = size
        self.onBeginEdit = onBeginEdit
        self.onEndEdit = onEndEdit
    }

    public init(
        label: String,
        value: Binding<Double>,
        mapping: ValueMapping,
        defaultValue: Double,
        valueString: String,
        accent: Color? = nil,
        accentRole: AccentRole = .primary,
        size: CGFloat = 38,
        onBeginEdit: (() -> Void)? = nil,
        onEndEdit: (() -> Void)? = nil
    ) {
        self.label = label
        self._value = value
        self.mapping = mapping
        self.defaultValue = defaultValue
        self.valueString = valueString
        self.accent = accent
        self.accentRole = accentRole
        self.size = size
        self.onBeginEdit = onBeginEdit
        self.onEndEdit = onEndEdit
    }

    /// Convenience initializer binding directly to any `ParameterSlot` (e.g. `AUParameterSlot` or `ValueSlot`)
    @MainActor
    public init(
        slot: some ParameterSlot,
        label: String? = nil,
        accent: Color? = nil,
        accentRole: AccentRole = .primary,
        size: CGFloat = 38,
        onBeginEdit: (() -> Void)? = nil,
        onEndEdit: (() -> Void)? = nil
    ) {
        self.label = label ?? slot.displayName
        self._value = slot.binding()
        self.mapping = slot.mapping
        self.defaultValue = slot.defaultValue
        self.valueString = slot.formattedString()
        self.accent = accent
        self.accentRole = accentRole
        self.size = size
        self.onBeginEdit = {
            slot.beginTouch()
            onBeginEdit?()
        }
        self.onEndEdit = {
            slot.endTouch()
            onEndEdit?()
        }
    }

    private var normalized: Double {
        mapping.toNormalized(value)
    }

    public var body: some View {
        let s = theme.surface
        let activeColor = accent ?? s.color(for: accentRole)
        let bounds = mapping.bounds
        let isBipolarZero = (bounds.lowerBound < 0.0 && bounds.upperBound > 0.0 && abs(defaultValue) < 1.0e-6)
        let zeroNorm = mapping.toNormalized(0.0)

        let canvasSize = size + 12
        let dialCenter = CGPoint(x: canvasSize * 0.5, y: canvasSize * 0.5)

        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 8.5, weight: .bold, design: s.labelFontDesign))
                .tracking(0.5)
                .foregroundStyle(s.primaryText.opacity(0.76))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            // +12pt Canvas frame guarantees 270° LED value arc & round end-caps never clip at edges
            Canvas { context, sz in
                let center = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let radius = size * 0.40
                let arcRadius = radius + 3.4

                let startDeg = KnobRotaryMath.startAngleDegrees
                let sweepDeg = KnobRotaryMath.sweepAngleDegrees
                let endDeg = KnobRotaryMath.angleDegrees(forNormalized: normalized)
                let zeroDeg = KnobRotaryMath.angleDegrees(forNormalized: zeroNorm)

                var track = Path()
                track.addArc(
                    center: center,
                    radius: arcRadius,
                    startAngle: .degrees(startDeg),
                    endAngle: .degrees(startDeg + sweepDeg),
                    clockwise: false
                )
                context.stroke(track, with: .color(.white.opacity(0.13)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))

                if isBipolarZero {
                    if abs(normalized - zeroNorm) > 0.005 {
                        var activeArc = Path()
                        activeArc.addArc(
                            center: center,
                            radius: arcRadius,
                            startAngle: .degrees(min(zeroDeg, endDeg)),
                            endAngle: .degrees(max(zeroDeg, endDeg)),
                            clockwise: false
                        )
                        context.stroke(activeArc, with: .color(activeColor), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                    }
                } else if normalized > 0.005 {
                    var activeArc = Path()
                    activeArc.addArc(
                        center: center,
                        radius: arcRadius,
                        startAngle: .degrees(startDeg),
                        endAngle: .degrees(endDeg),
                        clockwise: false
                    )
                    context.stroke(activeArc, with: .color(activeColor), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                }

                let outerRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                context.fill(
                    Path(ellipseIn: outerRect),
                    with: .linearGradient(
                        Gradient(colors: [s.knobOuterTop, s.knobOuterBottom]),
                        startPoint: CGPoint(x: outerRect.minX, y: outerRect.minY),
                        endPoint: CGPoint(x: outerRect.maxX, y: outerRect.maxY)
                    )
                )

                let capR = radius * 0.76
                let capRect = CGRect(x: center.x - capR, y: center.y - capR, width: capR * 2, height: capR * 2)
                context.fill(
                    Path(ellipseIn: capRect),
                    with: .linearGradient(
                        Gradient(colors: [s.knobCapTop, s.knobCapBottom]),
                        startPoint: CGPoint(x: capRect.minX, y: capRect.minY),
                        endPoint: CGPoint(x: capRect.maxX, y: capRect.maxY)
                    )
                )
                context.stroke(Path(ellipseIn: capRect), with: .color(s.knobCapRim), lineWidth: 0.8)

                let rad = endDeg * (.pi / 180.0)
                let p0 = CGPoint(x: center.x + CGFloat(cos(rad)) * (capR * 0.28), y: center.y + CGFloat(sin(rad)) * (capR * 0.28))
                let p1 = CGPoint(x: center.x + CGFloat(cos(rad)) * (capR * 0.90), y: center.y + CGFloat(sin(rad)) * (capR * 0.90))
                var pointer = Path()
                pointer.move(to: p0)
                pointer.addLine(to: p1)
                context.stroke(pointer, with: .color(s.knobPointer), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
            }
            .frame(width: canvasSize, height: canvasSize)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                onBeginEdit?()
                value = min(bounds.upperBound, max(bounds.lowerBound, defaultValue))
                onEndEdit?()
            }
            .gesture(
                DragGesture(minimumDistance: 2.5, coordinateSpace: .local)
                    .onChanged { gesture in
                        if !isDragging {
                            isDragging = true
                            hasEngagedArc = false
                            trackedNormalized = normalized
                            onBeginEdit?()
                        }
                        let dx = Double(gesture.location.x - dialCenter.x)
                        let dy = Double(gesture.location.y - dialCenter.y)
                        guard hypot(dx, dy) >= KnobRotaryMath.defaultCenterDeadZoneRadius else {
                            return
                        }
                        let nextNorm = KnobRotaryMath.normalizedValue(
                            for: gesture.location,
                            center: dialCenter,
                            previousNormalized: trackedNormalized,
                            enforceAntiWraparound: hasEngagedArc
                        )
                        hasEngagedArc = true
                        trackedNormalized = nextNorm
                        value = mapping.fromNormalized(nextNorm)
                    }
                    .onEnded { _ in
                        if isDragging {
                            isDragging = false
                            hasEngagedArc = false
                            onEndEdit?()
                        }
                    }
            )

            Text(valueString)
                .font(.system(size: 9.5, weight: .semibold, design: s.readoutFontDesign))
                .foregroundStyle(s.primaryText.opacity(0.90))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(minWidth: size + 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.isEmpty ? "Knob" : label)
        .accessibilityValue(valueString)
        .accessibilityAdjustableAction { direction in
            onBeginEdit?()
            let delta = (direction == .increment) ? 0.05 : -0.05
            value = mapping.fromNormalized(min(1.0, max(0.0, normalized + delta)))
            onEndEdit?()
        }
    }
}

// MARK: - Labeled & Inline Pure-SwiftUI Hardware Fader (Zero AppKit NSSlider Layer Leaks)

public struct Slider: View {
    public let title: String
    @Binding public var value: Double
    public let mapping: ValueMapping
    public var range: ClosedRange<Double> { mapping.bounds }
    public let defaultValue: Double
    public let valueText: String
    public var accent: Color?
    public var accentRole: AccentRole
    public var onBeginEdit: (() -> Void)?
    public var onEndEdit: (() -> Void)?

    @Environment(\.instrumentTheme) private var theme
    @State private var isDragging = false

    public init(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        defaultValue: Double? = nil,
        valueText: String,
        accent: Color? = nil,
        accentRole: AccentRole = .primary,
        onBeginEdit: (() -> Void)? = nil,
        onEndEdit: (() -> Void)? = nil
    ) {
        self.init(
            title: title,
            value: value,
            mapping: .linear(range),
            defaultValue: defaultValue,
            valueText: valueText,
            accent: accent,
            accentRole: accentRole,
            onBeginEdit: onBeginEdit,
            onEndEdit: onEndEdit
        )
    }

    public init(
        title: String,
        value: Binding<Double>,
        mapping: ValueMapping,
        defaultValue: Double? = nil,
        valueText: String,
        accent: Color? = nil,
        accentRole: AccentRole = .primary,
        onBeginEdit: (() -> Void)? = nil,
        onEndEdit: (() -> Void)? = nil
    ) {
        let bounds = mapping.bounds
        self.title = title
        self._value = value
        self.mapping = mapping
        if let defaultValue {
            self.defaultValue = defaultValue
        } else if bounds.lowerBound < 0.0 && bounds.upperBound > 0.0 {
            self.defaultValue = 0.0
        } else {
            self.defaultValue = value.wrappedValue
        }
        self.valueText = valueText
        self.accent = accent
        self.accentRole = accentRole
        self.onBeginEdit = onBeginEdit
        self.onEndEdit = onEndEdit
    }

    /// Compact inline track-only initializer (no header row)
    public init(
        value: Binding<Double>,
        range: ClosedRange<Double>,
        defaultValue: Double? = nil,
        accent: Color? = nil,
        accentRole: AccentRole = .primary,
        onBeginEdit: (() -> Void)? = nil,
        onEndEdit: (() -> Void)? = nil
    ) {
        self.init(
            title: "",
            value: value,
            mapping: .linear(range),
            defaultValue: defaultValue,
            valueText: "",
            accent: accent,
            accentRole: accentRole,
            onBeginEdit: onBeginEdit,
            onEndEdit: onEndEdit
        )
    }

    @MainActor
    public init(
        slot: some ParameterSlot,
        title: String? = nil,
        accent: Color? = nil,
        accentRole: AccentRole = .primary,
        onBeginEdit: (() -> Void)? = nil,
        onEndEdit: (() -> Void)? = nil
    ) {
        self.title = title ?? slot.displayName
        self._value = slot.binding()
        self.mapping = slot.mapping
        self.defaultValue = slot.defaultValue
        self.valueText = slot.formattedString()
        self.accent = accent
        self.accentRole = accentRole
        self.onBeginEdit = {
            slot.beginTouch()
            onBeginEdit?()
        }
        self.onEndEdit = {
            slot.endTouch()
            onEndEdit?()
        }
    }

    private var normalized: Double {
        mapping.toNormalized(value)
    }

    private var zeroNormalized: Double {
        mapping.toNormalized(0.0)
    }

    public var body: some View {
        let s = theme.surface
        let tintColor = accent ?? s.color(for: accentRole)
        let bounds = mapping.bounds
        let isBipolarZero = (bounds.lowerBound < 0.0 && bounds.upperBound > 0.0 && abs(defaultValue) < 1.0e-6)
        let showsHeader = !title.isEmpty || !valueText.isEmpty

        VStack(alignment: .leading, spacing: showsHeader ? 3 : 0) {
            if showsHeader {
                HStack {
                    Text(title)
                        .font(.system(size: 10.5, design: s.labelFontDesign))
                        .foregroundStyle(s.primaryText.opacity(0.85))
                        .lineLimit(1)
                    Spacer()
                    Text(valueText)
                        .font(.system(size: 10, weight: .semibold, design: s.readoutFontDesign))
                        .foregroundStyle(s.highlightBright)
                        .lineLimit(1)
                }
            }

            GeometryReader { geo in
                let w = max(16.0, geo.size.width)
                let h = max(14.0, geo.size.height)
                let thumbW: CGFloat = min(16.0, max(10.0, w * 0.22))
                let thumbH: CGFloat = min(13.0, h - 2.0)
                let trackH: CGFloat = 5.0
                let travel = max(1.0, w - thumbW)
                let u = CGFloat(normalized)
                let thumbCenterX = thumbW * 0.5 + u * travel
                let midY = h * 0.5

                Canvas { context, _ in
                    let trackRect = CGRect(x: 1.0, y: midY - trackH * 0.5, width: max(2.0, w - 2.0), height: trackH)
                    let trackPath = Path(roundedRect: trackRect, cornerRadius: trackH * 0.5)
                    context.fill(trackPath, with: .color(s.recessedWell))
                    context.stroke(trackPath, with: .color(s.borderHairline), lineWidth: 0.7)

                    if isBipolarZero {
                        let zeroX = thumbW * 0.5 + CGFloat(zeroNormalized) * travel
                        let x0 = min(zeroX, thumbCenterX)
                        let x1 = max(zeroX, thumbCenterX)
                        if x1 - x0 > 0.8 {
                            let fillRect = CGRect(x: x0, y: midY - (trackH - 1.4) * 0.5, width: x1 - x0, height: trackH - 1.4)
                            context.fill(Path(roundedRect: fillRect, cornerRadius: 2.0), with: .color(tintColor.opacity(0.82)))
                        }
                        let tickRect = CGRect(x: zeroX - 0.5, y: midY - trackH * 0.9, width: 1.0, height: trackH * 1.8)
                        context.fill(Path(tickRect), with: .color(s.primaryAccent.opacity(0.55)))
                    } else {
                        let fillW = max(0.0, thumbCenterX - 1.5)
                        if fillW > 1.0 {
                            let fillRect = CGRect(x: 1.5, y: midY - (trackH - 1.4) * 0.5, width: fillW, height: trackH - 1.4)
                            context.fill(Path(roundedRect: fillRect, cornerRadius: (trackH - 1.4) * 0.5), with: .color(tintColor.opacity(0.84)))
                        }
                    }

                    let capRect = CGRect(
                        x: thumbCenterX - thumbW * 0.5,
                        y: midY - thumbH * 0.5,
                        width: thumbW,
                        height: thumbH
                    )
                    let capPath = Path(roundedRect: capRect, cornerRadius: 3.5)
                    context.fill(
                        capPath,
                        with: .linearGradient(
                            Gradient(colors: [s.pedalActiveTop, s.pedalActiveMid, s.pedalActiveBottom]),
                            startPoint: CGPoint(x: capRect.minX, y: capRect.minY),
                            endPoint: CGPoint(x: capRect.minX, y: capRect.maxY)
                        )
                    )
                    context.stroke(
                        capPath,
                        with: .color(isDragging ? tintColor : s.knobCapRim),
                        lineWidth: isDragging ? 1.1 : 0.75
                    )

                    var notch = Path()
                    notch.move(to: CGPoint(x: thumbCenterX, y: capRect.minY + 2.2))
                    notch.addLine(to: CGPoint(x: thumbCenterX, y: capRect.maxY - 2.2))
                    context.stroke(notch, with: .color(Color.black.opacity(0.65)), lineWidth: 1.1)
                }
                .touchHitSlop(vertical: 14)
                .onTapGesture(count: 2) {
                    onBeginEdit?()
                    value = min(bounds.upperBound, max(bounds.lowerBound, defaultValue))
                    onEndEdit?()
                }
                .gesture(
                    DragGesture(minimumDistance: 2.5)
                        .onChanged { gesture in
                            if !isDragging {
                                isDragging = true
                                onBeginEdit?()
                            }
                            let rawU = Double((gesture.location.x - thumbW * 0.5) / travel)
                            let clampedU = min(1.0, max(0.0, rawU))
                            value = mapping.fromNormalized(clampedU)
                        }
                        .onEnded { _ in
                            if isDragging {
                                isDragging = false
                                onEndEdit?()
                            }
                        }
                )
            }
            .frame(height: 16)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.isEmpty ? "Slider" : title)
        .accessibilityValue(valueText.isEmpty ? String(format: "%.2f", value) : valueText)
        .accessibilityAdjustableAction { direction in
            onBeginEdit?()
            let delta = (direction == .increment) ? 0.05 : -0.05
            value = mapping.fromNormalized(min(1.0, max(0.0, normalized + delta)))
            onEndEdit?()
        }
    }
}
