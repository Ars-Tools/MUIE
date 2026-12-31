//
//  MusicalTyping.swift
//  MUIE.Panels — Vanilla QWERTY Computer Keyboard Musical Typing State Machine & View Modifier
//

import SwiftUI

/// Reusable QWERTY musical typing state machine mapping computer keys (`A..;`) to chromatic MIDI notes,
/// `Z`/`X` to octave shifts, and optional Spacebar to sustain pedal.
///
/// Tracks each held physical key's originally triggered MIDI note so changing octaves or modifiers mid-hold
/// never leaves stuck notes.
public struct QWERTYKeyboardMapper: Sendable, Equatable {
    public static let defaultSemitoneMap: [Character: Int] = [
        "a": 0, "w": 1, "s": 2, "e": 3, "d": 4,
        "f": 5, "t": 6, "g": 7, "y": 8, "h": 9,
        "u": 10, "j": 11, "k": 12, "o": 13, "l": 14,
        "p": 15, ";": 16,
    ]

    /// Common US-ANSI shifted punctuation pairs back to their unshifted musical key character.
    private static let shiftedPunctuationFallback: [Character: Character] = [
        ":": ";",
    ]

    public static let pitchClassNames = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]

    public var baseMIDI: Int
    public var baseMIDIRange: ClosedRange<Int>
    public var midiClampRange: ClosedRange<Int>
    public var handlesSpacebarSustain: Bool

    private var activeNoteByKey: [Character: Int] = [:]
    private var characterByKeyCode: [UInt16: Character] = [:]
    private var isSpacebarSustainHeld: Bool = false

    public var heldNotes: Set<Int> {
        Set(activeNoteByKey.values)
    }

    public var isSustainHeld: Bool {
        isSpacebarSustainHeld
    }

    public init(
        baseMIDI: Int = 60,
        baseMIDIRange: ClosedRange<Int> = 24...96,
        midiClampRange: ClosedRange<Int> = 0...127,
        handlesSpacebarSustain: Bool = true
    ) {
        self.baseMIDIRange = baseMIDIRange
        self.midiClampRange = midiClampRange
        self.baseMIDI = min(baseMIDIRange.upperBound, max(baseMIDIRange.lowerBound, baseMIDI))
        self.handlesSpacebarSustain = handlesSpacebarSustain
    }

    /// Processes a computer key-down event, invoking `onNoteOn` or `onSustainChanged` if handled.
    public mutating func handleKeyDown(
        _ character: Character,
        keyCode: UInt16? = nil,
        onNoteOn: (Int) -> Void,
        onSustainChanged: ((Bool) -> Void)? = nil
    ) -> Bool {
        let lower = Character(character.lowercased())
        if handlesSpacebarSustain && lower == " " {
            if !isSpacebarSustainHeld {
                isSpacebarSustainHeld = true
                if let keyCode { characterByKeyCode[keyCode] = " " }
                onSustainChanged?(true)
            }
            return true
        }
        if lower == "z" {
            baseMIDI = max(baseMIDIRange.lowerBound, baseMIDI - 12)
            return true
        }
        if lower == "x" {
            baseMIDI = min(baseMIDIRange.upperBound, baseMIDI + 12)
            return true
        }
        guard let offset = Self.defaultSemitoneMap[lower] else { return false }
        if activeNoteByKey[lower] != nil {
            return true // Ignore auto-repeat while held
        }
        let midi = min(midiClampRange.upperBound, max(midiClampRange.lowerBound, baseMIDI + offset))
        activeNoteByKey[lower] = midi
        if let keyCode {
            characterByKeyCode[keyCode] = lower
        }
        onNoteOn(midi)
        return true
    }

    /// Processes a computer key-up event, releasing only state actually initiated by `handleKeyDown`.
    public mutating func handleKeyUp(
        _ character: Character,
        keyCode: UInt16? = nil,
        onNoteOff: (Int) -> Void,
        onSustainChanged: ((Bool) -> Void)? = nil
    ) -> Bool {
        let rawLower = Character(character.lowercased())
        let lower: Character
        if let keyCode, let mapped = characterByKeyCode.removeValue(forKey: keyCode) {
            lower = mapped
        } else if activeNoteByKey[rawLower] == nil,
                  let unshifted = Self.shiftedPunctuationFallback[rawLower],
                  activeNoteByKey[unshifted] != nil {
            lower = unshifted
        } else {
            lower = rawLower
        }

        if lower == " " {
            guard isSpacebarSustainHeld else { return false }
            isSpacebarSustainHeld = false
            onSustainChanged?(false)
            return true
        }
        guard let activeMIDI = activeNoteByKey.removeValue(forKey: lower) else {
            return false
        }
        if !activeNoteByKey.values.contains(activeMIDI) {
            onNoteOff(activeMIDI)
        }
        return true
    }

    /// Releases all currently held QWERTY notes and any active Spacebar sustain.
    public mutating func releaseAll(
        onNoteOff: (Int) -> Void,
        onSustainChanged: ((Bool) -> Void)? = nil
    ) {
        let uniqueNotes = Set(activeNoteByKey.values)
        activeNoteByKey.removeAll()
        characterByKeyCode.removeAll()
        for midi in uniqueNotes {
            onNoteOff(midi)
        }
        if isSpacebarSustainHeld {
            isSpacebarSustainHeld = false
            onSustainChanged?(false)
        }
    }

    public static func noteName(forMIDI midi: Int) -> String {
        let clamped = max(0, min(127, midi))
        return "\(pitchClassNames[clamped % 12])\((clamped / 12) - 1)"
    }
}

