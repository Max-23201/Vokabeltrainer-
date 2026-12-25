import Foundation

/// Gedämpfte Feder. Lässt sich jederzeit umlenken, ohne dass die Bewegung springt.
struct Spring {
    var value: Double
    var target: Double
    var velocity: Double = 0
    var stiffness: Double
    var damping: Double

    init(_ value: Double = 0, stiffness: Double = 210, damping: Double = 25) {
        self.value = value
        self.target = value
        self.stiffness = stiffness
        self.damping = damping
    }

    var isAtRest: Bool { value == target && velocity == 0 }

    mutating func snap(to newValue: Double) {
        value = newValue
        target = newValue
        velocity = 0
    }

    mutating func tune(stiffness: Double, damping: Double) {
        self.stiffness = stiffness
        self.damping = damping
    }

    mutating func step(_ dt: Double) {
        guard !isAtRest, dt > 0 else { return }
        let steps = max(1, Int((dt / 0.004).rounded(.up)))
        let h = dt / Double(steps)
        for _ in 0..<steps {
            velocity += (-stiffness * (value - target) - damping * velocity) * h
            value += velocity * h
        }
        if abs(value - target) < 0.0006, abs(velocity) < 0.004 {
            value = target
            velocity = 0
        }
    }
}

func clamp(_ value: Double, _ low: Double = 0, _ high: Double = 1) -> Double { min(high, max(low, value)) }
func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

/// Weicher Übergang von 0 nach 1 (Smoothstep)
func smooth(_ t: Double) -> Double {
    let x = clamp(t)
    return x * x * (3 - 2 * x)
}
