//
//  ModulationMatrix.swift
//  MUIE.Panels — Vanilla Instrument-Agnostic MIDI Modulation Matrix & Learn Controls
//

import Controls
import Style
import SwiftUI
import WSP

// MARK: - MIDI Source Menu Choices (Featured + 128 CCs in 8 Banks of 16)

public struct MIDISourceChoicesView: View {
    public let onPick: (MIDIModulationSource) -> Void

    public init(onPick: @escaping (MIDIModulationSource) -> Void) {
        self.onPick = onPick
    }

    public var body: some View {
        Section("Performance Controllers") {
            ForEach(MIDIModulationSource.featuredSources, id: \.rawCode) { src in
                Button(src.displayName) { onPick(src) }
            }
        }
        Section("All MIDI CC (0–127)") {
            ForEach(0..<8, id: \.self) { bank in
                let lo = bank * 16
                let hi = lo + 15
                Menu("CC \(lo)–\(hi)") {
                    ForEach(lo...hi, id: \.self) { ccInt in
                        let src = MIDIModulationSource.cc(UInt8(ccInt))
                        Button(src.displayName) { onPick(src) }
                    }
                }
            }
        }
    }
}

// MARK: - Compact Parameter MIDI Mapping Badge (`MIDI` / `CC?` / `CC N` + Individual Unbind)

public struct MIDIMapBindingItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let shortLabel: String
    public let detailLabel: String

    public init(id: UUID, shortLabel: String, detailLabel: String) {
        self.id = id
        self.shortLabel = shortLabel
        self.detailLabel = detailLabel
    }
}

public struct MIDIMapBadge: View {
    public let count: Int
    public let destinationName: String
    public var bindings: [MIDIMapBindingItem]
    public var isLearning: Bool
    public var canLearnMore: Bool
    public var accentRole: AccentRole
    public let onOpenMappings: () -> Void
    public let onStartLearn: () -> Void
    public var onCancelLearn: () -> Void
    public var onUnbind: (UUID) -> Void

    @Environment(\.instrumentTheme) private var theme

    public init(
        count: Int,
        destinationName: String,
        bindings: [MIDIMapBindingItem] = [],
        isLearning: Bool = false,
        canLearnMore: Bool = true,
        accentRole: AccentRole = .secondary,
        onOpenMappings: @escaping () -> Void,
        onStartLearn: @escaping () -> Void,
        onCancelLearn: @escaping () -> Void = {},
        onUnbind: @escaping (UUID) -> Void = { _ in }
    ) {
        self.count = count
        self.destinationName = destinationName
        self.bindings = bindings
        self.isLearning = isLearning
        self.canLearnMore = canLearnMore
        self.accentRole = accentRole
        self.onOpenMappings = onOpenMappings
        self.onStartLearn = onStartLearn
        self.onCancelLearn = onCancelLearn
        self.onUnbind = onUnbind
    }

    private var effectiveCount: Int {
        max(count, bindings.count)
    }

    private var badgeText: String {
        if isLearning {
            return "CC?"
        }
        if bindings.count == 1 {
            return bindings[0].shortLabel
        }
        if bindings.count > 1 {
            return "\(bindings[0].shortLabel) +\(bindings.count - 1)"
        }
        return effectiveCount == 0 ? "MIDI" : "MIDI · \(effectiveCount)"
    }

    private var badgeIcon: String {
        if isLearning {
            return "antenna.radiowaves.left.and.right"
        }
        return effectiveCount == 0 ? "plus.circle" : "cable.connector"
    }

