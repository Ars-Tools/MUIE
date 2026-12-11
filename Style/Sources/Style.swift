//
//  Style.swift
//  MUIE.Style — SwiftUI Theme Protocol, Value Scaling & AUParameterTree Extensions
//

import AudioToolbox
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
        let clamped = max(r.lowerBound, min(r.upperBound, value))
        let span = r.upperBound - r.lowerBound
        guard span > 1.0e-12 else { return 0.0 }

        switch self {
        case .linear:
            return (clamped - r.lowerBound) / span
        case .logarithmic:
            let lo = max(1.0e-9, r.lowerBound)
            let hi = max(lo * 1.0001, r.upperBound)
            let v = max(lo, min(hi, value))
            return log(v / lo) / log(hi / lo)
        case .power(_, let exp):
            let u = (clamped - r.lowerBound) / span
            return pow(u, 1.0 / max(0.05, exp))
        }
    }

    public func fromNormalized(_ normalized: Double) -> Double {
        let r = bounds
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

// MARK: - AUParameterTree Master-Value SwiftUI Binding Store

@Observable
@MainActor
public final class AUParameterSlot {
    public let address: AUParameterAddress
    public let identifier: String
    public let displayName: String
    public let unitName: String
    public let range: ClosedRange<Double>
    public let defaultValue: Double

    public private(set) var currentValue: Double

    @ObservationIgnored fileprivate weak var auParameter: AUParameter?
    @ObservationIgnored fileprivate weak var parentStore: AUParameterStore?

    internal init(parameter: AUParameter, store: AUParameterStore, defaultValue: Double? = nil) {
        self.auParameter = parameter
        self.parentStore = store
        self.address = parameter.address
        self.identifier = parameter.identifier
        self.displayName = parameter.displayName
        self.unitName = parameter.unitName ?? ""
        let lo = Double(parameter.minValue)
        let hi = max(lo, Double(parameter.maxValue))
        self.range = lo...hi
        let initial = Double(parameter.value)
        self.defaultValue = defaultValue ?? initial
        self.currentValue = initial
    }

    public init(
        address: AUParameterAddress = 0,
        identifier: String = "param",
        displayName: String = "Parameter",
        unitName: String = "",
        range: ClosedRange<Double> = 0.0...1.0,
        defaultValue: Double = 0.0
    ) {
        self.auParameter = nil
        self.parentStore = nil
        self.address = address
        self.identifier = identifier
        self.displayName = displayName
        self.unitName = unitName
        self.range = range
        self.defaultValue = defaultValue
        self.currentValue = defaultValue
    }

    fileprivate func receiveObservedValue(_ val: AUValue) {
        let v = max(range.lowerBound, min(range.upperBound, Double(val)))
        if abs(currentValue - v) > 1.0e-7 {
            currentValue = v
        }
    }

    public func setValue(_ newValue: Double, eventType: AUParameterAutomationEventType = .value) {
        let clamped = max(range.lowerBound, min(range.upperBound, newValue))
        currentValue = clamped
        guard let param = auParameter else { return }
        if let tok = parentStore?.observerToken {
            param.setValue(AUValue(clamped), originator: tok, atHostTime: 0, eventType: eventType)
        } else {
            param.value = AUValue(clamped)
        }
    }

    public func beginTouch() {
        guard let param = auParameter, let tok = parentStore?.observerToken else { return }
        param.setValue(param.value, originator: tok, atHostTime: 0, eventType: .touch)
    }

    public func endTouch() {
        guard let param = auParameter, let tok = parentStore?.observerToken else { return }
        param.setValue(param.value, originator: tok, atHostTime: 0, eventType: .release)
    }

    public func binding() -> Binding<Double> {
        Binding(
            get: { self.currentValue },
            set: { self.setValue($0, eventType: .value) }
        )
    }

    public func formattedString() -> String {
        if let param = auParameter {
            var v = AUValue(currentValue)
            return param.string(fromValue: &v)
        }
        return unitName.isEmpty
            ? String(format: "%.2f", currentValue)
            : String(format: "%.2f %@", currentValue, unitName)
    }
}

@Observable
@MainActor
public final class AUParameterStore {
    @ObservationIgnored private nonisolated(unsafe) weak var parameterTree: AUParameterTree?
    @ObservationIgnored fileprivate nonisolated(unsafe) var observerToken: AUParameterObserverToken?
    @ObservationIgnored private var slots: [AUParameterAddress: AUParameterSlot] = [:]

    public init(parameterTree: AUParameterTree? = nil) {
        if let tree = parameterTree {
            attach(parameterTree: tree)
        }
    }

    deinit {
        if let tree = parameterTree, let tok = observerToken {
            tree.removeParameterObserver(tok)
        }
    }

    private nonisolated static func installTreeObserver(
        on tree: AUParameterTree,
        handler: @escaping @Sendable (AUParameterAddress, AUValue) -> Void
    ) -> AUParameterObserverToken {
        tree.token(byAddingParameterObserver: { address, newValue in
            handler(address, newValue)
        })
    }

    public func attach(parameterTree newTree: AUParameterTree?) {
        if let oldTree = parameterTree, let tok = observerToken {
            oldTree.removeParameterObserver(tok)
            observerToken = nil
        }
        self.parameterTree = newTree
        self.slots.removeAll()

        guard let tree = newTree else { return }
        observerToken = Self.installTreeObserver(on: tree) { [weak self] address, newValue in
            Task { @MainActor [weak self] in
                self?.slots[address]?.receiveObservedValue(newValue)
            }
        }
    }

    public func slot(forAddress address: AUParameterAddress, defaultValue: Double? = nil) -> AUParameterSlot {
        if let existing = slots[address] {
            return existing
        }
        let created: AUParameterSlot
        if let tree = parameterTree, let param = tree.parameter(withAddress: address) {
            created = AUParameterSlot(parameter: param, store: self, defaultValue: defaultValue)
        } else {
            created = AUParameterSlot(address: address, defaultValue: defaultValue ?? 0.0)
        }
        slots[address] = created
        return created
    }

    public func binding(forAddress address: AUParameterAddress, defaultValue: Double? = nil) -> Binding<Double> {
        slot(forAddress: address, defaultValue: defaultValue).binding()
    }

    public func syncAllFromTree() {
        guard let tree = parameterTree else { return }
        for (addr, slot) in slots {
            if let param = tree.parameter(withAddress: addr) {
                slot.receiveObservedValue(param.value)
            }
        }
    }
}
