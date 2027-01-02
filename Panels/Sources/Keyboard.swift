//
//  Keyboard.swift
//  MUIE.Panels — Playable 3D Virtual Piano Keyboard & 1:1 Key-Aligned Parameter Curve Editor
//

import Style
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Chromatic Piano Key Slot & Shared 1:1 Horizontal Grid Geometry

public struct KeySlot: Sendable, Equatable {
    public let midi: Int
    public let keyIndex: Int
    public let isBlack: Bool
    public let rect: CGRect
    /// Non-overlapping Voronoi horizontal column `[slotMinX ..< slotMinX + slotWidth]` for 1:1 per-key editors
    public let slotMinX: CGFloat
    public let slotWidth: CGFloat

    public var midX: CGFloat { rect.midX }

    public init(
        midi: Int,
        keyIndex: Int,
        isBlack: Bool,
        rect: CGRect,
        slotMinX: CGFloat,
        slotWidth: CGFloat
    ) {
        self.midi = midi
        self.keyIndex = keyIndex
        self.isBlack = isBlack
        self.rect = rect
        self.slotMinX = slotMinX
        self.slotWidth = slotWidth
    }
}

public enum KeyboardLayout {
    public static func isBlackPitchClass(_ pc: Int) -> Bool {
        let m = ((pc % 12) + 12) % 12
        return m == 1 || m == 3 || m == 6 || m == 8 || m == 10
    }

    public static func blackKeyShiftFraction(_ pc: Int) -> CGFloat {
        switch ((pc % 12) + 12) % 12 {
        case 1:  return 0.63 // C#
        case 3:  return 0.73 // D#
        case 6:  return 0.61 // F#
        case 8:  return 0.68 // G#
        case 10: return 0.75 // A#
        default: return 0.68
        }
    }

    /// Compute exact key rectangles AND 1:1 X-aligned parameter column slots across `size.width`
    public static func computeSlots(
        size: CGSize,
        midiRange: ClosedRange<Int> = 21...108,
        baseMIDI: Int = 21,
        topInset: CGFloat = 5.0
    ) -> [KeySlot] {
        let keyH = max(20.0, size.height - topInset)
        let whiteMIDIs = midiRange.filter { !isBlackPitchClass($0) }
        let whiteCount = max(1, whiteMIDIs.count)
        let whiteW = size.width / CGFloat(whiteCount)
        let blackW = whiteW * 0.62
        let blackH = keyH * 0.62

        var whiteIndexByMIDI: [Int: Int] = [:]
        var tempByMIDI: [Int: (isBlack: Bool, rect: CGRect)] = [:]
        tempByMIDI.reserveCapacity(midiRange.count)

        for (wIdx, midi) in whiteMIDIs.enumerated() {
            whiteIndexByMIDI[midi] = wIdx
            let rect = CGRect(
                x: CGFloat(wIdx) * whiteW,
                y: topInset,
                width: whiteW,
                height: keyH
            )
            tempByMIDI[midi] = (false, rect)
        }

        for midi in midiRange where isBlackPitchClass(midi) {
            guard let prevWhiteIdx = whiteIndexByMIDI[midi - 1] else { continue }
            let frac = blackKeyShiftFraction(midi)
            let centerX = (CGFloat(prevWhiteIdx) + frac) * whiteW + (0.32 * whiteW)
            let rect = CGRect(
                x: centerX - blackW * 0.5,
                y: topInset,
                width: blackW,
                height: blackH
            )
            tempByMIDI[midi] = (true, rect)
        }

        let orderedMIDIs = Array(midiRange)
        let centers: [CGFloat] = orderedMIDIs.map { tempByMIDI[$0]?.rect.midX ?? 0 }

        var slots: [KeySlot] = []
        slots.reserveCapacity(orderedMIDIs.count)

        for (i, midi) in orderedMIDIs.enumerated() {
            guard let info = tempByMIDI[midi] else { continue }
            let leftEdge: CGFloat = (i == 0) ? 0.0 : 0.5 * (centers[i - 1] + centers[i])
            let rightEdge: CGFloat = (i == orderedMIDIs.count - 1) ? size.width : 0.5 * (centers[i] + centers[i + 1])

            slots.append(
                KeySlot(
                    midi: midi,
                    keyIndex: midi - baseMIDI,
                    isBlack: info.isBlack,
                    rect: info.rect,
                    slotMinX: leftEdge,
                    slotWidth: max(1.0, rightEdge - leftEdge)
                )
            )
        }
        return slots
    }

