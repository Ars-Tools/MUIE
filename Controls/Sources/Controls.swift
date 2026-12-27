//
//  Controls.swift
//  MUIE.Controls — Reusable Themeable Synth / VST / AUv3 Hardware Controls
//

import Style
import SwiftUI

// MARK: - Precision Non-Clipping Rotary Knob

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
    @State private var dragStartNorm: Double?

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
        self.mapping = .linear(slot.range)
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

                let startDeg = 135.0
                let sweepDeg = 270.0
                let endDeg = startDeg + sweepDeg * normalized
                let zeroDeg = startDeg + sweepDeg * zeroNorm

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
            .frame(width: size + 12, height: size + 12)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if dragStartNorm == nil {
                            dragStartNorm = normalized
                            onBeginEdit?()
                        }
                        guard let startU = dragStartNorm else { return }
                        let deltaNorm = Double(-gesture.translation.height / 130.0)
                        value = mapping.fromNormalized(startU + deltaNorm)
                    }
                    .onEnded { _ in
                        dragStartNorm = nil
                        onEndEdit?()
                    }
            )
            .onTapGesture(count: 2) {
                onBeginEdit?()
                value = defaultValue
                onEndEdit?()
            }

            Text(valueString)
                .font(.system(size: 9.5, weight: .semibold, design: s.readoutFontDesign))
                .foregroundStyle(s.primaryText.opacity(0.90))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(minWidth: size + 16)
    }
}

// MARK: - Labeled & Inline Pure-SwiftUI Hardware Fader (Zero AppKit NSSlider Layer Leaks)

public struct Slider: View {
    public let title: String
    @Binding public var value: Double
    public let range: ClosedRange<Double>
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
        self.title = title
        self._value = value
        self.range = range
        if let defaultValue {
            self.defaultValue = defaultValue
        } else if range.lowerBound < 0.0 && range.upperBound > 0.0 {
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
            range: range,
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
        self.range = slot.range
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
        let span = max(1.0e-12, range.upperBound - range.lowerBound)
        return min(1.0, max(0.0, (value - range.lowerBound) / span))
    }

    private var zeroNormalized: Double {
        let span = max(1.0e-12, range.upperBound - range.lowerBound)
        return min(1.0, max(0.0, (0.0 - range.lowerBound) / span))
    }

    public var body: some View {
        let s = theme.surface
        let tintColor = accent ?? s.color(for: accentRole)
        let isBipolarZero = (range.lowerBound < 0.0 && range.upperBound > 0.0 && abs(defaultValue) < 1.0e-6)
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
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            if !isDragging {
                                isDragging = true
                                onBeginEdit?()
                            }
                            let rawU = Double((gesture.location.x - thumbW * 0.5) / travel)
                            let clampedU = min(1.0, max(0.0, rawU))
                            value = range.lowerBound + clampedU * (range.upperBound - range.lowerBound)
                        }
                        .onEnded { _ in
                            if isDragging {
                                isDragging = false
                                onEndEdit?()
                            }
                        }
                )
                .onTapGesture(count: 2) {
                    onBeginEdit?()
                    value = min(range.upperBound, max(range.lowerBound, defaultValue))
                    onEndEdit?()
                }
            }
            .frame(height: 16)
        }
    }
}

// MARK: - Illuminated Tab Pill & Hardware Push Button

public struct TabButton: View {
    public let title: String
    public let isSelected: Bool
    public var accent: Color?
    public var accentRole: AccentRole
    public let action: () -> Void

    @Environment(\.instrumentTheme) private var theme

    public init(
        title: String,
        isSelected: Bool,
        accent: Color? = nil,
        accentRole: AccentRole = .primary,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.isSelected = isSelected
        self.accent = accent
        self.accentRole = accentRole
        self.action = action
    }

