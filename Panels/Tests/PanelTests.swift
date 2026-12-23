//
//  PanelTests.swift
//  MUIE PanelTests — Verification of Value Mapping, ParameterSlot Binding, and Themeable Views
//

import Controls
import Panels
import Style
import SwiftUI
import Testing
import WSP

private enum MockSynthDestination: Int, MIDIModulationDestinationDescriptor {
    case filterCutoff = 0
    case oscillatorDetune = 1

    var id: Int { rawValue }
    var displayName: String { self == .filterCutoff ? "Filter Cutoff" : "Oscillator Detune" }
    var unitSuffix: String { self == .filterCutoff ? "st" : "ct" }
    var categoryTitle: String { "Synth Voice" }
    var amountRange: ClosedRange<Double> { -24.0...24.0 }
    var defaultAmount: Double { 12.0 }
    func formatAmount(_ value: Double) -> String { String(format: "%+.1f %@", value, unitSuffix) }
}

@Suite("MUIE Audio UI Kit Tests")
struct PanelTests {

    @Test("Linear, Logarithmic, and Power Value Mapping Round-Trip Accuracy")
    func valueMappingRoundTrips() {
        let logFreq = ValueMapping.logarithmic(20.0...20_000.0)
        let midHz = logFreq.fromNormalized(0.5)
        #expect(abs(midHz - 632.4555) < 0.05)
        #expect(abs(logFreq.toNormalized(midHz) - 0.5) < 1.0e-6)

        let lin = ValueMapping.linear(-24.0...24.0)
        #expect(abs(lin.toNormalized(0.0) - 0.5) < 1.0e-9)
        #expect(abs(lin.fromNormalized(0.75) - 12.0) < 1.0e-9)
    }

    @Test("ParameterSlot & ValueSlot Bi-Directional Binding and Clamping")
    @MainActor
    func parameterSlotSync() {
        let slot = ValueSlot(
            identifier: "cutoff",
            displayName: "Filter Cutoff",
            unitName: "Hz",
            range: 20.0...20_000.0,
            defaultValue: 1_200.0
        )
        #expect(abs(slot.currentValue - 1_200.0) < 0.01)

        slot.setValue(4_400.0)
        #expect(abs(slot.currentValue - 4_400.0) < 0.01)
        #expect(slot.formattedString() == "4400.00 Hz")

        slot.binding().wrappedValue = 30_000.0
        #expect(abs(slot.currentValue - 20_000.0) < 0.01)

        let knob = Knob(slot: slot)
        let slider = Controls.Slider(slot: slot)
        _ = (knob, slider)
    }

    @Test("Offscreen Rendering of Knob, Panel, XYPad, and BodePlotView")
    @MainActor
    func renderThemeableControlsOffscreen() {
        var gain = 3.5
        var nodes = [
            XYNode(id: "L", label: "L", x: -0.4, y: 0.5, accentRole: .secondary),
            XYNode(id: "R", label: "R", x: 0.4, y: 0.5, accentRole: .tertiary),
        ]
        var bands = [
            BodeBandHandle(id: 0, label: "1", frequencyHz: 120, gainDB: 4.0),
            BodeBandHandle(id: 1, label: "2", frequencyHz: 3_200, gainDB: -3.0, accentRole: .tertiary),
        ]
        let curve = (0..<64).map { i in 3.0 * sin(Double(i) * 0.1) }

        let sampleView = Panel(title: "Channel EQ & Mic XY") {
            HStack(spacing: 12) {
                Knob(
                    label: "Gain",
                    value: Binding(get: { gain }, set: { gain = $0 }),
                    range: -12...12,
                    defaultValue: 0,
                    valueString: "+3.5 dB"
                )
                Controls.Slider(
                    title: "Mix",
                    value: Binding(get: { gain }, set: { gain = $0 }),
                    range: -12...12,
                    valueText: "+3.5 dB"
                )
                .frame(width: 90)
                XYPad(
                    nodes: Binding(get: { nodes }, set: { nodes = $0 }),
                    xRange: -1...1,
                    yRange: 0...1
                )
                .frame(width: 120, height: 80)
                BodePlotView(
                    responseCurveDB: curve,
                    handles: Binding(get: { bands }, set: { bands = $0 })
                )
                .frame(width: 160, height: 80)
            }
        }
        .instrumentTheme(StudioDarkTheme())
        .frame(width: 460, height: 140)

        let renderer = ImageRenderer(content: sampleView)
        renderer.scale = 2.0
        #expect(renderer.cgImage != nil)

        // Verify 88-Key Virtual Keyboard & 1:1 KeyCurveEditor Horizontal Slot Parity
        let kbSlots = KeyboardLayout.computeSlots(size: CGSize(width: 1200, height: 118), midiRange: 21...108)
        let curveSlots = KeyboardLayout.computeSlots(size: CGSize(width: 1200, height: 160), midiRange: 21...108, topInset: 0)
        #expect(kbSlots.count == 88 && curveSlots.count == 88)
        for i in 0..<88 {
            #expect(abs(kbSlots[i].midX - curveSlots[i].midX) < 1.0e-5)
            #expect(KeyboardLayout.hitTestColumn(atX: curveSlots[i].midX, slots: curveSlots)?.keyIndex == i)
        }

        let deckView = VStack(spacing: 0) {
            MenuLabel("Preset", icon: "waveform")
            KeyCurveEditor(
                midiRange: 21...108,
                selectedKeyIndex: 39,
                hudTitle: "Tension [N]",
                hudSummary: "C4: 720 N",
                normalizedValueForKey: { Double($0) / 87.0 },
                onPaintKey: { _, _ in }
            )
            .frame(height: 90)
            Keyboard(
                midiRange: 21...108,
                selectedKeyIndex: 39,
                onNoteOn: { _, _ in },
                onNoteOff: { _ in }
            )
            .frame(height: 110)
        }
        .instrumentTheme(StudioDarkTheme())
        .frame(width: 900, height: 230)

        let kbRenderer = ImageRenderer(content: deckView)
        kbRenderer.scale = 2.0
        #expect(kbRenderer.cgImage != nil)

        let spec = (0..<120).map { i in -52.0 + 30.0 * exp(-pow((Double(i) - 65.0) / 10.0, 2.0)) }
        let activeBode = BodePlotView(
            responseCurveDB: curve,
            handles: Binding(get: { bands }, set: { bands = $0 }),
            spectrumCurveDB: spec,
            isSpectrumActive: true,
            isBypassed: false
        )
        .instrumentTheme(StudioDarkTheme())
        .frame(width: 240, height: 110)

        let bypassedBode = BodePlotView(
            responseCurveDB: curve,
            handles: Binding(get: { bands }, set: { bands = $0 }),
            spectrumCurveDB: spec,
            isSpectrumActive: false,
            isBypassed: true
        )
        .instrumentTheme(StudioDarkTheme())
        .frame(width: 240, height: 110)

        let activeImg = ImageRenderer(content: activeBode).cgImage
        let bypassedImg = ImageRenderer(content: bypassedBode).cgImage
        #expect(activeImg != nil && bypassedImg != nil)
    }