    public static func hitTestColumn(atX x: CGFloat, slots: [KeySlot]) -> KeySlot? {
        guard !slots.isEmpty else { return nil }
        if x <= slots.first!.slotMinX { return slots.first }
        for s in slots where x >= s.slotMinX && x <= s.slotMinX + s.slotWidth {
            return s
        }
        return slots.last
    }

    public static func hitTestKey(at point: CGPoint, slots: [KeySlot]) -> KeySlot? {
        for k in slots where k.isBlack && k.rect.contains(point) {
            return k
        }
        for k in slots where !k.isBlack && k.rect.contains(point) {
            return k
        }
        return nil
    }
}

// MARK: - Cabinet Side Cheekblock Trim

public struct CabinetCheekblock: View {
    public var width: CGFloat

    @Environment(\.instrumentTheme) private var theme

    public init(width: CGFloat = 16.0) {
        self.width = width
    }

    public var body: some View {
        let s = theme.surface
        ZStack {
            LinearGradient(
                colors: [
                    s.cabinetCheekTop,
                    s.cabinetCheekBottom,
                    s.canvasBackground,
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            Rectangle()
                .strokeBorder(s.borderHairline, lineWidth: 0.6)
        }
        .frame(width: width)
    }
}

// MARK: - Multi-Touch Polyphonic Key Tracker & UIKit Zero-Latency Touch Overlay

/// Reference-counted touch-to-MIDI state machine supporting simultaneous multi-touch chords
/// and independent per-finger glissando without duplicate Note-On or premature Note-Off events.
struct KeyboardTouchTracker<TouchID: Hashable & Sendable>: Sendable, Equatable {
    private(set) var midiByTouch: [TouchID: Int] = [:]

    var activeMIDIs: Set<Int> {
        Set(midiByTouch.values)
    }

    mutating func updateTouch(
        _ id: TouchID,
        at point: CGPoint,
        slots: [KeySlot],
        onNoteOn: (Int, Double) -> Void,
        onNoteOff: (Int) -> Void
    ) {
        if let hit = KeyboardLayout.hitTestKey(at: point, slots: slots) {
            let relY = Double((point.y - hit.rect.minY) / max(1.0, hit.rect.height))
            let clampedHit = max(0.12, min(1.0, relY))
            let previousMIDI = midiByTouch[id]
            guard previousMIDI != hit.midi else { return }

            midiByTouch[id] = hit.midi
            if let prev = previousMIDI, !midiByTouch.values.contains(prev) {
                onNoteOff(prev)
            }
            var holders = 0
            for held in midiByTouch.values where held == hit.midi {
                holders += 1
            }
            if holders == 1 {
                onNoteOn(hit.midi, clampedHit)
            }
        } else {
            endTouch(id, onNoteOff: onNoteOff)
        }
    }

    mutating func endTouch(_ id: TouchID, onNoteOff: (Int) -> Void) {
        guard let prev = midiByTouch.removeValue(forKey: id) else { return }
        if !midiByTouch.values.contains(prev) {
            onNoteOff(prev)
        }
    }

    mutating func releaseAll(onNoteOff: (Int) -> Void) {
        guard !midiByTouch.isEmpty else { return }
        let uniqueHeld = Set(midiByTouch.values)
        midiByTouch.removeAll()
        for midi in uniqueHeld {
            onNoteOff(midi)
        }
    }
}

#if canImport(UIKit)
@MainActor
private final class MultiTouchKeyboardUIView: UIView {
    var slots: [KeySlot] = []
    var onNoteOn: (Int, Double) -> Void = { _, _ in }
    var onNoteOff: (Int) -> Void = { _ in }
    var onActiveMIDIsChanged: (Set<Int>) -> Void = { _ in }

    private var tracker = KeyboardTouchTracker<ObjectIdentifier>()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isMultipleTouchEnabled = true
        isExclusiveTouch = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let before = tracker.activeMIDIs
        for touch in touches {
            tracker.updateTouch(
                ObjectIdentifier(touch),
                at: touch.location(in: self),
                slots: slots,
                onNoteOn: onNoteOn,
                onNoteOff: onNoteOff
            )
        }
        syncActiveMIDIs(previous: before)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        let before = tracker.activeMIDIs
        for touch in touches {
            tracker.updateTouch(
                ObjectIdentifier(touch),
                at: touch.location(in: self),
                slots: slots,
                onNoteOn: onNoteOn,
                onNoteOff: onNoteOff
            )
        }
        syncActiveMIDIs(previous: before)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let before = tracker.activeMIDIs
        for touch in touches {
            tracker.endTouch(ObjectIdentifier(touch), onNoteOff: onNoteOff)
        }
        syncActiveMIDIs(previous: before)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        let before = tracker.activeMIDIs
        for touch in touches {
            tracker.endTouch(ObjectIdentifier(touch), onNoteOff: onNoteOff)
        }
        syncActiveMIDIs(previous: before)
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil, !tracker.activeMIDIs.isEmpty {
            tracker.releaseAll(onNoteOff: onNoteOff)
            let notify = onActiveMIDIsChanged
            Task { @MainActor in
                notify([])
            }
        }
    }

    func releaseAllForDismantle() {
        tracker.releaseAll(onNoteOff: onNoteOff)
    }

    private func syncActiveMIDIs(previous: Set<Int>) {
        let current = tracker.activeMIDIs
        if current != previous {
            onActiveMIDIsChanged(current)
        }
    }
}

private struct MultiTouchKeyboardOverlay: UIViewRepresentable {
    var slots: [KeySlot]
    var onNoteOn: (Int, Double) -> Void
    var onNoteOff: (Int) -> Void
    var onActiveMIDIsChanged: (Set<Int>) -> Void

