import RingsCore
import SwiftUI

/// Meditation timer: pick the length, a gong at the start and at the end, works with the screen locked.
struct MeditationScreen: View {
    @ObservedObject var timer: MeditationTimer
    @ObservedObject var training: TrainingModel
    @Environment(\.ringColors) private var colors
    @State private var minutes = 20

    var body: some View {
        PhoneScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BackBar(title: "МЕДИТАЦИЯ", color: colors.mind) { EmptyView() }
                    if let run = timer.run {
                        running(run)
                    } else {
                        setup
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
        .navigationBarHidden(true)
        .onAppear { minutes = training.settings.meditationMinutes }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let done = timer.finishedMinutes {
                Panel {
                    ScoreHeader(value: "\(done)", color: colors.mind, lineOne: "мин", lineTwo: "записано в Здоровье")
                    Note(text: "Сессия попадёт в кольцо осознанности и, если в WHOOP включён Apple Health, — в WHOOP.")
                }
            }
            TimerRing(percent: 0, color: colors.mind) {
                VStack(spacing: 2) {
                    Text("\(minutes)")
                        .font(RingsFont.mono(64))
                        .foregroundStyle(colors.mind)
                        .glow(colors.mind, radius: 12)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("МИН").font(RingsFont.mono(15)).tracking(2).foregroundStyle(Phosphor.phd)
                }
            }
            .frame(maxWidth: 260)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Длительность \(minutes) минут")
            Panel(title: "ДЛИТЕЛЬНОСТЬ") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8) {
                    ForEach(MeditationRun.presets, id: \.self) { value in
                        BoxButton(title: "\(value)", color: colors.mind, filled: minutes == value, height: 44) { minutes = value }
                            .accessibilityLabel("\(value) минут")
                    }
                }
                Stepper(value: $minutes, in: 1...180) {
                    Text("Своя: \(minutes) мин").font(RingsFont.mono(15))
                }
            }
            PillButton(title: "\u{25B6}\u{FE0E} НАЧАТЬ · \(minutes) МИН", color: colors.mind, filled: true) {
                timer.start(minutes: minutes)
            }
            .environment(\.ringScale, 1.3)
            Note(text: "Гонг в начале и в конце. Экран можно заблокировать — таймер продолжит идти. Гонг прозвучит и в беззвучном режиме, на громкости медиа.")
                .padding(.horizontal, 4)
        }
    }

    private func running(_ run: MeditationRun) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            VStack(alignment: .leading, spacing: 16) {
                TimerRing(percent: run.progress(now: context.date) * 100, color: colors.mind) {
                    VStack(spacing: 4) {
                        Text(Display.timer(run.remaining(now: context.date).rounded(.up)))
                            .font(RingsFont.mono(60))
                            .foregroundStyle(colors.mind)
                            .glow(colors.mind, radius: 14)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text("ДО \(Display.clock(run.plannedEnd))")
                            .font(RingsFont.mono(15))
                            .tracking(2)
                            .foregroundStyle(Phosphor.phd)
                    }
                }
                .frame(maxWidth: 300)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Осталось \(Int((run.remaining(now: context.date) / 60).rounded(.up))) минут")
                PillButton(title: "\u{25A0}\u{FE0E} ЗАВЕРШИТЬ", color: colors.mind, filled: false) { timer.stop() }
                    .environment(\.ringScale, 1.3)
                Note(text: "Можно заблокировать экран. При досрочном завершении запишется прошедшее время (от 1 минуты), без гонга.")
                    .padding(.horizontal, 4)
            }
        }
    }
}
