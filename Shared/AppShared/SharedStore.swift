import Foundation
import Security
import RingsCore

enum AppConstants {
    static let urlScheme = "trackerrings"
    static let backgroundRefreshTask = "com.kmorozov.rings.refresh"
    static let complicationKind = "RingsComplication"
    static let widgetKind = "RingsWidget"
    /// Keychain access group shared by the app and its widgets ("<TeamID>.com.kmorozov.rings.shared"),
    /// read from Info.plist (`RingsKeychainGroup` = $(AppIdentifierPrefix)com.kmorozov.rings.shared).
    static var keychainGroup: String? {
        Bundle.main.object(forInfoDictionaryKey: "RingsKeychainGroup") as? String
    }
}

/// Latest `DaySnapshot` shared between an app and its widgets/complications.
/// Stored in a shared Keychain access group (needs no App Group registration on the developer portal);
/// falls back to local UserDefaults when the group is unavailable (previews, tests).
enum SnapshotStore {
    private static let account = "daySnapshot"
    private static let service = "com.kmorozov.rings.shared"

    /// App-local storage (not shared with extensions).
    static var defaults: UserDefaults { .standard }

    static func save(_ snapshot: DaySnapshot) {
        guard let data = try? JSONEncoder.rings.encode(snapshot) else { return }
        if !writeKeychain(data) { defaults.set(data, forKey: account) }
    }

    static func load() -> DaySnapshot? {
        guard let data = readKeychain() ?? defaults.data(forKey: account) else { return nil }
        return try? JSONDecoder.rings.decode(DaySnapshot.self, from: data)
    }

    static func clear() {
        SecItemDelete(baseQuery() as CFDictionary)
        defaults.removeObject(forKey: account)
    }

    private static func baseQuery() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let group = AppConstants.keychainGroup, !group.hasPrefix("$(") {
            query[kSecAttrAccessGroup as String] = group
        }
        return query
    }

    private static func writeKeychain(_ data: Data) -> Bool {
        let query = baseQuery()
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        var add = query
        add[kSecValueData as String] = data
        // Widgets refresh in the background, so the item must be readable after first unlock.
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    private static func readKeychain() -> Data? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }
}

extension DaySnapshot {
    /// Snapshot shown before any data exists (and in previews).
    static func empty(now: Date = Date(), appearance: Appearance = Appearance()) -> DaySnapshot {
        let dayStart = Calendar.current.startOfDay(for: now)
        let metrics = DayEngine.compute(dayStart: dayStart, now: now, health: HealthDay(), whoop: nil,
                                        history: MetricHistory(), settings: .default)
        return DaySnapshot(metrics: metrics, appearance: appearance, whoopConnected: false)
    }

    /// The exact numbers of the prototype — used by DEBUG demo mode, previews and screenshots.
    static func prototype(now: Date = Date()) -> DaySnapshot {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: now)
        func at(_ h: Int, _ m: Int) -> Date { calendar.date(bySettingHour: h, minute: m, second: 0, of: now) ?? now }
        let zones = [42, 28, 14, 6, 2].map { Double($0) * 60_000 }
        let whoop = WhoopDay(
            date: "",
            cycle: WhoopCycle(start: dayStart.addingTimeInterval(-3600), end: nil, strain: 13.6, kilojoule: 9000,
                              averageHeartRate: 72, maxHeartRate: 171, scored: true),
            recovery: nil,
            sleep: nil,
            workouts: [WhoopWorkout(id: "demo", start: at(8, 0), end: at(9, 32), sport: "running", strain: 9.1,
                                    averageHeartRate: 142, maxHeartRate: 176, zoneMs: [0] + zones)]
        )
        let health = HealthDay(
            hrv: 58, restingHeartRate: 54,
            sleep: SleepSummary(start: dayStart.addingTimeInterval(-1.5 * 3600), end: dayStart.addingTimeInterval(6.2 * 3600),
                                // 7:42 asleep of 8:37 in bed → quality 86 % (prototype)
                                asleep: 7 * 3600 + 42 * 60, inBed: 8 * 3600 + 37 * 60,
                                deep: 1.4 * 3600, rem: 1.9 * 3600, core: 4.4 * 3600, awake: 31 * 60),
            practices: [
                PracticeInterval(start: at(7, 10), end: at(7, 15), kind: .breathing),
                PracticeInterval(start: at(13, 40), end: at(13, 44), kind: .qigong),
            ],
            steps: 8_420, respiratoryRate: 14.6
        )
        let history = MetricHistory(strainRaw: [210, 180, 260, 150, 240, 200],
                                    hrvSDNN: Array(repeating: 52, count: 24) + [49, 55, 47, 60, 52, 51],
                                    hrvRMSSD: [],
                                    restingHR: Array(repeating: 57, count: 30))
        var metrics = DayEngine.compute(dayStart: dayStart, now: now, health: health, whoop: whoop,
                                        history: history, settings: .default)
        // Prototype confidence meters: 4/5 and 3/5.
        metrics.strain.confidence = 0.8
        metrics.energy.confidence = 0.6
        return DaySnapshot(metrics: metrics, appearance: Appearance(), whoopConnected: true)
    }
}
