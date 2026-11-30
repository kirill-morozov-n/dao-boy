import Foundation

/// The meditation gong, synthesised so that no recorded sound has to ship with the app:
/// a few inharmonic partials in slightly detuned pairs, each with its own exponential decay.
public enum GongSynth {
    public static let sampleRate = 44_100
    public static let seconds = 8.0

    /// The app plays the gong at the media volume (that is what lets it sound in silent mode). At zero it plays and
    /// is not heard, so the app must not count it as the signal. `volume` is `AVAudioSession.outputVolume`, 0…1.
    public static func audible(atVolume volume: Float) -> Bool {
        volume >= 0.01
    }

    /// (frequency ratio to the fundamental, level, decay time in seconds)
    static let partials: [(ratio: Double, level: Double, decay: Double)] = [
        (1.00, 1.00, 3.2),
        (1.004, 0.55, 3.0),
        (2.76, 0.45, 1.9),
        (2.772, 0.25, 1.7),
        (5.40, 0.22, 1.1),
        (8.93, 0.10, 0.6),
    ]

    /// Samples in −1…1.
    public static func samples(fundamental: Double = 220, sampleRate: Int = sampleRate, seconds: Double = seconds) -> [Float] {
        let count = max(0, Int(Double(sampleRate) * seconds))
        guard count > 0 else { return [] }
        var out = [Float](repeating: 0, count: count)
        var peak: Double = 0
        var raw = [Double](repeating: 0, count: count)
        let attack = 0.006
        let fadeOut = 0.25
        for i in 0..<count {
            let t = Double(i) / Double(sampleRate)
            var value = 0.0
            for partial in partials {
                value += partial.level * exp(-t / partial.decay) * sin(2 * .pi * fundamental * partial.ratio * t)
            }
            // Soft strike and a clean end, so the file neither clicks at the start nor is cut off.
            let envelope = min(1, t / attack) * min(1, (seconds - t) / fadeOut)
            raw[i] = value * envelope
            peak = max(peak, abs(raw[i]))
        }
        guard peak > 0 else { return out }
        let gain = 0.89 / peak
        for i in 0..<count { out[i] = Float(raw[i] * gain) }
        return out
    }

    /// 16-bit mono PCM WAV.
    public static func wav(fundamental: Double = 220, sampleRate: Int = sampleRate, seconds: Double = seconds) -> Data {
        let samples = samples(fundamental: fundamental, sampleRate: sampleRate, seconds: seconds)
        let dataSize = samples.count * 2
        var data = Data(capacity: 44 + dataSize)
        func append32(_ value: Int) { withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) } }
        func append16(_ value: Int) { withUnsafeBytes(of: UInt16(value).littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8))
        append32(36 + dataSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append32(16)
        append16(1)                 // PCM
        append16(1)                 // mono
        append32(sampleRate)
        append32(sampleRate * 2)    // byte rate
        append16(2)                 // block align
        append16(16)                // bits per sample
        data.append(contentsOf: Array("data".utf8))
        append32(dataSize)
        for sample in samples {
            let clamped = max(-1, min(1, sample))
            withUnsafeBytes(of: Int16(clamped * 32_767).littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }
}

/// What tells the person the meditation is over — exactly one of them, never two sounds at once.
public enum MeditationEndSignal: Equatable, Sendable {
    /// A system alarm (AlarmKit), like the Clock timer: heard with the silent switch on and the media volume at zero.
    case alarm
    /// The app's own gong, at the media volume.
    case gong
    /// The backup notification: banner and vibration, the gong at ringer volume when the phone is not silenced.
    case notification

    /// `volume` is `AVAudioSession.outputVolume`, 0…1.
    public static func choose(alarmScheduled: Bool, audioRunning: Bool, volume: Float) -> MeditationEndSignal {
        if alarmScheduled { return .alarm }
        return audioRunning && GongSynth.audible(atVolume: volume) ? .gong : .notification
    }
}

/// The meditation timer's clock: everything is derived from the wall-clock end, never from counted ticks.
public struct MeditationRun: Codable, Equatable, Sendable {
    public var id: UUID
    public var start: Date
    public var plannedEnd: Date

    public init(id: UUID = UUID(), start: Date, minutes: Int) {
        self.id = id
        self.start = start
        self.plannedEnd = start.addingTimeInterval(Double(max(1, minutes)) * 60)
    }

    public var planned: TimeInterval { plannedEnd.timeIntervalSince(start) }

    public func remaining(now: Date) -> TimeInterval { max(0, plannedEnd.timeIntervalSince(now)) }

    public func progress(now: Date) -> Double {
        planned > 0 ? min(max(now.timeIntervalSince(start) / planned, 0), 1) : 1
    }

    public func isOver(now: Date) -> Bool { now >= plannedEnd }

    /// What to write to Apple Health when the session stops at `now`: the full run once it is over, the elapsed part
    /// when stopped early, nothing for less than a minute.
    public func recordedEnd(stoppedAt now: Date) -> Date? {
        let end = min(max(now, start), plannedEnd)
        return end.timeIntervalSince(start) >= MeditationRun.minimumRecorded ? end : nil
    }

    public static let minimumRecorded: TimeInterval = 60
    public static let presets = [5, 10, 15, 20, 30, 45, 60]
}
