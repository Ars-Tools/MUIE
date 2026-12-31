//
//  Style.swift
//  MUIE.Style — SwiftUI Theme Protocol, Value Scaling & Abstract Parameter Slot Contract
//

import Foundation
import Observation
import SwiftUI

// MARK: - Semantic Accent & Instrument Surface Styling

public enum AccentRole: Sendable, Hashable {
    case primary
    case secondary
    case tertiary
    case neutral
}

public struct SurfaceStyle: Sendable {
    public var canvasBackground: Color
    public var panelTop: Color
    public var panelBottom: Color
    public var recessedWell: Color

    public var primaryText: Color
    public var secondaryText: Color

    public var primaryAccent: Color
    public var secondaryAccent: Color
    public var tertiaryAccent: Color
    public var highlightBright: Color

    public var borderHairline: Color
    public var specularHighlight: Color

    public var knobOuterTop: Color
    public var knobOuterBottom: Color
    public var knobCapTop: Color
    public var knobCapBottom: Color
    public var knobCapRim: Color
    public var knobPointer: Color

    public var pedalActiveTop: Color
    public var pedalActiveMid: Color
    public var pedalActiveBottom: Color
    public var pedalIdleTop: Color
    public var pedalIdleBottom: Color

    public var keybedFeltRail: Color
    public var cabinetCheekTop: Color
    public var cabinetCheekBottom: Color

    public var panelCornerRadius: CGFloat
    public var controlCornerRadius: CGFloat
    public var headerFontDesign: Font.Design
    public var labelFontDesign: Font.Design
    public var readoutFontDesign: Font.Design

    public init(
        canvasBackground: Color,
        panelTop: Color,
        panelBottom: Color,
        recessedWell: Color,
        primaryText: Color,
        secondaryText: Color,
        primaryAccent: Color,
        secondaryAccent: Color,
        tertiaryAccent: Color,
        highlightBright: Color,
        borderHairline: Color,
        specularHighlight: Color,
        knobOuterTop: Color,
        knobOuterBottom: Color,
        knobCapTop: Color,
        knobCapBottom: Color,
        knobCapRim: Color,
        knobPointer: Color,
        pedalActiveTop: Color,
        pedalActiveMid: Color,
        pedalActiveBottom: Color,
        pedalIdleTop: Color,
        pedalIdleBottom: Color,
        keybedFeltRail: Color = Color(red: 0.50, green: 0.08, blue: 0.11),
        cabinetCheekTop: Color = Color(red: 0.18, green: 0.19, blue: 0.22),
        cabinetCheekBottom: Color = Color(red: 0.08, green: 0.09, blue: 0.11),
        panelCornerRadius: CGFloat = 8,
        controlCornerRadius: CGFloat = 5,
        headerFontDesign: Font.Design = .rounded,
        labelFontDesign: Font.Design = .rounded,
        readoutFontDesign: Font.Design = .monospaced
    ) {
        self.canvasBackground = canvasBackground
        self.panelTop = panelTop
        self.panelBottom = panelBottom
        self.recessedWell = recessedWell
        self.primaryText = primaryText
        self.secondaryText = secondaryText
        self.primaryAccent = primaryAccent
        self.secondaryAccent = secondaryAccent
        self.tertiaryAccent = tertiaryAccent
        self.highlightBright = highlightBright
        self.borderHairline = borderHairline
        self.specularHighlight = specularHighlight
        self.knobOuterTop = knobOuterTop
        self.knobOuterBottom = knobOuterBottom
        self.knobCapTop = knobCapTop
        self.knobCapBottom = knobCapBottom
        self.knobCapRim = knobCapRim
        self.knobPointer = knobPointer
        self.pedalActiveTop = pedalActiveTop
        self.pedalActiveMid = pedalActiveMid
        self.pedalActiveBottom = pedalActiveBottom
        self.pedalIdleTop = pedalIdleTop
        self.pedalIdleBottom = pedalIdleBottom
        self.keybedFeltRail = keybedFeltRail
        self.cabinetCheekTop = cabinetCheekTop
        self.cabinetCheekBottom = cabinetCheekBottom
        self.panelCornerRadius = panelCornerRadius
        self.controlCornerRadius = controlCornerRadius
        self.headerFontDesign = headerFontDesign
        self.labelFontDesign = labelFontDesign
        self.readoutFontDesign = readoutFontDesign
    }

