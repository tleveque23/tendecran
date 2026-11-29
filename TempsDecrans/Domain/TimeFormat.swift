import Foundation

nonisolated enum TimeFormat {
    /// « 2 h », « 2 h 30 », « 45 min », « 0 min »
    static func minutes(_ minutes: Int) -> String {
        let sign = minutes < 0 ? "−" : ""
        let value = abs(minutes)
        let h = value / 60
        let m = value % 60
        if h == 0 { return "\(sign)\(m) min" }
        if m == 0 { return "\(sign)\(h) h" }
        return "\(sign)\(h) h \(String(format: "%02d", m))"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        minutes(Int((seconds / 60).rounded(.towardZero)))
    }

    /// Compte à rebours : « 1:05:09 » ou « 05:09 » (valeur absolue)
    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(abs(seconds).rounded(.down))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }
}