    func makeUIView(context: Context) -> MultiTouchKeyboardUIView {
        let view = MultiTouchKeyboardUIView(frame: .zero)
        applyBindings(to: view)
        return view
    }

    func updateUIView(_ uiView: MultiTouchKeyboardUIView, context: Context) {
        applyBindings(to: uiView)
    }

    static func dismantleUIView(_ uiView: MultiTouchKeyboardUIView, coordinator: ()) {
        uiView.releaseAllForDismantle()
    }

    private func applyBindings(to uiView: MultiTouchKeyboardUIView) {
        uiView.slots = slots
        uiView.onNoteOn = onNoteOn
        uiView.onNoteOff = onNoteOff
        uiView.onActiveMIDIsChanged = onActiveMIDIsChanged
    }
}
#endif

// MARK: - Playable 3D Sculpted Virtual Piano Keyboard

public struct Keyboard: View {
    public let midiRange: ClosedRange<Int>
    public var baseMIDI: Int
    public var selectedKeyIndex: Int?
    public var keyDownMask: [Bool]
    public var keyEnergies: [Float]
    public var cheekWidth: CGFloat
    public let onNoteOn: (Int, Double) -> Void
    public let onNoteOff: (Int) -> Void

    @Environment(\.instrumentTheme) private var theme
    @State private var activeTouchMIDIs: Set<Int> = []

    public init(
        midiRange: ClosedRange<Int> = 21...108,
        baseMIDI: Int = 21,
        selectedKeyIndex: Int? = nil,
        keyDownMask: [Bool] = [],
        keyEnergies: [Float] = [],
        cheekWidth: CGFloat = 16.0,
        onNoteOn: @escaping (Int, Double) -> Void,
        onNoteOff: @escaping (Int) -> Void
    ) {
        self.midiRange = midiRange
        self.baseMIDI = baseMIDI
        self.selectedKeyIndex = selectedKeyIndex
        self.keyDownMask = keyDownMask
        self.keyEnergies = keyEnergies
        self.cheekWidth = cheekWidth
        self.onNoteOn = onNoteOn
        self.onNoteOff = onNoteOff
    }