#if os(macOS)
import AppKit

/// Lowest-priority fallback responder spliced at the tail of an `NSWindow`'s responder chain
/// (after `NSWindow` / `NSWindowController`, immediately before `nil` / `noResponder(for:)`).
///
/// Tracks forwarded key-downs by physical hardware `NSEvent.keyCode` so releasing a key after
/// pressing `Shift`/`Command`/`Option` (e.g. `Shift + ;` reporting `":"` on `keyUp`) always
/// releases the exact originally triggered character.
@MainActor
final class FallbackMusicalKeyResponder: NSResponder {
    private static let nonMusicalModifiers: NSEvent.ModifierFlags = [
        .command, .control, .option, .function, .numericPad,
    ]
    private static let escapeKeyCode: UInt16 = 53

    weak var attachedWindow: NSWindow?
    var isInputSuspended: () -> Bool = { false }
    var onEscape: (() -> Bool)?
    var onReleaseAll: (() -> Void)?
    var onKeyDown: (Character) -> Bool = { _ in false }
    var onKeyUp: (Character) -> Bool = { _ in false }
    private var forwardedCharactersByKeyCode: [UInt16: [Character]] = [:]

    var hasActiveForwardedKeys: Bool {
        !forwardedCharactersByKeyCode.isEmpty
    }

    func releaseActiveKeysIfNeeded() {
        guard hasActiveForwardedKeys else { return }
        forwardedCharactersByKeyCode.removeAll()
        onReleaseAll?()
    }

    static func isTextInputResponder(_ responder: NSResponder?, in window: NSWindow?) -> Bool {
        guard let fr = responder, fr !== window else { return false }
        return (fr is NSText) || (fr is any NSTextInputClient)
    }

    func attachIfNeeded(to targetWindow: NSWindow) {
        if attachedWindow !== targetWindow {
            detach()
            attachedWindow = targetWindow
        }
        var visited = Set<ObjectIdentifier>()
        var cursor: NSResponder = targetWindow
        visited.insert(ObjectIdentifier(cursor))
        while let next = cursor.nextResponder {
            let id = ObjectIdentifier(next)
            if !visited.insert(id).inserted {
                return
            }
            if next === self {
                return
            }
            if let existing = next as? FallbackMusicalKeyResponder {
                existing.detach()
                continue
            }
            cursor = next
        }
        nextResponder = nil
        cursor.nextResponder = self
    }

    func detach() {
        guard let targetWindow = attachedWindow else {
            forwardedCharactersByKeyCode.removeAll()
            nextResponder = nil
            return
        }
        var visited = Set<ObjectIdentifier>()
        var cursor: NSResponder = targetWindow
        visited.insert(ObjectIdentifier(cursor))
        while let next = cursor.nextResponder {
            let id = ObjectIdentifier(next)
            if !visited.insert(id).inserted {
                break
            }
            if next === self {
                cursor.nextResponder = nextResponder
                break
            }
            cursor = next
        }
        forwardedCharactersByKeyCode.removeAll()
        nextResponder = nil
        attachedWindow = nil
    }

