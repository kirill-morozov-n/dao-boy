import Foundation
import RingsCore
import SwiftUI
#if canImport(AlarmKit)
import ActivityKit
import AlarmKit
#endif

#if canImport(AlarmKit)
/// Nothing beyond the title is needed on the alarm screen; the type only names our alarms for the system.
@available(iOS 26.0, *)
struct MeditationAlarmMetadata: AlarmMetadata {}
#endif

/// The end of a meditation as a system alarm (AlarmKit, iOS 26+), rung the way the Clock timer rings.
///
/// An app's own sound follows the media volume, and a notification is silenced by the silent switch. On 2026-11-30 both
/// were at zero and the end of a 55-minute session went unheard. An alarm plays at ringer volume, which cannot go to
/// zero, breaks through the silent switch and Focus, rings even when the app has been killed, shows «Стоп» on the Lock
/// Screen and is passed on to the watch. Its id is the session's id.
@MainActor
enum MeditationAlarm {
    /// The last thing that went wrong (read by the device tests).
    private(set) static var lastError: String?

    /// The person has refused Дао-Бой alarms (the screen says where to turn them back on).
    static var denied: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return AlarmManager.shared.authorizationState == .denied }
        #endif
        return false
    }

    /// Puts the end of `run` into the system's alarms, asking for permission the first time.
    /// `false` when it could not be done (older iOS, permission refused, an error): the caller falls back to the
    /// app's own gong and the backup notification.
    static func schedule(_ run: MeditationRun) async -> Bool {
        #if canImport(AlarmKit)
        // 26.1: the alarm screen's «Стоп» is the system's own (the 26.0 initialiser that took one is deprecated).
        guard #available(iOS 26.1, *) else { return false }
        let manager = AlarmManager.shared
        do {
            if manager.authorizationState == .notDetermined {
                _ = try await manager.requestAuthorization()
            }
            guard manager.authorizationState == .authorized else {
                lastError = "not authorized"
                return false
            }
            let sound: AlertConfiguration.AlertSound = MeditationTimer.installGongSound() ? .named(MeditationTimer.soundFile) : .default
            let palette = AppModel.shared.settings.appearance.palette
            let attributes = AlarmAttributes<MeditationAlarmMetadata>(
                presentation: AlarmPresentation(alert: .init(title: "Медитация окончена", secondaryButton: nil, secondaryButtonBehavior: nil)),
                metadata: MeditationAlarmMetadata(),
                tintColor: RingColors.of(palette).mind)
            let configuration = AlarmManager.AlarmConfiguration<MeditationAlarmMetadata>.alarm(
                schedule: .fixed(run.plannedEnd), attributes: attributes,
                stopIntent: nil, secondaryIntent: nil, sound: sound)
            _ = try await manager.schedule(id: run.id, configuration: configuration)
            lastError = nil
            return true
        } catch {
            lastError = String(describing: error)
            return false
        }
        #else
        return false
        #endif
    }

    /// Stopped early: the alarm must not ring.
    static func cancel(_ id: UUID) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { try? AlarmManager.shared.cancel(id: id) }
        #endif
    }

    /// Silences a ringing alarm (the device tests; the person uses «Стоп» on the alarm itself).
    static func stop(_ id: UUID) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { try? AlarmManager.shared.stop(id: id) }
        #endif
    }

    /// The alarm's state as the system has it: «scheduled», «alerting», … — `nil` when there is none.
    static func state(_ id: UUID) -> String? {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *), let alarm = alarms().first(where: { $0.id == id }) {
            switch alarm.state {
            case .scheduled: return "scheduled"
            case .countdown: return "countdown"
            case .paused: return "paused"
            case .alerting: return "alerting"
            @unknown default: return "unknown"
            }
        }
        #endif
        return nil
    }

    /// Waiting to ring (it survives the app being killed).
    static func isScheduled(_ id: UUID) -> Bool { state(id) == "scheduled" }

    /// Alarms of sessions that are gone are taken back. One that is ringing is left: «Стоп» is the person's to press.
    static func cancelOrphans(keeping id: UUID?) {
        #if canImport(AlarmKit)
        guard #available(iOS 26.0, *) else { return }
        for alarm in alarms() where alarm.id != id && alarm.state == .scheduled {
            try? AlarmManager.shared.cancel(id: alarm.id)
        }
        #endif
    }

    #if canImport(AlarmKit)
    @available(iOS 26.0, *)
    private static func alarms() -> [Alarm] {
        (try? AlarmManager.shared.alarms) ?? []
    }
    #endif
}
