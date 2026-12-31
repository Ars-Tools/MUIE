//
//  ControlTests.swift
//  MUIE ControlTests — Verification of Circular Rotary Knob Angle Mapping & Edge Cases
//

import Controls
import CoreGraphics
import Foundation
import Style
import SwiftUI
import Testing

@Suite("MUIE Controls Rotary Knob Tests")
struct ControlTests {
    private let center = CGPoint(x: 25.0, y: 25.0)
    private let radius: Double = 20.0

    /// Returns a point at `angleDegrees` (screen-space: `0°` = 3 o'clock, `+90°` = 6 o'clock) from `center`.
    private func point(atDegrees deg: Double, radius r: Double? = nil) -> CGPoint {
        let dist = r ?? radius
        let rad = deg * (.pi / 180.0)
        return CGPoint(
            x: center.x + CGFloat(cos(rad) * dist),
            y: center.y + CGFloat(sin(rad) * dist)
        )
    }

    @Test("Cardinal sweep positions align 1:1 with drawn 270° arc (7:30 = 0.0, 12:00 = 0.5, 4:30 = 1.0)")
    func cardinalSweepAngles() {
        // Min: 7:30 (135°)
        let minVal = KnobRotaryMath.normalizedValue(
            for: point(atDegrees: 135.0),
            center: center,
            previousNormalized: 0.5
        )
        #expect(abs(minVal - 0.0) < 1.0e-9)

        // 9 o'clock (180°) -> 45° / 270° = 1/6
        let nineVal = KnobRotaryMath.normalizedValue(
            for: point(atDegrees: 180.0),
            center: center,
            previousNormalized: 0.5
        )
        #expect(abs(nineVal - (1.0 / 6.0)) < 1.0e-9)

        // Mid: 12 o'clock (270° / -90°) -> 135° / 270° = 0.5
        let midVal = KnobRotaryMath.normalizedValue(
            for: point(atDegrees: 270.0),
            center: center,
            previousNormalized: 0.5
        )
        #expect(abs(midVal - 0.5) < 1.0e-9)

        // 3 o'clock (0° / 360°) -> 225° / 270° = 5/6
        let threeVal = KnobRotaryMath.normalizedValue(
            for: point(atDegrees: 0.0),
            center: center,
            previousNormalized: 0.5
        )
        #expect(abs(threeVal - (5.0 / 6.0)) < 1.0e-9)

        // Max: 4:30 (45° / 405°) -> 270° / 270° = 1.0
        let maxVal = KnobRotaryMath.normalizedValue(
            for: point(atDegrees: 45.0),
            center: center,
            previousNormalized: 0.5
        )
        #expect(abs(maxVal - 1.0) < 1.0e-9)

        // Full round-trip against angleDegrees(forNormalized:) across the entire 270° sweep
        for step in 0...27 {
            let expected = Double(step) / 27.0
            let deg = KnobRotaryMath.angleDegrees(forNormalized: expected)
            let mapped = KnobRotaryMath.normalizedValue(
                for: point(atDegrees: deg),
                center: center,
                previousNormalized: expected,
                enforceAntiWraparound: true
            )
            #expect(abs(mapped - expected) < 1.0e-9)
        }
    }

    @Test("Center dead-zone (< 4.0 pt) preserves previous value without jitter")
    func centerDeadZonePreservation() {
        let preserved = 0.63
        // Exact center (0 pt)
        #expect(KnobRotaryMath.normalizedValue(for: center, center: center, previousNormalized: preserved) == preserved)

        // Just inside default 4.0 pt radius at arbitrary angles
        for deg in stride(from: 0.0, to: 360.0, by: 30.0) {
            let p = point(atDegrees: deg, radius: 3.99)
            let result = KnobRotaryMath.normalizedValue(for: p, center: center, previousNormalized: preserved)
            #expect(result == preserved)
        }

        // At or beyond 4.0 pt radius, angle tracking activates
        let outside = point(atDegrees: 270.0, radius: 4.0)
        let tracked = KnobRotaryMath.normalizedValue(for: outside, center: center, previousNormalized: preserved)
        #expect(abs(tracked - 0.5) < 1.0e-9)
    }

    @Test("Bottom dead-zone clamps smoothly to 0.0 or 1.0 depending on side")
    func bottomDeadZoneClamping() {
        // Initial touch (enforceAntiWraparound: false) splits at 6 o'clock (90°):
        // 5 o'clock (60°) -> 1.0; 7 o'clock (120°) -> 0.0
        let fiveOClock = KnobRotaryMath.normalizedValue(
            for: point(atDegrees: 60.0),
            center: center,
            previousNormalized: 0.5,
            enforceAntiWraparound: false
        )
        #expect(fiveOClock == 1.0)

        let sevenOClock = KnobRotaryMath.normalizedValue(
            for: point(atDegrees: 120.0),
            center: center,
            previousNormalized: 0.5,
            enforceAntiWraparound: false
        )
        #expect(sevenOClock == 0.0)

        // Approaching from high end (prev > 0.5): entire bottom gap stays pinned at 1.0
        for deg in [50.0, 60.0, 90.0, 120.0, 130.0] {
            let v = KnobRotaryMath.normalizedValue(
                for: point(atDegrees: deg),
                center: center,
                previousNormalized: 0.92
            )
            #expect(v == 1.0)
        }

        // Approaching from low end (prev < 0.5): entire bottom gap stays pinned at 0.0
        for deg in [130.0, 120.0, 90.0, 60.0, 50.0] {
            let v = KnobRotaryMath.normalizedValue(
                for: point(atDegrees: deg),
                center: center,
                previousNormalized: 0.08
            )
            #expect(v == 0.0)
        }
    }

