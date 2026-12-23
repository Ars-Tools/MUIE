//
//  MusicalTyping.swift
//  MUIE.Panels — Vanilla QWERTY Computer Keyboard Musical Typing State Machine & View Modifier
//

import SwiftUI

/// Reusable QWERTY musical typing state machine mapping computer keys (`A..;`) to chromatic MIDI notes,
/// `Z`/`X` to octave shifts, and optional Spacebar to sustain pedal.
///
/// Tracks each held physical character key's originally triggered MIDI note so changing octaves mid-hold
/// never leaves stuck notes.
public struct QWERTYKeyboardMapper: Sendable, Equatable {
    public static let defaultSemitoneMap: [Character: Int] = [
        "a": 0, "w": 1, "s": 2, "e": 3, "d": 4,
        "f": 5, "t": 6, "g": 7, "y": 8, "h": 9,
        "u": 10, "j": 11, "k": 12, "o": 13, "l": 14,
        "p": 15, ";": 16,
    ]

    public static let pitchClassNames = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]

    public var baseMIDI: Int
    public var baseMIDIRange: ClosedRange<Int>
    public var midiClampRange: ClosedRange<Int>
    public var handlesSpacebarSustain: Bool

    private var activeNoteByKey: [Character: Int] = [:]

    public var heldNotes: Set<Int> {
        Set(activeNoteByKey.values)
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
        onNoteOn: (Int) -> Void,
        onSustainChanged: ((Bool) -> Void)? = nil
    ) -> Bool {
        let lower = Character(character.lowercased())
        if handlesSpacebarSustain && lower == " " {
            onSustainChanged?(true)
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
        onNoteOn(midi)
        return true
    }

    /// Processes a computer key-up event, releasing the exact note triggered by `character`.
    public mutating func handleKeyUp(
        _ character: Character,
        onNoteOff: (Int) -> Void,
        onSustainChanged: ((Bool) -> Void)? = nil
    ) -> Bool {
        let lower = Character(character.lowercased())
        if handlesSpacebarSustain && lower == " " {
            onSustainChanged?(false)
            return true
        }
        if let activeMIDI = activeNoteByKey.removeValue(forKey: lower) {
            if !activeNoteByKey.values.contains(activeMIDI) {
                onNoteOff(activeMIDI)
            }
            return true
        }
        return Self.defaultSemitoneMap[lower] != nil
    }

    /// Releases all currently held QWERTY notes.
    public mutating func releaseAll(onNoteOff: (Int) -> Void) {
        let uniqueNotes = Set(activeNoteByKey.values)
        activeNoteByKey.removeAll()
        for midi in uniqueNotes {
            onNoteOff(midi)
        }
    }

    public static func noteName(forMIDI midi: Int) -> String {
        let clamped = max(0, min(127, midi))
        return "\(pitchClassNames[clamped % 12])\((clamped / 12) - 1)"
    }
}

extension View {
    /// Attaches vanilla computer-keyboard musical typing handlers (`onKeyDown` / `onKeyUp` + optional Escape handler).
    public func musicalKeyHandling(
        isInputSuspended: @escaping () -> Bool = { false },
        onEscape: (() -> Bool)? = nil,
        onKeyDown: @escaping (Character) -> Bool,
        onKeyUp: @escaping (Character) -> Bool
    ) -> some View {
        self
            .focusable()
            .focusEffectDisabled()
            .onKeyPress(phases: [.down, .up]) { keyPress in
                if keyPress.phase == .down, keyPress.key == .escape, let onEscape, onEscape() {
                    return .handled
                }
                if keyPress.phase == .down && isInputSuspended() {
                    return .ignored
                }
                guard let ch = keyPress.characters.first else { return .ignored }
                if keyPress.phase == .down {
                    return onKeyDown(ch) ? .handled : .ignored
                } else if keyPress.phase == .up {
                    return onKeyUp(ch) ? .handled : .ignored
                }
                return .ignored
            }
    }
}
