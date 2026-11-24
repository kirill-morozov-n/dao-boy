import AVFoundation
import Foundation
import RingsCore
import SwiftUI
import UIKit
import UserNotifications

/// Meditation timer with a gong at the start and at the end.
///
/// iOS suspends an app seconds after the screen locks, so a plain timer would never ring. While a session runs the app
/// keeps an audio session open and plays silence between the gongs — that is what keeps it alive in the background.
/// The end is always taken from the wall clock, and a local notification with the same gong is scheduled as a backup
/// in case iOS stops the app anyway (a phone call, a crash).
@MainActor
final class MeditationTimer: ObservableObject {
    static let shared = MeditationTimer()

    @Published private(set) var run: MeditationRun?
    /// Minutes written to Apple Health by the session that just ended (shown until dismissed).
    @Published var finishedMinutes: Int?
    @Published var message: String?

    private let store = TrainingModel.shared.store
    private let health = HealthReader.shared
    private let engine = AVAudioEngine()
    private let gong = AVAudioPlayerNode()
    private let silence = AVAudioPlayerNode()
    private var gongBuffer: AVAudioPCMBuffer?
    private var silenceBuffer: AVAudioPCMBuffer?
    private var graphBuilt = false
    private var clock: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    private static let notificationId = "rings.meditation.end"
    private static let soundFile = "rings-gong-v1.wav"
    private static let pendingKey = "meditationPendingSaves"
    /// The app's own gong is skipped when it wakes up this late — the notification has already rung.
    private static let lateGongLimit: TimeInterval = 10

    private struct Pending: Codable {
        var id: UUID
        var start: Date
        var end: Date
    }

    var isRunning: Bool { run != nil }
    /// The audio engine that keeps the app alive in the background is running (read by the device tests).
    var audioRunning: Bool { engine.isRunning }
    /// Sessions waiting to be written to Apple Health.
    var pendingCount: Int { loadPending().count }

    // MARK: Start / stop

    func start(minutes: Int) {
        guard run == nil else { return }
        let run = TestHooks.shortened(MeditationRun(start: Date(), minutes: minutes))
        self.run = run
        finishedMinutes = nil
        store.saveMeditation(run)
        TrainingModel.shared.settings.meditationMinutes = minutes
        startAudio(playGong: true)
        scheduleBackupNotification(for: run)
        startClock()
    }

    /// «ЗАВЕРШИТЬ» before the time is up: no gong, the elapsed part is recorded.
    func stop() {
        guard let run else { return }
        end(run, at: Date(), ring: false)
    }

    /// Called at launch: a session that was running when the app died is resumed or, if its time has passed, recorded.
    func restore() {
        guard run == nil, let saved = store.loadMeditation() else {
            Task { await flushPending() }
            return
        }
        if saved.isOver(now: Date()) {
            end(saved, at: Date(), ring: false)
        } else {
            run = saved
            startAudio(playGong: false)
            scheduleBackupNotification(for: saved)
            startClock()
        }
    }

    private func startClock() {
        clock?.cancel()
        clock = Task { [weak self] in
            // Short sleeps and a wall-clock check: counting ticks would drift whenever the app is paused.
            while !Task.isCancelled {
                guard let self, let run = self.run else { return }
                if run.isOver(now: Date()) {
                    let late = Date().timeIntervalSince(run.plannedEnd)
                    self.end(run, at: Date(), ring: late < Self.lateGongLimit)
                    return
                }
                let wait = min(0.5, run.remaining(now: Date()))
                try? await Task.sleep(nanoseconds: UInt64(max(wait, 0.02) * 1_000_000_000))
            }
        }
    }