    @Test("Anti-wraparound prevents 1.0 -> 0.0 and 0.0 -> 1.0 teleportation when crossing 6 o'clock")
    func antiWraparoundAcrossSixOClock() {
        // Sweep clockwise past max (4:30 = 45°), across 6 o'clock (90°), past 7:30 (135°) into 8:30 (165°)
        var u = 0.85
        let clockwisePastMaxAngles = [30.0, 45.0, 60.0, 90.0, 120.0, 135.0, 150.0, 165.0]
        for deg in clockwisePastMaxAngles {
            u = KnobRotaryMath.normalizedValue(for: point(atDegrees: deg), center: center, previousNormalized: u)
            #expect(u >= 0.85, "Clockwise drag across 6 o'clock teleported to \(u) at \(deg)°")
        }
        #expect(u == 1.0)

        // Reversing counter-clockwise back past 4:30 into 4:00 (30°) resumes smooth tracking
        u = KnobRotaryMath.normalizedValue(for: point(atDegrees: 30.0), center: center, previousNormalized: u)
        #expect(abs(u - (255.0 / 270.0)) < 1.0e-9)

        // Sweep counter-clockwise past min (7:30 = 135°), across 6 o'clock (90°), past 4:30 (45°) into 3:30 (15°)
        u = 0.15
        let counterClockwisePastMinAngles = [150.0, 135.0, 120.0, 90.0, 60.0, 45.0, 30.0, 15.0]
        for deg in counterClockwisePastMinAngles {
            u = KnobRotaryMath.normalizedValue(for: point(atDegrees: deg), center: center, previousNormalized: u)
            #expect(u <= 0.15, "Counter-clockwise drag across 6 o'clock teleported to \(u) at \(deg)°")
        }
        #expect(u == 0.0)

        // Reversing clockwise back past 7:30 into 8:00 (150°) resumes smooth tracking
        u = KnobRotaryMath.normalizedValue(for: point(atDegrees: 150.0), center: center, previousNormalized: u)
        #expect(abs(u - (15.0 / 270.0)) < 1.0e-9)

        // Direct single-frame skip across the entire bottom dead-zone also stays clamped
        let skipHighToLow = KnobRotaryMath.normalizedValue(
            for: point(atDegrees: 145.0),
            center: center,
            previousNormalized: 0.98
        )
        #expect(skipHighToLow == 1.0)

        let skipLowToHigh = KnobRotaryMath.normalizedValue(
            for: point(atDegrees: 35.0),
            center: center,
            previousNormalized: 0.02
        )
        #expect(skipLowToHigh == 0.0)
    }

    @Test("Initial arc engagement allows direct jump from any starting value without wraparound lock")
    func initialArcEngagementDirectJump() {
        // Knob starts at 0.0, user clicks directly at 3 o'clock (0° -> 5/6) or 4:30 (45° -> 1.0)
        let directMax = KnobRotaryMath.normalizedValue(
            for: point(atDegrees: 45.0),
            center: center,
            previousNormalized: 0.0,
            enforceAntiWraparound: false
        )
        #expect(abs(directMax - 1.0) < 1.0e-9)

        // Knob starts at 1.0, user clicks directly at 7:30 (135° -> 0.0)
        let directMin = KnobRotaryMath.normalizedValue(
            for: point(atDegrees: 135.0),
            center: center,
            previousNormalized: 1.0,
            enforceAntiWraparound: false
        )
        #expect(abs(directMin - 0.0) < 1.0e-9)
    }

    @Test("Wheel thumb position eliminates edge parallax and ValueMapping/KnobRotaryMath guard NaN")
    func wheelZeroParallaxAndNaNSafety() {
        // Total width 64, thumbWidth 11, edgeInset 2 -> thumb center spans [7.5 ... 56.5]
        #expect(abs(Wheel.normalizedThumbPosition(forLocationX: 7.5, totalWidth: 64) - 0.0) < 1.0e-9)
        #expect(abs(Wheel.normalizedThumbPosition(forLocationX: 32.0, totalWidth: 64) - 0.5) < 1.0e-9)
        #expect(abs(Wheel.normalizedThumbPosition(forLocationX: 56.5, totalWidth: 64) - 1.0) < 1.0e-9)
        #expect(Wheel.normalizedThumbPosition(forLocationX: .nan, totalWidth: 64) == 0.0)

        let logMap = ValueMapping.logarithmic(20.0...20_000.0)
        #expect(logMap.toNormalized(.nan) == 0.0)
        #expect(logMap.fromNormalized(.nan) == 20.0)
        #expect(KnobRotaryMath.angleDegrees(forNormalized: .nan) == KnobRotaryMath.startAngleDegrees)
        #expect(KnobRotaryMath.normalizedValue(for: point(atDegrees: 270.0), center: center, previousNormalized: .nan) == 0.5)
    }

    @MainActor
    @Test("ParameterSlot mapping propagates to Knob and Slider, and asciiUppercased preserves Greek SI symbols")
    func parameterSlotMappingAndGreekUppercasing() {
        #expect("Hammer β, String ρ, Decay μs, Load Ω".asciiUppercased == "HAMMER β, STRING ρ, DECAY μS, LOAD Ω")

        let logSlot = ValueSlot(
            identifier: "cutoff",
            displayName: "Cutoff",
            unitName: "Hz",
            mapping: .logarithmic(20.0...20_000.0),
            defaultValue: 632.4555
        )
        let knob = Knob(slot: logSlot)
        let slider = Controls.Slider(slot: logSlot)
        #expect(knob.mapping == .logarithmic(20.0...20_000.0))
        #expect(slider.mapping == .logarithmic(20.0...20_000.0))
        #expect(slider.range == 20.0...20_000.0)
    }
}