    public var body: some View {
        let s = theme.surface
        HStack(spacing: 0) {
            if cheekWidth > 0 {
                CabinetCheekblock(width: cheekWidth)
            }

            GeometryReader { geo in
                let keys = KeyboardLayout.computeSlots(
                    size: geo.size,
                    midiRange: midiRange,
                    baseMIDI: baseMIDI,
                    topInset: 6.0
                )
                let canvas = Canvas { context, size in
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(s.canvasBackground))

                    // Woven felt rail + subtle metallic hairline along top
                    context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: 6)), with: .color(s.keybedFeltRail))
                    context.fill(Path(CGRect(x: 0, y: 5.2, width: size.width, height: 0.8)), with: .color(s.primaryAccent.opacity(0.55)))

                    // 1. Sculpted Ivory White Keys
                    for k in keys where !k.isBlack {
                        let isDown = (keyDownMask.indices.contains(k.keyIndex) && keyDownMask[k.keyIndex]) || activeTouchMIDIs.contains(k.midi)
                        let isSelected = (selectedKeyIndex == k.keyIndex)
                        let energy = keyEnergies.indices.contains(k.keyIndex) ? Double(keyEnergies[k.keyIndex]) : 0.0
                        let glow = min(1.0, log2(1.0 + energy * 80_000.0) * 0.22)

                        let dipY: CGFloat = isDown ? 2.0 : 0.0
                        let insetRect = CGRect(
                            x: k.rect.minX + 0.5,
                            y: k.rect.minY + dipY,
                            width: max(1.0, k.rect.width - 1.0),
                            height: max(8.0, k.rect.height - dipY - 3.0)
                        )
                        let lipRect = CGRect(
                            x: insetRect.minX,
                            y: insetRect.maxY - 3.5,
                            width: insetRect.width,
                            height: 5.5
                        )

                        context.fill(
                            Path(roundedRect: lipRect, cornerRadius: 2.2),
                            with: .color(isDown ? Color(white: 0.62) : Color(red: 0.78, green: 0.75, blue: 0.69))
                        )

                        let topCol = isDown
                            ? Color(red: 0.84, green: 0.83, blue: 0.80)
                            : Color(red: 0.96, green: 0.95, blue: 0.92)
                        let midCol = isDown
                            ? Color(red: 0.78, green: 0.79, blue: 0.82)
                            : Color(red: 0.93, green: 0.91, blue: 0.87)
                        let botCol = isDown
                            ? Color(red: 0.74, green: 0.76, blue: 0.80)
                            : Color(
                                red: 0.89 + 0.10 * glow,
                                green: 0.86 - 0.05 * glow,
                                blue: 0.80 - 0.25 * glow
                            )

                        let bodyPath = Path(roundedRect: insetRect, cornerRadius: 2.2)
                        context.fill(
                            bodyPath,
                            with: .linearGradient(
                                Gradient(colors: [topCol, midCol, botCol]),
                                startPoint: CGPoint(x: insetRect.midX, y: insetRect.minY),
                                endPoint: CGPoint(x: insetRect.midX, y: insetRect.maxY)
                            )
                        )

                        let fallboardShadow = CGRect(x: insetRect.minX, y: insetRect.minY, width: insetRect.width, height: 6)
                        context.fill(
                            Path(fallboardShadow),
                            with: .linearGradient(
                                Gradient(colors: [.black.opacity(isDown ? 0.36 : 0.20), .clear]),
                                startPoint: CGPoint(x: insetRect.midX, y: insetRect.minY),
                                endPoint: CGPoint(x: insetRect.midX, y: insetRect.minY + 6)
                            )
                        )

                        context.stroke(
                            bodyPath,
                            with: .color(isSelected ? s.highlightBright : Color.black.opacity(0.55)),
                            lineWidth: isSelected ? 1.5 : 0.65
                        )

                        if glow > 0.04 {
                            let barH = max(3.0, insetRect.height * 0.08)
                            let glowRect = CGRect(
                                x: insetRect.minX + 1,
                                y: insetRect.maxY - barH - 2,
                                width: max(1, insetRect.width - 2),
                                height: barH
                            )
                            context.fill(
                                Path(roundedRect: glowRect, cornerRadius: 1.5),
                                with: .color(s.highlightBright.opacity(0.90 * glow))
                            )
                        }

                        if isSelected {
                            let dot = CGRect(x: insetRect.midX - 2.8, y: insetRect.maxY - 12, width: 5.6, height: 5.6)
                            context.fill(Path(ellipseIn: dot), with: .color(s.primaryAccent))
                        }

                        if k.midi % 12 == 0 || k.midi == 21 {
                            let label = k.midi == 21 ? "A0" : "C\((k.midi / 12) - 1)"
                            let text = Text(label)
                                .font(.system(size: max(7.5, min(9.5, insetRect.width * 0.50)), weight: .bold, design: s.headerFontDesign))
                                .foregroundStyle(Color(red: 0.34, green: 0.28, blue: 0.20))
                            context.draw(
                                text,
                                at: CGPoint(x: insetRect.midX, y: insetRect.maxY - 20),
                                anchor: .center
                            )
                        }
                    }

