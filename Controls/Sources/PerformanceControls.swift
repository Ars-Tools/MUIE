//
//  PerformanceControls.swift
//  MUIE.Controls — Themeable Tab/Push Buttons, Menu Labels, Pedals, Wheels & Signal Meters
//

import Style
import SwiftUI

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
        .touchHitSlop(vertical: 10)
        .instrumentFocusRing(cornerRadius: s.controlCornerRadius, accent: activeAccent)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
        .touchHitSlop(vertical: 10)
        .instrumentFocusRing(cornerRadius: s.controlCornerRadius, accent: activeAccent)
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
    public var onBeginEdit: (() -> Void)?
    public var onEndEdit: (() -> Void)?

    @Environment(\.instrumentTheme) private var theme
    @State private var dragStart: Double?

    public init(
        name: String,
        value: Binding<Double>,
        isToggleOnly: Bool = false,
        showValueAlways: Bool = false,
        compact: Bool = false,
        onBeginEdit: (() -> Void)? = nil,
        onEndEdit: (() -> Void)? = nil
    ) {
        self.name = name
        self._value = value
        self.isToggleOnly = isToggleOnly
        self.showValueAlways = showValueAlways
        self.compact = compact
        self.onBeginEdit = onBeginEdit
        self.onEndEdit = onEndEdit
    }

    public var body: some View {
        let s = theme.surface
        let clampedValue = value.isNaN ? 0.0 : min(1.0, max(0.0, value))
        let pillWidth: CGFloat = compact
            ? (showValueAlways ? 33 : 26)
            : (showValueAlways ? 38 : 32)
        HStack(spacing: compact ? 4 : 5) {
            Text(name.asciiUppercased)
                .font(.system(size: compact ? 8.0 : 8.5, weight: .bold, design: s.headerFontDesign))
                .tracking(compact ? 0.35 : 0.6)
                .foregroundStyle(clampedValue > 0.05 ? s.highlightBright : s.primaryText.opacity(0.58))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            ZStack {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: clampedValue > 0.05
                                ? [s.pedalActiveTop, s.pedalActiveMid, s.pedalActiveBottom]
                                : [s.pedalIdleTop, s.pedalIdleBottom],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: pillWidth, height: 15)
                    .scaleEffect(y: 1.0 - 0.14 * clampedValue)
                    .shadow(color: clampedValue > 0.05 ? s.primaryAccent.opacity(0.55) : .black.opacity(0.5), radius: 3, y: 1)

                if !isToggleOnly && (showValueAlways || (clampedValue > 0.02 && clampedValue < 0.98)) {
                    Text(String(format: "%.0f%%", clampedValue * 100))
                        .font(.system(size: compact ? 7.0 : 7.5, weight: .bold, design: s.readoutFontDesign))
                        .foregroundStyle(clampedValue > 0.05 ? .black : s.primaryText.opacity(0.85))
                }
            }
            .touchHitSlop(vertical: 12)
            .onTapGesture {
                onBeginEdit?()
                value = (clampedValue > 0.3) ? 0.0 : 1.0
                onEndEdit?()
            }
            .gesture(
                DragGesture(minimumDistance: 2.5)
                    .onChanged { g in
                        guard !isToggleOnly else { return }
                        if dragStart == nil {
                            dragStart = clampedValue
                            onBeginEdit?()
                        }
                        if let st = dragStart {
                            value = max(0.0, min(1.0, st + Double(-g.translation.height / 45.0)))
                        }
                    }
                    .onEnded { _ in
                        if dragStart != nil {
                            dragStart = nil
                            onEndEdit?()
                        }
                    }
            )
        }
        .padding(.horizontal, compact ? 5.5 : 7)
        .padding(.vertical, 3)
        .background(s.recessedWell, in: Capsule())
        .overlay(Capsule().strokeBorder(s.borderHairline, lineWidth: 0.7))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name.isEmpty ? "Pedal" : name)
        .accessibilityValue(isToggleOnly ? (clampedValue >= 0.5 ? "On" : "Off") : String(format: "%.0f%%", clampedValue * 100))
        .accessibilityAdjustableAction { direction in
            onBeginEdit?()
            if isToggleOnly {
                value = (direction == .increment) ? 1.0 : 0.0
            } else {
                value = min(1.0, max(0.0, clampedValue + ((direction == .increment) ? 0.1 : -0.1)))
            }
            onEndEdit?()
        }
    }
}

public struct Wheel: View {
    public let label: String
    @Binding public var value: Double
    public let isBipolar: Bool
    public var springReturn: Bool
    public var accent: Color?
    public var width: CGFloat
    public var onBeginEdit: (() -> Void)?
    public var onEndEdit: (() -> Void)?

    @Environment(\.instrumentTheme) private var theme
    @State private var isDragging = false

