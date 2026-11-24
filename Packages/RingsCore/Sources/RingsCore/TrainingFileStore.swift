import Foundation

/// The strength log on disk: one JSON file per finished session, plus the session in progress.
/// Kept apart from the day cache on purpose — the log cannot be recomputed from Apple Health.
public final class TrainingFileStore {
    public let directory: URL
    private let fileManager = FileManager.default

    public init(directory: URL) {
        self.directory = directory
        try? fileManager.createDirectory(at: sessionsDirectory, withIntermediateDirectories: true)
    }

    /// `Application Support/Training`
    public static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Training", isDirectory: true)
    }

    private var sessionsDirectory: URL { directory.appendingPathComponent("sessions", isDirectory: true) }
    private var activeURL: URL { directory.appendingPathComponent("active.json") }
    private var meditationURL: URL { directory.appendingPathComponent("meditation.json") }
    private func url(for id: UUID) -> URL { sessionsDirectory.appendingPathComponent("\(id.uuidString).json") }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder.rings.encode(value).write(to: url, options: .atomic)
    }

    private func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder.rings.decode(type, from: data)
    }

    // MARK: Finished sessions

    /// Oldest first. Files that cannot be read are skipped, never deleted.
    public func loadSessions() -> [TrainingSession] {
        let files = (try? fileManager.contentsOfDirectory(at: sessionsDirectory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { read(TrainingSession.self, from: $0) }
            .sorted { $0.startedAt < $1.startedAt }
    }

    public func save(_ session: TrainingSession) throws {
        try write(session, to: url(for: session.id))
    }

    public func delete(_ id: UUID) {
        try? fileManager.removeItem(at: url(for: id))
    }

    // MARK: Session in progress

    public func loadActive() -> TrainingSession? {
        read(TrainingSession.self, from: activeURL)
    }

    public func saveActive(_ session: TrainingSession?) {
        if let session {
            try? write(session, to: activeURL)
        } else {
            try? fileManager.removeItem(at: activeURL)
        }
    }

    // MARK: Meditation in progress

    public func loadMeditation() -> MeditationRun? {
        read(MeditationRun.self, from: meditationURL)
    }

    public func saveMeditation(_ run: MeditationRun?) {
        if let run {
            try? write(run, to: meditationURL)
        } else {
            try? fileManager.removeItem(at: meditationURL)
        }
    }

    /// Removes the whole log.
    public func deleteAll() {
        try? fileManager.removeItem(at: directory)
        try? fileManager.createDirectory(at: sessionsDirectory, withIntermediateDirectories: true)
    }
}
