import RingsCore
import SwiftUI

// MARK: - Силовая: выбор тренировки

struct TrainingHomeScreen: View {
    @ObservedObject var model: TrainingModel
    @Environment(\.ringColors) private var colors
    @State private var day: TrainingDay = .a
    @State private var location: TrainingLocation = .gym
    @State private var intro = false
    @State private var showWorkout = false
    @State private var confirmDiscard = false

    var body: some View {
        PhoneScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BackBar(title: "СИЛОВАЯ", color: colors.strain) {
                        NavigationLink(value: PhoneRoute.trainingHistory) {
                            Text("ИСТОРИЯ ›").font(RingsFont.mono(14)).tracking(1.5).foregroundStyle(colors.strain)
                        }
                    }

                    if let active = model.active {
                        activePanel(active)
                        Perk(.strength, size: 170)
                            .foregroundStyle(colors.strain)
                            .glow(colors.strain, radius: 6)
                            .frame(maxWidth: .infinity)
                    } else {
                        ChoiceToggle(choices: TrainingDay.allCases.map { ($0, "\($0.letter) · \($0.weekdayTitle)") },
                                     selection: $day, color: colors.strain)
                        ChoiceToggle(choices: TrainingLocation.allCases.map { ($0, $0.title) },
                                     selection: $location, color: colors.strain)
                        planPanel

                        Panel {
                            HStack(spacing: 12) {
                                Perk(.intro, size: 56).foregroundStyle(intro ? colors.strain : Phosphor.phd)
                                Toggle(isOn: $intro) {
                                    Text("Вводные недели").font(RingsFont.mono(15))
                                }
                                .tint(colors.strain)
                            }
                            Note(text: "1–2 подхода, запас 4–5 повторов. Первые две недели и после перерыва.")
                            if model.suggestsIntro, !intro, let days = model.daysSinceLastSession {
                                Note(text: "Перерыв \(days) дн. — программа советует начать с вводных недель.")
                                    .foregroundStyle(colors.strain)
                            }
                        }

                        PillButton(title: "\u{25B6}\u{FE0E} НАЧАТЬ ТРЕНИРОВКУ", color: colors.strain, filled: true) {
                            model.start(day: day, location: location, intro: intro)
                            showWorkout = model.active != nil
                        }
                        .environment(\.ringScale, 1.3)

                        HStack(alignment: .top, spacing: 12) {
                            Perk(location == .home ? .home : .gym, size: 84).foregroundStyle(colors.strain)
                            Note(text: location == .home ? TrainingText.homeHint : TrainingText.gymHint)
                        }
                        .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
        .navigationBarHidden(true)
        .navigationDestination(isPresented: $showWorkout) { WorkoutScreen(model: model) }
        .onAppear {
            day = model.suggestedDay
            location = model.settings.location
            intro = model.settings.intro
        }
        .confirmationDialog("Удалить незавершённую тренировку?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { model.discard() }
        } message: {
            Text("Отмеченные подходы не сохранятся.")
        }
    }

    private var planPanel: some View {
        let slots = model.programme.variant(day, location)?.slots ?? []
        return Panel(title: "\(day.letter): \(day.focus.uppercased())") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(slots) { slot in
                    if let exercise = model.programme.exercise(slot.exerciseId) {
                        NavigationLink(value: PhoneRoute.exercise(exercise.id)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(exercise.name)
                                    .font(RingsFont.mono(15))
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(TrainingText.target(sets: intro ? TrainingProgress.introSets(slot.sets) : slot.sets,
                                                         min: slot.min, max: slot.max,
                                                         measure: exercise.measure, perSide: exercise.perSide))
                                    .font(RingsFont.mono(13))
                                    .foregroundStyle(Phosphor.phd)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func activePanel(_ active: TrainingSession) -> some View {
        Panel(title: model.activeIsStale ? "НЕЗАВЕРШЁННАЯ ТРЕНИРОВКА" : "ИДЁТ ТРЕНИРОВКА") {
            MetricRow(label: active.title, value: "\(active.doneSetCount)/\(active.setCount) подх.")
            MetricRow(label: "НАЧАЛО", value: "\(Display.weekday(active.startedAt)) \(Display.clock(active.startedAt))")
            if model.activeIsStale {
                Note(text: "Последний подход отмечен в \(Display.clock(active.lastActivityAt)). Завершите её — в журнал и Здоровье она попадёт по времени последнего подхода.")
                PillButton(title: "\u{25A0}\u{FE0E} ЗАВЕРШИТЬ", color: colors.strain, filled: true) { model.finish() }
                    .environment(\.ringScale, 1.3)
                BoxButton(title: "ПРОДОЛЖИТЬ", color: colors.strain) { showWorkout = true }
            } else {
                PillButton(title: "\u{25B6}\u{FE0E} ПРОДОЛЖИТЬ", color: colors.strain, filled: true) { showWorkout = true }
                    .environment(\.ringScale, 1.3)
            }
            BoxButton(title: "УДАЛИТЬ", color: Phosphor.phd) { confirmDiscard = true }
        }
    }
}

// MARK: - Тренировка

private struct SetTarget: Identifiable {
    var slotId: String
    var setIndex: Int
    var id: String { "\(slotId)#\(setIndex)" }
}

struct WorkoutScreen: View {
    @ObservedObject var model: TrainingModel
    @Environment(\.ringColors) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var editing: SetTarget?
    @State private var confirmFinish = false

    var body: some View {
        PhoneScreen {
            if let session = model.active {
                workout(session)
            } else if let finished = model.justFinished {
                summary(finished)
            } else {
                VStack { Note(text: "Тренировка не запущена.") }
                    .onAppear { dismiss() }
            }
        }
        .navigationBarHidden(true)
        .sheet(item: $editing) { target in
            SetEditorSheet(model: model, slotId: target.slotId, setIndex: target.setIndex)
        }
        .confirmationDialog("Завершить тренировку?", isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("Завершить и сохранить") { model.finish() }
            Button("Удалить без сохранения", role: .destructive) {
                model.discard()
                dismiss()
            }
        } message: {
            if let session = model.active {
                Text(session.doneSetCount == 0 ? "Ни один подход не отмечен — сохранять нечего."
                     : "Сделано \(session.doneSetCount) из \(session.setCount) подходов. Неотмеченные в журнал не попадут.")
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    // MARK: Running

    private func workout(_ session: TrainingSession) -> some View {
        let index = min(model.exerciseIndex, session.exercises.count - 1)
        let exercise = session.exercises[index]
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                BackBar(title: session.title + (session.intro ? " · ВВОДНАЯ" : ""), color: colors.strain) {
                    Button { confirmFinish = true } label: {
                        Text("ЗАВЕРШИТЬ")
                            .font(RingsFont.display(11))
                            .tracking(2)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .overlay(Capsule().strokeBorder(colors.strain, lineWidth: 1))
                    }
                    .foregroundStyle(colors.strain)
                }

                VStack(alignment: .leading, spacing: 6) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        HStack {
                            Text(Display.timer(context.date.timeIntervalSince(session.startedAt)))
                            Text(model.watchIsRecording ? "· ♥ ЧАСЫ ПИШУТ ПУЛЬС" : "· БЕЗ ЧАСОВ")
                                .foregroundStyle(Phosphor.phd)
                            Spacer()
                            Text("\(session.doneSetCount)/\(session.setCount)")
                        }
                        .font(RingsFont.mono(14))
                    }
                    SegmentBar(percent: session.setCount > 0 ? Double(session.doneSetCount) / Double(session.setCount) * 100 : 0,
                               color: colors.strain)
                }

                if let end = model.restEndsAt { restPanel(end: end) }

                exercisePanel(exercise, index: index, session: session)

                HStack(spacing: 10) {
                    BoxButton(title: "‹ ПРЕД.", color: index > 0 ? colors.strain : Phosphor.dim, height: 44) {
                        model.showExercise(index - 1)
                    }
                    .disabled(index == 0)
                    BoxButton(title: "СЛЕД. ›", color: index < session.exercises.count - 1 ? colors.strain : Phosphor.dim, height: 44) {
                        model.showExercise(index + 1)
                    }
                    .disabled(index >= session.exercises.count - 1)
                }

                Panel(title: "ПЛАН") {
                    VStack(spacing: 10) {
                        ForEach(Array(session.exercises.enumerated()), id: \.offset) { position, item in
                            Button { model.showExercise(position) } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(item.isComplete ? "✓" : position == index ? "\u{25B6}\u{FE0E}" : "·")
                                        .frame(width: 16)
                                        .foregroundStyle(item.isComplete ? colors.strain : Phosphor.phd)
                                    Text(item.name)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text("\(item.doneSets.count)/\(item.sets.count)").foregroundStyle(Phosphor.phd)
                                }
                                .font(RingsFont.mono(14))
                                .foregroundStyle(position == index ? colors.strain : Phosphor.ph)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if session.doneSetCount == session.setCount {
                    PillButton(title: "\u{25A0}\u{FE0E} ЗАВЕРШИТЬ ТРЕНИРОВКУ", color: colors.strain, filled: true) { model.finish() }
                        .environment(\.ringScale, 1.3)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
    }

    private func exercisePanel(_ exercise: LoggedExercise, index: Int, session: TrainingSession) -> some View {
        let previous = model.previous(for: exercise, before: session.startedAt)
        return Panel(title: "\(index + 1)/\(session.exercises.count) · ЦЕЛЬ \(TrainingText.target(exercise))") {
            Text(exercise.name)
                .font(RingsFont.mono(19))
                .foregroundStyle(colors.strain)
                .glow(colors.strain, radius: 6)
                .fixedSize(horizontal: false, vertical: true)

            if let previous {
                Note(text: "Прошлый раз, \(Display.dayMonth(previous.session.startedAt).lowercased()): \(TrainingText.sets(previous.exercise))"
                     + (previous.exercise.note.map { " · \($0)" } ?? ""))
            } else {
                Note(text: "Первый раз — начни с веса, с которым остаётся запас 3–4 повтора.")
            }

            VStack(spacing: 8) {
                ForEach(Array(exercise.sets.enumerated()), id: \.offset) { setIndex, set in
                    SetRowView(index: setIndex, set: set, exercise: exercise, color: colors.strain,
                               onEdit: { editing = SetTarget(slotId: exercise.slotId, setIndex: setIndex) },
                               onToggle: { model.toggleSet(slotId: exercise.slotId, setIndex: setIndex) })
                }
            }

            HStack(spacing: 8) {
                BoxButton(title: "+ ПОДХОД", color: Phosphor.phd) { model.addSet(slotId: exercise.slotId) }
                if exercise.sets.count > 1, exercise.sets.last?.done == false {
                    BoxButton(title: "− ПОДХОД", color: Phosphor.phd) { model.removeLastSet(slotId: exercise.slotId) }
                }
            }

            if let e1RM = TrainingProgress.e1RM(exercise) {
                MetricRow(label: "≈1ПМ СЕГОДНЯ", value: "\(TrainingText.weight((e1RM * 10).rounded() / 10)) кг")
            }
            if TrainingProgress.topOfRange(exercise, intro: session.intro) {
                Text("▲ " + TrainingProgress.advice(for: exercise).text)
                    .font(RingsFont.mono(14))
                    .foregroundStyle(colors.strain)
                    .glow(colors.strain, radius: 6)
            }
            if exercise.name.contains(" / ") || exercise.name.contains(" или ") {
                VariantField(model: model, slotId: exercise.slotId, note: exercise.note ?? "", color: colors.strain)
            }
            FoldNote(title: "КАК ПРИБАВЛЯТЬ", text: session.intro ? TrainingText.introHint
                 : session.location == .home ? TrainingText.homeHint : TrainingText.gymHint)
        }
    }

    private func restPanel(end: Date) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let left = max(0, end.timeIntervalSince(context.date))
            let total = max(model.restTotal ?? left, 1)
            Panel(title: "ОТДЫХ") {
                HStack(alignment: .firstTextBaseline) {
                    Text(Display.timer(left.rounded(.up)))
                        .font(RingsFont.mono(34))
                        .foregroundStyle(colors.energy)
                        .glow(colors.energy, radius: 8)
                    Spacer()
                    Perk(.rest, size: 72).foregroundStyle(colors.energy)
                }
                SegmentBar(percent: (1 - left / total) * 100, color: colors.energy)
                HStack(spacing: 8) {
                    BoxButton(title: "−30", color: colors.energy) { model.adjustRest(by: -30) }
                    BoxButton(title: "+30", color: colors.energy) { model.adjustRest(by: 30) }
                    BoxButton(title: "ПРОПУСК", color: colors.energy) { model.skipRest() }
                }
            }
        }
    }

    // MARK: Finished

    private func summary(_ session: TrainingSession) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TerminalHeader(title: "ТРЕНИРОВКА ЗАПИСАНА")
                    .padding(.top, 12)
                Perk(.workoutDone, size: 150)
                    .foregroundStyle(colors.strain)
                    .glow(colors.strain, radius: 6)
                    .frame(maxWidth: .infinity)
                Panel {
                    ScoreHeader(value: "\(session.doneSetCount)", color: colors.strain,
                                lineOne: "подходов", lineTwo: "\(session.title) · \(Display.duration(session.duration))")
                    MetricRow(label: "APPLE HEALTH", value: session.healthLabel)
                    if let kcal = session.kcal {
                        MetricRow(label: "АКТИВНЫЕ ККАЛ", value: "\(Int(kcal.rounded()))" + (session.health == .savedByPhone ? " (оценка)" : ""))
                    }
                    if let hr = session.averageHeartRate { MetricRow(label: "СРЕДНИЙ ПУЛЬС", value: "\(Int(hr.rounded()))") }
                }
                SessionExercisesPanel(session: session, color: colors.strain)
                if !model.settings.whoopHintDismissed {
                    WhoopHintPanel(model: model, dismissible: true)
                }
                PillButton(title: "ГОТОВО", color: colors.strain, filled: true) {
                    model.justFinished = nil
                    dismiss()
                }
                .environment(\.ringScale, 1.3)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
    }
}

/// «Что именно делал» for the either/or slots of day C.
private struct VariantField: View {
    @ObservedObject var model: TrainingModel
    var slotId: String
    @State var note: String
    var color: Color

    var body: some View {
        TextField("", text: $note, prompt: Text("какой вариант делал").foregroundColor(Phosphor.phd))
            .font(RingsFont.mono(15))
            .foregroundStyle(color)
            .submitLabel(.done)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Phosphor.phd.opacity(0.6), lineWidth: 1))
            .onChange(of: note) { model.setNote(slotId: slotId, note: $0) }
            .accessibilityLabel("Вариант упражнения")
    }
}

/// Weight / reps / seconds of one set.
struct SetEditorSheet: View {
    @ObservedObject var model: TrainingModel
    var slotId: String
    var setIndex: Int
    @Environment(\.dismiss) private var dismiss
    @Environment(\.ringColors) private var colors
    @State private var weightText = ""
    @FocusState private var weightFocused: Bool

    private var exercise: LoggedExercise? { model.active?.exercises.first { $0.slotId == slotId } }
    private var set: LoggedSet? {
        guard let exercise, exercise.sets.indices.contains(setIndex) else { return nil }
        return exercise.sets[setIndex]
    }

    var body: some View {
        PhoneScreen {
            if let exercise, let set {
                VStack(alignment: .leading, spacing: 18) {
                    TerminalHeader(title: "ПОДХОД \(setIndex + 1)")
                    Text(exercise.name)
                        .font(RingsFont.mono(16))
                        .fixedSize(horizontal: false, vertical: true)
                    Note(text: "Цель: \(TrainingText.target(exercise))")

                    VStack(alignment: .leading, spacing: 6) {
                        StepField(caption: exercise.load == .bodyweight ? "ДОП. ВЕС, КГ" : "ВЕС, КГ",
                                  value: set.weight.map(TrainingText.weight) ?? "—", color: colors.strain,
                                  onMinus: { write(weight: max(0, (set.weight ?? 0) - 2.5)) },
                                  onPlus: { write(weight: (set.weight ?? 0) + 2.5) })
                        HStack(spacing: 8) {
                            TextField("", text: $weightText, prompt: Text("точный вес").foregroundColor(Phosphor.phd))
                                .keyboardType(.decimalPad)
                                .focused($weightFocused)
                                .font(RingsFont.mono(15))
                                .padding(.horizontal, 12)
                                .frame(height: 40)
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Phosphor.phd.opacity(0.6), lineWidth: 1))
                                .onChange(of: weightText) { text in
                                    if let value = Double(text.replacingOccurrences(of: ",", with: ".")), value >= 0, value < 1000 {
                                        write(weight: value)
                                    }
                                }
                            if weightFocused {
                                BoxButton(title: "OK", color: colors.strain, height: 40) { weightFocused = false }
                                    .frame(width: 70)
                            }
                        }
                    }

                    if exercise.measure == .seconds {
                        StepField(caption: "СЕКУНДЫ" + (exercise.perSide.map { " " + $0.suffix.uppercased() } ?? ""),
                                  value: set.seconds.map(String.init) ?? "—", color: colors.strain,
                                  onMinus: { write(seconds: max(0, (set.seconds ?? exercise.targetMin) - 5)) },
                                  onPlus: { write(seconds: (set.seconds ?? exercise.targetMin - 5) + 5) })
                    } else {
                        StepField(caption: "ПОВТОРЫ" + (exercise.perSide.map { " " + $0.suffix.uppercased() } ?? ""),
                                  value: set.reps.map(String.init) ?? "—", color: colors.strain,
                                  onMinus: { write(reps: max(0, (set.reps ?? exercise.targetMin) - 1)) },
                                  onPlus: { write(reps: (set.reps ?? exercise.targetMin - 1) + 1) })
                    }

                    Spacer(minLength: 0)
                    PillButton(title: set.done ? "ГОТОВО" : "✓ ПОДХОД СДЕЛАН", color: colors.strain, filled: true) {
                        if !set.done { model.toggleSet(slotId: slotId, setIndex: setIndex) }
                        dismiss()
                    }
                    .environment(\.ringScale, 1.3)
                    Button("Закрыть") { dismiss() }
                        .font(RingsFont.mono(15))
                        .foregroundStyle(Phosphor.phd)
                        .frame(maxWidth: .infinity)
                }
                .padding(16)
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private func write(weight: Double? = nil, reps: Int? = nil, seconds: Int? = nil) {
        guard let set else { return }
        model.setValues(slotId: slotId, setIndex: setIndex,
                        weight: weight ?? set.weight, reps: reps ?? set.reps, seconds: seconds ?? set.seconds)
    }
}

// MARK: - История

struct TrainingHistoryScreen: View {
    @ObservedObject var model: TrainingModel
    @Environment(\.ringColors) private var colors

    var body: some View {
        PhoneScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BackBar(title: "ИСТОРИЯ", color: colors.strain) { EmptyView() }
                    if !model.sessions.isEmpty { Perk(.history, size: 130).foregroundStyle(colors.strain).frame(maxWidth: .infinity) }
                    if model.sessions.isEmpty {
                        Panel {
                            Perk(.empty, size: 150).foregroundStyle(Phosphor.phd).frame(maxWidth: .infinity)
                            Note(text: "Журнал пуст. Завершённые тренировки появятся здесь.")
                        }
                    } else {
                        Panel(title: "ТРЕНИРОВОК: \(model.sessions.count)") {
                            VStack(spacing: 14) {
                                ForEach(model.sessions.reversed()) { session in
                                    NavigationLink(value: PhoneRoute.session(session.id)) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack {
                                                Text(session.dateTitle).foregroundStyle(Phosphor.phd)
                                                Text(session.title + (session.intro ? " · ВВОД." : ""))
                                                Spacer()
                                                Text("›").foregroundStyle(Phosphor.phd)
                                            }
                                            .font(RingsFont.mono(15))
                                            Text("\(session.doneSetCount) подх. · \(Display.duration(session.duration)) · \(session.healthLabel)")
                                                .font(RingsFont.mono(12))
                                                .foregroundStyle(Phosphor.phd)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
        .navigationBarHidden(true)
    }
}

struct SessionExercisesPanel: View {
    var session: TrainingSession
    var color: Color

    var body: some View {
        Panel(title: "УПРАЖНЕНИЯ") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(session.exercises.enumerated()), id: \.offset) { _, exercise in
                    NavigationLink(value: PhoneRoute.exercise(exercise.exerciseId)) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(exercise.name + (exercise.note.map { " (\($0))" } ?? ""))
                                .font(RingsFont.mono(15))
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack {
                                Text(TrainingText.sets(exercise) + (exercise.perSide.map { " " + $0.suffix } ?? ""))
                                Spacer()
                                if TrainingProgress.topOfRange(exercise, intro: session.intro) { Text("▲").foregroundStyle(color) }
                            }
                            .font(RingsFont.mono(13))
                            .foregroundStyle(exercise.doneSets.isEmpty ? Phosphor.dim : Phosphor.phd)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct SessionDetailScreen: View {
    @ObservedObject var model: TrainingModel
    var id: UUID
    @Environment(\.ringColors) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var writing = false

    var body: some View {
        PhoneScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BackBar(title: model.session(id)?.title ?? "ТРЕНИРОВКА", color: colors.strain) { EmptyView() }
                    if let session = model.session(id) {
                        Panel {
                            HStack(alignment: .bottom, spacing: 8) {
                                ScoreHeader(value: "\(session.doneSetCount)", color: colors.strain, lineOne: "подходов",
                                            lineTwo: "\(session.dateTitle) · \(Display.clock(session.startedAt))")
                                Perk(.session, size: 96).foregroundStyle(colors.strain)
                            }
                            MetricRow(label: "ДЛИТЕЛЬНОСТЬ", value: Display.duration(session.duration))
                            if session.intro { MetricRow(label: "РЕЖИМ", value: "ВВОДНЫЕ НЕДЕЛИ") }
                            if let kcal = session.kcal {
                                MetricRow(label: "АКТИВНЫЕ ККАЛ",
                                          value: "\(Int(kcal.rounded()))" + (session.health == .savedByPhone ? " (оценка)" : ""))
                            }
                            if let hr = session.averageHeartRate {
                                MetricRow(label: "ПУЛЬС", value: "ср. \(Int(hr.rounded()))" + (session.maxHeartRate.map { " · макс. \(Int($0.rounded()))" } ?? ""))
                            }
                            MetricRow(label: "APPLE HEALTH", value: session.healthLabel)
                            if session.health == .failed || session.health == .awaitingWatch {
                                BoxButton(title: writing ? "ЗАПИСЫВАЮ…" : "ЗАПИСАТЬ В ЗДОРОВЬЕ С IPHONE", color: colors.strain) {
                                    guard !writing else { return }
                                    writing = true
                                    Task {
                                        await model.writeToHealth(id)
                                        writing = false
                                    }
                                }
                                Note(text: session.health == .awaitingWatch
                                     ? "Часы записывали эту тренировку и ещё не передали её. Запись с iPhone будет без пульса; если запись часов появится позже, останется она."
                                     : "Проверьте доступ: Настройки → Здоровье → Доступ к данным → Дао-Бой → Тренировки.")
                            }
                        }
                        SessionExercisesPanel(session: session, color: colors.strain)
                        Panel {
                            Button("Удалить тренировку") { confirmDelete = true }
                                .font(RingsFont.mono(14))
                                .foregroundStyle(colors.strain)
                            Note(text: "Удаляет запись из журнала и запись iPhone из Здоровья. Запись, сделанную часами, удаляйте в приложении «Здоровье».")
                        }
                    } else {
                        Panel { Note(text: "Тренировка не найдена.") }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
        .navigationBarHidden(true)
        .confirmationDialog("Удалить тренировку?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                model.deleteSession(id)
                dismiss()
            }
        }
    }
}

// MARK: - Прогресс упражнения

struct ExerciseProgressScreen: View {
    @ObservedObject var model: TrainingModel
    var exerciseId: String
    @Environment(\.ringColors) private var colors

    var body: some View {
        let history = TrainingProgress.sessions(with: exerciseId, in: model.sessions)
        let name = history.first?.exercise.name ?? model.programme.exercise(exerciseId)?.name ?? "УПРАЖНЕНИЕ"
        let points = TrainingProgress.series(exerciseId: exerciseId, in: model.sessions)
        let best = TrainingProgress.best(exerciseId: exerciseId, in: model.sessions)
        PhoneScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BackBar(title: "ПРОГРЕСС", color: colors.strain) { EmptyView() }
                    Text(name)
                        .font(RingsFont.mono(19))
                        .foregroundStyle(colors.strain)
                        .glow(colors.strain, radius: 6)
                        .fixedSize(horizontal: false, vertical: true)

                    if let best, let latest = history.first {
                        Panel(title: "ЛУЧШИЙ ПОДХОД") {
                            Perk(.record, size: 96).foregroundStyle(colors.strain).frame(maxWidth: .infinity)
                            ScoreHeader(value: TrainingText.set(best.set, in: best.exercise), color: colors.strain,
                                        lineOne: Display.dayMonth(best.date).lowercased(),
                                        lineTwo: best.exercise.perSide?.suffix ?? "")
                            if let e1RM = TrainingProgress.epley(weight: best.set.weight, reps: best.set.reps),
                               best.exercise.load == .weighted, best.exercise.measure == .reps {
                                MetricRow(label: "≈1ПМ (ЭПЛИ)", value: "\(TrainingText.weight((e1RM * 10).rounded() / 10)) кг")
                                if (best.set.reps ?? 0) > 12 {
                                    Note(text: "Оценка по \(best.set.reps ?? 0) повторам грубая: формула надёжна до ~12.")
                                }
                            }
                            MetricRow(label: "ПОСЛЕДНИЙ РАЗ", value: TrainingText.sets(latest.exercise))
                            if TrainingProgress.topOfRange(latest.exercise, intro: latest.session.intro) {
                                Text("▲ " + TrainingProgress.advice(for: latest.exercise).text)
                                    .font(RingsFont.mono(14))
                                    .foregroundStyle(colors.strain)
                            }
                        }
                        Panel(title: "ДИНАМИКА · \(latest.exercise.progressUnit)") {
                            if points.count >= 2 {
                                ProgressChart(points: points, color: colors.strain)
                                HStack {
                                    Text(Display.dayMonth(points.first!.date).lowercased())
                                    Spacer()
                                    Text(Display.dayMonth(points.last!.date).lowercased())
                                }
                                .font(RingsFont.mono(11))
                                .foregroundStyle(Phosphor.phd)
                            } else {
                                Perk(.progress, size: 110).foregroundStyle(Phosphor.phd).frame(maxWidth: .infinity)
                                Note(text: "График появится после второй тренировки с этим упражнением.")
                            }
                        }
                        Panel(title: "ПОСЛЕДНИЕ ТРЕНИРОВКИ") {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(Array(history.prefix(10).enumerated()), id: \.offset) { _, item in
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack {
                                            Text(Display.dayMonth(item.session.startedAt).lowercased()).foregroundStyle(Phosphor.phd)
                                            Text(item.session.title)
                                            Spacer()
                                            if let value = TrainingProgress.e1RM(item.exercise) {
                                                Text("≈\(TrainingText.weight((value * 10).rounded() / 10))").foregroundStyle(Phosphor.phd)
                                            }
                                        }
                                        .font(RingsFont.mono(13))
                                        Text(TrainingText.sets(item.exercise) + (item.exercise.note.map { " · \($0)" } ?? ""))
                                            .font(RingsFont.mono(15))
                                    }
                                }
                            }
                        }
                    } else {
                        Panel { Note(text: "Это упражнение ещё не выполнялось. После первой тренировки здесь появятся лучший подход и динамика.") }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
        .navigationBarHidden(true)
    }
}

// MARK: - WHOOP

/// WHOOP has no way for an app to add an activity; it copies workouts and mindful minutes from Apple Health itself.
struct WhoopHintPanel: View {
    @ObservedObject var model: TrainingModel
    var dismissible: Bool

    var body: some View {
        Panel(title: "КАК ЭТО ПОПАДАЕТ В WHOOP") {
            Perk(.whoop, size: 110).foregroundStyle(Phosphor.ph).frame(maxWidth: .infinity)
            StepRow(glyph: .heart, text: "Дао-Бой пишет силовые и медитации в Apple Health")
            StepRow(glyph: .link, text: "В WHOOP: меню → Integrations → Apple Health")
            StepRow(glyph: .listChecks, text: "Разрешите тренировки и минуты осознанности")
            FoldNote(text: "Включается один раз; названия пунктов в WHOOP могут отличаться. Пульс и нагрузку WHOOP считает по своему браслету. Если он сам распознал активность в это же время, копия из Здоровья не добавится — в приложении такие записи склеиваются в одну.")
            if dismissible {
                BoxButton(title: "ПОНЯТНО, БОЛЬШЕ НЕ ПОКАЗЫВАТЬ", color: Phosphor.phd) {
                    model.settings.whoopHintDismissed = true
                }
            }
        }
    }
}
