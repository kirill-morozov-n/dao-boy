import RingsCore
import SwiftUI

// MARK: - Нагрузка

struct StrainDetailScreen: View {
    @ObservedObject var model: AppModel
    @Environment(\.ringColors) private var colors
    @State private var range: DetailRange = .day

    var body: some View {
        let strain = model.metrics.strain
        let widths = Display.zoneWidths(strain.zones)
        PhoneScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BackBar(title: "НАГРУЗКА", color: colors.strain) { EmptyView() }
                    RangeToggle(range: $range, color: colors.strain)

                    if range == .day {
                        Panel {
                            HStack(alignment: .bottom, spacing: 8) {
                                ScoreHeader(value: "\(strain.score)", color: colors.strain, lineOne: "/100",
                                        lineTwo: strain.whoopStrain.map { "WHOOP \(Display.whoopStrain($0))" } ?? strain.source.label)
                                Perk(.strain, size: 84).foregroundStyle(colors.strain).glow(colors.strain, radius: 4)
                            }
                            SegmentBar(percent: Double(strain.score), color: colors.strain)
                            FoldNote(text: strain.whoopStrain != nil
                                 ? "Нагрузка за день из WHOOP (шкала 0–21 → 0–100)."
                                 : "Время в зонах × веса (1, 2, 4, 6, 8) от личной цели \(Int(strain.goal)) — 125% от средней за неделю.")
                        }
                        Panel(title: "ПУЛЬСОВЫЕ ЗОНЫ · \(strain.zoneSource.label)") {
                            Perk(.heart, size: 110).foregroundStyle(colors.strain).frame(maxWidth: .infinity)
                            VStack(spacing: 9) {
                                ForEach(0..<5, id: \.self) { index in
                                    HStack(spacing: 10) {
                                        Text("З\(index + 1)").foregroundStyle(Phosphor.phd).frame(width: 30, alignment: .leading)
                                        ZoneBar(fraction: widths[index], color: colors.strain)
                                        Text("\(Int(strain.zones.minutes[index + 1].rounded()))м").frame(width: 52, alignment: .trailing)
                                    }
                                    .font(RingsFont.mono(15))
                                }
                            }
                            FoldNote(text: "Зоны от максимального пульса \(Int(model.userSettings.maxHeartRate)): З1 50–60%, З2 60–70%, З3 70–80%, З4 80–90%, З5 90%+.")
                        }
                        Panel(title: "ТРЕНИРОВКИ") {
                            if strain.workouts.isEmpty {
                                Note(text: "Сегодня тренировок нет.")
                            }
                            ForEach(Array(strain.workouts.enumerated()), id: \.offset) { _, workout in
                                // A session from our strength log opens its sets and weights.
                                if let id = workout.sessionId, TrainingModel.shared.session(id) != nil {
                                    NavigationLink(value: PhoneRoute.session(id)) { workoutRow(workout, linked: true) }
                                        .buttonStyle(.plain)
                                } else {
                                    workoutRow(workout, linked: false)
                                }
                            }
                        }
                        Panel { ConfidenceFooter(confidence: strain.confidence) }
                    } else {
                        Perk(.week, size: 120).foregroundStyle(colors.strain).frame(maxWidth: .infinity)
                        weekPanel(values: model.week.map { $0.strain.score }, color: colors.strain, unit: "/100")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
        .navigationBarHidden(true)
    }

    private func workoutRow(_ workout: WorkoutSummary, linked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(Display.clock(workout.start)).foregroundStyle(Phosphor.phd)
                Text(workout.title + (workout.detail.map { " · \($0)" } ?? ""))
                Spacer()
                Text(Display.duration(workout.duration))
                if linked { Text("›").foregroundStyle(Phosphor.phd) }
            }
            .font(RingsFont.mono(15))
            Text(workoutDetails(workout))
                .font(RingsFont.mono(12))
                .foregroundStyle(Phosphor.phd)
        }
        .contentShape(Rectangle())
    }

    private func workoutDetails(_ w: WorkoutSummary) -> String {
        var parts: [String] = [w.source.label]
        if let kcal = w.kcal, kcal > 0 { parts.append("\(Int(kcal.rounded())) ккал") }
        if let strain = w.strain { parts.append("strain \(Display.whoopStrain(strain))") }
        if let avg = w.averageHeartRate { parts.append("ср. \(Int(avg))") }
        if let max = w.maxHeartRate { parts.append("макс. \(Int(max))") }
        return parts.joined(separator: " · ")
    }

    private func weekPanel(values: [Int], color: Color, unit: String) -> some View {
        WeekPanel(model: model, values: values.map(Optional.init), color: color, unit: unit)
    }
}

