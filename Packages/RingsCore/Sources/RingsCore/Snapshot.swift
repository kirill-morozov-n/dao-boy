import Foundation

public enum RingPalette: String, Codable, CaseIterable, Sendable {
    case colored = "Цветные"
    case mono = "Монохром"
}

public struct Appearance: Codable, Equatable, Sendable {
    public var palette: RingPalette
    public var scanlines: Bool

    public init(palette: RingPalette = .colored, scanlines: Bool = true) {
        self.palette = palette
        self.scanlines = scanlines
    }
}

/// What the iPhone sends to the watch and writes for widgets/complications.
public struct DaySnapshot: Codable, Equatable, Sendable {
    public static let version = 1

    public var version: Int
    public var metrics: DayMetrics
    public var appearance: Appearance
    public var whoopConnected: Bool
    /// Goals and max HR, so the watch computes the same way as the phone.
    public var settings: UserSettings?

    public init(metrics: DayMetrics, appearance: Appearance, whoopConnected: Bool, settings: UserSettings? = nil) {
        self.version = Self.version
        self.metrics = metrics
        self.appearance = appearance
        self.whoopConnected = whoopConnected
        self.settings = settings
    }

    public func isFresh(now: Date, maxAge: TimeInterval = 6 * 3600) -> Bool {
        now.timeIntervalSince(metrics.computedAt) < maxAge
    }

    /// Fresh and about today — the watch shows the phone's Strain/Energy only while this holds.
    public func isCurrent(now: Date, calendar: Calendar = .current) -> Bool {
        isFresh(now: now) && calendar.isDate(metrics.dayStart, inSameDayAs: now)
    }
}

public extension JSONEncoder {
    static var rings: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

public extension JSONDecoder {
    /// Accepts ISO-8601 dates with or without fractional seconds (backend sends `…T06:00:00.000Z`).
    static var rings: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: string) ?? ISO8601DateFormatter().date(from: string) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad date \(string)")
        }
        return decoder
    }
}
