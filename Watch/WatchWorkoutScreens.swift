import RingsCore
import SwiftUI

/// Strength session on the wrist: the exercise the iPhone shows, pulse and energy, «подход готов», rest timer.
struct WatchWorkoutView: View {
    @ObservedObject var recorder: WorkoutRecorder
    @Environment(\.ringColors) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var confirmEnd = false

    var body: some View {
        WatchScreen(title: recorder.state?.title ?? "СИЛОВАЯ", titleColor: colors.strain, isDetail: true) {
            if let state = recorder.state, state.phase == .active {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    FitOrScroll { running(state, now: context.date) }
                }
            } else {
                FitOrScroll { idle(recorder.state) }
            }
        }
        .confirmationDialog("Завершить тренировку?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("Завершить") { recorder.endFromWatch() }
            Button("Отмена", role: .cancel) {}
        }
    }

    private func running(_ state: LiveWorkoutState, now: Date) -> some View {
        let rest = state.restEndsAt.map { $0.timeIntervalSince(now) }.flatMap { $0 > 0 ? $0 : nil }
        return VStack(alignment: .leading, spacing: 0) {
            Text(state.exerciseName)
                .font(RingsFont.mono(12, scale: watchScale))
                .foregroundStyle(colors.strain)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6 * watchScale)
            HStack {
                Text(state.setIndex < state.setCount ? "ПОДХОД \(state.setIndex + 1)/\(state.setCount)" : "ВСЕ ПОДХОДЫ ✓")
                Spacer()
                Text(state.plannedText)
            }
            .font(RingsFont.mono(11, scale: watchScale))
            .padding(.top, 4 * watchScale)
            Text("цель \(state.targetText)")
                .font(RingsFont.mono(10, scale: watchScale))
                .foregroundStyle(Phosphor.phd)
                .lineLimit(1)

            HStack(spacing: 8 * watchScale) {
                Text(recorder.heartRate.map { "♥ \(Int($0.rounded()))" } ?? "♥ —").foregroundStyle(colors.strain)
                Text(recorder.kcal.map { "\(Int($0.rounded())) ккал" } ?? "")
                Spacer()
                Text(Display.timer(now.timeIntervalSince(state.startedAt))).foregroundStyle(Phosphor.phd)
            }
            .font(RingsFont.mono(11, scale: watchScale))
            .padding(.top, 6 * watchScale)

            SegmentBar(percent: state.totalSets > 0 ? Double(state.doneSets) / Double(state.totalSets) * 100 : 0,
                       color: colors.strain)
                .padding(.top, 5 * watchScale)

            Spacer(minLength: 6 * watchScale)

            if let rest {
                HStack(alignment: .firstTextBaseline) {
                    Text("ОТДЫХ").font(RingsFont.mono(10, scale: watchScale)).foregroundStyle(Phosphor.phd)
                    Spacer()
                    Text(Display.timer(rest.rounded(.up)))
                        .font(RingsFont.mono(24, scale: watchScale))
                        .foregroundStyle(colors.energy)
                        .glow(colors.energy, radius: 6)
                }
                PillButton(title: "ПРОПУСК", color: colors.energy, filled: false) { recorder.skipRest() }
                    .padding(.top, 4 * watchScale)
            } else if state.allDone {
                PillButton(title: "\u{25A0}\u{FE0E} ЗАВЕРШИТЬ", color: colors.strain, filled: true) { recorder.endFromWatch() }
            } else if state.setIndex < state.setCount {
                PillButton(title: "✓ ПОДХОД ГОТОВ", color: colors.strain, filled: true) { recorder.tickSet() }
            } else {
                Text("следующее упражнение — на iPhone" + (state.nextName.map { ": \($0)" } ?? ""))
                    .font(RingsFont.mono(10, scale: watchScale))
                    .foregroundStyle(Phosphor.phd)
                    .lineLimit(2)
            }

            if !state.allDone {
                Button { confirmEnd = true } label: {
                    Text("завершить")
                        .font(RingsFont.mono(10, scale: watchScale))
                        .foregroundStyle(Phosphor.phd)
                        .frame(maxWidth: .infinity)
                        .frame(height: 20 * watchScale)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 3 * watchScale)
                .accessibilityLabel("Завершить тренировку")
            }
        }
    }

    private func idle(_ state: LiveWorkoutState?) -> some View {
        VStack(alignment: .leading, spacing: 8 * watchScale) {
            if let state, state.phase == .finished {
                ScoreHeader(value: "\(state.doneSets)", color: colors.strain, lineOne: "подходов", lineTwo: "записано")
                    .padding(.top, 8 * watchScale)
                Text(recorder.recording ? "сохраняю в Здоровье…" : "тренировка завершена")
                    .font(RingsFont.mono(11, scale: watchScale))
                    .foregroundStyle(Phosphor.phd)
            } else {
                Text("Тренировка запускается на iPhone: Дао-Бой → Силовая.")
                    .font(RingsFont.mono(11, scale: watchScale))
                    .foregroundStyle(Phosphor.phd)
                    .padding(.top, 8 * watchScale)
            }
            Spacer(minLength: 0)
            PillButton(title: "ГОТОВО", color: colors.strain, filled: false) { dismiss() }
        }
    }
}