struct WeekPanel: View {
    @ObservedObject var model: AppModel
    var values: [Int?]
    var color: Color
    var unit: String

    var body: some View {
        let known = values.compactMap { $0 }
        Panel(title: "7 ДНЕЙ") {
            WeekBars(values: values, days: model.week.map(\.dayStart), color: color)
            MetricRow(label: "В СРЕДНЕМ",
                      value: known.isEmpty ? "—" : "\(known.reduce(0, +) / known.count)\(unit)")
            if values.count < 7 {
                Note(text: "История накапливается: дни появляются по мере использования приложения.")
            }
        }
    }
}

// MARK: - Ци

struct EnergyDetailScreen: View {
    @ObservedObject var model: AppModel
    @Environment(\.ringColors) private var colors
    @State private var range: DetailRange = .day

    var body: some View {
        let energy = model.metrics.energy
        PhoneScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BackBar(title: "ЦИ", color: colors.energy) { EmptyView() }
                    RangeToggle(range: $range, color: colors.energy)

                    if range == .day {
                        Panel {
                            HStack(alignment: .bottom, spacing: 8) {
                                ScoreHeader(value: energy.score.map(String.init) ?? "—", color: colors.energy,
                                        lineOne: "/100", lineTwo: "восстановление · \(energy.source.label)")
                                Perk(.qi, size: 84).foregroundStyle(colors.energy).glow(colors.energy, radius: 4)
                            }
                            SegmentBar(percent: Double(energy.score ?? 0), color: colors.energy)
                        }
                        Panel(title: "ПОКАЗАТЕЛИ") {
                            VStack(spacing: 9) {
                                MetricRow(label: energy.hrvKind == .rmssd ? "ВСР · RMSSD" : "ВСР · SDNN",
                                          value: energy.hrv.map { "\(Int($0.rounded())) мс \(Display.arrow($0, baseline: energy.hrvBaseline))" } ?? "—",
                                          side: energy.hrvBaseline.map { "б.\(Int($0.rounded()))" } ?? "")
                                MetricRow(label: "ПУЛЬС ПОКОЯ",
                                          value: energy.restingHeartRate.map { "\(Int($0.rounded())) \(Display.arrow($0, baseline: energy.restingHeartRateBaseline))" } ?? "—",
                                          side: energy.restingHeartRateBaseline.map { "б.\(Int($0.rounded()))" } ?? "")
                                MetricRow(label: "СОН", value: energy.sleepAsleep.map { Display.duration($0) } ?? "—",
                                          side: energy.sleepQuality.map { "\(Int(($0 * 100).rounded()))%" } ?? "")
                                if energy.sleepAsleep != nil {
                                    Perk(.sleep, size: 96).foregroundStyle(colors.energy).frame(maxWidth: .infinity)
                                }
                                if let sleep = energy.sleep {
                                    MetricRow(label: "  В ПОСТЕЛИ", value: Display.duration(sleep.inBed), side: "")
                                    if let deep = sleep.deep { MetricRow(label: "  ГЛУБОКИЙ", value: Display.duration(deep), side: "") }
                                    if let rem = sleep.rem { MetricRow(label: "  REM", value: Display.duration(rem), side: "") }
                                    if let core = sleep.core { MetricRow(label: "  БАЗОВЫЙ", value: Display.duration(core), side: "") }
                                    if let awake = sleep.awake { MetricRow(label: "  ПРОБУЖДЕНИЯ", value: Display.duration(awake), side: "") }
                                }
                                MetricRow(label: "ДЫХАНИЕ", value: energy.respiratoryRate.map { String(format: "%.1f /мин", $0) } ?? "—", side: "")
                            }
                        }
                        if let qi = energy.qi {
                            Panel(title: "ПРАВИЛА ТРАКТАТОВ") {
                                Perk(.scroll, size: 110).foregroundStyle(colors.energy).frame(maxWidth: .infinity)
                                VStack(alignment: .leading, spacing: 9) {
                                    ForEach(qi.rules, id: \.title) { rule in
                                        VStack(alignment: .leading, spacing: 2) {
                                            MetricRow(label: rule.title, value: rule.value, side: rule.effect)
                                            Text(rule.source)
                                                .font(RingsFont.mono(11))
                                                .foregroundStyle(Phosphor.phd.opacity(0.7))
                                        }
                                    }
                                }
                                FoldNote(text: "Пульс:дыхание — ударов на вдох-выдох на рассвете (平旦). 4–5 — норма (平); реже — Ци сохраняется; 6 — 離經, 8 — 奪精. Практика: до +15% за 29 мин (один круг Ци, 二百七十息); дыхание и цигун после полудня не засчитываются (死炁).")
                            }
                        }
                        Panel(title: "ВСР · 7 ДНЕЙ") {
                            MiniBars(heights: Display.hrvBarHeights(energy.hrvWeek, baseline: energy.hrvBaseline),
                                     baselineLevel: energy.hrvBaseline == nil ? nil : Display.hrvBaselineLevel,
                                     highlight: colors.energy, height: 60)
                        }
                        SelfRatingPanel(model: model, color: colors.energy)
                        Panel {
                            ConfidenceFooter(confidence: energy.confidence)
                            FoldNote(title: "ФОРМУЛА ЦИ", text: "Ци = 100 × база × пульс:дыхание × режим × постель × нагрузка × практика. База — 0.4·ВСР/база + 0.4·сон + 0.2·(пульс покоя ниже базы = плюс); с WHOOP — его Recovery.")
                        }
                    } else {
                        Perk(.week, size: 120).foregroundStyle(colors.energy).frame(maxWidth: .infinity)
                        WeekPanel(model: model, values: model.week.map { $0.energy.score }, color: colors.energy, unit: "/100")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
        .navigationBarHidden(true)
    }
}

/// Subjective energy 1–5 (spec: user input, used to validate the Energy hypothesis).
struct SelfRatingPanel: View {
    @ObservedObject var model: AppModel
    var color: Color