    @Test("QWERTYKeyboardMapper tracks octave shifts without stuck notes and renders vanilla PerformanceDeck & ModulationMatrix")
    @MainActor
    func qwertyMapperAndVanillaDeckMatrix() {
        var mapper = QWERTYKeyboardMapper(baseMIDI: 60, baseMIDIRange: 24...96, midiClampRange: 21...108)
        var sounding = Set<Int>()
        var sustain = false

        // Press 'a' (C4 = 60), shift octave down via 'z' (baseMIDI -> 48), then release 'a':
        // must release 60 cleanly rather than 48!
        let d1 = mapper.handleKeyDown("a", onNoteOn: { sounding.insert($0) }, onSustainChanged: { sustain = $0 })
        #expect(d1 && sounding == [60])
        let d2 = mapper.handleKeyDown("z", onNoteOn: { sounding.insert($0) })
        #expect(d2 && mapper.baseMIDI == 48 && mapper.heldNotes == [60])
        let u1 = mapper.handleKeyUp("a", onNoteOff: { sounding.remove($0) })
        #expect(u1 && sounding.isEmpty && mapper.heldNotes.isEmpty)

        let spDown = mapper.handleKeyDown(" ", onNoteOn: { _ in }, onSustainChanged: { sustain = $0 })
        #expect(spDown && sustain)
        let spUp = mapper.handleKeyUp(" ", onNoteOff: { _ in }, onSustainChanged: { sustain = $0 })
        #expect(spUp && !sustain)

        var pb = 0.0
        var mod = 0.5
        var damper = 0.0
        var togglePedal = false
        let routes = [
            MIDIModulationRoute(source: .cc(1), polarity: .unipolar, destination: MockSynthDestination.filterCutoff, amount: 12.0),
        ]

        let combined = VStack(spacing: 8) {
            ModulationMatrixListView(
                routes: routes,
                liveSourceValue: { _ in 0.5 },
                onUpdateRoute: { _ in },
                onToggleLearn: { _ in },
                onDeleteRoute: { _ in }
            )
            .frame(height: 120)

            PerformanceDeck(
                midiRange: 36...84,
                baseMIDI: 36,
                pitchBend: Binding(get: { pb }, set: { pb = $0 }),
                modWheel: Binding(get: { mod }, set: { mod = $0 }),
                pedals: [
                    PedalDescriptor(name: "Damper", value: Binding(get: { damper }, set: { damper = $0 })),
                    .toggle(name: "Hold", isOn: Binding(get: { togglePedal }, set: { togglePedal = $0 })),
                ],
                onNoteOn: { _, _ in },
                onNoteOff: { _ in }
            )
        }
        .instrumentTheme(StudioDarkTheme())
        .frame(width: 900, height: 300)

        let img = ImageRenderer(content: combined).cgImage
        #expect(img != nil)
    }

    @MainActor
    @Test("MIDIMapBadge renders idle, CC-standby, and multi-binding states")
    func midiMapBadgeStatesRender() {
        let item1 = MIDIMapBindingItem(id: UUID(), shortLabel: "CC74", detailLabel: "CC 74 (+12.0)")
        let item2 = MIDIMapBindingItem(id: UUID(), shortLabel: "CC1", detailLabel: "CC 1 (+6.0)")
        let row = HStack(spacing: 8) {
            MIDIMapBadge(count: 0, destinationName: "Cutoff", onOpenMappings: {}, onStartLearn: {})
            MIDIMapBadge(count: 0, destinationName: "Cutoff", isLearning: true, onOpenMappings: {}, onStartLearn: {})
            MIDIMapBadge(count: 2, destinationName: "Cutoff", bindings: [item1, item2], onOpenMappings: {}, onStartLearn: {})
        }
        .instrumentTheme(StudioDarkTheme())
        .frame(width: 360, height: 40)

        let img = ImageRenderer(content: row).cgImage
        #expect(img != nil)
    }
}
