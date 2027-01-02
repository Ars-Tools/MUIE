//
//  PerformanceDeck.swift
//  MUIE.Panels — Vanilla Functional Synth / Instrument Bottom Performance Deck
//

import Controls
import Style
import SwiftUI

/// Descriptor for a continuous (`0...1`) or toggle pedal mounted in `PerformanceDeck`.
public struct PedalDescriptor: Identifiable {
    public let id: String
    public let name: String
    public let value: Binding<Double>
    public let isToggleOnly: Bool
    public let showValueAlways: Bool

    public init(
        id: String? = nil,
        name: String,
        value: Binding<Double>,
        isToggleOnly: Bool = false,
        showValueAlways: Bool = false
    ) {
        self.id = id ?? name
        self.name = name
        self.value = value
        self.isToggleOnly = isToggleOnly
        self.showValueAlways = showValueAlways
    }

    public static func toggle(id: String? = nil, name: String, isOn: Binding<Bool>) -> PedalDescriptor {
        PedalDescriptor(
            id: id ?? name,
            name: name,
            value: Binding(
                get: { isOn.wrappedValue ? 1.0 : 0.0 },
                set: { isOn.wrappedValue = ($0 >= 0.5) }
            ),
            isToggleOnly: true
        )
    }
}

/// Vanilla, unopinionated bottom performance deck providing a collapsible playable 2D keyboard,
/// pitch-bend & modulation wheels, arbitrary leading/center accessory views, and configurable pedals.
///
/// Instrument-specific cabinet/lacquer backgrounds or borders belong in the host application's own `ViewModifier`.
public struct PerformanceDeck<LeadingControls: View, CenterReadout: View>: View {
    public var midiRange: ClosedRange<Int>
    public var baseMIDI: Int
    public var selectedKeyIndex: Int?
    public var keyDownMask: [Bool]
    public var keyEnergies: [Float]
    public var cheekWidth: CGFloat
    public var keyboardHeight: CGFloat
    public var showsKeyboardSection: Bool
    public var isKeyboardExpanded: Binding<Bool>?

    @Binding public var pitchBend: Double
    public var springReturnPitchBend: Bool
    @Binding public var modWheel: Double
    public var pedals: [PedalDescriptor]

    public let onNoteOn: (Int, Double) -> Void
    public let onNoteOff: (Int) -> Void
    @ViewBuilder public let leadingControls: () -> LeadingControls
    @ViewBuilder public let centerReadout: () -> CenterReadout

    public init(
        midiRange: ClosedRange<Int> = 21...108,
        baseMIDI: Int = 21,
        selectedKeyIndex: Int? = nil,
        keyDownMask: [Bool] = [],
        keyEnergies: [Float] = [],
        cheekWidth: CGFloat = 0,
        keyboardHeight: CGFloat = 122,
        showsKeyboardSection: Bool = true,
        isKeyboardExpanded: Binding<Bool>? = nil,
        pitchBend: Binding<Double>,
        springReturnPitchBend: Bool = true,
        modWheel: Binding<Double>,
        pedals: [PedalDescriptor] = [],
        onNoteOn: @escaping (Int, Double) -> Void,
        onNoteOff: @escaping (Int) -> Void,
        @ViewBuilder leadingControls: @escaping () -> LeadingControls = { EmptyView() },
        @ViewBuilder centerReadout: @escaping () -> CenterReadout = { EmptyView() }
    ) {
        self.midiRange = midiRange
        self.baseMIDI = baseMIDI
        self.selectedKeyIndex = selectedKeyIndex
        self.keyDownMask = keyDownMask
        self.keyEnergies = keyEnergies
        self.cheekWidth = cheekWidth
        self.keyboardHeight = keyboardHeight
        self.showsKeyboardSection = showsKeyboardSection
        self.isKeyboardExpanded = isKeyboardExpanded
        self._pitchBend = pitchBend
        self.springReturnPitchBend = springReturnPitchBend
        self._modWheel = modWheel
        self.pedals = pedals
        self.onNoteOn = onNoteOn
        self.onNoteOff = onNoteOff
        self.leadingControls = leadingControls
        self.centerReadout = centerReadout
    }

    public var body: some View {
        let keysDisplayed = showsKeyboardSection && (isKeyboardExpanded?.wrappedValue ?? true)
        VStack(spacing: 0) {
            if keysDisplayed {
                Keyboard(
                    midiRange: midiRange,
                    baseMIDI: baseMIDI,
                    selectedKeyIndex: selectedKeyIndex,
                    keyDownMask: keyDownMask,
                    keyEnergies: keyEnergies,
                    cheekWidth: cheekWidth,
                    onNoteOn: onNoteOn,
                    onNoteOff: onNoteOff
                )
                .frame(height: keyboardHeight)
            }

            HStack(spacing: 8) {
                if showsKeyboardSection, let expandedBinding = isKeyboardExpanded {
                    TabButton(
                        title: "Keys",
                        isSelected: expandedBinding.wrappedValue,
                        accentRole: .secondary
                    ) {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            expandedBinding.wrappedValue.toggle()
                        }
                    }
                }

                leadingControls()

                Wheel(
                    label: "BEND",
                    value: $pitchBend,
                    isBipolar: true,
                    springReturn: springReturnPitchBend,
                    width: 64
                )

                Wheel(
                    label: "MOD",
                    value: $modWheel,
                    isBipolar: false,
                    width: 54
                )

                centerReadout()
                    .layoutPriority(-1)

                Spacer(minLength: 4)

                if !pedals.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            ForEach(pedals) { p in
                                Pedal(
                                    name: p.name,
                                    value: p.value,
                                    isToggleOnly: p.isToggleOnly,
                                    showValueAlways: p.showValueAlways
                                )
                            }
                        }
                        HStack(spacing: 4) {
                            ForEach(pedals) { p in
                                Pedal(
                                    name: p.name,
                                    value: p.value,
                                    isToggleOnly: p.isToggleOnly,
                                    showValueAlways: p.showValueAlways,
                                    compact: true
                                )
                            }
                        }
                    }
                    .lineLimit(1)
                    .layoutPriority(1)
                }
            }
            .frame(height: 24)
            .padding(.horizontal, 16)
            .padding(.vertical, 5.5)
        }
        #if os(iOS)
        .defersSystemGestures(on: .bottom)
        #endif
    }
}