    override func keyDown(with event: NSEvent) {
        let hostWindow = attachedWindow ?? event.window
        if Self.isTextInputResponder(hostWindow?.firstResponder, in: hostWindow) {
            releaseActiveKeysIfNeeded()
            super.keyDown(with: event)
            return
        }
        if isInputSuspended() {
            releaseActiveKeysIfNeeded()
            super.keyDown(with: event)
            return
        }
        guard event.modifierFlags.intersection(Self.nonMusicalModifiers).isEmpty else {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == Self.escapeKeyCode, !event.isARepeat, let onEscape, onEscape() {
            return
        }
        guard let ch = Self.primaryCharacter(from: event) else {
            super.keyDown(with: event)
            return
        }
        if onKeyDown(ch) {
            let norm = Character(ch.lowercased())
            var list = forwardedCharactersByKeyCode[event.keyCode] ?? []
            if !list.contains(norm) {
                list.append(norm)
                forwardedCharactersByKeyCode[event.keyCode] = list
            }
            return
        }
        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        let rawCh = Self.primaryCharacter(from: event)
        let norm = rawCh.map { Character($0.lowercased()) }

        if var list = forwardedCharactersByKeyCode[event.keyCode], !list.isEmpty {
            let resolved: Character
            if let norm, let idx = list.firstIndex(of: norm) {
                resolved = list.remove(at: idx)
            } else {
                resolved = list.removeFirst()
            }
            if list.isEmpty {
                forwardedCharactersByKeyCode.removeValue(forKey: event.keyCode)
            } else {
                forwardedCharactersByKeyCode[event.keyCode] = list
            }
            _ = onKeyUp(resolved)
            return
        }

        guard let ch = rawCh else {
            super.keyUp(with: event)
            return
        }
        guard event.modifierFlags.intersection(Self.nonMusicalModifiers).isEmpty else {
            super.keyUp(with: event)
            return
        }
        let hostWindow = attachedWindow ?? event.window
        if Self.isTextInputResponder(hostWindow?.firstResponder, in: hostWindow) {
            super.keyUp(with: event)
            return
        }
        if onKeyUp(ch) {
            return
        }
        super.keyUp(with: event)
    }

    private static func primaryCharacter(from event: NSEvent) -> Character? {
        if let unmodified = event.charactersIgnoringModifiers, let first = unmodified.first {
            return first
        }
        return event.characters?.first
    }
}

@MainActor
final class MusicalKeyAnchorNSView: NSView {
    let responder = FallbackMusicalKeyResponder()
    private weak var observedWindow: NSWindow?
    private var firstResponderObservation: NSKeyValueObservation?

    override var acceptsFirstResponder: Bool { false }
    override var canBecomeKeyView: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow !== window, window != nil {
            responder.onReleaseAll?()
            responder.detach()
            removeWindowObservers()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncWindowAttachment()
    }

    override func layout() {
        super.layout()
        if let win = window {
            responder.attachIfNeeded(to: win)
        }
    }

    func syncWindowAttachment() {
        guard let win = window else {
            removeWindowObservers()
            responder.detach()
            return
        }
        responder.attachIfNeeded(to: win)
        checkFocusSuspension(in: win)
        Task { @MainActor [weak self, weak win] in
            guard let self, let win, self.window === win else { return }
            self.responder.attachIfNeeded(to: win)
            self.checkFocusSuspension(in: win)
        }
        guard observedWindow !== win else { return }
        removeWindowObservers()
        observedWindow = win

        firstResponderObservation = win.observe(\.firstResponder, options: [.new]) { [weak self, weak win] _, _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    guard let self, let win else { return }
                    self.checkFocusSuspension(in: win)
                }
            } else {
                Task { @MainActor [weak self, weak win] in
                    guard let self, let win else { return }
                    self.checkFocusSuspension(in: win)
                }
            }
        }

        let nc = NotificationCenter.default
        nc.addObserver(
            self,
            selector: #selector(handleWindowDidBecomeKey(_:)),
            name: NSWindow.didBecomeKeyNotification,
            object: win
        )
        nc.addObserver(
            self,
            selector: #selector(handleWindowDidResignKey(_:)),
            name: NSWindow.didResignKeyNotification,
            object: win
        )
        nc.addObserver(
            self,
            selector: #selector(handleWindowDidUpdate(_:)),
            name: NSWindow.didUpdateNotification,
            object: win
        )
    }

    private func checkFocusSuspension(in win: NSWindow) {
        if FallbackMusicalKeyResponder.isTextInputResponder(win.firstResponder, in: win)
            || responder.isInputSuspended()
        {
            responder.releaseActiveKeysIfNeeded()
        }
    }

    func teardown() {
        removeWindowObservers()
        responder.onReleaseAll?()
        responder.detach()
    }

    @objc private func handleWindowDidBecomeKey(_ notification: Notification) {
        guard let currentWin = window else { return }
        responder.attachIfNeeded(to: currentWin)
    }

    @objc private func handleWindowDidResignKey(_ notification: Notification) {
        responder.onReleaseAll?()
        responder.detach()
    }

    @objc private func handleWindowDidUpdate(_ notification: Notification) {
        guard let currentWin = window else { return }
        checkFocusSuspension(in: currentWin)
    }

    private func removeWindowObservers() {
        firstResponderObservation?.invalidate()
        firstResponderObservation = nil
        guard let observedWindow else { return }
        let nc = NotificationCenter.default
        nc.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: observedWindow)
        nc.removeObserver(self, name: NSWindow.didResignKeyNotification, object: observedWindow)
        nc.removeObserver(self, name: NSWindow.didUpdateNotification, object: observedWindow)
        self.observedWindow = nil
    }
}