    var body: some View {
        let today = Calendar.current.startOfDay(for: Date())
        let current = model.rating(for: today)
        Panel(title: "САМОЧУВСТВИЕ") {
            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { value in
                    Button {
                        model.setRating(current == value ? nil : value, for: today)
                    } label: {
                        Text("\(value)")
                            .font(RingsFont.mono(17))
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .foregroundStyle(current == value ? Phosphor.ink : color)
                            .background(current == value ? color : .clear, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(color.opacity(0.7), lineWidth: 1))
                    }
                    .accessibilityLabel("Самочувствие \(value) из 5")
                }
            }
            Note(text: "Как вы себя ощущаете? Помогает сверить кольцо Ци с реальностью; в расчёт не входит.")
        }
    }
}

// MARK: - Осознанность

struct MindDetailScreen: View {
    @ObservedObject var model: AppModel
    @Environment(\.ringColors) private var colors
    @State private var range: DetailRange = .day
    @State private var addingPractice = false

    var body: some View {
        let mind = model.metrics.mindfulness
        PhoneScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BackBar(title: "ОСОЗНАННОСТЬ", color: colors.mind) { EmptyView() }
                    RangeToggle(range: $range, color: colors.mind)

                    if range == .day {
                        Panel {
                            HStack(alignment: .bottom, spacing: 8) {
                                ScoreHeader(value: "\(mind.minutes)", color: colors.mind,
                                        lineOne: "/\(mind.goalMinutes) мин",
                                        lineTwo: "засчитано \(mind.creditedMinutes ?? mind.minutes) · \(mind.score)%")
                                Perk(.mind, size: 84).foregroundStyle(colors.mind).glow(colors.mind, radius: 4)
                            }
                            SegmentBar(percent: Double(mind.score), color: colors.mind)
                        }
                        Panel(title: "СЕГОДНЯ") {
                            if mind.sessions.isEmpty {
                                Note(text: "Практик пока нет. Начните дыхательную сессию на часах или запишите практику.")
                            }
                            ForEach(Array(mind.sessions.reversed().enumerated()), id: \.offset) { _, session in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 12) {
                                        Text(Display.clock(session.start)).foregroundStyle(Phosphor.phd)
                                        Text(session.kind.title)
                                        Spacer()
                                        Text("\(session.minutes)м")
                                    }
                                    .font(RingsFont.mono(15))
                                    if let detail = Display.practiceDetail(session) {
                                        Text(detail)
                                            .font(RingsFont.mono(12))
                                            .foregroundStyle(Phosphor.phd)
                                    }
                                }
                            }
                        }
                        NavigationLink(value: PhoneRoute.meditation) {
                            Text("\u{25B6}\u{FE0E} ТАЙМЕР МЕДИТАЦИИ")
                                .font(RingsFont.display(12, scale: 1.3))
                                .tracking(2.6)
                                .frame(maxWidth: .infinity)
                                .frame(height: 32 * 1.3)
                                .foregroundStyle(Phosphor.ink)
                                .background { Capsule().fill(colors.mind).glow(colors.mind, radius: 12) }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(PressScaleStyle())
                        PillButton(title: "+ ЗАПИСАТЬ ПРАКТИКУ", color: colors.mind, filled: false) {
                            addingPractice = true
                        }
                        .environment(\.ringScale, 1.3)
                        FoldNote(title: "КАК ЗАСЧИТЫВАЮТСЯ МИНУТЫ", text: "Минуты практики засчитываются с поправкой на пульс и дыхание: дыхание считается ударами сердца (以心數, «Баопу-цзы»; 5 ударов — обычное, 10 — глубокое, до +25%), пульс сравнивается с рассветным (平旦, «Су вэнь» 17; спокойнее — до +10%, возбуждённо — до −15%), ВСР во время сессии — с вашей базой. Источники: WHOOP, «Здоровье», межударные интервалы Apple Watch, метроном на часах. Пересечения считаются один раз.")
                    } else {
                        Perk(.week, size: 120).foregroundStyle(colors.mind).frame(maxWidth: .infinity)
                        WeekPanel(model: model, values: model.week.map { $0.mindfulness.score }, color: colors.mind, unit: "%")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
        .navigationBarHidden(true)
        .sheet(isPresented: $addingPractice) {
            AddPracticeSheet(model: model)
        }
    }
}

