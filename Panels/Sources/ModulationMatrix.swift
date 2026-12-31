//
//  ModulationMatrix.swift
//  MUIE.Panels — Vanilla Instrument-Agnostic MIDI Modulation Matrix & Learn Controls
//

import Controls
import Style
import SwiftUI
import WSP

// MARK: - MIDI Source Menu Choices (Scoped Channel Controllers, CC 0–119, and Note Messages)

public struct MIDISourceChoicesView: View {
    public let scope: MIDIModulationSource.MessageScope?
    public let onPick: (MIDIModulationSource) -> Void

    static let ccBankRanges: [ClosedRange<UInt8>] = (0..<8).map { bank in
        let lo = UInt8(bank * 16)
        let hi = min(lo + 15, 119)
        return lo...hi
    }

    public init(
        scope: MIDIModulationSource.MessageScope? = nil,
        onPick: @escaping (MIDIModulationSource) -> Void
    ) {
        self.scope = scope
        self.onPick = onPick
    }

    @ViewBuilder
    private var ccBanksSection: some View {
        Section("All MIDI CC (0–119)") {
            ForEach(Self.ccBankRanges, id: \.lowerBound) { range in
                Menu("CC \(range.lowerBound)–\(range.upperBound)") {
                    ForEach(range, id: \.self) { cc in
                        let src = MIDIModulationSource.cc(cc)
                        Button(src.displayName) { onPick(src) }
                    }
                }
            }
        }
    }

