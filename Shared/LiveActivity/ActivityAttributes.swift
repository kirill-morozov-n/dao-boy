import ActivityKit
import Foundation
import RingsCore

/// The meditation timer on the Lock Screen and in the Dynamic Island. Compiled into the app (which starts and ends
/// the activity) and the widget extension (which draws it).
///
/// Everything the countdown needs is fixed when the session starts, so the activity never has to be updated while
/// it runs: the system counts down by itself (`Text(timerInterval:)`).
struct MeditationActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// `nil` while the session runs; the minutes recorded once it has ended with the gong.
        var recordedMinutes: Int?
    }

    var run: MeditationRun
    var palette: RingPalette
}

/// The strength session on the Lock Screen. Its content is the state the phone already sends to the watch.
struct WorkoutActivityAttributes: ActivityAttributes {
    typealias ContentState = LiveWorkoutState

    var sessionId: UUID
    var palette: RingPalette
}

enum LiveActivityLinks {
    static let meditation = URL(string: "\(AppConstants.urlScheme)://meditation")!
    static let workout = URL(string: "\(AppConstants.urlScheme)://workout")!
}
