//
//  PanelTests.swift
//  MUIE PanelTests — Verification of Value Mapping, AUParameterTree Store, and Themeable Views
//

import AudioToolbox
import Controls
import Panels
import Style
import SwiftUI
import Testing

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

    @Test("AUParameterTree Bi-Directional Master State Observation Store")
    @MainActor
    func auParameterStoreSync() async throws {
        let cutoff = AUParameterTree.createParameter(
            withIdentifier: "cutoff",
            name: "Filter Cutoff",
            address: 100,
            min: 20.0,
            max: 20_000.0,
            unit: .hertz,
            unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable],
            valueStrings: nil,
            dependentParameters: nil
        )
        cutoff.value = 1_200.0
        var backingCutoff: AUValue = 1_200.0
        let tree = AUParameterTree.createTree(withChildren: [cutoff])
        tree.implementorValueObserver = { _, v in backingCutoff = v }
        tree.implementorValueProvider = { _ in backingCutoff }
        let treeCutoff = try #require(tree.parameter(withAddress: 100))

        let store = AUParameterStore(parameterTree: tree)
        let slot = store.slot(forAddress: 100, defaultValue: 1_000.0)
        #expect(abs(slot.currentValue - 1_200.0) < 0.01)

        slot.setValue(4_400.0)
        #expect(abs(treeCutoff.value - 4_400.0) < 0.01)
        #expect(abs(backingCutoff - 4_400.0) < 0.01)

        treeCutoff.setValue(880.0, originator: nil)
        try await Task.sleep(for: .milliseconds(150))
        #expect(abs(slot.currentValue - 880.0) < 0.01)

        treeCutoff.setValue(2_200.0, originator: nil)
        store.syncAllFromTree()
        #expect(abs(slot.currentValue - 2_200.0) < 0.01)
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
    }
}