    public init(
        label: String,
        value: Binding<Double>,
        isBipolar: Bool,
        springReturn: Bool = false,
        accent: Color? = nil,
        width: CGFloat = 74,
        onBeginEdit: (() -> Void)? = nil,
        onEndEdit: (() -> Void)? = nil
    ) {
        self.label = label
        self._value = value
        self.isBipolar = isBipolar
        self.springReturn = springReturn
        self.accent = accent
        self.width = width
        self.onBeginEdit = onBeginEdit
        self.onEndEdit = onEndEdit
    }

    /// Maps horizontal pointer `x` within `totalWidth` onto `[0.0, 1.0]` aligned 1:1 with the thumb center.
    nonisolated public static func normalizedThumbPosition(
        forLocationX locationX: CGFloat,
        totalWidth: CGFloat,
        thumbWidth: CGFloat = 11,
        edgeInset: CGFloat = 2
    ) -> Double {
        let usableW = max(1.0, totalWidth - thumbWidth - edgeInset * 2.0)
        let originX = edgeInset + thumbWidth * 0.5
        let raw = Double((locationX - originX) / usableW)
        guard !raw.isNaN else { return 0.0 }
        return min(1.0, max(0.0, raw))
    }

    public var body: some View {
        let s = theme.surface
        let activeAccent = accent ?? s.primaryAccent
        let safeVal = value.isNaN ? 0.0 : value
        let clampedVal = isBipolar ? max(-1.0, min(1.0, safeVal)) : max(0.0, min(1.0, safeVal))
        HStack(spacing: 5) {
            Text(label.asciiUppercased)
                .font(.system(size: 8.5, weight: .bold, design: s.headerFontDesign))
                .tracking(0.5)
                .foregroundStyle(s.primaryText.opacity(0.75))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            GeometryReader { geo in
                let norm01 = isBipolar ? (0.5 * (clampedVal + 1.0)) : clampedVal
                let thumbW: CGFloat = 11
                let edgeInset: CGFloat = 2
                let usableW = max(1, geo.size.width - thumbW - edgeInset * 2)
                let thumbX = edgeInset + CGFloat(norm01) * usableW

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
                            .padding(.leading, edgeInset)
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
                .touchHitSlop(vertical: 12)
                .onTapGesture(count: 2) {
                    onBeginEdit?()
                    value = 0.0
                    onEndEdit?()
                }
                .gesture(
                    DragGesture(minimumDistance: 2.5)
                        .onChanged { g in
                            if !isDragging {
                                isDragging = true
                                onBeginEdit?()
                            }
                            let u = Self.normalizedThumbPosition(
                                forLocationX: g.location.x,
                                totalWidth: geo.size.width,
                                thumbWidth: thumbW,
                                edgeInset: edgeInset
                            )
                            value = isBipolar ? (2.0 * u - 1.0) : u
                        }
                        .onEnded { _ in
                            if isDragging {
                                isDragging = false
                                if springReturn {
                                    value = 0.0
                                }
                                onEndEdit?()
                            }
                        }
                )
            }
            .frame(width: width, height: 15)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(s.recessedWell, in: Capsule())
        .overlay(Capsule().strokeBorder(s.borderHairline, lineWidth: 0.7))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.isEmpty ? "Wheel" : label)
        .accessibilityValue(String(format: isBipolar ? "%+.0f%%" : "%.0f%%", clampedVal * 100))
        .accessibilityAdjustableAction { direction in
            onBeginEdit?()
            let delta = ((direction == .increment) ? 0.1 : -0.1) * (isBipolar ? 2.0 : 1.0)
            let lo = isBipolar ? -1.0 : 0.0
            value = min(1.0, max(lo, clampedVal + delta))
            onEndEdit?()
        }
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
        let safeVal = value.isNaN ? 0.0 : value
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(s.recessedWell)
                if isBipolar {
                    let mid = geo.size.width * 0.5
                    let span = CGFloat(max(-1.0, min(1.0, safeVal))) * mid
                    Rectangle()
                        .fill(barColor)
                        .frame(width: max(1.5, abs(span)), height: geo.size.height - 4)
                        .offset(x: span >= 0 ? mid : (mid + span))
                    Rectangle()
                        .fill(s.primaryAccent.opacity(0.5))
                        .frame(width: 1, height: geo.size.height)
                        .offset(x: mid)
                } else {
                    let w = CGFloat(max(0.0, min(1.0, safeVal))) * (geo.size.width - 4)
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(2, w), height: geo.size.height - 4)
                        .padding(.leading, 2)
                }
            }
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.6))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Signal level")
        .accessibilityValue(String(format: isBipolar ? "%+.0f%%" : "%.0f%%", safeVal * 100))
    }
}
