import Foundation

/// Checks done before anything is handed to HealthKit: it raises Objective-C exceptions on impossible values,
/// which Swift cannot catch.
public enum HealthWrite {
    public enum Problem: Error, Equatable, LocalizedError {
        case notFinite, endBeforeStart, tooShort, tooLong, inFuture, tooOld, badEnergy

        public var errorDescription: String? {
            switch self {
            case .notFinite: return "Некорректное время."
            case .endBeforeStart: return "Конец раньше начала."
            case .tooShort: return "Слишком короткая запись."
            case .tooLong: return "Слишком длинная запись."
            case .inFuture: return "Запись заканчивается в будущем."
            case .tooOld: return "Запись старше 30 дней."
            case .badEnergy: return "Некорректные калории."
            }
        }
    }

    public static let maxAge: TimeInterval = 30 * 86_400
    /// Practices can be entered by hand for any past date.
    public static let manualMaxAge: TimeInterval = 3650 * 86_400
    public static let futureTolerance: TimeInterval = 60
    public static let maxWorkout: TimeInterval = 6 * 3600
    public static let minWorkout: TimeInterval = 60
    public static let maxKcal = 5000.0

    public static func validate(start: Date, end: Date, now: Date, minDuration: TimeInterval, maxDuration: TimeInterval,
                                maxAge: TimeInterval = maxAge) throws {
        let s = start.timeIntervalSinceReferenceDate, e = end.timeIntervalSinceReferenceDate
        guard s.isFinite, e.isFinite else { throw Problem.notFinite }
        guard end >= start else { throw Problem.endBeforeStart }
        guard e - s >= minDuration else { throw Problem.tooShort }
        guard e - s <= maxDuration else { throw Problem.tooLong }
        guard end <= now.addingTimeInterval(futureTolerance) else { throw Problem.inFuture }
        guard start >= now.addingTimeInterval(-maxAge) else { throw Problem.tooOld }
    }

    public static func validateWorkout(start: Date, end: Date, now: Date) throws {
        try validate(start: start, end: end, now: now, minDuration: minWorkout, maxDuration: maxWorkout)
    }

    /// A mindful session or a practice entered by hand: at least a second, at most a day.
    public static func validateMindful(start: Date, end: Date, now: Date) throws {
        try validate(start: start, end: end, now: now, minDuration: 1, maxDuration: 86_400, maxAge: manualMaxAge)
    }

    public static func validate(kcal: Double) throws {
        guard kcal.isFinite, kcal >= 0, kcal <= maxKcal else { throw Problem.badEnergy }
    }

    /// Active energy when no watch measured it: `(MET − 1) × kg × hours` (resting energy is left out).
    public static func estimatedKcal(met: Double, bodyMassKg: Double?, duration: TimeInterval) -> Double? {
        guard let kg = bodyMassKg, kg.isFinite, (30...250).contains(kg), met > 1, duration > 0, duration.isFinite else { return nil }
        let value = (met - 1) * kg * duration / 3600
        return value.isFinite && value <= maxKcal ? value : nil
    }
}
