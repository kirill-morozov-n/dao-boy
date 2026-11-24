import Foundation

/// Combines HealthKit and WHOOP data for one calendar day using the spec's source priority:
/// WHOOP first for Strain and Energy, Apple Health for the rest, missing data lowers confidence.
public enum DayEngine {
    /// Apple Health heart rate must cover this share of the day to be used for zones.
    public static let healthZoneCoverage = 0.5
    public static let weekLength = 7

    public static func compute(dayStart: Date, now: Date, health: HealthDay, whoop: WhoopDay?,
                               history: MetricHistory, settings: UserSettings,
                               calendar: Calendar = .current) -> DayMetrics {
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let windowEnd = min(max(now, dayStart), dayEnd)
        let strain = strainResult(dayStart: dayStart, windowEnd: windowEnd, health: health, whoop: whoop, history: history, settings: settings)
        let practices = mergedPractices(health: health, whoop: whoop)
            .compactMap { clip($0, from: dayStart, to: dayEnd) }
            .map { measure($0, health: health) }
        let energy = energyResult(health: health, whoop: whoop, history: history, settings: settings,
                                  practices: practices, dayStart: dayStart, calendar: calendar)
        let mindfulness = MindfulnessScorer.compute(intervals: practices, goalMinutes: settings.mindfulGoalMinutes,
                                                    restingHeartRate: dawnPulse(health: health, whoop: whoop),
                                                    hrvBaseline: Baseline.mean(history: history.hrvSDNN))
        return DayMetrics(dayStart: dayStart, computedAt: now, strain: strain, energy: energy,
                          mindfulness: mindfulness, steps: health.steps)
    }

    static func strainResult(dayStart: Date, windowEnd: Date, health: HealthDay, whoop: WhoopDay?,
                             history: MetricHistory, settings: UserSettings) -> StrainResult {
        let todayHR = health.heartRate.filter { $0.date >= dayStart && $0.date < windowEnd }
        let coverage = Confidence.strain(heartRate: todayHR, from: dayStart, to: windowEnd)
        let healthZones = HeartRateZones.minutes(samples: todayHR, maxHR: settings.maxHeartRate, end: windowEnd)
        let whoopWorkouts = whoop?.workouts ?? []
        let whoopZones = whoopWorkouts.reduce(ZoneMinutes.zero) { $0 + $1.zones }

        let zones: ZoneMinutes
        let zoneSource: DataSource
        let whoopScoredDay = whoop?.cycle?.strain != nil
        if !whoopWorkouts.isEmpty && whoopScoredDay {
            // WHOOP first: the day's strain comes from WHOOP, so do its zones.
            zones = whoopZones
            zoneSource = .whoop
        } else if coverage >= healthZoneCoverage || (whoopWorkouts.isEmpty && !todayHR.isEmpty) {
            zones = healthZones
            zoneSource = .appleHealth
        } else if !whoopWorkouts.isEmpty {
            zones = whoopZones
            zoneSource = .whoop
        } else {
            zones = .zero
            zoneSource = .none
        }

        let raw = StrainScorer.raw(zones)
        let goal = StrainScorer.goal(history: history.strainRaw)
        // One row per real session; WHOOP activities that are practices belong to the Mindfulness ring only.
        let workouts = SessionMerge.workouts(health: health.workouts,
                                             whoop: whoopWorkouts.filter { $0.practiceKind == nil }.map(\.summary))

        if let cycle = whoop?.cycle, let whoopStrain = cycle.strain {
            return StrainResult(score: StrainScorer.score(whoopStrain: whoopStrain), raw: raw, goal: goal,
                                whoopStrain: whoopStrain, zones: zones, zoneSource: zoneSource,
                                confidence: cycle.scored ? 1 : coverage, source: .whoop, workouts: workouts)
        }
        let source: DataSource = zoneSource == .none ? .none : zoneSource
        return StrainResult(score: StrainScorer.score(raw: raw, goal: goal), raw: raw, goal: goal,
                            whoopStrain: nil, zones: zones, zoneSource: zoneSource,
                            confidence: zoneSource == .whoop ? 0.6 : coverage, source: source, workouts: workouts)
    }