    public var body: some View {
        switch scope {
        case .channel:
            Section("Channel Controllers") {
                ForEach(MIDIModulationSource.channelFeaturedSources, id: \.rawCode) { src in
                    Button(src.displayName) { onPick(src) }
                }
            }
            ccBanksSection
        case .note:
            Section("Note Messages") {
                ForEach(MIDIModulationSource.noteFeaturedSources, id: \.rawCode) { src in
                    Button(src.displayName) { onPick(src) }
                }
            }
        case nil:
            Section("Channel Messages") {
                ForEach(MIDIModulationSource.channelFeaturedSources, id: \.rawCode) { src in
                    Button(src.displayName) { onPick(src) }
                }
            }
            ccBanksSection
            Section("Note Messages") {
                ForEach(MIDIModulationSource.noteFeaturedSources, id: \.rawCode) { src in
                    Button(src.displayName) { onPick(src) }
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
        .touchHitSlop(horizontal: 6, vertical: 10)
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
    public var sourceScope: MIDIModulationSource.MessageScope?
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
        sourceScope: MIDIModulationSource.MessageScope? = nil,
        learningRouteID: UUID? = nil,
        accentRoleForDestination: @escaping (Destination) -> AccentRole = { _ in .primary },
        liveSourceValue: @escaping (MIDIModulationSource) -> Double,
        onUpdateRoute: @escaping (MIDIModulationRoute<Destination>) -> Void,
        onBeginEdit: @escaping () -> Void = {},
        onToggleLearn: @escaping (UUID) -> Void = { _ in },
        onDeleteRoute: @escaping (UUID) -> Void
    ) {
        self.routes = routes
        self.fixedDestination = fixedDestination
        self.sourceScope = sourceScope
        self.learningRouteID = learningRouteID
        self.accentRoleForDestination = accentRoleForDestination
        self.liveSourceValue = liveSourceValue
        self.onUpdateRoute = onUpdateRoute
        self.onBeginEdit = onBeginEdit
        self.onToggleLearn = onToggleLearn
        self.onDeleteRoute = onDeleteRoute
    }

    var filteredRoutes: [MIDIModulationRoute<Destination>] {
        routes.filter { route in
            (fixedDestination == nil || route.destination == fixedDestination)
                && (sourceScope == nil || route.source.messageScope == sourceScope)
        }
    }

    var showsLearnColumn: Bool {
        switch sourceScope {
        case .note:
            false
        case .channel, nil:
            true
        }
    }

    func showsLearnButton(for route: MIDIModulationRoute<Destination>) -> Bool {
        switch (showsLearnColumn, route.source.isNoteMessage) {
        case (true, false):
            true
        case (false, _), (true, true):
            false
        }
    }

    var emptyStateMessage: String {
        switch (fixedDestination != nil, sourceScope) {
        case (false, .channel):
            "No channel message mappings — click Add Route or choose a template."
        case (false, .note):
            "No note message mappings — click Add Route to scale parameters by velocity or key position."
        case (false, nil):
            "No mappings yet — click Add Route to create a modulation mapping."
        case (true, .channel):
            "No channel controller mappings for this parameter yet."
        case (true, .note):
            "No note message mappings for this parameter yet."
        case (true, nil):
            "No mappings for this parameter yet."
        }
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
        let filtered = filteredRoutes
        let rowsContent = VStack(spacing: 6) {
            ForEach(filtered) { route in
                ModulationRouteRow(
                    route: route,
                    fixedDestination: fixedDestination != nil,
                    sourceScope: sourceScope,
                    showsLearnColumn: showsLearnColumn,
                    showsLearnButton: showsLearnButton(for: route),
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
                if showsLearnColumn {
                    Text("LEARN").frame(width: 50)
                }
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
                Text(emptyStateMessage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(s.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity)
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
    let sourceScope: MIDIModulationSource.MessageScope?
    let showsLearnColumn: Bool
    let showsLearnButton: Bool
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
        let activeLearning = isLearning && showsLearnButton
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
            .touchHitSlop(horizontal: 8, vertical: 10)
            .instrumentFocusRing(cornerRadius: 12, accent: accent)
            .accessibilityLabel(route.isEnabled ? "Disable mapping" : "Enable mapping")

            Menu {
                MIDISourceChoicesView(scope: sourceScope) { source in
                    onBeginEdit()
                    var next = route
                    next.source = source
                    switch (source.isNaturallyBipolar, next.polarity == .bipolar) {
                    case (true, _):
                        next.polarity = .bipolar
                    case (false, true):
                        next.polarity = .unipolar
                    case (false, false):
                        break
                    }
                    onUpdate(next)
                }
            } label: {
                MenuLabel(route.source.displayName)
                    .frame(width: 170)
            }
            .buttonStyle(.plain)
            .touchHitSlop(vertical: 10)
            .instrumentFocusRing(cornerRadius: s.controlCornerRadius, accent: accent)
            .accessibilityLabel("Modulation source")
            .accessibilityValue(route.source.displayName)

            switch (showsLearnColumn, showsLearnButton) {
            case (false, _):
                EmptyView()
            case (true, false):
                Spacer().frame(width: 50)
            case (true, true):
                PushButton(
                    activeLearning ? "Move…" : "Learn",
                    accent: s.highlightBright,
                    prominent: activeLearning,
                    action: onToggleLearn
                )
                .frame(width: 50)
            }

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
            .touchHitSlop(vertical: 10)
            .instrumentFocusRing(cornerRadius: s.controlCornerRadius, accent: accent)
            .accessibilityLabel("Modulation curve")
            .accessibilityValue(route.polarity.label)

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
                .touchHitSlop(vertical: 10)
                .instrumentFocusRing(cornerRadius: s.controlCornerRadius, accent: accent)
                .accessibilityLabel("Modulation destination")
                .accessibilityValue(route.destination.displayName)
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
                .accessibilityLabel("\(route.destination.displayName) modulation depth")
                .accessibilityValue(route.destination.formatAmount(route.amount))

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
            .touchHitSlop(horizontal: 10, vertical: 10)
            .instrumentFocusRing(cornerRadius: s.controlCornerRadius, accent: accent)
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
                    activeLearning ? s.highlightBright : accent.opacity(route.isEnabled ? 0.28 : 0.08),
                    lineWidth: activeLearning ? 1.2 : 0.7
                )
        )
    }
}