private struct MusicalKeyResponderAnchor: NSViewRepresentable {
    var isInputSuspended: () -> Bool
    var onEscape: (() -> Bool)?
    var onReleaseAll: (() -> Void)?
    var onKeyDown: (Character) -> Bool
    var onKeyUp: (Character) -> Bool

    func makeNSView(context: Context) -> MusicalKeyAnchorNSView {
        let view = MusicalKeyAnchorNSView(frame: .zero)
        updateCallbacks(on: view)
        return view
    }

    func updateNSView(_ nsView: MusicalKeyAnchorNSView, context: Context) {
        updateCallbacks(on: nsView)
        nsView.syncWindowAttachment()
    }

    static func dismantleNSView(_ nsView: MusicalKeyAnchorNSView, coordinator: ()) {
        nsView.teardown()
    }

    private func updateCallbacks(on nsView: MusicalKeyAnchorNSView) {
        nsView.responder.isInputSuspended = isInputSuspended
        nsView.responder.onEscape = onEscape
        nsView.responder.onReleaseAll = onReleaseAll
        nsView.responder.onKeyDown = onKeyDown
        nsView.responder.onKeyUp = onKeyUp
    }
}
#else
private struct NonMacMusicalKeyModifier: ViewModifier {
    var isInputSuspended: () -> Bool
    var onEscape: (() -> Bool)?
    var onReleaseAll: (() -> Void)?
    var onKeyDown: (Character) -> Bool
    var onKeyUp: (Character) -> Bool

    @FocusState private var isFocused: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var heldCharacters: Set<Character> = []

    private func releaseHeldIfNeeded() {
        if !heldCharacters.isEmpty {
            heldCharacters.removeAll()
        }
        onReleaseAll?()
    }

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
            .onChange(of: isFocused) { _, focused in
                if !focused {
                    releaseHeldIfNeeded()
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    releaseHeldIfNeeded()
                }
            }
            .onDisappear {
                releaseHeldIfNeeded()
            }
            .onKeyPress(phases: [.down, .up]) { keyPress in
                switch keyPress.phase {
                case .up:
                    guard let ch = keyPress.characters.first else { return .ignored }
                    let norm = Character(ch.lowercased())
                    let resolved: Character
                    if heldCharacters.remove(norm) != nil {
                        resolved = norm
                    } else if norm == ":", heldCharacters.remove(";") != nil {
                        resolved = ";"
                    } else {
                        resolved = norm
                    }
                    return onKeyUp(resolved) ? .handled : .ignored

                case .down:
                    if isInputSuspended() {
                        if !heldCharacters.isEmpty {
                            releaseHeldIfNeeded()
                        }
                        return .ignored
                    }
                    guard keyPress.modifiers.intersection([.command, .control, .option]).isEmpty else {
                        return .ignored
                    }
                    if keyPress.key == .escape, let onEscape, onEscape() {
                        return .handled
                    }
                    guard let ch = keyPress.characters.first else { return .ignored }
                    if onKeyDown(ch) {
                        heldCharacters.insert(Character(ch.lowercased()))
                        return .handled
                    }
                    return .ignored

                default:
                    return .ignored
                }
            }
    }
}
#endif

extension View {
    /// Attaches vanilla computer-keyboard musical typing handlers (`onKeyDown` / `onKeyUp`,
    /// optional `onEscape`, and optional `onReleaseAll` cleanup when key-window or scene focus is lost).
    ///
    /// On macOS, splices a non-interactive fallback `NSResponder` at the tail of the hosting
    /// `NSWindow`'s responder chain so menu shortcuts, key equivalents, and focused `TextField` /
    /// `NSTextView` editors consume input first without requiring UI-mode suspension flags.
    public func musicalKeyHandling(
        isInputSuspended: @escaping () -> Bool = { false },
        onEscape: (() -> Bool)? = nil,
        onReleaseAll: (() -> Void)? = nil,
        onKeyDown: @escaping (Character) -> Bool,
        onKeyUp: @escaping (Character) -> Bool
    ) -> some View {
        #if os(macOS)
        self.background {
            MusicalKeyResponderAnchor(
                isInputSuspended: isInputSuspended,
                onEscape: onEscape,
                onReleaseAll: onReleaseAll,
                onKeyDown: onKeyDown,
                onKeyUp: onKeyUp
            )
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        #else
        self.modifier(
            NonMacMusicalKeyModifier(
                isInputSuspended: isInputSuspended,
                onEscape: onEscape,
                onReleaseAll: onReleaseAll,
                onKeyDown: onKeyDown,
                onKeyUp: onKeyUp
            )
        )
        #endif
    }
}
