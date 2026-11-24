import Foundation
import HealthKit
import RingsCore

/// Reads and writes the HealthKit data the rings need (shared by iPhone and Apple Watch).
final class HealthReader {
    static let shared = HealthReader()
    static let practiceKindKey = "RingsPracticeKind"
    /// Breaths per minute of a session paced by our breathing guide (Mindfulness: 以心數 — beats per breath).
    static let breathsPerMinuteKey = "RingsBreathsPerMinute"
    /// Links an Apple Health workout to the session in our strength log.
    static let sessionIdKey = "RingsSessionId"
    /// «A · ЗАЛ»
    static let workoutDetailKey = "RingsWorkoutDetail"
    /// Both our apps (iPhone and Apple Watch) start with this bundle id.
    static let ownBundlePrefix = "com.kmorozov.rings"

    let store = HKHealthStore()

    private let bpm = HKUnit.count().unitDivided(by: .minute())
    private let ms = HKUnit.secondUnit(with: .milli)

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static let readTypes: Set<HKObjectType> = [
        HKQuantityType(.heartRate),
        HKQuantityType(.heartRateVariabilitySDNN),
        HKSeriesType.heartbeat(),
        HKQuantityType(.restingHeartRate),
        HKQuantityType(.stepCount),
        HKQuantityType(.respiratoryRate),
        HKCategoryType(.sleepAnalysis),
        HKCategoryType(.mindfulSession),
        HKObjectType.workoutType(),
        HKCharacteristicType(.dateOfBirth),
        // Strength sessions: energy recorded by the watch, body mass for the estimate without it.
        HKQuantityType(.activeEnergyBurned),
        HKQuantityType(.basalEnergyBurned),
        HKQuantityType(.bodyMass),
    ]

    static let shareTypes: Set<HKSampleType> = [
        HKCategoryType(.mindfulSession),
        HKObjectType.workoutType(),
        HKQuantityType(.activeEnergyBurned),
    ]