    public func color(for role: AccentRole) -> Color {
        switch role {
        case .primary:   return primaryAccent
        case .secondary: return secondaryAccent
        case .tertiary:  return tertiaryAccent
        case .neutral:   return primaryText.opacity(0.65)
        }
    }
}

public protocol Theme: Sendable {
    var id: String { get }
    var surface: SurfaceStyle { get }
}

public struct StudioDarkTheme: Theme {
    public let id = "studio.dark"
    public let surface: SurfaceStyle

    public init() {
        self.surface = SurfaceStyle(
            canvasBackground: Color(red: 0.06, green: 0.065, blue: 0.075),
            panelTop: Color(red: 0.12, green: 0.13, blue: 0.15),
            panelBottom: Color(red: 0.08, green: 0.085, blue: 0.10),
            recessedWell: Color(red: 0.035, green: 0.04, blue: 0.05),
            primaryText: Color(red: 0.93, green: 0.94, blue: 0.96),
            secondaryText: Color(red: 0.64, green: 0.67, blue: 0.72),
            primaryAccent: Color(red: 0.32, green: 0.78, blue: 0.98),
            secondaryAccent: Color(red: 0.42, green: 0.86, blue: 0.68),
            tertiaryAccent: Color(red: 0.96, green: 0.62, blue: 0.28),
            highlightBright: Color(red: 0.72, green: 0.92, blue: 1.00),
            borderHairline: Color.white.opacity(0.14),
            specularHighlight: Color.white.opacity(0.06),
            knobOuterTop: Color(white: 0.26),
            knobOuterBottom: Color(white: 0.07),
            knobCapTop: Color(red: 0.19, green: 0.21, blue: 0.25),
            knobCapBottom: Color(red: 0.10, green: 0.11, blue: 0.13),
            knobCapRim: Color.white.opacity(0.22),
            knobPointer: Color(red: 0.78, green: 0.94, blue: 1.00),
            pedalActiveTop: Color(red: 0.55, green: 0.88, blue: 1.00),
            pedalActiveMid: Color(red: 0.28, green: 0.72, blue: 0.94),
            pedalActiveBottom: Color(red: 0.14, green: 0.44, blue: 0.62),
            pedalIdleTop: Color(white: 0.28),
            pedalIdleBottom: Color(white: 0.14)
        )
    }
}

private struct InstrumentThemeEnvironmentKey: EnvironmentKey {
    static let defaultValue: any Theme = StudioDarkTheme()
}

public extension EnvironmentValues {
    var instrumentTheme: any Theme {
        get { self[InstrumentThemeEnvironmentKey.self] }
        set { self[InstrumentThemeEnvironmentKey.self] = newValue }
    }
}

public extension View {
    func instrumentTheme(_ theme: some Theme) -> some View {
        environment(\.instrumentTheme, theme)
    }
}

// MARK: - Normalized <-> Engineering / SI Value Scaling

public enum ValueMapping: Sendable, Equatable {
    case linear(ClosedRange<Double>)
    case logarithmic(ClosedRange<Double>)
    case power(ClosedRange<Double>, exponent: Double)

    public var bounds: ClosedRange<Double> {
        switch self {
        case .linear(let r), .logarithmic(let r), .power(let r, _):
            return r
        }
    }

    public func toNormalized(_ value: Double) -> Double {
        let r = bounds
        guard !value.isNaN else { return 0.0 }
        let clamped = max(r.lowerBound, min(r.upperBound, value))
        let span = r.upperBound - r.lowerBound
        guard span > 1.0e-12 else { return 0.0 }

        switch self {
        case .linear:
            return (clamped - r.lowerBound) / span
        case .logarithmic:
            let lo = max(1.0e-9, r.lowerBound)
            let hi = max(lo * 1.0001, r.upperBound)
            let v = max(lo, min(hi, clamped))
            return log(v / lo) / log(hi / lo)
        case .power(_, let exp):
            let u = (clamped - r.lowerBound) / span
            return pow(u, 1.0 / max(0.05, exp))
        }
    }