struct AddPracticeSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.ringColors) private var colors
    @State private var kind: PracticeKind = .meditation
    @State private var minutes = 10
    @State private var start = Date().addingTimeInterval(-10 * 60)
    /// Until the user picks a start time, the practice is assumed to have just ended.
    @State private var startChosen = false
    @State private var saving = false
    /// Breaths per minute during the practice, if known (0 = unknown).
    @State private var breaths = 0

    private let kinds: [PracticeKind] = [.meditation, .breathing, .qigong, .taiChi, .yoga]
    private let breathOptions = [0, 4, 6, 8, 10, 12]

    var body: some View {
        PhoneScreen {
            VStack(alignment: .leading, spacing: 18) {
                TerminalHeader(title: "НОВАЯ ПРАКТИКА")
                Perk(.breath, size: 110).foregroundStyle(colors.mind).frame(maxWidth: .infinity)
                Panel(title: "ТИП") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                        ForEach(kinds, id: \.self) { item in
                            Button { kind = item } label: {
                                Text(item.title.uppercased())
                                    .font(RingsFont.mono(13))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 36)
                                    .foregroundStyle(kind == item ? Phosphor.ink : colors.mind)
                                    .background(kind == item ? colors.mind : .clear, in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(colors.mind.opacity(0.7), lineWidth: 1))
                            }
                        }
                    }
                }
                Panel(title: "ВРЕМЯ") {
                    DatePicker("Начало", selection: Binding(get: { start }, set: { start = $0; startChosen = true }),
                               in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                        .font(RingsFont.mono(15))
                        .tint(colors.mind)
                    ValueStepper(label: "Длительность, мин", text: "\(minutes)", value: $minutes,
                                 range: 1...180, step: 1, color: colors.mind)
                }
                Panel(title: "ДЫХАНИЙ В МИНУТУ") {
                    HStack(spacing: 6) {
                        ForEach(breathOptions, id: \.self) { value in
                            Button { breaths = value } label: {
                                Text(value == 0 ? "?" : "\(value)")
                                    .font(RingsFont.mono(14))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .foregroundStyle(breaths == value ? Phosphor.ink : colors.mind)
                                    .background(breaths == value ? colors.mind : .clear, in: RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(colors.mind.opacity(0.7), lineWidth: 1))
                            }
                        }
                    }
                    FoldNote(text: "Дыхание считают ударами сердца (以心數, «Баопу-цзы»): чем медленнее дыхание при спокойном пульсе, тем больше засчитывается.")
                }
                Note(text: kind == .meditation || kind == .breathing
                     ? "Запишется в Здоровье как сессия осознанности."
                     : "Запишется в Здоровье как тренировка «\(kind.title)».")
                Spacer()
                PillButton(title: saving ? "СОХРАНЯЮ…" : "СОХРАНИТЬ", color: colors.mind, filled: true) {
                    guard !saving else { return }
                    saving = true
                    Task {
                        await model.addPractice(kind: kind, start: start, minutes: minutes,
                                                breathsPerMinute: breaths > 0 ? Double(breaths) : nil)
                        dismiss()
                    }
                }
                .environment(\.ringScale, 1.3)
                Button("Отмена") { dismiss() }
                    .font(RingsFont.mono(15))
                    .foregroundStyle(Phosphor.phd)
                    .frame(maxWidth: .infinity)
            }
            .padding(16)
            .onChange(of: minutes) { value in
                if !startChosen { start = Date().addingTimeInterval(-Double(value) * 60) }
            }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }
}
