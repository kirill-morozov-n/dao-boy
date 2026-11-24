import Foundation
import RingsCore
import SwiftUI

/// The evening stretching checklist, kept in the app's defaults.
@MainActor
final class StretchModel: ObservableObject {
    static let shared = StretchModel()

    @Published private(set) var log: StretchLog

    private static let key = "stretchLog"

    private init() {
        log = TestHooks.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(StretchLog.self, from: $0) } ?? StretchLog()
    }

    let exercises = StretchRoutine.evening

    var doneToday: Int { log.doneCount(now: Date()) }

    func toggle(_ id: String) {
        log.toggle(id, now: Date())
        TestHooks.defaults.set(try? JSONEncoder().encode(log), forKey: Self.key)
    }
}