    static func energyResult(health: HealthDay, whoop: WhoopDay?, history: MetricHistory, settings: UserSettings,
                             practices: [PracticeInterval] = [], dayStart: Date? = nil,
                             calendar: Calendar = .current) -> EnergyResult {
        let rhrBaseline = Baseline.mean(history: history.restingHR)
        let start = dayStart ?? calendar.startOfDay(for: health.sleep?.end ?? Date())

        if let recovery = whoop?.recovery, let recoveryScore = recovery.score {
            let sleep = whoop?.sleep
            let hrvBaseline = Baseline.mean(history: history.hrvRMSSD)
            let factors = qiFactors(health: health, whoop: whoop, history: history, settings: settings,
                                    practices: practices, dayStart: start, calendar: calendar)
            return EnergyResult(
                score: EnergyScorer.score(whoopRecovery: recoveryScore, factors: factors),
                hrv: recovery.hrvRmssd, hrvBaseline: hrvBaseline, hrvKind: .rmssd,
                restingHeartRate: recovery.restingHeartRate, restingHeartRateBaseline: rhrBaseline,
                sleepAsleep: sleep?.asleep, sleepInBed: sleep?.inBedMs.map { $0 / 1000 },
                sleepQuality: sleep?.performancePct.map { $0 / 100 } ?? health.sleep.map { sleepQuality($0, settings) },
                sleep: sleep?.summary ?? health.sleep,
                respiratoryRate: sleep?.respiratoryRate ?? health.respiratoryRate,
                confidence: Confidence.whoopRecovery(calibrating: recovery.calibrating),
                source: .whoop,
                hrvWeek: week(history.hrvRMSSD, today: recovery.hrvRmssd),
                qi: factors
            )
        }

        let hrvBaseline = Baseline.mean(history: history.hrvSDNN)
        // WHOOP sleep first even before WHOOP has scored the recovery.
        let whoopSleep = whoop?.sleep
        let quality = whoopSleep?.performancePct.map { $0 / 100 } ?? health.sleep.map { sleepQuality($0, settings) }
        let inputs = EnergyInputs(hrv: health.hrv, hrvBaseline: hrvBaseline,
                                  restingHR: health.restingHeartRate, restingHRBaseline: rhrBaseline,
                                  sleepQuality: quality)
        let factors = qiFactors(health: health, whoop: whoop, history: history, settings: settings,
                                practices: practices, dayStart: start, calendar: calendar)
        let score = EnergyScorer.score(inputs, factors: factors)
        return EnergyResult(
            score: score,
            hrv: health.hrv, hrvBaseline: hrvBaseline, hrvKind: .sdnn,
            restingHeartRate: health.restingHeartRate, restingHeartRateBaseline: rhrBaseline,
            sleepAsleep: whoopSleep?.asleep ?? health.sleep?.asleep,
            sleepInBed: whoopSleep?.inBedMs.map { $0 / 1000 } ?? health.sleep?.inBed,
            sleepQuality: quality, sleep: whoopSleep?.summary ?? health.sleep,
            respiratoryRate: whoopSleep?.respiratoryRate ?? health.respiratoryRate,
            confidence: score == nil ? 0 : Confidence.energy(inputs, baselineDays: history.hrvSDNN.count),
            source: score == nil ? .none : .appleHealth,
            hrvWeek: week(history.hrvSDNN, today: health.hrv),
            qi: factors
        )
    }

