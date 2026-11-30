import ActivityKit
import RingsCore
import SwiftUI
import WidgetKit

/// Meditation timer on the Lock Screen and in the Dynamic Island. Tapping it opens the timer.
struct MeditationLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MeditationActivityAttributes.self) { context in
            MeditationActivityView(run: context.attributes.run, palette: context.attributes.palette,
                                   state: context.state, stale: context.isStale)
                .activityBackgroundTint(Phosphor.phbg)
                .activitySystemActionForegroundColor(color(context))
                .widgetURL(LiveActivityLinks.meditation)
        } dynamicIsland: { context in
            let run = context.attributes.run
            let color = color(context)
            let ended = context.state.recordedMinutes != nil || context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Icon(glyph: .lotus, size: 20)
                        Text("МЕДИТАЦИЯ").font(RingsFont.mono(13)).tracking(1.5).lineLimit(1)
                    }
                    .foregroundStyle(color)
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    MeditationCountdown(run: run, ended: ended, minutes: context.state.recordedMinutes, size: 22)
                        .foregroundStyle(color)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        if ended {
                            Text("окончена в \(Display.clock(run.plannedEnd))")
                                .font(RingsFont.mono(14))
                                .foregroundStyle(Phosphor.phd)
                        } else {
                            ProgressView(timerInterval: run.start...run.plannedEnd, countsDown: false) {
                                EmptyView()
                            } currentValueLabel: {
                                EmptyView()
                            }
                            .progressViewStyle(.linear)
                            .tint(color)
                            Text("до \(Display.clock(run.plannedEnd))")
                                .font(RingsFont.mono(14))
                                .foregroundStyle(Phosphor.phd)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Icon(glyph: .lotus, size: 18).foregroundStyle(color)
            } compactTrailing: {
                MeditationCountdown(run: run, ended: ended, minutes: context.state.recordedMinutes, size: 15)
                    .foregroundStyle(color)
            } minimal: {
                MeditationRing(run: run, color: color, ended: ended, iconSize: 10)
            }
            .keylineTint(color)
            .widgetURL(LiveActivityLinks.meditation)
        }
    }

    private func color(_ context: ActivityViewContext<MeditationActivityAttributes>) -> Color {
        RingColors.of(context.attributes.palette).mind
    }
}

/// Time left in the Dynamic Island, «✓ 20 м» once over. A system timer takes all the width it gets, so it is pinned
/// to the width of its longest value.
private struct MeditationCountdown: View {
    var run: MeditationRun
    var ended: Bool
    var minutes: Int?
    var size: CGFloat

    var body: some View {
        if ended {
            Text("✓ \(minutes ?? Int((run.planned / 60).rounded())) м")
                .font(RingsFont.mono(size))
                .lineLimit(1)
        } else {
            Text(timerInterval: run.start...run.plannedEnd, countsDown: true)
                .font(RingsFont.mono(size))
                .multilineTextAlignment(.trailing)
                .frame(width: size * (run.planned >= 3600 ? 4.4 : 3.1), alignment: .trailing)
                .lineLimit(1)
        }
    }
}

/// The strength session on the Lock Screen and in the Dynamic Island. Tapping it opens the workout.
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            WorkoutActivityView(state: context.state, palette: context.attributes.palette)
                .activityBackgroundTint(Phosphor.phbg)
                .activitySystemActionForegroundColor(RingColors.of(context.attributes.palette).strain)
                .widgetURL(LiveActivityLinks.workout)
        } dynamicIsland: { context in
            let state = context.state
            let colors = RingColors.of(context.attributes.palette)
            let rest = state.restEndsAt.flatMap { end in state.restStartedAt.map { $0...end } }
                .flatMap { $0.lowerBound < $0.upperBound ? $0 : nil }
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Icon(glyph: .barbell, size: 20)
                        Text(state.title).font(RingsFont.mono(13)).lineLimit(1)
                    }
                    .foregroundStyle(colors.strain)
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(state.doneSets)/\(state.totalSets)")
                        .font(RingsFont.mono(18))
                        .foregroundStyle(colors.strain)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(state.allDone ? "Все подходы сделаны" : state.exerciseName)
                            .font(RingsFont.mono(15))
                            .foregroundStyle(Phosphor.ph)
                            .lineLimit(1)
                        if let rest {
                            HStack {
                                Text("ОТДЫХ").font(RingsFont.mono(13)).tracking(2)
                                Spacer()
                                Text(timerInterval: rest, countsDown: true)
                                    .font(RingsFont.mono(18))
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 90, alignment: .trailing)
                            }
                            .foregroundStyle(colors.energy)
                            RestBar(start: rest.lowerBound, end: rest.upperBound, color: colors.energy)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Icon(glyph: rest == nil ? .barbell : .hourglass, size: 18)
                    .foregroundStyle(rest == nil ? colors.strain : colors.energy)
            } compactTrailing: {
                if let rest {
                    Text(timerInterval: rest, countsDown: true)
                        .font(RingsFont.mono(15))
                        .foregroundStyle(colors.energy)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 46, alignment: .trailing)
                } else {
                    Text("\(state.doneSets)/\(state.totalSets)")
                        .font(RingsFont.mono(15))
                        .foregroundStyle(colors.strain)
                }
            } minimal: {
                if let rest {
                    ProgressView(timerInterval: rest, countsDown: true) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .progressViewStyle(.circular)
                    .tint(colors.energy)
                } else {
                    Icon(glyph: .barbell, size: 14).foregroundStyle(colors.strain)
                }
            }
            .keylineTint(colors.strain)
            .widgetURL(LiveActivityLinks.workout)
        }
    }
}
