//
//  PanelTests.swift
//  MUIE PanelTests — Verification of Value Mapping, ParameterSlot Binding, and Themeable Views
//

import Controls
@testable import Panels
import Style
import SwiftUI
import Testing
import WSP
#if os(macOS)
import AppKit
#endif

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
        #expect(spDown && sustain && mapper.isSustainHeld)
        let spUp = mapper.handleKeyUp(" ", onNoteOff: { _ in }, onSustainChanged: { sustain = $0 })
        #expect(spUp && !sustain && !mapper.isSustainHeld)

        // Untracked key-ups (e.g. releasing keys never pressed as musical notes) must return false
        // and never emit spurious Note-Off or sustain-off callbacks.
        var spuriousCallback = false
        let untrackedA = mapper.handleKeyUp("a", onNoteOff: { _ in spuriousCallback = true })
        let untrackedZ = mapper.handleKeyUp("z", onNoteOff: { _ in spuriousCallback = true })
        let untrackedSpace = mapper.handleKeyUp(" ", onNoteOff: { _ in spuriousCallback = true }, onSustainChanged: { _ in spuriousCallback = true })
        #expect(!untrackedA && !untrackedZ && !untrackedSpace && !spuriousCallback)

        // Verify releaseAll clears both held notes and active Spacebar sustain.
        _ = mapper.handleKeyDown("s", onNoteOn: { sounding.insert($0) })
        _ = mapper.handleKeyDown(" ", onNoteOn: { _ in }, onSustainChanged: { sustain = $0 })
        #expect(sounding == [50] && sustain && mapper.isSustainHeld)
        mapper.releaseAll(onNoteOff: { sounding.remove($0) }, onSustainChanged: { sustain = $0 })
        #expect(sounding.isEmpty && mapper.heldNotes.isEmpty && !sustain && !mapper.isSustainHeld)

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

        let overflowRoutes = (0..<6).map { i in
            MIDIModulationRoute(
                source: .cc(UInt8(i + 1)),
                polarity: .unipolar,
                destination: i.isMultiple(of: 2) ? MockSynthDestination.filterCutoff : .oscillatorDetune,
                amount: Double(i + 1) * 2.0
            )
        }
        let overflowMatrix = ModulationMatrixListView(
            routes: overflowRoutes,
            liveSourceValue: { _ in 0.5 },
            onUpdateRoute: { _ in },
            onToggleLearn: { _ in },
            onDeleteRoute: { _ in }
        )
        .instrumentTheme(StudioDarkTheme())
        .frame(width: 680, height: 140)
        #expect(ImageRenderer(content: overflowMatrix).cgImage != nil)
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

    @MainActor
    @Test("MIDISourceChoicesView and ModulationMatrixListView filter by MessageScope, omit Learn on note routes, and tailor empty states")
    func modulationMatrixMessageScopeFilteringAndLearnBehavior() {
        // 1. MIDISourceChoicesView public init & CC bank ranges (0..<120 in 8 banks, omitting 120–127)
        let allChoices = MIDISourceChoicesView { _ in }
        let channelChoices = MIDISourceChoicesView(scope: .channel) { _ in }
        let noteChoices = MIDISourceChoicesView(scope: .note) { _ in }
        #expect(allChoices.scope == nil)
        #expect(channelChoices.scope == .channel)
        #expect(noteChoices.scope == .note)

        let ranges = MIDISourceChoicesView.ccBankRanges
        #expect(ranges.count == 8)
        #expect(ranges.first == 0...15)
        #expect(ranges.last == 112...119)
        let flattenedCCs = ranges.flatMap { Array($0) }
        #expect(flattenedCCs == Array(0..<120))
        #expect(MIDIModulationSource.channelFeaturedSources.allSatisfy { $0.isChannelMessage })
        #expect(MIDIModulationSource.noteFeaturedSources.allSatisfy { $0.isNoteMessage })

        // 2. ModulationMatrixListView scope + fixedDestination filtering & per-row Learn visibility
        let noteSources = MIDIModulationSource.noteFeaturedSources
        #expect(noteSources.count >= 2)
        let ccRoute = MIDIModulationRoute(
            source: .cc(1),
            polarity: .unipolar,
            destination: MockSynthDestination.filterCutoff,
            amount: 12.0
        )
        let pbRoute = MIDIModulationRoute(
            source: .pitchBend,
            polarity: .bipolar,
            destination: MockSynthDestination.oscillatorDetune,
            amount: 7.0
        )
        let velRoute = MIDIModulationRoute(
            source: noteSources[0],
            polarity: .unipolar,
            destination: MockSynthDestination.filterCutoff,
            amount: 8.0
        )
        let keyRoute = MIDIModulationRoute(
            source: noteSources[1],
            polarity: .bipolar,
            destination: MockSynthDestination.oscillatorDetune,
            amount: -6.0
        )
        let mixedRoutes = [ccRoute, pbRoute, velRoute, keyRoute]

        let unscopedMatrix = ModulationMatrixListView(
            routes: mixedRoutes,
            learningRouteID: velRoute.id,
            liveSourceValue: { _ in 0.5 },
            onUpdateRoute: { _ in },
            onToggleLearn: { _ in },
            onDeleteRoute: { _ in }
        )
        #expect(unscopedMatrix.filteredRoutes.map(\.id) == mixedRoutes.map(\.id))
        #expect(unscopedMatrix.showsLearnColumn)
        #expect(unscopedMatrix.showsLearnButton(for: ccRoute))
        #expect(unscopedMatrix.showsLearnButton(for: pbRoute))
        #expect(!unscopedMatrix.showsLearnButton(for: velRoute))
        #expect(!unscopedMatrix.showsLearnButton(for: keyRoute))

        let channelMatrix = ModulationMatrixListView(
            routes: mixedRoutes,
            sourceScope: .channel,
            learningRouteID: ccRoute.id,
            liveSourceValue: { _ in 0.5 },
            onUpdateRoute: { _ in },
            onToggleLearn: { _ in },
            onDeleteRoute: { _ in }
        )
        #expect(channelMatrix.filteredRoutes.map(\.id) == [ccRoute.id, pbRoute.id])
        #expect(channelMatrix.showsLearnColumn)
        #expect(channelMatrix.showsLearnButton(for: ccRoute))

        let noteMatrix = ModulationMatrixListView(
            routes: mixedRoutes,
            sourceScope: .note,
            liveSourceValue: { _ in 0.5 },
            onUpdateRoute: { _ in },
            onDeleteRoute: { _ in }
        )
        #expect(noteMatrix.filteredRoutes.map(\.id) == [velRoute.id, keyRoute.id])
        #expect(!noteMatrix.showsLearnColumn)
        #expect(!noteMatrix.showsLearnButton(for: velRoute))
        #expect(!noteMatrix.showsLearnButton(for: keyRoute))

        let fixedNoteMatrix = ModulationMatrixListView(
            routes: mixedRoutes,
            fixedDestination: .filterCutoff,
            sourceScope: .note,
            liveSourceValue: { _ in 0.5 },
            onUpdateRoute: { _ in },
            onDeleteRoute: { _ in }
        )
        #expect(fixedNoteMatrix.filteredRoutes.map(\.id) == [velRoute.id])

        // 3. Tailored empty-state messages across (fixedDestination != nil, sourceScope)
        let emptyChannel = ModulationMatrixListView<MockSynthDestination>(
            routes: [],
            sourceScope: .channel,
            liveSourceValue: { _ in 0.0 },
            onUpdateRoute: { _ in },
            onDeleteRoute: { _ in }
        )
        let emptyNote = ModulationMatrixListView<MockSynthDestination>(
            routes: [],
            sourceScope: .note,
            liveSourceValue: { _ in 0.0 },
            onUpdateRoute: { _ in },
            onDeleteRoute: { _ in }
        )
        let emptyFixedChannel = ModulationMatrixListView<MockSynthDestination>(
            routes: [],
            fixedDestination: .filterCutoff,
            sourceScope: .channel,
            liveSourceValue: { _ in 0.0 },
            onUpdateRoute: { _ in },
            onDeleteRoute: { _ in }
        )
        let emptyFixedNote = ModulationMatrixListView<MockSynthDestination>(
            routes: [],
            fixedDestination: .filterCutoff,
            sourceScope: .note,
            liveSourceValue: { _ in 0.0 },
            onUpdateRoute: { _ in },
            onDeleteRoute: { _ in }
        )
        #expect(emptyChannel.emptyStateMessage == "No channel message mappings — click Add Route or choose a template.")
        #expect(emptyNote.emptyStateMessage == "No note message mappings — click Add Route to scale parameters by velocity or key position.")
        #expect(emptyFixedChannel.emptyStateMessage.contains("channel"))
        #expect(emptyFixedNote.emptyStateMessage.contains("note"))

        // 4. Offscreen rendering of scoped source menus, populated matrices, and empty states
        let scopedPreview = VStack(spacing: 8) {
            HStack(spacing: 8) {
                Menu("All") { allChoices }
                Menu("Channel") { channelChoices }
                Menu("Note") { noteChoices }
            }
            unscopedMatrix.frame(height: 200)
            channelMatrix.frame(height: 120)
            noteMatrix.frame(height: 120)
            emptyChannel.frame(height: 80)
            emptyNote.frame(height: 80)
        }
        .instrumentTheme(StudioDarkTheme())
        .frame(width: 720, height: 740)

        #expect(ImageRenderer(content: scopedPreview).cgImage != nil)
    }

    #if os(macOS)
    @MainActor
    @Test("FallbackMusicalKeyResponder yields to focused SwiftUI TextField and Command shortcuts without UI-mode flags")
    func macOSResponderChainMusicalTypingPriority() throws {
        final class QuietKeyTestWindow: NSWindow {
            override func noResponder(for eventSelector: Selector) {
                // Suppress audible NSBeep for intentionally unmapped keys ('r') in unit tests.
            }
        }

        struct HostedMusicalTextFieldView: View {
            @State var presetName = ""
            let onEscape: () -> Bool
            let onReleaseAll: () -> Void
            let onKeyDown: (Character) -> Bool
            let onKeyUp: (Character) -> Bool

            var body: some View {
                VStack(spacing: 8) {
                    TextField("Preset Name", text: $presetName)
                    Text("Musical Surface")
                }
                .padding(12)
                .musicalKeyHandling(
                    onEscape: onEscape,
                    onReleaseAll: onReleaseAll,
                    onKeyDown: onKeyDown,
                    onKeyUp: onKeyUp
                )
            }
        }

        func findEditableTextField(in root: NSView) -> NSTextField? {
            if let tf = root as? NSTextField, tf.isEditable {
                return tf
            }
            for subview in root.subviews {
                if let found = findEditableTextField(in: subview) {
                    return found
                }
            }
            return nil
        }

        func sendKeyPair(
            _ character: Character,
            keyCode: UInt16 = 0,
            modifiers: NSEvent.ModifierFlags = [],
            to window: NSWindow
        ) {
            let s = String(character)
            let down = NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: modifiers,
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                characters: s,
                charactersIgnoringModifiers: s,
                isARepeat: false,
                keyCode: keyCode
            )!
            let up = NSEvent.keyEvent(
                with: .keyUp,
                location: .zero,
                modifierFlags: modifiers,
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                characters: s,
                charactersIgnoringModifiers: s,
                isARepeat: false,
                keyCode: keyCode
            )!
            if !window.performKeyEquivalent(with: down) {
                window.sendEvent(down)
            }
            window.sendEvent(up)
        }

        _ = NSApplication.shared

        var mapper = QWERTYKeyboardMapper(baseMIDI: 60, baseMIDIRange: 24...96, midiClampRange: 21...108)
        var keyDownCalls: [Character] = []
        var keyUpCalls: [Character] = []
        var notesOn: [Int] = []
        var notesOff: [Int] = []
        var sustainStates: [Bool] = []
        var escapeCount = 0
        var releaseAllCount = 0

        let window = QuietKeyTestWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 160),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let hostingView = NSHostingView(
            rootView: HostedMusicalTextFieldView(
                onEscape: {
                    escapeCount += 1
                    return true
                },
                onReleaseAll: {
                    releaseAllCount += 1
                    mapper.releaseAll(
                        onNoteOff: { notesOff.append($0) },
                        onSustainChanged: { sustainStates.append($0) }
                    )
                },
                onKeyDown: { ch in
                    keyDownCalls.append(ch)
                    return mapper.handleKeyDown(
                        ch,
                        onNoteOn: { notesOn.append($0) },
                        onSustainChanged: { sustainStates.append($0) }
                    )
                },
                onKeyUp: { ch in
                    keyUpCalls.append(ch)
                    return mapper.handleKeyUp(
                        ch,
                        onNoteOff: { notesOff.append($0) },
                        onSustainChanged: { sustainStates.append($0) }
                    )
                }
            )
        )
        hostingView.frame = NSRect(x: 0, y: 0, width: 320, height: 160)
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()

        let textField = try #require(findEditableTextField(in: hostingView))

        // 1. With no control focused (window.makeFirstResponder(nil)), musical keys & Escape reach the tail responder.
        window.makeFirstResponder(nil)
        let uneditedSequence: [Character] = ["a", "f", "o", "r", "t", "e", " "]
        for ch in uneditedSequence {
            sendKeyPair(ch, to: window)
        }
        #expect(keyDownCalls == uneditedSequence)
        #expect(keyUpCalls == uneditedSequence)
        // 'a'=60, 'f'=65, 'o'=73, 'r'=unmapped, 't'=66, 'e'=63, ' '=sustain
        #expect(notesOn == [60, 65, 73, 66, 63])
        #expect(notesOff == [60, 65, 73, 66, 63])
        #expect(sustainStates == [true, false])
        #expect(mapper.heldNotes.isEmpty && !mapper.isSustainHeld)

        let escDown = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "\u{1b}",
            charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false,
            keyCode: 53
        )!
        window.sendEvent(escDown)
        #expect(escapeCount == 1)

        // 2. Focus the SwiftUI TextField (NSTextView field editor becomes window.firstResponder):
        // typing musical keys & Space must go into the TextField and trigger ZERO musical callbacks.
        keyDownCalls.removeAll()
        keyUpCalls.removeAll()
        notesOn.removeAll()
        notesOff.removeAll()
        sustainStates.removeAll()
        escapeCount = 0

        let focused = window.makeFirstResponder(textField)
        #expect(focused)
        #expect(window.firstResponder is NSText)

        let textInputSequence: [Character] = ["a", "w", "s", "f", "z", "x", " "]
        for ch in textInputSequence {
            sendKeyPair(ch, to: window)
        }
        #expect(textField.stringValue == "awsfzx ")
        #expect(keyDownCalls.isEmpty)
        #expect(keyUpCalls.isEmpty)
        #expect(notesOn.isEmpty)
        #expect(notesOff.isEmpty)
        #expect(sustainStates.isEmpty)

        // 3. Command+Z key equivalent must not trigger octave shift or musical notes (neither in TextField nor unfocused).
        let baseBeforeCmdZ = mapper.baseMIDI
        sendKeyPair("z", keyCode: 6, modifiers: [.command], to: window)
        window.makeFirstResponder(nil)
        sendKeyPair("z", keyCode: 6, modifiers: [.command], to: window)
        #expect(mapper.baseMIDI == baseBeforeCmdZ)
        #expect(keyDownCalls.isEmpty)
        #expect(keyUpCalls.isEmpty)
        #expect(notesOn.isEmpty)

        // 4. Resigning key window releases any held notes/sustain and detaches cleanly; becoming key re-attaches.
        let aDown = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "a",
            charactersIgnoringModifiers: "a",
            isARepeat: false,
            keyCode: 0
        )!
        window.sendEvent(aDown)
        #expect(mapper.heldNotes == [60])

        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        #expect(releaseAllCount == 1)
        #expect(mapper.heldNotes.isEmpty)
        #expect(notesOff == [60])

        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        notesOn.removeAll()
        notesOff.removeAll()
        sendKeyPair("a", to: window)
        #expect(notesOn == [60] && notesOff == [60])

        // 5. Pressing ';' (keyCode 41) then holding Shift before releasing ';' (delivering ':' on keyUp)
        // must release the originally triggered E5 (MIDI 76) cleanly with zero stuck notes.
        notesOn.removeAll()
        notesOff.removeAll()
        let semiDown = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: ";",
            charactersIgnoringModifiers: ";",
            isARepeat: false,
            keyCode: 41
        )!
        let colonUp = NSEvent.keyEvent(
            with: .keyUp,
            location: .zero,
            modifierFlags: [.shift],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: ":",
            charactersIgnoringModifiers: ":",
            isARepeat: false,
            keyCode: 41
        )!
        window.sendEvent(semiDown)
        #expect(mapper.heldNotes == [76] && notesOn == [76])
        window.sendEvent(colonUp)
        #expect(mapper.heldNotes.isEmpty && notesOff == [76])

        // 6. Holding a musical key and moving focus into a TextField inside the same key window
        // immediately releases held notes without waiting for window resignation.
        notesOn.removeAll()
        notesOff.removeAll()
        let prevReleaseCount = releaseAllCount
        let holdG = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "g",
            charactersIgnoringModifiers: "g",
            isARepeat: false,
            keyCode: 5
        )!
        window.sendEvent(holdG)
        #expect(mapper.heldNotes == [67])
        #expect(window.makeFirstResponder(textField))
        window.update()
        #expect(releaseAllCount > prevReleaseCount)
        #expect(mapper.heldNotes.isEmpty && notesOff == [67])
    }
    #endif

    @Test("KeyboardTouchTracker supports zero-latency touch-down, polyphonic chords, glissando, and reference-counted release")
    func multiTouchKeyboardTracker() throws {
        let slots = KeyboardLayout.computeSlots(
            size: CGSize(width: 1_200, height: 120),
            midiRange: 21...108,
            baseMIDI: 21,
            topInset: 6.0
        )
        func centerOfMIDI(_ midi: Int) throws -> CGPoint {
            let slot = try #require(slots.first(where: { $0.midi == midi }))
            return CGPoint(x: slot.rect.midX, y: slot.rect.maxY - 12.0)
        }

        var tracker = KeyboardTouchTracker<Int>()
        var events: [String] = []
        let recordOn: (Int, Double) -> Void = { midi, _ in events.append("on:\(midi)") }
        let recordOff: (Int) -> Void = { midi in events.append("off:\(midi)") }

        // 1. Immediate touch-down Note-On (before any movement or lift) + multi-touch C-major triad (60, 64, 67).
        tracker.updateTouch(1, at: try centerOfMIDI(60), slots: slots, onNoteOn: recordOn, onNoteOff: recordOff)
        #expect(events == ["on:60"] && tracker.activeMIDIs == [60])

        tracker.updateTouch(2, at: try centerOfMIDI(64), slots: slots, onNoteOn: recordOn, onNoteOff: recordOff)
        tracker.updateTouch(3, at: try centerOfMIDI(67), slots: slots, onNoteOn: recordOn, onNoteOff: recordOff)
        #expect(events == ["on:60", "on:64", "on:67"] && tracker.activeMIDIs == [60, 64, 67])

        // 2. Lifting one finger (E4 = 64) releases only 64 while C4 and G4 keep sounding.
        tracker.endTouch(2, onNoteOff: recordOff)
        #expect(events.last == "off:64" && tracker.activeMIDIs == [60, 67])

        // 3. Per-finger glissando + shared-key reference counting:
        // Slide finger 3 from G4 (67) -> F4 (65) -> C4 (60, already held by finger 1!).
        events.removeAll()
        tracker.updateTouch(3, at: try centerOfMIDI(65), slots: slots, onNoteOn: recordOn, onNoteOff: recordOff)
        #expect(events == ["off:67", "on:65"] && tracker.activeMIDIs == [60, 65])

        events.removeAll()
        tracker.updateTouch(3, at: try centerOfMIDI(60), slots: slots, onNoteOn: recordOn, onNoteOff: recordOff)
        // Must release 65 and NOT re-trigger Note-On for already-sounding 60.
        #expect(events == ["off:65"] && tracker.activeMIDIs == [60])

        // Lifting finger 1 must NOT cut off 60 while finger 3 still holds 60; lifting finger 3 releases 60.
        events.removeAll()
        tracker.endTouch(1, onNoteOff: recordOff)
        #expect(events.isEmpty && tracker.activeMIDIs == [60])

        tracker.endTouch(3, onNoteOff: recordOff)
        #expect(events == ["off:60"] && tracker.activeMIDIs.isEmpty)

        // 4. Sliding outside bounds and releaseAll cleanup.
        events.removeAll()
        tracker.updateTouch(4, at: try centerOfMIDI(72), slots: slots, onNoteOn: recordOn, onNoteOff: recordOff)
        tracker.updateTouch(5, at: try centerOfMIDI(76), slots: slots, onNoteOn: recordOn, onNoteOff: recordOff)
        tracker.updateTouch(4, at: CGPoint(x: -20, y: -20), slots: slots, onNoteOn: recordOn, onNoteOff: recordOff)
        #expect(events == ["on:72", "on:76", "off:72"] && tracker.activeMIDIs == [76])

        events.removeAll()
        tracker.releaseAll(onNoteOff: recordOff)
        #expect(events == ["off:76"] && tracker.activeMIDIs.isEmpty)
    }
}