                    // 2. 3D Sculpted Ebony Sharp Keys
                    for k in keys where k.isBlack {
                        let isDown = (keyDownMask.indices.contains(k.keyIndex) && keyDownMask[k.keyIndex]) || activeTouchMIDIs.contains(k.midi)
                        let isSelected = (selectedKeyIndex == k.keyIndex)
                        let energy = keyEnergies.indices.contains(k.keyIndex) ? Double(keyEnergies[k.keyIndex]) : 0.0
                        let glow = min(1.0, log2(1.0 + energy * 80_000.0) * 0.26)

                        if !isDown {
                            context.fill(
                                Path(roundedRect: k.rect.offsetBy(dx: 1.4, dy: 2.4), cornerRadius: 2.5),
                                with: .color(.black.opacity(0.38))
                            )
                        }

                        let outerRect = isDown ? k.rect.offsetBy(dx: 0, dy: 1.4) : k.rect
                        let outerPath = Path(roundedRect: outerRect, cornerRadius: 2.4)
                        context.fill(
                            outerPath,
                            with: .linearGradient(
                                Gradient(colors: [
                                    Color(red: 0.08, green: 0.08, blue: 0.10),
                                    Color(red: 0.03, green: 0.03, blue: 0.04),
                                ]),
                                startPoint: CGPoint(x: outerRect.midX, y: outerRect.minY),
                                endPoint: CGPoint(x: outerRect.midX, y: outerRect.maxY)
                            )
                        )

                        let crownRect = CGRect(
                            x: outerRect.minX + max(1.0, outerRect.width * 0.13),
                            y: outerRect.minY + 1.0,
                            width: max(1.5, outerRect.width * 0.74),
                            height: max(4.0, outerRect.height - (isDown ? 3.5 : 6.0))
                        )
                        let crownTop = isDown
                            ? Color(red: 0.24, green: 0.22, blue: 0.19)
                            : Color(red: 0.26, green: 0.26, blue: 0.30)
                        let crownBot = Color(
                            red: 0.10 + 0.48 * glow,
                            green: 0.10 + 0.34 * glow,
                            blue: 0.12 + 0.08 * glow
                        )
                        context.fill(
                            Path(roundedRect: crownRect, cornerRadius: 1.6),
                            with: .linearGradient(
                                Gradient(colors: [crownTop, crownBot]),
                                startPoint: CGPoint(x: crownRect.midX, y: crownRect.minY),
                                endPoint: CGPoint(x: crownRect.midX, y: crownRect.maxY)
                            )
                        )

                        context.stroke(
                            outerPath,
                            with: .color(isSelected ? s.highlightBright : Color.white.opacity(0.14)),
                            lineWidth: isSelected ? 1.3 : 0.55
                        )
                    }
                }
                #if canImport(UIKit)
                canvas.overlay {
                    MultiTouchKeyboardOverlay(
                        slots: keys,
                        onNoteOn: onNoteOn,
                        onNoteOff: onNoteOff,
                        onActiveMIDIsChanged: { activeTouchMIDIs = $0 }
                    )
                }
                #else
                canvas.gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if let hit = KeyboardLayout.hitTestKey(at: value.location, slots: keys) {
                                let relY = Double((value.location.y - hit.rect.minY) / max(1.0, hit.rect.height))
                                let clampedHit = max(0.12, min(1.0, relY))
                                if !activeTouchMIDIs.contains(hit.midi) || activeTouchMIDIs.count != 1 {
                                    for prev in activeTouchMIDIs where prev != hit.midi {
                                        onNoteOff(prev)
                                    }
                                    if !activeTouchMIDIs.contains(hit.midi) {
                                        onNoteOn(hit.midi, clampedHit)
                                    }
                                    activeTouchMIDIs = [hit.midi]
                                }
                            } else if !activeTouchMIDIs.isEmpty {
                                for prev in activeTouchMIDIs {
                                    onNoteOff(prev)
                                }
                                activeTouchMIDIs.removeAll()
                            }
                        }
                        .onEnded { _ in
                            for prev in activeTouchMIDIs {
                                onNoteOff(prev)
                            }
                            activeTouchMIDIs.removeAll()
                        }
                )
                #endif
            }

            if cheekWidth > 0 {
                CabinetCheekblock(width: cheekWidth)
            }
        }
        #if os(iOS)
        .defersSystemGestures(on: .bottom)
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Piano Keyboard")
        .accessibilityValue("\(midiRange.count) keys")
    }
}

