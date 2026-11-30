import RingsCore
import SwiftUI

// Lock Screen views of the Live Activities. They live next to the attributes (not in the widget extension) so that
// the app's device tests can render them into screenshots too.
//
// Every number that changes by itself is a system timer (`Text(timerInterval:)`, `ProgressView(timerInterval:)`):
// the activity keeps counting with the app suspended.

/// The meditation timer: a ring that fills up, the time left and when it ends.
struct MeditationActivityView: View {
    var run: MeditationRun
    var palette: RingPalette
    var state: MeditationActivityAttributes.ContentState
    /// The planned end has passed without the app ending the activity (the app was stopped).
    var stale: Bool

    private var color: Color { RingColors.of(palette).mind }
    private var ended: Bool { state.recordedMinutes != nil || stale }

    var body: some View {
        HStack(spacing: 14) {
            MeditationRing(run: run, color: color, ended: ended, iconSize: 24)
                .frame(width: 62, height: 62)
            VStack(alignment: .leading, spacing: 2) {
                Text(ended ? "МЕДИТАЦИЯ ОКОНЧЕНА" : "МЕДИТАЦИЯ")
                    .font(RingsFont.mono(13))
                    .tracking(2)
                    .foregroundStyle(Phosphor.phd)
                    .lineLimit(1)
                if ended {
                    Text("\(state.recordedMinutes ?? Int((run.planned / 60).rounded())) МИН")
                        .font(RingsFont.mono(40))
                        .foregroundStyle(color)
                        .glow(color, radius: 8)
                        .lineLimit(1)
                } else {
                    Text(timerInterval: run.start...run.plannedEnd, countsDown: true)
                        .font(RingsFont.mono(40))
                        .foregroundStyle(color)
                        .glow(color, radius: 8)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 2) {
                Text(ended ? "В" : "ДО").font(RingsFont.mono(13)).tracking(2).foregroundStyle(Phosphor.phd)
                Text(Display.clock(run.plannedEnd)).font(RingsFont.mono(20)).foregroundStyle(color)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Phosphor.phbg)
        .accessibilityElement(children: .combine)
    }
}

/// Ring of the meditation timer with the lotus in the middle; full once the session is over.
struct MeditationRing: View {
    var run: MeditationRun
    var color: Color
    var ended: Bool
    var iconSize: CGFloat

    var body: some View {
        ZStack {
            if ended {
                Circle().stroke(color, lineWidth: 5)
            } else {
                ProgressView(timerInterval: run.start...run.plannedEnd, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.circular)
                .tint(color)
            }
            Icon(glyph: .lotus, size: iconSize).foregroundStyle(color)
        }
    }
}

/// The strength session: day and time since the start, the exercise, sets done or the rest that runs.
struct WorkoutActivityView: View {
    var state: LiveWorkoutState
    var palette: RingPalette

    private var colors: RingColors { RingColors.of(palette) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Icon(glyph: .barbell, size: 18).foregroundStyle(colors.strain)
                Text(state.title)
                    .font(RingsFont.mono(15))
                    .tracking(1)
                    .foregroundStyle(colors.strain)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(state.startedAt, style: .timer)
                    .font(RingsFont.mono(15))
                    .foregroundStyle(Phosphor.phd)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 84, alignment: .trailing)
                Text("\(state.doneSets)/\(state.totalSets)")
                    .font(RingsFont.mono(15))
                    .foregroundStyle(colors.strain)
            }
            Text(state.allDone ? "Все подходы сделаны" : state.exerciseName)
                .font(RingsFont.mono(17))
                .foregroundStyle(Phosphor.ph)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let end = state.restEndsAt, let start = state.restStartedAt, end > start {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Icon(glyph: .hourglass, size: 16).foregroundStyle(colors.energy)
                    Text("ОТДЫХ").font(RingsFont.mono(14)).tracking(2).foregroundStyle(colors.energy)
                    Spacer(minLength: 8)
                    Text(timerInterval: start...end, countsDown: true)
                        .font(RingsFont.mono(28))
                        .foregroundStyle(colors.energy)
                        .glow(colors.energy, radius: 6)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 110, alignment: .trailing)
                }
                RestBar(start: start, end: end, color: colors.energy)
            } else if !state.allDone {
                HStack(spacing: 8) {
                    Text("ПОДХОД \(min(state.setIndex + 1, max(state.setCount, 1)))/\(state.setCount)")
                    if !state.plannedText.isEmpty { Text("· \(state.plannedText)") }
                    Spacer(minLength: 8)
                    Text(state.targetText)
                }
                .font(RingsFont.mono(14))
                .foregroundStyle(Phosphor.phd)
                .lineLimit(1)
                SegmentBar(percent: state.totalSets > 0 ? Double(state.doneSets) / Double(state.totalSets) * 100 : 0,
                           color: colors.strain, height: 6)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Phosphor.phbg)
        .accessibilityElement(children: .combine)
    }
}

/// The rest emptying from full to nothing.
struct RestBar: View {
    var start: Date
    var end: Date
    var color: Color

    var body: some View {
        ProgressView(timerInterval: start...end, countsDown: true) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.linear)
        .tint(color)
    }
}