/// Meditation timer on the wrist: a tap at the start and at the end, up to an hour.
struct WatchMeditationView: View {
    @ObservedObject var model: WatchModel
    @Environment(\.ringColors) private var colors
    @AppStorage("watchMeditationMinutes") private var minutes = 20

    var body: some View {
        WatchScreen(title: "МЕДИТАЦИЯ", titleColor: colors.mind, isDetail: true) {
            if let run = model.meditation {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(spacing: 0) {
                        TimerRing(percent: run.progress(now: context.date) * 100, color: colors.mind) {
                            VStack(spacing: 1 * watchScale) {
                                Text(Display.timer(run.remaining(now: context.date).rounded(.up)))
                                    .font(RingsFont.mono(24, scale: watchScale))
                                    .foregroundStyle(colors.mind)
                                    .glow(colors.mind, radius: 6)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.5)
                                Text("до \(Display.clock(run.plannedEnd))")
                                    .font(RingsFont.mono(10, scale: watchScale))
                                    .foregroundStyle(Phosphor.phd)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.vertical, 4 * watchScale)
                        PillButton(title: "\u{25A0}\u{FE0E} ЗАВЕРШИТЬ", color: colors.mind, filled: false) {
                            Task { await model.finishMeditation(completed: false) }
                        }
                    }
                }
            } else {
                VStack(spacing: 0) {
                    if let done = model.meditationFinishedMinutes {
                        Text("записано: \(done) мин")
                            .font(RingsFont.mono(11, scale: watchScale))
                            .foregroundStyle(colors.mind)
                            .padding(.top, 6 * watchScale)
                    }
                    HStack(spacing: 2 * watchScale) {
                        stepButton("−") { step(-1) }
                        TimerRing(percent: 0, color: colors.mind) {
                            VStack(spacing: 0) {
                                Text("\(minutes)")
                                    .font(RingsFont.mono(30, scale: watchScale))
                                    .foregroundStyle(colors.mind)
                                    .glow(colors.mind, radius: 8)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.5)
                                Text("мин").font(RingsFont.mono(10, scale: watchScale)).foregroundStyle(Phosphor.phd)
                            }
                        }
                        stepButton("+") { step(1) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 4 * watchScale)
                    PillButton(title: "\u{25B6}\u{FE0E} НАЧАТЬ", color: colors.mind, filled: true) {
                        model.startMeditation(minutes: minutes)
                    }
                }
            }
        }
    }

    private func step(_ direction: Int) {
        let presets = MeditationRun.presets
        if direction > 0 {
            minutes = presets.first { $0 > minutes } ?? presets.last ?? minutes
        } else {
            minutes = presets.last { $0 < minutes } ?? presets.first ?? minutes
        }
    }

    private func stepButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(RingsFont.mono(22, scale: watchScale))
                .foregroundStyle(colors.mind)
                .frame(width: 30 * watchScale, height: 30 * watchScale)
                .overlay(Circle().strokeBorder(Phosphor.phd, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title == "+" ? "Больше" : "Меньше")
    }
}