    public var body: some View {
        let s = theme.surface
        let activeAccent = accent ?? s.color(for: accentRole)
        SwiftUI.Button(action: action) {
            HStack(spacing: 4) {
                Circle()
                    .fill(isSelected ? activeAccent : Color.white.opacity(0.16))
                    .frame(width: 4.5, height: 4.5)
                    .shadow(color: isSelected ? activeAccent.opacity(0.8) : .clear, radius: 2.5)
                Text(title)
                    .font(.system(size: 10, weight: isSelected ? .bold : .medium, design: s.labelFontDesign))
                    .foregroundStyle(isSelected ? s.primaryText : s.primaryText.opacity(0.65))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: s.controlCornerRadius)
                    .fill(
                        isSelected
                            ? LinearGradient(
                                colors: [activeAccent.opacity(0.26), activeAccent.opacity(0.10)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            : LinearGradient(
                                colors: [Color.white.opacity(0.05), Color.black.opacity(0.25)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.controlCornerRadius)
                    .strokeBorder(
                        isSelected ? activeAccent.opacity(0.75) : Color.white.opacity(0.10),
                        lineWidth: 0.8
                    )
            )
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}

public struct PushButton: View {
    public let title: String
    public var icon: String?
    public var accent: Color?
    public var accentRole: AccentRole
    public var prominent: Bool
    public var disabled: Bool
    public let action: () -> Void

    @Environment(\.instrumentTheme) private var theme

    public init(
        _ title: String,
        icon: String? = nil,
        accent: Color? = nil,
        accentRole: AccentRole = .primary,
        prominent: Bool = false,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.accent = accent
        self.accentRole = accentRole
        self.prominent = prominent
        self.disabled = disabled
        self.action = action
    }

    public var body: some View {
        let s = theme.surface
        let activeAccent = accent ?? s.color(for: accentRole)
        SwiftUI.Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 9.5, weight: .bold))
                }
                if !title.isEmpty {
                    Text(title)
                        .font(.system(size: 10, weight: .semibold, design: s.labelFontDesign))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .foregroundStyle(
                disabled
                    ? Color.white.opacity(0.25)
                    : (prominent ? Color.black : s.primaryText.opacity(0.88))
            )
            .padding(.horizontal, title.isEmpty ? 7 : 8.5)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: s.controlCornerRadius)
                    .fill(
                        prominent && !disabled
                            ? LinearGradient(
                                colors: [s.highlightBright, s.primaryAccent],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            : LinearGradient(
                                colors: [Color(white: 0.16), Color(white: 0.08)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: s.controlCornerRadius)
                    .strokeBorder(
                        prominent
                            ? s.highlightBright.opacity(0.9)
                            : activeAccent.opacity(disabled ? 0.10 : 0.35),
                        lineWidth: 0.8
                    )
            )
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(disabled)
    }
}

public struct MenuLabel: View {
    public let text: String
    public var icon: String?
    public var accent: Color?
    public var accentRole: AccentRole

    @Environment(\.instrumentTheme) private var theme

    public init(
        _ text: String,
        icon: String? = nil,
        accent: Color? = nil,
        accentRole: AccentRole = .primary
    ) {
        self.text = text
        self.icon = icon
        self.accent = accent
        self.accentRole = accentRole
    }

    public var body: some View {
        let s = theme.surface
        let activeAccent = accent ?? s.color(for: accentRole)
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(activeAccent)
            }
            Text(text)
                .font(.system(size: 9.5, weight: .semibold, design: s.labelFontDesign))
                .foregroundStyle(s.primaryText.opacity(0.92))
                .lineLimit(1)
            Spacer(minLength: 2)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(activeAccent)
        }
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(s.recessedWell, in: RoundedRectangle(cornerRadius: s.controlCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: s.controlCornerRadius)
                .strokeBorder(activeAccent.opacity(0.36), lineWidth: 0.75)
        )
    }
}

// MARK: - Continuous / Toggle Pedal & Performance Wheel Controls

public struct Pedal: View {
    public let name: String
    @Binding public var value: Double
    public var isToggleOnly: Bool
    public var showValueAlways: Bool
    public var compact: Bool

    @Environment(\.instrumentTheme) private var theme
    @State private var dragStart: Double?

    public init(
        name: String,
        value: Binding<Double>,
        isToggleOnly: Bool = false,
        showValueAlways: Bool = false,
        compact: Bool = false
    ) {
        self.name = name
        self._value = value
        self.isToggleOnly = isToggleOnly
        self.showValueAlways = showValueAlways
        self.compact = compact
    }

    public var body: some View {
        let s = theme.surface
        let pillWidth: CGFloat = compact
            ? (showValueAlways ? 33 : 26)
            : (showValueAlways ? 38 : 32)
        HStack(spacing: compact ? 4 : 5) {
            Text(name.uppercased())
                .font(.system(size: compact ? 8.0 : 8.5, weight: .bold, design: s.headerFontDesign))
                .tracking(compact ? 0.35 : 0.6)
                .foregroundStyle(value > 0.05 ? s.highlightBright : s.primaryText.opacity(0.58))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            ZStack {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: value > 0.05
                                ? [s.pedalActiveTop, s.pedalActiveMid, s.pedalActiveBottom]
                                : [s.pedalIdleTop, s.pedalIdleBottom],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: pillWidth, height: 15)
                    .scaleEffect(y: 1.0 - 0.14 * value)
                    .shadow(color: value > 0.05 ? s.primaryAccent.opacity(0.55) : .black.opacity(0.5), radius: 3, y: 1)

                if !isToggleOnly && (showValueAlways || (value > 0.02 && value < 0.98)) {
                    Text(String(format: "%.0f%%", value * 100))
                        .font(.system(size: compact ? 7.0 : 7.5, weight: .bold, design: s.readoutFontDesign))
                        .foregroundStyle(value > 0.05 ? .black : s.primaryText.opacity(0.85))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                value = (value > 0.3) ? 0.0 : 1.0
            }
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { g in
                        guard !isToggleOnly else { return }
                        if dragStart == nil { dragStart = value }
                        if let st = dragStart {
                            value = max(0.0, min(1.0, st + Double(-g.translation.height / 45.0)))
                        }
                    }
                    .onEnded { _ in dragStart = nil }
            )
        }
        .padding(.horizontal, compact ? 5.5 : 7)
        .padding(.vertical, 3)
        .background(s.recessedWell, in: Capsule())
        .overlay(Capsule().strokeBorder(s.borderHairline, lineWidth: 0.7))
    }
}

public struct Wheel: View {
    public let label: String
    @Binding public var value: Double
    public let isBipolar: Bool
    public var springReturn: Bool
    public var accent: Color?
    public var width: CGFloat

