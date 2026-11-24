import Foundation

/// Pure formatting helpers that reproduce the prototype's numbers and proportions.
public enum Display {
    public static let minBarHeight = 0.04
    /// HRV chart range is [baseline − 12, baseline + 13] → baseline sits at 48 % (prototype).
    public static let hrvRangeBelow = 12.0
    public static let hrvRangeAbove = 13.0
    public static var hrvBaselineLevel: Double { hrvRangeBelow / (hrvRangeBelow + hrvRangeAbove) }

    private static let weekdays = ["ВС", "ПН", "ВТ", "СР", "ЧТ", "ПТ", "СБ"]
    private static let months = ["ЯНВ", "ФЕВ", "МАР", "АПР", "МАЙ", "ИЮН", "ИЮЛ", "АВГ", "СЕН", "ОКТ", "НОЯ", "ДЕК"]

    /// Number of lit cells in a segmented bar (JS `Math.round` semantics).
    public static func litCells(percent: Double, count: Int) -> Int {
        let value = (min(max(percent, 0), 100) / 100 * Double(count)).rounded(.toNearestOrAwayFromZero)
        return Int(value)
    }

    public static func whoopStrain(_ value: Double) -> String {
        String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }

    /// `7:42` — hours and minutes.
    public static func duration(_ seconds: TimeInterval) -> String {
        let totalMinutes = Int((max(seconds, 0) / 60).rounded())
        return "\(totalMinutes / 60):" + String(format: "%02d", totalMinutes % 60)
    }

    /// `2:05` — minutes and seconds.
    public static func timer(_ seconds: TimeInterval) -> String {
        let total = Int(max(seconds, 0))
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }

    public static func arrow(_ value: Double?, baseline: Double?) -> String {
        guard let value, let baseline else { return "" }
        let a = value.rounded(), b = baseline.rounded()
        if a > b { return "▲" }
        if a < b { return "▼" }
        return ""
    }

    public static func hrvBarHeights(_ values: [Double?], baseline: Double?) -> [Double] {
        let lowest: Double
        if let baseline {
            lowest = baseline - hrvRangeBelow
        } else {
            let known = values.compactMap { $0 }
            lowest = (known.reduce(0, +) / Double(max(known.count, 1))) - hrvRangeBelow
        }
        let span = hrvRangeBelow + hrvRangeAbove
        return values.map { value in
            guard let value else { return 0 }
            return min(max((value - lowest) / span, minBarHeight), 1)
        }
    }

    /// Widths of zones 1…5 relative to the longest of them.
    public static func zoneWidths(_ zones: ZoneMinutes) -> [Double] {
        let active = Array(zones.minutes.dropFirst())
        let longest = active.max() ?? 0
        guard longest > 0 else { return Array(repeating: 0, count: 5) }
        return active.map { $0 / longest }
    }

    public static func weekday(_ date: Date, calendar: Calendar = .current) -> String {
        weekdays[calendar.component(.weekday, from: date) - 1]
    }

    public static func dayMonth(_ date: Date, calendar: Calendar = .current) -> String {
        "\(calendar.component(.day, from: date)) \(months[calendar.component(.month, from: date) - 1])"
    }

    public static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

public extension Display {
    /// «♥58 · 9,7 уд/дых · ×1.21» under a practice row; `nil` when nothing was measured.
    static func practiceDetail(_ session: PracticeSession) -> String? {
        var parts: [String] = []
        if let hr = session.heartRate { parts.append("♥\(Int(hr.rounded()))") }
        if let r = session.beatsPerBreath { parts.append(String(format: "%.1f", r).replacingOccurrences(of: ".", with: ",") + " уд/дых") }
        if let q = session.quality { parts.append("×" + String(format: "%.2f", q).replacingOccurrences(of: ".", with: ",")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Breathing session animation (prototype screen 04): 4 s inhale, 6 s exhale, cosine easing.
public enum Breathing {
    public static let inhale: TimeInterval = 4
    public static let exhale: TimeInterval = 6
    public static var cycle: TimeInterval { inhale + exhale }

    public struct State: Equatable {
        public var isInhale: Bool
        /// 0.5…1
        public var scale: Double
        public var label: String { isInhale ? "ВДОХ" : "ВЫДОХ" }
    }

    public static func state(elapsed: TimeInterval) -> State {
        let position = elapsed.truncatingRemainder(dividingBy: cycle)
        let isInhale = position < inhale
        let k = isInhale ? position / inhale : 1 - (position - inhale) / exhale
        let ease = 0.5 - cos(k * .pi) / 2
        return State(isInhale: isInhale, scale: 0.5 + 0.5 * ease)
    }

    public static func addedMinutes(elapsed: TimeInterval) -> Int {
        Int(max(elapsed, 0) / 60)
    }
}
