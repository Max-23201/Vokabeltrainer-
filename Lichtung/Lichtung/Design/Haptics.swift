import CoreHaptics
import UIKit

/// Fühlbare Rückmeldung: Sand unter dem Finger, wenn ein Foto zerfällt, ein klarer Klick, wenn es bleibt.
@MainActor
final class Haptics {
    private var engine: CHHapticEngine?
    private var sand: CHHapticAdvancedPatternPlayer?
    private var isSandRunning = false
    private let click = UIImpactFeedbackGenerator(style: .rigid)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let isSupported = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    func prepare() {
        click.prepare()
        guard isSupported, engine == nil else { return }
        do {
            let engine = try CHHapticEngine()
            engine.isAutoShutdownEnabled = true
            engine.resetHandler = { [weak self] in
                DispatchQueue.main.async {
                    self?.sand = nil
                    self?.isSandRunning = false
                    try? self?.engine?.start()
                }
            }
            engine.stoppedHandler = { [weak self] _ in
                DispatchQueue.main.async {
                    self?.sand = nil
                    self?.isSandRunning = false
                }
            }
            try engine.start()
            self.engine = engine
        } catch {
            engine = nil
        }
    }

    /// Rieseln, solange das Foto unter dem Finger zerfällt (0 bis 1)
    func sand(_ level: Double) {
        guard isSupported, let engine else { return }
        if level < 0.02 {
            guard isSandRunning else { return }
            try? sand?.stop(atTime: CHHapticTimeImmediate)
            isSandRunning = false
            return
        }
        if sand == nil {
            let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.55),
            ], relativeTime: 0, duration: 30)
            guard let pattern = try? CHHapticPattern(events: [event], parameters: []) else { return }
            sand = try? engine.makeAdvancedPlayer(with: pattern)
            sand?.loopEnabled = true
        }
        // Körnig statt gleichmäßig: Die Stärke zittert ein wenig.
        let intensity = Float(level * Double.random(in: 0.35...0.75))
        if !isSandRunning {
            try? engine.start()
            try? sand?.start(atTime: CHHapticTimeImmediate)
            isSandRunning = true
        }
        try? sand?.sendParameters([
            CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: intensity, relativeTime: 0),
            CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: Float.random(in: -0.25...0.1), relativeTime: 0),
        ], atTime: CHHapticTimeImmediate)
    }

    private func play(_ events: [CHHapticEvent]) -> Bool {
        guard isSupported, let engine, let pattern = try? CHHapticPattern(events: events, parameters: []),
              let player = try? engine.makePlayer(with: pattern) else { return false }
        do {
            try engine.start()
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            return false
        }
    }

    private func grain(_ time: Double, _ intensity: Double, _ sharpness: Double) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(intensity)),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(sharpness)),
        ], relativeTime: time)
    }

    /// Foto ist weg: Körner prasseln und laufen aus.
    func crumble() {
        sand(0)
        var time = 0.0
        let events = (0..<15).map { i -> CHHapticEvent in
            defer { time += 0.014 + 0.006 * Double(i) * Double.random(in: 0.4...1) }
            return grain(time, 0.75 * pow(0.84, Double(i)), Double.random(in: 0.25...0.7))
        }
        if !play(events) { soft.impactOccurred(intensity: 0.8) }
    }

    /// Foto bleibt.
    func stay() {
        sand(0)
        if !play([grain(0, 0.8, 0.95), grain(0.055, 0.35, 0.6)]) { click.impactOccurred(intensity: 0.8) }
    }

    func tap() { soft.impactOccurred(intensity: 0.7) }

    /// Finale: Staub sammelt sich und rastet ein.
    func gather() {
        var events = (0..<34).map { i -> CHHapticEvent in
            let t = Double(i) / 33
            return grain(0.2 + t * 1.9, 0.12 + 0.35 * t * t, 0.2 + 0.4 * t)
        }
        events.append(grain(2.32, 1, 0.5))
        events.append(grain(2.42, 0.5, 0.8))
        if !play(events) { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }
}