    private func end(_ run: MeditationRun, at date: Date, ring: Bool) {
        clock?.cancel()
        clock = nil
        self.run = nil
        store.saveMeditation(nil)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationId])
        if ring {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.notificationId])
            playGong()
            // Keep the audio alive until the gong has faded.
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64((GongSynth.seconds + 0.5) * 1_000_000_000))
                guard let self, self.run == nil else { return }
                self.stopAudio()
            }
        } else {
            stopAudio()
        }
        guard let recordedEnd = run.recordedEnd(stoppedAt: date) else { return }
        finishedMinutes = max(1, Int((recordedEnd.timeIntervalSince(run.start) / 60).rounded()))
        addPending(Pending(id: run.id, start: run.start, end: recordedEnd))
        Task { await flushPending() }
    }

    // MARK: Apple Health

    private func loadPending() -> [Pending] {
        TestHooks.defaults.data(forKey: Self.pendingKey).flatMap { try? JSONDecoder().decode([Pending].self, from: $0) } ?? []
    }

    private func savePending(_ items: [Pending]) {
        TestHooks.defaults.set(try? JSONEncoder().encode(items), forKey: Self.pendingKey)
    }

    private func addPending(_ item: Pending) {
        savePending(loadPending() + [item])
    }

    /// Writes finished sessions to Apple Health. With the phone locked the Health database may be unavailable,
    /// so a session stays queued until a write succeeds; the sync id makes a repeated write harmless.
    func flushPending() async {
        guard TestHooks.healthEnabled else { return }
        var failed: [Pending] = []
        var saved = false
        for item in loadPending() {
            do {
                try await health.saveMindfulSession(start: item.start, end: item.end, kind: .meditation, syncId: item.id)
                saved = true
            } catch is HealthWrite.Problem {
                continue // can never be written — drop it
            } catch {
                failed.append(item)
            }
        }
        savePending(failed)
        if !failed.isEmpty, UIApplication.shared.applicationState == .active, UIApplication.shared.isProtectedDataAvailable {
            message = "Медитация не записалась в Здоровье. Проверьте доступ: Настройки → Здоровье → Доступ к данным → Дао-Бой."
        }
        if saved { await AppModel.shared.refresh() }
    }

    // MARK: Audio

    private func buildGraphIfNeeded() {
        guard !graphBuilt else { return }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(GongSynth.sampleRate), channels: 1) else { return }
        let samples = GongSynth.samples()
        if let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
           let channel = buffer.floatChannelData {
            buffer.frameLength = AVAudioFrameCount(samples.count)
            samples.withUnsafeBufferPointer { channel[0].update(from: $0.baseAddress!, count: samples.count) }
            gongBuffer = buffer
        }
        let silentFrames = AVAudioFrameCount(GongSynth.sampleRate)
        if let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: silentFrames) {
            buffer.frameLength = silentFrames // freshly allocated buffers are zeroed
            silenceBuffer = buffer
        }
        engine.attach(gong)
        engine.attach(silence)
        engine.connect(gong, to: engine.mainMixerNode, format: format)
        engine.connect(silence, to: engine.mainMixerNode, format: format)
        graphBuilt = true

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            guard type == .ended else { return }
            Task { @MainActor [weak self] in self?.resumeAudio() }
        })
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.resumeAudio() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.resumeAudio() }
        })
    }

    private func startAudio(playGong ring: Bool) {
        buildGraphIfNeeded()
        do {
            // .playback keeps running with the screen locked (and, by design, ignores the silent switch);
            // .mixWithOthers leaves the user's own music playing.
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            if !engine.isRunning { try engine.start() }
        } catch {
            message = "Не удалось включить звук таймера: \(error.localizedDescription)"
            return
        }
        if let silenceBuffer {
            silence.stop()
            silence.scheduleBuffer(silenceBuffer, at: nil, options: .loops)
            silence.play()
        }
        if ring { playGong() }
    }

    /// After a phone call or a change of headphones: bring the audio back if the session is still running.
    private func resumeAudio() {
        guard run != nil else { return }
        startAudio(playGong: false)
    }

    private func playGong() {
        guard let gongBuffer else { return }
        if !engine.isRunning {
            try? AVAudioSession.sharedInstance().setActive(true)
            try? engine.start()
        }
        guard engine.isRunning else { return }
        gong.stop()
        gong.scheduleBuffer(gongBuffer, at: nil, options: [])
        gong.play()
    }

    private func stopAudio() {
        gong.stop()
        silence.stop()
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Backup notification

    /// Notification sounds must be files in `Library/Sounds`; the gong is synthesised into one on first use.
    private static func installNotificationSound() -> Bool {
        guard let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first else { return false }
        let directory = library.appendingPathComponent("Sounds", isDirectory: true)
        let url = directory.appendingPathComponent(soundFile)
        if FileManager.default.fileExists(atPath: url.path) { return true }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try GongSynth.wav().write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func scheduleBackupNotification(for run: MeditationRun) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationId])
        let delay = run.remaining(now: Date()) + 3
        guard TestHooks.notificationsEnabled else { return }
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = "Медитация окончена"
            content.body = "\(Int(run.planned / 60)) мин"
            content.sound = Self.installNotificationSound()
                ? UNNotificationSound(named: UNNotificationSoundName(Self.soundFile)) : .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(delay, 1), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: Self.notificationId, content: content, trigger: trigger))
            // The session may have been stopped while the permission dialog was open.
            if await MainActor.run(body: { self.run?.id != run.id }) {
                center.removePendingNotificationRequests(withIdentifiers: [Self.notificationId])
            }
        }
    }
}