// MARK: - 1:1 Key-Aligned Per-Key Parameter Curve Editor

public struct KeyCurveEditor: View {
    public let midiRange: ClosedRange<Int>
    public var baseMIDI: Int
    public var isBipolarZeroCentered: Bool
    public var selectedKeyIndex: Int?
    public var highlightedKeyIndices: ClosedRange<Int>?
    public var keyDownMask: [Bool]
    public var keyEnergies: [Float]
    public var hudTitle: String
    public var hudSummary: String
    public var accent: Color?
    public var accentRole: AccentRole
    public var cheekWidth: CGFloat
    public let normalizedValueForKey: (Int) -> Double
    public let onPaintKey: (Int, Double) -> Void
    public var onSelectKey: ((Int) -> Void)?
    public var onBeginEdit: (() -> Void)?
    public var onEndEdit: (() -> Void)?

    @Environment(\.instrumentTheme) private var theme
    @State private var lastPaintedKey: Int?
    @State private var lastPaintedNorm: Double?

    public init(
        midiRange: ClosedRange<Int> = 21...108,
        baseMIDI: Int = 21,
        isBipolarZeroCentered: Bool = false,
        selectedKeyIndex: Int? = nil,
        highlightedKeyIndices: ClosedRange<Int>? = nil,
        keyDownMask: [Bool] = [],
        keyEnergies: [Float] = [],
        hudTitle: String = "",
        hudSummary: String = "",
        accent: Color? = nil,
        accentRole: AccentRole = .primary,
        cheekWidth: CGFloat = 16.0,
        normalizedValueForKey: @escaping (Int) -> Double,
        onPaintKey: @escaping (Int, Double) -> Void,
        onSelectKey: ((Int) -> Void)? = nil,
        onBeginEdit: (() -> Void)? = nil,
        onEndEdit: (() -> Void)? = nil
    ) {
        self.midiRange = midiRange
        self.baseMIDI = baseMIDI
        self.isBipolarZeroCentered = isBipolarZeroCentered
        self.selectedKeyIndex = selectedKeyIndex
        self.highlightedKeyIndices = highlightedKeyIndices
        self.keyDownMask = keyDownMask
        self.keyEnergies = keyEnergies
        self.hudTitle = hudTitle
        self.hudSummary = hudSummary
        self.accent = accent
        self.accentRole = accentRole
        self.cheekWidth = cheekWidth
        self.normalizedValueForKey = normalizedValueForKey
        self.onPaintKey = onPaintKey
        self.onSelectKey = onSelectKey
        self.onBeginEdit = onBeginEdit
        self.onEndEdit = onEndEdit
    }

