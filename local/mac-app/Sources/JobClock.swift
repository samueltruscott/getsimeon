import Foundation

/// The time side of a background job (BackgroundWork.swift): how long one usually takes,
/// learned from the last few, and how full the bar is meanwhile. The bar follows the
/// clock, not the job's own steps, which are uneven: one can take twenty minutes and the
/// next ten seconds, and a bar that sits still reads as broken.
enum JobClock {
    private static func key(_ kind: String) -> String { "jobTimes." + kind }

    /// The average of the last three times this kind of job finished, or `usual`.
    static func estimate(_ kind: String, usual: TimeInterval, defaults: UserDefaults = .standard) -> TimeInterval {
        let past = (defaults.array(forKey: key(kind)) as? [Double]) ?? []
        guard !past.isEmpty else { return usual }
        return past.reduce(0, +) / Double(past.count)
    }

    static func remember(_ kind: String, _ seconds: TimeInterval, defaults: UserDefaults = .standard) {
        guard seconds > 5 else { return }                 // a job that stopped at once says nothing
        var past = (defaults.array(forKey: key(kind)) as? [Double]) ?? []
        past.append(seconds)
        defaults.set(Array(past.suffix(3)), forKey: key(kind))
    }

    /// How full the bar is after `elapsed` of an `estimate`: quick at first, 85% at the
    /// estimate, and creeping towards 95% after it, never full until the job really is.
    static func fraction(elapsed: TimeInterval, estimate: TimeInterval) -> Double {
        guard estimate > 0, elapsed > 0 else { return 0 }
        return 0.95 * (1 - exp(-2.25 * elapsed / estimate))
    }

    /// "About 12 minutes left", from the estimate; once past it, "Nearly there…"; and well past it, how long it has
    /// been going, rather than "Nearly there…" for an hour (review X1-8).
    static func remaining(elapsed: TimeInterval, estimate: TimeInterval) -> String {
        let left = estimate - elapsed
        if left < -10 * 60 {
            let m = Int(elapsed / 60)
            return tr("Taking longer than usual: \(m) minutes so far", "Tar längre tid än vanligt: \(m) minuter hittills", "Duurt langer dan gewoonlijk: al \(m) minuten")
        }
        if left < 45 { return tr("Nearly there…", "Snart klart…", "Bijna klaar…") }
        let m = Int((left / 60).rounded())
        return m <= 1 ? tr("About a minute left", "Ungefär en minut kvar", "Nog ongeveer een minuut")
                      : tr("About \(m) minutes left", "Ungefär \(m) minuter kvar", "Nog ongeveer \(m) minuten")
    }
}
