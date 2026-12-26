import Foundation

/// Merkt sich über einen Absturz hinweg, womit die App gerade beschäftigt war.
/// Bricht sie zweimal hintereinander bei derselben Hintergrundarbeit ab, bleibt diese Arbeit einen Tag lang aus. Die App selbst läuft weiter.
final class CrashGuard {
    private let defaults: UserDefaults
    private let version: String
    private var running: String?

    init(defaults: UserDefaults = .standard, version: String = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") {
        self.defaults = defaults
        self.version = version
    }

    private func key(_ step: String, _ name: String) -> String { "abbruch-\(version)-\(step)-\(name)" }

    private func failures(_ step: String) -> Int { defaults.integer(forKey: key(step, "anzahl")) }
    private func setFailures(_ count: Int, _ step: String) { defaults.set(count, forKey: key(step, "anzahl")) }

    /// Vermerkt, dass die Arbeit beginnt. `false` heißt: diesmal lieber auslassen.
    func begin(_ step: String, now: Date = Date()) -> Bool {
        let pause = key(step, "bis")
        if defaults.double(forKey: pause) > now.timeIntervalSince1970 { return false }
        guard failures(step) < 2 else {
            setFailures(0, step)
            defaults.set(now.timeIntervalSince1970 + 86400, forKey: pause)
            return false
        }
        setFailures(failures(step) + 1, step)
        running = step
        return true
    }

    /// Die Arbeit ist geschafft.
    func end(_ step: String) {
        setFailures(0, step)
        running = nil
    }

    /// Die Arbeit wurde absichtlich abgebrochen. Das zählt weder als Erfolg noch als Absturz.
    func abandon(_ step: String) {
        setFailures(max(0, failures(step) - 1), step)
        running = nil
    }

    /// Wird die App im Hintergrund beendet, war das kein Absturz.
    func setPaused(_ paused: Bool) {
        guard let running else { return }
        setFailures(paused ? 0 : 1, running)
    }
}