    public func fromNormalized(_ normalized: Double) -> Double {
        let r = bounds
        guard !normalized.isNaN else { return r.lowerBound }
        let u = max(0.0, min(1.0, normalized))
        let span = r.upperBound - r.lowerBound

        switch self {
        case .linear:
            return r.lowerBound + u * span
        case .logarithmic:
            let lo = max(1.0e-9, r.lowerBound)
            let hi = max(lo * 1.0001, r.upperBound)
            return lo * pow(hi / lo, u)
        case .power(_, let exp):
            return r.lowerBound + pow(u, max(0.05, exp)) * span
        }
    }
}

// MARK: - SI / Greek-Safe ASCII Uppercasing

public extension String {
    /// Uppercases ASCII letters (`a`–`z` -> `A`–`Z`) while preserving SI/Greek symbols (`μ`, `ρ`, `β`, `Ω`).
    var asciiUppercased: String {
        var result = String()
        result.reserveCapacity(utf8.count)
        for scalar in unicodeScalars {
            if scalar.value >= 0x61 && scalar.value <= 0x7A,
               let upper = UnicodeScalar(scalar.value - 0x20) {
                result.unicodeScalars.append(upper)
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}

// MARK: - Abstract Parameter Slot Protocol & Standalone ValueSlot

/// AudioToolbox-independent UI binding contract for continuous synth/effect parameters.
/// Concrete AUv3 `AUParameterStore` / `AUParameterSlot` implementations live in `MUTE.ASP` / `AUv3`.
@MainActor
public protocol ParameterSlot: AnyObject {
    var identifier: String { get }
    var displayName: String { get }
    var unitName: String { get }
    var range: ClosedRange<Double> { get }
    var mapping: ValueMapping { get }
    var defaultValue: Double { get }
    var currentValue: Double { get }

    func setValue(_ newValue: Double)
    func beginTouch()
    func endTouch()
    func formattedString() -> String
}

extension ParameterSlot {
    @MainActor
    public var mapping: ValueMapping { .linear(range) }

    @MainActor
    public func binding() -> Binding<Double> {
        Binding(
            get: { self.currentValue },
            set: { self.setValue($0) }
        )
    }
}

/// Pure SwiftUI observable parameter slot for standalone previews, tests, or non-AUv3 view models.
@Observable
@MainActor
public final class ValueSlot: ParameterSlot {
    public let identifier: String
    public let displayName: String
    public let unitName: String
    public let range: ClosedRange<Double>
    public let mapping: ValueMapping
    public let defaultValue: Double
    public private(set) var currentValue: Double

    public init(
        identifier: String = "param",
        displayName: String = "Parameter",
        unitName: String = "",
        range: ClosedRange<Double> = 0.0...1.0,
        defaultValue: Double = 0.0
    ) {
        self.identifier = identifier
        self.displayName = displayName
        self.unitName = unitName
        self.range = range
        self.mapping = .linear(range)
        let clamped = max(range.lowerBound, min(range.upperBound, defaultValue))
        self.defaultValue = clamped
        self.currentValue = clamped
    }

    public init(
        identifier: String = "param",
        displayName: String = "Parameter",
        unitName: String = "",
        mapping: ValueMapping,
        defaultValue: Double
    ) {
        let bounds = mapping.bounds
        self.identifier = identifier
        self.displayName = displayName
        self.unitName = unitName
        self.range = bounds
        self.mapping = mapping
        let clamped = max(bounds.lowerBound, min(bounds.upperBound, defaultValue))
        self.defaultValue = clamped
        self.currentValue = clamped
    }

    public func setValue(_ newValue: Double) {
        guard !newValue.isNaN else { return }
        currentValue = max(range.lowerBound, min(range.upperBound, newValue))
    }

    public func beginTouch() {}
    public func endTouch() {}

    public func formattedString() -> String {
        unitName.isEmpty
            ? String(format: "%.2f", currentValue)
            : String(format: "%.2f %@", currentValue, unitName)
    }
}