    @ViewBuilder
    private func pillLabel(tint: Color, highlighted: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: badgeIcon)
            Text(badgeText)
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(highlighted ? theme.surface.highlightBright : tint)
        .padding(.horizontal, 7)
        .frame(height: 23)
        .background(
            (highlighted ? theme.surface.highlightBright : tint).opacity(highlighted ? 0.22 : 0.10),
            in: Capsule()
        )
        .overlay {
            if highlighted {
                Capsule().strokeBorder(theme.surface.highlightBright, lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
    }

    public var body: some View {
        let s = theme.surface
        let tint = s.color(for: accentRole)
        if isLearning {
            Button(action: onCancelLearn) {
                pillLabel(tint: tint, highlighted: true)
            }
            .buttonStyle(.plain)
            .help("Waiting for a MIDI CC message for \(destinationName). Click to cancel.")
            .accessibilityLabel("Cancel MIDI CC learn for \(destinationName)")
        } else if effectiveCount == 0 {
            Button {
                if canLearnMore {
                    onStartLearn()
                } else {
                    onOpenMappings()
                }
            } label: {
                pillLabel(tint: tint, highlighted: false)
            }
            .buttonStyle(.plain)
            .help("Click to wait for a MIDI CC and bind it to \(destinationName)")
            .accessibilityLabel("Learn MIDI CC for \(destinationName)")
            .contextMenu {
                Button("Learn MIDI CC", action: onStartLearn)
                    .disabled(!canLearnMore)
                Button("Edit Mappings…", action: onOpenMappings)
            }
        } else {
            Menu {
                Button {
                    onStartLearn()
                } label: {
                    Label("Learn Another CC…", systemImage: "antenna.radiowaves.left.and.right")
                }
                .disabled(!canLearnMore)

                if !bindings.isEmpty {
                    Section("Assigned Controllers") {
                        ForEach(bindings) { item in
                            Button(role: .destructive) {
                                onUnbind(item.id)
                            } label: {
                                Label("Unbind \(item.detailLabel)", systemImage: "minus.circle")
                            }
                        }
                        if bindings.count > 1 {
                            Button(role: .destructive) {
                                for item in bindings {
                                    onUnbind(item.id)
                                }
                            } label: {
                                Label("Unbind All (\(bindings.count))", systemImage: "trash")
                            }
                        }
                    }
                }

                Divider()
                Button {
                    onOpenMappings()
                } label: {
                    Label("Edit Depth & Curve…", systemImage: "slider.horizontal.3")
                }
            } label: {
                pillLabel(tint: tint, highlighted: false)
            }
            .buttonStyle(.plain)
            .help("Manage or unbind MIDI CC mappings for \(destinationName)")
            .accessibilityLabel("MIDI mappings for \(destinationName)")
        }
    }
}

// MARK: - Generic MIDI Modulation Matrix Table (`ModulationMatrixListView`)

public struct ModulationMatrixListView<Destination: MIDIModulationDestinationDescriptor>: View {
    public let routes: [MIDIModulationRoute<Destination>]
    public var fixedDestination: Destination?
    public var learningRouteID: UUID?
    public var accentRoleForDestination: (Destination) -> AccentRole
    public let liveSourceValue: (MIDIModulationSource) -> Double
    public let onUpdateRoute: (MIDIModulationRoute<Destination>) -> Void
    public var onBeginEdit: () -> Void
    public let onToggleLearn: (UUID) -> Void
    public let onDeleteRoute: (UUID) -> Void

    @Environment(\.instrumentTheme) private var theme

    public init(
        routes: [MIDIModulationRoute<Destination>],
        fixedDestination: Destination? = nil,
        learningRouteID: UUID? = nil,
        accentRoleForDestination: @escaping (Destination) -> AccentRole = { _ in .primary },
        liveSourceValue: @escaping (MIDIModulationSource) -> Double,
        onUpdateRoute: @escaping (MIDIModulationRoute<Destination>) -> Void,
        onBeginEdit: @escaping () -> Void = {},
        onToggleLearn: @escaping (UUID) -> Void,
        onDeleteRoute: @escaping (UUID) -> Void
    ) {
        self.routes = routes
        self.fixedDestination = fixedDestination
        self.learningRouteID = learningRouteID
        self.accentRoleForDestination = accentRoleForDestination
        self.liveSourceValue = liveSourceValue
        self.onUpdateRoute = onUpdateRoute
        self.onBeginEdit = onBeginEdit
        self.onToggleLearn = onToggleLearn
        self.onDeleteRoute = onDeleteRoute
    }

    private var orderedCategoryTitles: [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        for dst in Destination.allCases where seen.insert(dst.categoryTitle).inserted {
            ordered.append(dst.categoryTitle)
        }
        return ordered
    }

    public var body: some View {
        let s = theme.surface
        let filtered = routes.filter { fixedDestination == nil || $0.destination == fixedDestination }
        let rowsContent = VStack(spacing: 6) {
            ForEach(filtered) { route in
                ModulationRouteRow(
                    route: route,
                    fixedDestination: fixedDestination != nil,
                    categoryTitles: orderedCategoryTitles,
                    isLearning: learningRouteID == route.id,
                    accentRole: accentRoleForDestination(route.destination),
                    liveValue: liveSourceValue(route.source),
                    onUpdate: onUpdateRoute,
                    onBeginEdit: onBeginEdit,
                    onToggleLearn: { onToggleLearn(route.id) },
                    onDelete: { onDeleteRoute(route.id) }
                )
            }
        }

        VStack(spacing: 9) {
            HStack(spacing: 8) {
                Text("ON").frame(width: 24)
                Text("SOURCE").frame(width: 170, alignment: .leading)
                Text("LEARN").frame(width: 50)
                Text("CURVE").frame(width: 66)
                Text("LIVE").frame(width: 50)
                Text(fixedDestination == nil ? "DESTINATION" : "CHANGE")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("DEPTH").frame(width: 142, alignment: .trailing)
                Spacer().frame(width: 22)
            }
            .padding(.horizontal, 8)
            .font(.system(size: 9, weight: .bold, design: s.readoutFontDesign))
            .foregroundStyle(s.primaryAccent)

            if filtered.isEmpty {
                Spacer()
                Text("No mappings yet")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(s.secondaryText)
                Spacer()
            } else {
                ViewThatFits(in: .vertical) {
                    rowsContent.fixedSize(horizontal: false, vertical: true)
                    ScrollView { rowsContent }
                        .scrollIndicators(.visible)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

private struct ModulationRouteRow<Destination: MIDIModulationDestinationDescriptor>: View {
    let route: MIDIModulationRoute<Destination>
    let fixedDestination: Bool
    let categoryTitles: [String]
    let isLearning: Bool
    let accentRole: AccentRole
    let liveValue: Double
    let onUpdate: (MIDIModulationRoute<Destination>) -> Void
    let onBeginEdit: () -> Void
    let onToggleLearn: () -> Void
    let onDelete: () -> Void

    @Environment(\.instrumentTheme) private var theme

    var body: some View {
        let s = theme.surface
        let accent = s.color(for: accentRole)
        let shaped = route.polarity.shape(
            rawValue: Float(liveValue),
            sourceIsBipolar: route.source.isNaturallyBipolar
        )

        HStack(spacing: 8) {
            Button {
                onBeginEdit()
                var next = route
                next.isEnabled.toggle()
                onUpdate(next)
            } label: {
                Circle()
                    .fill(route.isEnabled ? s.highlightBright : s.primaryText.opacity(0.14))
                    .frame(width: 11, height: 11)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityLabel(route.isEnabled ? "Disable mapping" : "Enable mapping")

            Menu {
                MIDISourceChoicesView { source in
                    onBeginEdit()
                    var next = route
                    next.source = source
                    if source.isNaturallyBipolar { next.polarity = .bipolar }
                    else if next.polarity == .bipolar { next.polarity = .unipolar }
                    onUpdate(next)
                }
            } label: {
                MenuLabel(route.source.displayName)
                    .frame(width: 170)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()

            PushButton(
                isLearning ? "Move…" : "Learn",
                accent: s.highlightBright,
                prominent: isLearning,
                action: onToggleLearn
            )
            .frame(width: 50)

            Button {
                onBeginEdit()
                var next = route
                let all = MIDIModulationPolarity.allCases
                let idx = all.firstIndex(of: route.polarity) ?? 0
                next.polarity = all[(idx + 1) % all.count]
                onUpdate(next)
            } label: {
                Text(route.polarity.label)
                    .font(.system(size: 9, weight: .bold, design: s.readoutFontDesign))
                    .foregroundStyle(s.primaryText.opacity(0.9))
                    .frame(width: 66, height: 24)
                    .background(s.recessedWell, in: RoundedRectangle(cornerRadius: s.controlCornerRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.controlCornerRadius)
                            .strokeBorder(s.borderHairline, lineWidth: 0.7)
                    )
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()

            SignalMeter(value: shaped, isBipolar: route.polarity == .bipolar, accent: accent)
                .frame(width: 50, height: 14)

            if fixedDestination {
                Text(route.destination.formatAmount(route.isEnabled ? shaped * route.amount : 0))
                    .font(.system(size: 10, weight: .medium, design: s.readoutFontDesign))
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Menu {
                    ForEach(categoryTitles, id: \.self) { cat in
                        Section(cat) {
                            ForEach(Array(Destination.allCases).filter { $0.categoryTitle == cat }) { dst in
                                Button(dst.displayName) {
                                    onBeginEdit()
                                    var next = route
                                    next.destination = dst
                                    next.amount = dst.defaultAmount
                                    onUpdate(next)
                                }
                            }
                        }
                    }
                } label: {
                    MenuLabel(route.destination.displayName, accent: accent)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
            }

            HStack(spacing: 6) {
                Controls.Slider(
                    value: Binding(
                        get: { route.amount },
                        set: { newAmt in
                            var next = route
                            let r = route.destination.amountRange
                            next.amount = max(r.lowerBound, min(r.upperBound, newAmt))
                            onUpdate(next)
                        }
                    ),
                    range: route.destination.amountRange,
                    defaultValue: 0.0,
                    accent: accent,
                    onBeginEdit: onBeginEdit
                )
                .frame(width: 62)

                Text(route.destination.formatAmount(route.amount))
                    .font(.system(size: 9.5, weight: .bold, design: s.readoutFontDesign))
                    .foregroundStyle(route.isEnabled ? s.primaryText : s.primaryText.opacity(0.4))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(width: 74, alignment: .trailing)
            }
            .frame(width: 142)

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(s.secondaryText)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityLabel("Remove mapping")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(route.isEnabled ? s.primaryText.opacity(0.035) : s.recessedWell)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(
                    isLearning ? s.highlightBright : accent.opacity(route.isEnabled ? 0.28 : 0.08),
                    lineWidth: isLearning ? 1.2 : 0.7
                )
        )
    }
}