    @Environment(\.instrumentTheme) private var theme

    public init(
        label: String,
        value: Binding<Double>,
        isBipolar: Bool,
        springReturn: Bool = false,
        accent: Color? = nil,
        width: CGFloat = 74
    ) {
        self.label = label
        self._value = value
        self.isBipolar = isBipolar
        self.springReturn = springReturn
        self.accent = accent
        self.width = width
    }

    public var body: some View {
        let s = theme.surface
        let activeAccent = accent ?? s.primaryAccent
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 8.5, weight: .bold, design: s.headerFontDesign))
                .tracking(0.5)
                .foregroundStyle(s.primaryText.opacity(0.75))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            GeometryReader { geo in
                let norm01 = isBipolar ? (0.5 * (max(-1.0, min(1.0, value)) + 1.0)) : max(0.0, min(1.0, value))
                let thumbW: CGFloat = 11
                let usableW = max(1, geo.size.width - thumbW - 4)
                let thumbX = 2 + CGFloat(norm01) * usableW

                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.75))

                    if isBipolar {
                        let midX = geo.size.width * 0.5
                        let curX = thumbX + thumbW * 0.5
                        Rectangle()
                            .fill(activeAccent.opacity(0.42))
                            .frame(width: abs(curX - midX), height: geo.size.height - 4)
                            .offset(x: min(midX, curX))

                        Rectangle()
                            .fill(s.primaryAccent.opacity(0.45))
                            .frame(width: 1, height: geo.size.height - 2)
                            .offset(x: midX)
                    } else {
                        Capsule()
                            .fill(activeAccent.opacity(0.38))
                            .frame(width: max(4, thumbX + thumbW * 0.5), height: geo.size.height - 4)
                            .padding(.leading, 2)
                    }

                    RoundedRectangle(cornerRadius: 3)
                        .fill(
                            LinearGradient(
                                colors: [s.pedalActiveTop, s.pedalActiveMid, s.pedalActiveBottom],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: thumbW, height: geo.size.height - 3)
                        .shadow(color: .black.opacity(0.6), radius: 1.5, x: 0, y: 1)
                        .offset(x: thumbX)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            let u = max(0.0, min(1.0, Double(g.location.x / max(1.0, geo.size.width))))
                            value = isBipolar ? (2.0 * u - 1.0) : u
                        }
                        .onEnded { _ in
                            if springReturn {
                                value = 0.0
                            }
                        }
                )
                .onTapGesture(count: 2) {
                    value = 0.0
                }
            }
            .frame(width: width, height: 15)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(s.recessedWell, in: Capsule())
        .overlay(Capsule().strokeBorder(s.borderHairline, lineWidth: 0.7))
    }
}

// MARK: - Compact Signal / Gain-Reduction Meter

public struct SignalMeter: View {
    public let value: Double
    public var isBipolar: Bool
    public var accent: Color?

    @Environment(\.instrumentTheme) private var theme

    public init(value: Double, isBipolar: Bool = false, accent: Color? = nil) {
        self.value = value
        self.isBipolar = isBipolar
        self.accent = accent
    }

    public var body: some View {
        let s = theme.surface
        let barColor = accent ?? s.primaryAccent
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(s.recessedWell)
                if isBipolar {
                    let mid = geo.size.width * 0.5
                    let span = CGFloat(max(-1.0, min(1.0, value))) * mid
                    Rectangle()
                        .fill(barColor)
                        .frame(width: max(1.5, abs(span)), height: geo.size.height - 4)
                        .offset(x: span >= 0 ? mid : (mid + span))
                    Rectangle()
                        .fill(s.primaryAccent.opacity(0.5))
                        .frame(width: 1, height: geo.size.height)
                        .offset(x: mid)
                } else {
                    let w = CGFloat(max(0.0, min(1.0, value))) * (geo.size.width - 4)
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(2, w), height: geo.size.height - 4)
                        .padding(.leading, 2)
                }
            }
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.6))
        }
    }
}