    public var body: some View {
        let s = theme.surface
        let accentColor = accent ?? s.color(for: accentRole)
        let fullSpanCount = midiRange.count

        HStack(spacing: 0) {
            if cheekWidth > 0 {
                CabinetCheekblock(width: cheekWidth)
            }

            ZStack(alignment: .topLeading) {
                GeometryReader { geo in
                    let slots = KeyboardLayout.computeSlots(
                        size: geo.size,
                        midiRange: midiRange,
                        baseMIDI: baseMIDI,
                        topInset: 0
                    )

                    Canvas { context, size in
                        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(s.recessedWell))

                        for slot in slots {
                            let laneRect = CGRect(x: slot.slotMinX, y: 0, width: slot.slotWidth, height: size.height)
                            if slot.isBlack {
                                context.fill(Path(laneRect), with: .color(.black.opacity(0.36)))
                            } else {
                                context.fill(Path(laneRect), with: .color(s.primaryText.opacity(0.018)))
                            }

                            if let hl = highlightedKeyIndices,
                               hl.count < fullSpanCount,
                               hl.contains(slot.keyIndex) {
                                context.fill(Path(laneRect), with: .color(accentColor.opacity(0.065)))
                            }
                        }

                        for g in [0.25, 0.50, 0.75] {
                            let gy = size.height * (1.0 - g)
                            var p = Path()
                            p.move(to: CGPoint(x: 0, y: gy))
                            p.addLine(to: CGPoint(x: size.width, y: gy))
                            context.stroke(
                                p,
                                with: .color(s.primaryAccent.opacity(g == 0.50 && isBipolarZeroCentered ? 0.36 : 0.09)),
                                lineWidth: g == 0.50 && isBipolarZeroCentered ? 1.0 : 0.6
                            )
                        }

                        var curvePath = Path()
                        var startedCurve = false

                        for slot in slots {
                            let k = slot.keyIndex
                            let norm = max(0.0, min(1.0, normalizedValueForKey(k)))
                            let y = size.height * (1.0 - CGFloat(norm))
                            let isSelected = (selectedKeyIndex == k)
                            let isDown = keyDownMask.indices.contains(k) && keyDownMask[k]
                            let energy = keyEnergies.indices.contains(k) ? Double(keyEnergies[k]) : 0.0
                            let energyGlow = min(1.0, log2(1.0 + energy * 80_000.0) * 0.30)

                            if slot.midi % 12 == 0 {
                                var octLine = Path()
                                octLine.move(to: CGPoint(x: slot.rect.minX, y: 0))
                                octLine.addLine(to: CGPoint(x: slot.rect.minX, y: size.height))
                                context.stroke(octLine, with: .color(s.primaryAccent.opacity(0.18)), lineWidth: 0.7)

                                let label = Text("C\((slot.midi / 12) - 1)")
                                    .font(.system(size: 8.5, weight: .bold, design: s.headerFontDesign))
                                    .foregroundStyle(s.primaryAccent.opacity(0.55))
                                context.draw(label, at: CGPoint(x: slot.midX, y: size.height - 8), anchor: .center)
                            }

                            if isSelected {
                                var beam = Path()
                                beam.move(to: CGPoint(x: slot.midX, y: 0))
                                beam.addLine(to: CGPoint(x: slot.midX, y: size.height))
                                context.stroke(
                                    beam,
                                    with: .color(s.highlightBright.opacity(0.65)),
                                    style: StrokeStyle(lineWidth: 1.3, dash: [3, 2])
                                )
                            }

                            let barW = max(1.5, slot.slotWidth - (slot.isBlack ? 1.6 : 1.0))
                            let barX = slot.midX - barW * 0.5
                            let barRect: CGRect
                            if isBipolarZeroCentered {
                                let midY = size.height * 0.5
                                barRect = CGRect(
                                    x: barX,
                                    y: min(midY, y),
                                    width: barW,
                                    height: max(1.5, abs(midY - y))
                                )
                            } else {
                                barRect = CGRect(
                                    x: barX,
                                    y: y,
                                    width: barW,
                                    height: max(1.5, size.height - y)
                                )
                            }

                            let inHighlight = highlightedKeyIndices?.contains(k) ?? true
                            let barColor: Color
                            if isSelected {
                                barColor = s.highlightBright
                            } else if isDown || energyGlow > 0.08 {
                                barColor = s.tertiaryAccent
                            } else {
                                let baseOpacity = inHighlight ? (slot.isBlack ? 0.52 : 0.76) : 0.22
                                barColor = accentColor.opacity(baseOpacity)
                            }

                            context.fill(Path(roundedRect: barRect, cornerRadius: 1.2), with: .color(barColor))

                            let pt = CGPoint(x: slot.midX, y: y)
                            if !startedCurve {
                                curvePath.move(to: pt)
                                startedCurve = true
                            } else {
                                curvePath.addLine(to: pt)
                            }
                        }

                        context.stroke(curvePath, with: .color(s.primaryText.opacity(0.85)), lineWidth: 1.3)
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { val in
                                if lastPaintedKey == nil {
                                    onBeginEdit?()
                                }
                                guard let hitSlot = KeyboardLayout.hitTestColumn(atX: val.location.x, slots: slots) else {
                                    return
                                }
                                let k = hitSlot.keyIndex
                                let norm = max(0.0, min(1.0, 1.0 - Double(val.location.y / max(1.0, geo.size.height))))
                                onSelectKey?(k)

                                if let prevK = lastPaintedKey, let prevN = lastPaintedNorm, abs(k - prevK) > 1 {
                                    let lo = min(prevK, k)
                                    let hi = max(prevK, k)
                                    for stepK in lo...hi {
                                        let t = Double(stepK - prevK) / Double(k - prevK)
                                        let interp = prevN + t * (norm - prevN)
                                        onPaintKey(stepK, interp)
                                    }
                                } else {
                                    onPaintKey(k, norm)
                                }
                                lastPaintedKey = k
                                lastPaintedNorm = norm
                            }
                            .onEnded { _ in
                                lastPaintedKey = nil
                                lastPaintedNorm = nil
                                onEndEdit?()
                            }
                    )
                }

                if !hudTitle.isEmpty || !hudSummary.isEmpty {
                    HStack(spacing: 6) {
                        if !hudTitle.isEmpty {
                            Text(hudTitle)
                                .font(.system(size: 9.5, weight: .bold, design: s.labelFontDesign))
                                .foregroundStyle(accentColor)
                        }
                        if !hudTitle.isEmpty && !hudSummary.isEmpty {
                            Text("│")
                                .foregroundStyle(.white.opacity(0.25))
                        }
                        if !hudSummary.isEmpty {
                            Text(hudSummary)
                                .font(.system(size: 9.5, weight: .semibold, design: s.readoutFontDesign))
                                .foregroundStyle(s.primaryText.opacity(0.92))
                        }
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Color.black.opacity(0.68), in: RoundedRectangle(cornerRadius: s.controlCornerRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: s.controlCornerRadius)
                            .strokeBorder(accentColor.opacity(0.35), lineWidth: 0.7)
                    )
                    .padding(7)
                    .allowsHitTesting(false)
                }
            }
            .overlay(Rectangle().strokeBorder(s.borderHairline, lineWidth: 0.7))

            if cheekWidth > 0 {
                CabinetCheekblock(width: cheekWidth)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hudTitle.isEmpty ? "Key Curve Editor" : hudTitle)
        .accessibilityValue(hudSummary)
    }
}
