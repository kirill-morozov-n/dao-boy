import Foundation

/// One real session can reach us twice: our own Apple Health record and the copy WHOOP made of it
/// (or WHOOP's own detection of the same activity). These rules fold such pairs into one row.
public enum SessionMerge {
    /// Two records are the same session when they share at least half of the shorter one.
    public static func sameSession(_ aStart: Date, _ aEnd: Date, _ bStart: Date, _ bEnd: Date) -> Bool {
        let overlap = min(aEnd, bEnd).timeIntervalSince(max(aStart, bStart))
        let shorter = min(aEnd.timeIntervalSince(aStart), bEnd.timeIntervalSince(bStart))
        guard overlap > 0, shorter > 0 else { return false }
        return overlap >= shorter / 2
    }

    private static func same(_ a: WorkoutSummary, _ b: WorkoutSummary) -> Bool {
        sameSession(a.start, a.end, b.start, b.end)
    }

    /// Our own record first, then the one that has a pulse, then the longer one.
    private static func preferred(_ a: WorkoutSummary, _ b: WorkoutSummary) -> WorkoutSummary {
        func rank(_ w: WorkoutSummary) -> (Int, Int, TimeInterval) {
            (w.origin == .rings ? 1 : 0, w.averageHeartRate != nil ? 1 : 0, w.duration)
        }
        return rank(a) >= rank(b) ? a : b
    }

    /// Workouts for the «ТРЕНИРОВКИ» list, oldest first. Strain, pulse and source come from WHOOP;
    /// title, detail and the link to our log come from our own record.
    public static func workouts(health: [WorkoutSummary], whoop: [WorkoutSummary]) -> [WorkoutSummary] {
        // Apple Health can hold the same session twice (ours + a copy written by another app).
        var local: [WorkoutSummary] = []
        for workout in health.sorted(by: { $0.start < $1.start }) {
            if let index = local.firstIndex(where: { same($0, workout) }) {
                var kept = preferred(local[index], workout)
                let other = kept == local[index] ? workout : local[index]
                kept.averageHeartRate = kept.averageHeartRate ?? other.averageHeartRate
                kept.maxHeartRate = kept.maxHeartRate ?? other.maxHeartRate
                kept.kcal = kept.kcal ?? other.kcal
                local[index] = kept
            } else {
                local.append(workout)
            }
        }

        var result: [WorkoutSummary] = []
        var used = Set<Int>()
        for remote in whoop {
            var merged = remote
            if let index = local.indices.first(where: { !used.contains($0) && same(local[$0], remote) }) {
                used.insert(index)
                let mine = local[index]
                if mine.origin == .rings {
                    merged.title = mine.title
                    merged.detail = mine.detail
                    merged.sessionId = mine.sessionId
                    merged.origin = .rings
                }
                merged.kcal = mine.kcal ?? merged.kcal
                merged.averageHeartRate = merged.averageHeartRate ?? mine.averageHeartRate
                merged.maxHeartRate = merged.maxHeartRate ?? mine.maxHeartRate
            }
            result.append(merged)
        }
        result += local.indices.filter { !used.contains($0) }.map { local[$0] }
        return result.sorted { $0.start < $1.start }
    }

    /// Practices for the Mindfulness ring; a practice known to both sources is counted once.
    /// WHOOP first, as everywhere: its kind and bounds win over a kind Apple Health only lets us guess.
    /// A record our own app wrote knows its kind for certain, so it stays and only takes WHOOP's pulse.
    /// Either way the breathing pace and HRV we measured are kept.
    public static func practices(health: [PracticeInterval], whoop: [PracticeInterval]) -> [PracticeInterval] {
        var result: [PracticeInterval] = []
        var matched = Set<Int>()
        for local in health {
            guard let index = whoop.indices.first(where: { sameSession(whoop[$0].start, whoop[$0].end, local.start, local.end) }) else {
                result.append(local)
                continue
            }
            let remote = whoop[index]
            var merged = local.kindIsExplicit == true ? local : remote
            merged.averageHeartRate = remote.averageHeartRate ?? local.averageHeartRate
            merged.breathsPerMinute = local.breathsPerMinute ?? remote.breathsPerMinute
            merged.hrvSDNN = local.hrvSDNN ?? remote.hrvSDNN
            // Two local records of one WHOOP practice: the second adds nothing new.
            if matched.insert(index).inserted || local.kindIsExplicit == true { result.append(merged) }
        }
        result += whoop.indices.filter { !matched.contains($0) }.map { whoop[$0] }
        return result.sorted { $0.start < $1.start }
    }
}
