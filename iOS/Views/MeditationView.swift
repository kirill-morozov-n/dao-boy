import RingsCore
import SwiftUI

/// Meditation timer: pick the length, a gong at the start and at the end, works with the screen locked.
struct MeditationScreen: View {
    @ObservedObject var timer: MeditationTimer
    @ObservedObject var training: TrainingModel
    @Environment(\.ringColors) private var colors
    @State private var minutes = 20
    /// What is typed in the «своя» field; `minutes` follows it while it is a number within the limits.
    @State private var typed = "20"
    @FocusState private var typing: Bool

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
        .onChange(of: minutes) { value in
            if Int(typed) != value { typed = "\(value)" }
        }
        .onChange(of: typed) { text in
            let digits = String(text.filter(\.isNumber).prefix(3))
            if digits != text { typed = digits; return }
            if let value = Int(digits), value >= 1 { minutes = min(value, 180) }
        }
        .onChange(of: typing) { focused in
            if !focused { typed = "\(minutes)" }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Готово") { typing = false }
            }
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let done = timer.finishedMinutes {
                Panel {
                    Perk(.meditation, size: 120).foregroundStyle(colors.mind).frame(maxWidth: .infinity)
                    ScoreHeader(value: "\(done)", color: colors.mind, lineOne: "мин", lineTwo: "записано в Здоровье")
                    Note(text: "Сессия попадёт в кольцо осознанности и, если в WHOOP включён Apple Health, — в WHOOP.")
                    if timer.lastGongMuted {
                        VolumeWarning(text: "Гонга в конце не было слышно: громкость медиа была на нуле, поэтому пришло уведомление. Перед началом прибавьте громкость кнопками сбоку.")
                    }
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
                // One row: seven presets fit without the empty eighth cell a 4-column grid leaves.
                HStack(spacing: 6) {
                    ForEach(MeditationRun.presets, id: \.self) { value in
                        BoxButton(title: "\(value)", color: colors.mind, filled: minutes == value, height: 44, padding: 2) { minutes = value }
                            .accessibilityLabel("\(value) минут")
                    }
                }
                HStack(spacing: 6) {
                    Text("Своя, мин").font(RingsFont.mono(15)).foregroundStyle(Phosphor.phd)
                    Spacer(minLength: 8)
                    StepButton(title: "−", color: colors.mind, enabled: minutes > 1) { minutes -= 1 }
                        .accessibilityLabel("Меньше на минуту")
                    TextField("20", text: $typed)
                        .keyboardType(.numberPad)
                        .focused($typing)
                        .multilineTextAlignment(.center)
                        .font(RingsFont.mono(20))
                        .foregroundStyle(colors.mind)
                        .frame(width: 72, height: 44)
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(colors.mind.opacity(typing ? 1 : 0.7), lineWidth: 1))
                        .accessibilityLabel("Своя длительность, минут")
                    StepButton(title: "+", color: colors.mind, enabled: minutes < 180) { minutes += 1 }
                        .accessibilityLabel("Больше на минуту")
                }
            }
            PillButton(title: "\u{25B6}\u{FE0E} НАЧАТЬ · \(minutes) МИН", color: colors.mind, filled: true) {
                typing = false
                timer.start(minutes: minutes)
            }
            .environment(\.ringScale, 1.3)
            HStack(alignment: .center, spacing: 12) {
                if timer.finishedMinutes == nil { Perk(.meditation, size: 92).foregroundStyle(colors.mind) }
                Note(text: "Гонг в начале и в конце. Экран можно заблокировать — таймер будет виден на экране блокировки. В конце зазвонит будильник, как у таймера iPhone: и в беззвучном режиме, и на нулевой громкости. Остановите его кнопкой на экране.")
            }
            .padding(.horizontal, 4)
            if MeditationAlarm.denied {
                VolumeWarning(text: "Будильники для Дао-Бой выключены — в беззвучном режиме конец будет только вибрацией. Включите их: Настройки → Дао-Бой.")
            }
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
                // With the system alarm the end is heard whatever the volume; only the app's own gong needs it.
                if timer.volumeMuted && !timer.alarmScheduled {
                    VolumeWarning(text: "Громкость медиа на нуле — гонга не будет слышно. Прибавьте её кнопками сбоку, это можно сделать и на заблокированном экране.")
                }
                Note(text: "Можно заблокировать экран — таймер будет виден на нём. При досрочном завершении запишется прошедшее время (от 1 минуты), без гонга.")
                    .padding(.horizontal, 4)
                Perk(.mind, size: 170)
                    .foregroundStyle(colors.mind)
                    .glow(colors.mind, radius: 6)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
        }
    }
}

/// The media volume is at zero: said in the timer's own colour, not dimmed like the other notes.
private struct VolumeWarning: View {
    @Environment(\.ringColors) private var colors
    var text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Icon(glyph: .warning, size: 15)
            Text(text)
                .font(RingsFont.mono(13))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(colors.mind)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}