    /// Treatise multipliers (see `QiFactors`). WHOOP values win where WHOOP measures the same thing.
    static func qiFactors(health: HealthDay, whoop: WhoopDay?, history: MetricHistory, settings: UserSettings,
                          practices: [PracticeInterval], dayStart: Date, calendar: Calendar) -> QiFactors {
        var f = QiFactors()

        // 脈息 — pulse per breath at dawn (Su Wen 17/18, Nan Jing 14).
        let pulse = dawnPulse(health: health, whoop: whoop)
        let breath = whoop?.sleep?.respiratoryRate ?? health.dawnRespiratoryRate ?? health.respiratoryRate
        if let ratio = PulseBreath.ratio(heartRate: pulse, respiratoryRate: breath) {
            f.pulseBreathRatio = ratio
            f.pulseBreath = PulseBreath.factor(ratio: ratio)
        } else if let pulse, (25...200).contains(pulse) {
            f.pulseOnly = pulse
            f.pulseBreath = PulseBreath.factor(heartRateOnly: pulse)
        }

        // 起居有常 — regular hours (Su Wen 1).
        if let pct = whoop?.sleep?.consistencyPct {
            f.sleepConsistencyPct = pct
            f.regularity = SleepRegularity.factor(whoopConsistencyPct: pct)
        } else {
            let tonight = (whoop?.sleep?.summary ?? health.sleep).map { [$0.midpoint] } ?? []
            if let spread = SleepRegularity.spread(midpoints: history.sleepMidpoints + tonight, calendar: calendar) {
                f.sleepSpread = spread
                f.regularity = SleepRegularity.factor(spread: spread)
            }
        }

        // 久臥傷氣 — long lying (Su Wen 23).
        if let whoopSleep = whoop?.sleep, let inBedMs = whoopSleep.inBedMs {
            let need = whoopSleep.needMs.map { $0 / 1000 } ?? settings.sleepNeed
            f.excessInBed = max(0, inBedMs / 1000 - need)
            f.longLying = LongLying.factor(inBed: inBedMs / 1000, need: need)
        } else if let sleep = health.sleep, sleep.inBed > 0 {
            f.excessInBed = max(0, sleep.inBed - settings.sleepNeed)
            f.longLying = LongLying.factor(inBed: sleep.inBed, need: settings.sleepNeed)
        }

        // 勞則氣耗 — yesterday's overwork (Su Wen 39).
        if let strain = history.yesterdayWhoopStrain {
            f.yesterdayWhoopStrain = strain
            f.overwork = Overwork.factor(whoopStrain: strain)
        } else if let raw = history.yesterdayStrainRaw {
            let goal = StrainScorer.goal(history: history.strainRaw.dropLast())
            if goal > 0 {
                f.yesterdayLoad = raw / goal
                f.overwork = Overwork.factor(load: raw / goal)
            }
        }

        // 練功 — practice adds Qi (Ling Shu 15, Su Wen 1, Zhuangzi 15, Baopuzi 8).
        if !practices.isEmpty {
            let effective = PracticeQi.effective(practices, dayStart: dayStart)
            f.practiceCounted = effective.counted
            f.practiceSkipped = effective.skipped
            f.practice = PracticeQi.factor(effective: effective.counted)
        }
        return f
    }

    /// A practice known to both sources is counted once: our kind and breathing pace, WHOOP's pulse.
    static func mergedPractices(health: HealthDay, whoop: WhoopDay?) -> [PracticeInterval] {
        SessionMerge.practices(health: health.practices, whoop: whoop?.workouts.compactMap(\.practiceInterval) ?? [])
    }

    static func sleepQuality(_ sleep: SleepSummary, _ settings: UserSettings) -> Double {
        EnergyScorer.sleepQuality(asleep: sleep.asleep, inBed: sleep.inBed, need: settings.sleepNeed)
    }

    /// Last 6 days of history + today, padded with `nil` at the front.
    static func week(_ history: [Double], today: Double?) -> [Double?] {
        let past = history.suffix(weekLength - 1).map { Optional($0) }
        let padding = Array(repeating: Double?.none, count: weekLength - 1 - past.count)
        return padding + past + [today]
    }

    static func clip(_ interval: PracticeInterval, from: Date, to: Date) -> PracticeInterval? {
        let start = max(interval.start, from)
        let end = min(interval.end, to)
        guard end > start else { return nil }
        var clipped = interval
        clipped.start = start
        clipped.end = end
        return clipped
    }

    /// The calm reference pulse (平旦, Su Wen 17): WHOOP resting HR (taken in sleep) → last 2 h of sleep → Apple resting HR.
    static func dawnPulse(health: HealthDay, whoop: WhoopDay?) -> Double? {
        whoop?.recovery?.restingHeartRate ?? health.dawnHeartRate ?? health.restingHeartRate
    }

    /// Fills what the source did not record: pulse from Apple Watch samples, breath from HealthKit / heartbeat-series
    /// estimates, HRV from the SDNN reading Apple Watch takes after a mindfulness session.
    static func measure(_ practice: PracticeInterval, health: HealthDay) -> PracticeInterval {
        var p = practice
        let window = DateInterval(start: p.start, end: p.end)
        if p.averageHeartRate == nil {
            let pulse = health.heartRate.filter { window.contains($0.date) }.map(\.bpm)
            if pulse.count >= 2 { p.averageHeartRate = pulse.reduce(0, +) / Double(pulse.count) }
        }
        if p.breathsPerMinute == nil {
            p.breathsPerMinute = NightWindow.mean(health.respiratorySamples.filter { window.contains($0.date) })
        }
        if p.hrvSDNN == nil {
            // Apple Watch writes the session's HRV at (or right after) its end.
            let afterEnd = DateInterval(start: p.start, end: p.end.addingTimeInterval(120))
            p.hrvSDNN = NightWindow.mean(health.hrvSamples.filter { afterEnd.contains($0.date) })
        }
        return p
    }
}