    func requestAuthorization() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: Self.shareTypes, read: Self.readTypes)
    }

    /// Whether the user was already asked (HealthKit never reveals read permission itself).
    func authorizationRequested() async -> Bool {
        guard isAvailable else { return false }
        let status = try? await store.statusForAuthorizationRequest(toShare: Self.shareTypes, read: Self.readTypes)
        return status == .unnecessary
    }

    var canWriteMindful: Bool {
        store.authorizationStatus(for: HKCategoryType(.mindfulSession)) == .sharingAuthorized
    }

    // MARK: - One day

    func healthDay(dayStart: Date, now: Date, calendar: Calendar = .current, excludeWhoopWorkouts: Bool = false) async -> HealthDay {
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let end = min(max(now, dayStart), dayEnd)

        async let heartRate = heartRateSamples(from: dayStart, to: end)
        async let sleep = lastNightSleep(dayStart: dayStart, now: now)
        async let practicesAndWorkouts = practicesAndWorkouts(from: dayStart, to: dayEnd, excludeWhoop: excludeWhoopWorkouts)
        async let steps = cumulativeSum(.stepCount, unit: .count(), from: dayStart, to: end)
        // Averaged like the 30-day baseline (daily averages), so today and the baseline compare like with like.
        async let restingHR = averageValue(.restingHeartRate, unit: bpm, from: dayStart, to: dayEnd)

        let night = await sleep
        // HRV and breathing rate: Apple Watch measures them overnight; fall back to the whole day.
        let window = NightWindow.window(sleep: night, dayStart: dayStart, end: end)
        async let hrvSamples = timedValues(.heartRateVariabilitySDNN, unit: ms, from: min(window.start, dayStart), to: max(window.end, end))
        async let respiratory = averageValue(.respiratoryRate, unit: bpm, from: window.start, to: window.end)
        // 平旦 (Su Wen 17): pulse and breathing in the last 2 h of sleep, for the pulse-to-breath rule (Su Wen 18).
        let dawn = night.map(NightWindow.dawn(sleep:))
        async let dawnHR = dawn.asyncMap { await self.averageValue(.heartRate, unit: self.bpm, from: $0.start, to: $0.end) }
        async let dawnRR = dawn.asyncMap { await self.averageValue(.respiratoryRate, unit: self.bpm, from: $0.start, to: $0.end) }

        // Breath and HRV during practices (Mindfulness ring): HealthKit breathing rate + rate estimated from heartbeat series.
        async let dayBreaths = timedValues(.respiratoryRate, unit: bpm, from: dayStart, to: end)
        async let seriesBreaths = heartbeatBreathEstimates(from: dayStart, to: end)
        let (practices, workouts) = await practicesAndWorkouts
        let allHRV = await hrvSamples
        return HealthDay(
            heartRate: await heartRate,
            hrv: NightWindow.value(samples: allHRV, sleep: night, dayStart: dayStart, end: end),
            restingHeartRate: await restingHR,
            sleep: night,
            practices: practices,
            workouts: workouts,
            steps: await steps,
            respiratoryRate: await respiratory,
            dawnHeartRate: await dawnHR ?? nil,
            dawnRespiratoryRate: await dawnRR ?? nil,
            respiratorySamples: (await dayBreaths) + (await seriesBreaths),
            hrvSamples: allHRV.filter { $0.date >= dayStart && $0.date < end }
        )
    }

    // MARK: - History

    /// Previous `days` days (today excluded): HRV in the same night window as today, resting HR, sleep midpoints
    /// and raw strain of the last week (yesterday separately, for 勞則氣耗).
    func history(before dayStart: Date, days: Int = 30, maxHeartRate: Double, calendar: Calendar = .current) async -> MetricHistory {
        guard let start = calendar.date(byAdding: .day, value: -days, to: dayStart) else { return MetricHistory() }
        let dayStarts = (0..<days).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        async let hrvSamples = timedValues(.heartRateVariabilitySDNN, unit: ms, from: start.addingTimeInterval(-12 * 3600), to: dayStart)
        async let rhr = dailyAverages(.restingHeartRate, unit: bpm, from: start, to: dayStart, calendar: calendar)
        async let strain = dailyStrainRaw(before: dayStart, days: StrainScorer.historyWindow, maxHeartRate: maxHeartRate, calendar: calendar)
        let nights = await withTaskGroup(of: (Date, SleepSummary?).self) { group in
            for day in dayStarts {
                group.addTask {
                    let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
                    return (day, await self.lastNightSleep(dayStart: day, now: end))
                }
            }
            var map: [Date: SleepSummary] = [:]
            for await (day, sleep) in group { if let sleep { map[day] = sleep } }
            return map
        }
        let samples = await hrvSamples
        let hrv: [Double] = dayStarts.compactMap { day in
            let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
            return NightWindow.value(samples: samples, sleep: nights[day], dayStart: day, end: end)
        }
        let strainByDay = await strain
        let yesterday = calendar.date(byAdding: .day, value: -1, to: dayStart) ?? dayStart
        return MetricHistory(strainRaw: strainByDay.keys.sorted().compactMap { strainByDay[$0] },
                             hrvSDNN: hrv, hrvRMSSD: [], restingHR: await rhr,
                             sleepMidpoints: dayStarts.compactMap { nights[$0]?.midpoint },
                             yesterdayStrainRaw: strainByDay[yesterday])
    }

    /// 7-day HRV values for charts (oldest first), `nil` for days without data.
    func dailyAverageSeries(_ id: HKQuantityTypeIdentifier, unit: HKUnit, days: Int, endingWith dayStart: Date,
                            now: Date, calendar: Calendar = .current) async -> [Double?] {
        guard let start = calendar.date(byAdding: .day, value: -(days - 1), to: dayStart) else { return [] }
        let values = await dailyAverageMap(id, unit: unit, from: start, to: now, calendar: calendar)
        return (0..<days).map { offset in
            let day = calendar.date(byAdding: .day, value: offset, to: start)!
            return values[calendar.startOfDay(for: day)]
        }
    }

    func age() -> Int? {
        guard let birth = try? store.dateOfBirthComponents(), let date = Calendar.current.date(from: birth) else { return nil }
        return Calendar.current.dateComponents([.year], from: date, to: Date()).year
    }

    // MARK: - Writing

    /// `syncId` makes the write repeatable: saving the same session again replaces it instead of adding a copy.
    func saveMindfulSession(start: Date, end: Date, kind: PracticeKind, breathsPerMinute: Double? = nil,
                            syncId: UUID? = nil) async throws {
        let end = max(end, start.addingTimeInterval(1))
        try HealthWrite.validateMindful(start: start, end: end, now: Date())
        var metadata: [String: Any] = [Self.practiceKindKey: kind.rawValue]
        if let breathsPerMinute, breathsPerMinute.isFinite { metadata[Self.breathsPerMinuteKey] = breathsPerMinute }
        if let syncId {
            metadata[HKMetadataKeySyncIdentifier] = "rings.mindful.\(syncId.uuidString)"
            metadata[HKMetadataKeySyncVersion] = 1
        }
        let sample = HKCategorySample(type: HKCategoryType(.mindfulSession), value: HKCategoryValue.notApplicable.rawValue,
                                      start: start, end: end, metadata: metadata)
        try await store.save(sample)
    }

    /// Mindful sessions written with this sync id (normally one).
    func mindfulSessions(syncId: UUID) async -> [HKCategorySample] {
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier,
                                                    allowedValues: ["rings.mindful.\(syncId.uuidString)"])
        let descriptor = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.mindfulSession), predicate: predicate)],
                                                 sortDescriptors: [SortDescriptor(\.startDate)])
        return (try? await descriptor.result(for: store)) ?? []
    }

    func deleteMindfulSession(syncId: UUID) async {
        let own = await mindfulSessions(syncId: syncId)
        guard !own.isEmpty else { return }
        try? await store.delete(own)
    }

    /// Qigong / tai chi / yoga are stored as workouts so other apps see them as movement practice.
    func savePracticeWorkout(start: Date, end: Date, kind: PracticeKind, breathsPerMinute: Double? = nil) async throws {
        try HealthWrite.validateMindful(start: start, end: end, now: Date())
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = Self.activityType(for: kind)
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        try await builder.beginCollection(at: start)
        var metadata: [String: Any] = [Self.practiceKindKey: kind.rawValue]
        if let breathsPerMinute, breathsPerMinute.isFinite { metadata[Self.breathsPerMinuteKey] = breathsPerMinute }
        try await builder.addMetadata(metadata)
        try await builder.endCollection(at: end)
        _ = try await builder.finishWorkout()
    }

    // MARK: Strength sessions

    static func strengthMetadata(sessionId: UUID, detail: String, version: Int) -> [String: Any] {
        [sessionIdKey: sessionId.uuidString,
         workoutDetailKey: detail,
         HKMetadataKeyIndoorWorkout: true,
         HKMetadataKeySyncIdentifier: "rings.strength.\(sessionId.uuidString)",
         HKMetadataKeySyncVersion: version]
    }

    static func strengthConfiguration() -> HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        return configuration
    }

    /// The iPhone's own record of a strength session — used when no watch recorded it.
    func saveStrengthWorkout(sessionId: UUID, start: Date, end: Date, detail: String, kcal: Double?) async throws {
        try HealthWrite.validateWorkout(start: start, end: end, now: Date())
        let builder = HKWorkoutBuilder(healthStore: store, configuration: Self.strengthConfiguration(), device: .local())
        try await builder.beginCollection(at: start)
        let energyType = HKQuantityType(.activeEnergyBurned)
        if let kcal, kcal > 0, (try? HealthWrite.validate(kcal: kcal)) != nil,
           store.authorizationStatus(for: energyType) == .sharingAuthorized {
            let sample = HKQuantitySample(type: energyType, quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
                                          start: start, end: end)
            try await builder.addSamples([sample])
        }
        try await builder.addMetadata(Self.strengthMetadata(sessionId: sessionId, detail: detail, version: 1))
        try await builder.endCollection(at: end)
        _ = try await builder.finishWorkout()
    }

    /// Every Apple Health workout that carries this session's id (normally one).
    func strengthWorkouts(sessionId: UUID) async -> [HKWorkout] {
        let predicate = HKQuery.predicateForObjects(withMetadataKey: Self.sessionIdKey, allowedValues: [sessionId.uuidString])
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate)])
        return (try? await descriptor.result(for: store)) ?? []
    }

    /// What the watch recorded for a session, if it did.
    func watchRecording(sessionId: UUID) async -> (kcal: Double?, averageHeartRate: Double?, maxHeartRate: Double?)? {
        let own = Bundle.main.bundleIdentifier
        guard let workout = await strengthWorkouts(sessionId: sessionId)
            .first(where: { $0.sourceRevision.source.bundleIdentifier != own }) else { return nil }
        let heartRate = workout.statistics(for: HKQuantityType(.heartRate))
        return (workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
                heartRate?.averageQuantity()?.doubleValue(for: bpm),
                heartRate?.maximumQuantity()?.doubleValue(for: bpm))
    }

    /// Deletes this device's own record of the session (HealthKit lets an app delete only what it saved).
    func deleteOwnStrengthWorkout(sessionId: UUID) async {
        let own = Bundle.main.bundleIdentifier
        let mine = await strengthWorkouts(sessionId: sessionId).filter { $0.sourceRevision.source.bundleIdentifier == own }
        guard !mine.isEmpty else { return }
        try? await store.delete(mine)
    }

    /// Most recent body mass in kilograms.
    func latestBodyMass() async -> Double? {
        await quantitySamples(.bodyMass, from: .distantPast, to: Date(), newestFirst: true, limit: 1)
            .first?.quantity.doubleValue(for: .gramUnit(with: .kilo))
    }

    static func activityType(for kind: PracticeKind) -> HKWorkoutActivityType {
        switch kind {
        case .taiChi: return .taiChi
        case .yoga: return .yoga
        default: return .mindAndBody
        }
    }

    // MARK: - Queries

    private func quantitySamples(_ id: HKQuantityTypeIdentifier, from: Date, to: Date, newestFirst: Bool = false,
                                 limit: Int? = nil) async -> [HKQuantitySample] {
        guard to > from else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: newestFirst ? .reverse : .forward)],
            limit: limit)
        return (try? await descriptor.result(for: store)) ?? []
    }

    private func heartRateSamples(from: Date, to: Date) async -> [HeartRateSample] {
        await quantitySamples(.heartRate, from: from, to: to).map {
            HeartRateSample(date: $0.startDate, bpm: $0.quantity.doubleValue(for: bpm))
        }
    }

    private func averageValue(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async -> Double? {
        let values = await quantitySamples(id, from: from, to: to).map { $0.quantity.doubleValue(for: unit) }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private func cumulativeSum(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async -> Double? {
        guard to > from else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
        let descriptor = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(id), predicate: predicate),
                                                     options: .cumulativeSum)
        return try? await descriptor.result(for: store)?.sumQuantity()?.doubleValue(for: unit)
    }

    private func dailyAverageMap(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date,
                                 calendar: Calendar) async -> [Date: Double] {
        guard to > from else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: predicate),
            options: .discreteAverage,
            anchorDate: calendar.startOfDay(for: from),
            intervalComponents: DateComponents(day: 1))
        guard let collection = try? await descriptor.result(for: store) else { return [:] }
        var map: [Date: Double] = [:]
        collection.enumerateStatistics(from: from, to: to) { statistics, _ in
            if let value = statistics.averageQuantity()?.doubleValue(for: unit) {
                map[calendar.startOfDay(for: statistics.startDate)] = value
            }
        }
        return map
    }

    private func dailyAverages(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date,
                               calendar: Calendar) async -> [Double] {
        let map = await dailyAverageMap(id, unit: unit, from: from, to: to, calendar: calendar)
        return map.keys.sorted().compactMap { map[$0] }
    }

    /// Raw strain per calendar day (days with too few heart-rate samples are left out).
    private func dailyStrainRaw(before dayStart: Date, days: Int, maxHeartRate: Double, calendar: Calendar) async -> [Date: Double] {
        guard let start = calendar.date(byAdding: .day, value: -days, to: dayStart) else { return [:] }
        let samples = await heartRateSamples(from: start, to: dayStart)
        var byDay: [Date: [HeartRateSample]] = [:]
        for sample in samples { byDay[calendar.startOfDay(for: sample.date), default: []].append(sample) }
        var result: [Date: Double] = [:]
        for (day, daySamples) in byDay where daySamples.count > 12 {
            guard let end = calendar.date(byAdding: .day, value: 1, to: day) else { continue }
            result[day] = StrainScorer.raw(HeartRateZones.minutes(samples: daySamples, maxHR: maxHeartRate, end: end))
        }
        return result
    }

    /// Breathing rate estimated from each beat-to-beat series (Apple Watch records them during mindfulness sessions
    /// and HRV readings): respiratory sinus arrhythmia, see `BreathEstimate`. One value at the middle of each series.
    private func heartbeatBreathEstimates(from: Date, to: Date) async -> [TimedValue] {
        guard to > from else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
        let descriptor = HKSampleQueryDescriptor(predicates: [.sample(type: HKSeriesType.heartbeat(), predicate: predicate)],
                                                 sortDescriptors: [SortDescriptor(\.startDate)])
        guard let series = try? await descriptor.result(for: store) else { return [] }
        var result: [TimedValue] = []
        for sample in series.compactMap({ $0 as? HKHeartbeatSeriesSample })
        where sample.endDate.timeIntervalSince(sample.startDate) >= BreathEstimate.minSeconds {
            let beats = await beatTimes(of: sample)
            if let rate = BreathEstimate.breathsPerMinute(beatTimes: beats) {
                let middle = sample.startDate.addingTimeInterval(sample.endDate.timeIntervalSince(sample.startDate) / 2)
                result.append(TimedValue(date: middle, value: rate))
            }
        }
        return result
    }

    private func beatTimes(of sample: HKHeartbeatSeriesSample) async -> [TimeInterval] {
        await withCheckedContinuation { continuation in
            var times: [TimeInterval] = []
            var resumed = false
            let query = HKHeartbeatSeriesQuery(heartbeatSeries: sample) { _, timeSinceStart, _, done, error in
                if error == nil { times.append(timeSinceStart) }
                if (done || error != nil) && !resumed {
                    resumed = true
                    continuation.resume(returning: times)
                }
            }
            store.execute(query)
        }
    }

    private func timedValues(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async -> [TimedValue] {
        await quantitySamples(id, from: from, to: to).map { TimedValue(date: $0.startDate, value: $0.quantity.doubleValue(for: unit)) }
    }

    // MARK: Sleep

    /// The main sleep that ended on this day: from yesterday noon to today 14:00, one source only.
    private func lastNightSleep(dayStart: Date, now: Date) async -> SleepSummary? {
        let from = dayStart.addingTimeInterval(-12 * 3600)
        let to = min(dayStart.addingTimeInterval(14 * 3600), max(now, dayStart))
        guard to > from else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await descriptor.result(for: store), !samples.isEmpty else { return nil }

        let asleepValues: Set<Int> = [
            HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
            HKCategoryValueSleepAnalysis.asleepCore.rawValue,
            HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
            HKCategoryValueSleepAnalysis.asleepREM.rawValue,
        ]
        // Several sources (Watch, iPhone, WHOOP, …) overlap — keep the one with the most sleep.
        let bySource = Dictionary(grouping: samples) { $0.sourceRevision.source.bundleIdentifier }
        let best = bySource.values.max { lhs, rhs in
            total(lhs.filter { asleepValues.contains($0.value) }) < total(rhs.filter { asleepValues.contains($0.value) })
        } ?? samples

        let asleepSamples = best.filter { asleepValues.contains($0.value) }
        guard let first = asleepSamples.first else { return nil }
        let asleep = union(asleepSamples)
        let inBedSamples = best.filter { $0.value == HKCategoryValueSleepAnalysis.inBed.rawValue }
        let start = min(first.startDate, inBedSamples.first?.startDate ?? first.startDate)
        let end = max(asleepSamples.map(\.endDate).max() ?? first.endDate, inBedSamples.map(\.endDate).max() ?? first.endDate)
        let inBed = inBedSamples.isEmpty ? end.timeIntervalSince(start) : max(union(inBedSamples), asleep)
        func stage(_ value: HKCategoryValueSleepAnalysis) -> TimeInterval? {
            let matching = best.filter { $0.value == value.rawValue }
            return matching.isEmpty ? nil : total(matching)
        }
        return SleepSummary(start: start, end: end, asleep: asleep, inBed: inBed,
                            deep: stage(.asleepDeep), rem: stage(.asleepREM), core: stage(.asleepCore), awake: stage(.awake))
    }

    private func total(_ samples: [HKCategorySample]) -> TimeInterval {
        samples.reduce(0) { $0 + $1.endDate.timeIntervalSince($1.startDate) }
    }

    private func union(_ samples: [HKCategorySample]) -> TimeInterval {
        MindfulnessScorer.unionDuration(samples.map { PracticeInterval(start: $0.startDate, end: $0.endDate, kind: .meditation) })
    }

    // MARK: Practices & workouts

    private func practicesAndWorkouts(from: Date, to: Date, excludeWhoop: Bool) async -> ([PracticeInterval], [WorkoutSummary]) {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
        let mindfulDescriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.mindfulSession), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)])
        let workoutDescriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)])
        async let mindful = (try? mindfulDescriptor.result(for: store)) ?? []
        async let workouts = (try? workoutDescriptor.result(for: store)) ?? []

        var practices: [PracticeInterval] = await mindful.map { sample in
            PracticeInterval(start: sample.startDate, end: sample.endDate, kind: Self.kind(of: sample),
                             breathsPerMinute: (sample.metadata?[Self.breathsPerMinuteKey] as? NSNumber)?.doubleValue,
                             kindIsExplicit: sample.metadata?[Self.practiceKindKey] != nil ? true : nil)
        }
        var summaries: [WorkoutSummary] = []
        for workout in await workouts {
            switch workout.workoutActivityType {
            case .mindAndBody, .taiChi, .yoga:
                let fallback: PracticeKind = workout.workoutActivityType == .taiChi ? .taiChi
                    : workout.workoutActivityType == .yoga ? .yoga : .qigong
                let recorded = (workout.metadata?[Self.practiceKindKey] as? String).flatMap(PracticeKind.init(rawValue:))
                let kind = recorded ?? fallback
                // Pulse straight from the workout's statistics when the source (Apple Watch, WHOOP…) recorded it.
                let pulse = workout.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: bpm)
                practices.append(PracticeInterval(start: workout.startDate, end: workout.endDate, kind: kind,
                                                  averageHeartRate: pulse,
                                                  breathsPerMinute: (workout.metadata?[Self.breathsPerMinuteKey] as? NSNumber)?.doubleValue,
                                                  kindIsExplicit: recorded != nil ? true : nil))
            default:
                let bundle = workout.sourceRevision.source.bundleIdentifier.lowercased()
                if excludeWhoop && bundle.contains("whoop") { continue }
                let heartRate = workout.statistics(for: HKQuantityType(.heartRate))
                let origin: WorkoutOrigin = bundle.hasPrefix(Self.ownBundlePrefix) ? .rings : bundle.contains("whoop") ? .whoop : .other
                summaries.append(WorkoutSummary(
                    start: workout.startDate, end: workout.endDate,
                    title: Self.title(of: workout.workoutActivityType),
                    averageHeartRate: heartRate?.averageQuantity()?.doubleValue(for: bpm),
                    maxHeartRate: heartRate?.maximumQuantity()?.doubleValue(for: bpm),
                    source: .appleHealth,
                    origin: origin,
                    detail: workout.metadata?[Self.workoutDetailKey] as? String,
                    sessionId: (workout.metadata?[Self.sessionIdKey] as? String).flatMap(UUID.init(uuidString:)),
                    kcal: workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())))
            }
        }
        return (practices.sorted { $0.start < $1.start }, summaries)
    }

    static func kind(of sample: HKCategorySample) -> PracticeKind {
        if let raw = sample.metadata?[practiceKindKey] as? String, let kind = PracticeKind(rawValue: raw) { return kind }
        // Apple's Mindfulness app («Дыхание» / «Размышление»)
        if sample.sourceRevision.source.bundleIdentifier.hasPrefix("com.apple.Mindfulness") { return .breathing }
        return .meditation
    }

    static func title(of type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: return "Бег"
        case .walking: return "Ходьба"
        case .hiking: return "Поход"
        case .cycling: return "Велосипед"
        case .swimming: return "Плавание"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Силовая"
        case .highIntensityIntervalTraining: return "ВИИТ"
        case .crossTraining: return "Кросс-тренинг"
        case .elliptical: return "Эллипс"
        case .rowing: return "Гребля"
        case .boxing, .kickboxing: return "Бокс"
        case .martialArts: return "Единоборства"
        case .pilates: return "Пилатес"
        case .dance, .socialDance, .cardioDance: return "Танцы"
        case .tennis: return "Теннис"
        case .flexibility: return "Растяжка"
        case .cooldown: return "Заминка"
        case .stairClimbing, .stairs: return "Лестница"
        case .coreTraining: return "Кор"
        default: return "Тренировка"
        }
    }
}

private extension Optional {
    func asyncMap<T>(_ transform: (Wrapped) async -> T) async -> T? {
        guard let value = self else { return nil }
        return await transform(value)
    }
}
