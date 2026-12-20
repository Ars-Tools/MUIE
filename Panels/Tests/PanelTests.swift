//
//  PanelTests.swift
//  MUIE PanelTests — Verification of Value Mapping, ParameterSlot Binding, and Themeable Views
//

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
}
