import RingsCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var whoop = WhoopClient.shared
    @ObservedObject private var training = TrainingModel.shared
    @Environment(\.ringColors) private var colors
    @State private var confirmDelete = false
    @State private var confirmDisconnect = false
    @State private var confirmDeleteLog = false

    var body: some View {
        PhoneScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BackBar(title: "НАСТРОЙКИ", color: Phosphor.ph) { EmptyView() }

                    Panel(title: "ИСТОЧНИКИ") {
                        MetricRow(label: "APPLE HEALTH", value: HealthReader.shared.isAvailable ? "ПОДКЛЮЧЕНО" : "НЕДОСТУПНО")
                        Button("Запросить доступ к Здоровью") { Task { await model.requestHealthAccess(); await model.refresh() } }
                            .font(RingsFont.mono(14))
                        FoldNote(text: "Отдельные типы данных включаются в Настройки → Здоровье → Доступ к данным → Дао-Бой.")
                        Divider().overlay(Phosphor.dim)
                        MetricRow(label: "WHOOP", value: whoop.connected ? "ПОДКЛЮЧЁН" : "НЕ ПОДКЛЮЧЁН")
                        if whoop.connected {
                            Button("Отключить WHOOP и удалить его данные") { confirmDisconnect = true }
                                .font(RingsFont.mono(14))
                                .foregroundStyle(colors.strain)
                        } else {
                            Button(whoop.busy ? "Подключаю…" : "Подключить WHOOP") { Task { await model.connectWhoop() } }
                                .font(RingsFont.mono(14))
                                .disabled(whoop.busy)
                        }
                        FoldNote(text: "Если WHOOP подключён, нагрузка и восстановление берутся из него, остальное — из Apple Health.")
                    }

                    WhoopHintPanel(model: training, dismissible: false)

                    Panel(title: "СИЛОВАЯ") {
                        Stepper(value: $training.settings.restSeconds, in: 30...300, step: 15) {
                            Text("Отдых между подходами: \(Display.timer(TimeInterval(training.settings.restSeconds)))")
                                .font(RingsFont.mono(15))
                        }
                        MetricRow(label: "ТРЕНИРОВОК В ЖУРНАЛЕ", value: "\(training.sessions.count)")
                        FoldNote(text: "Журнал хранится только на этом iPhone. Тренировки также записываются в Здоровье: с часами — с пульсом и калориями, без часов — с оценкой калорий по весу тела.")
                    }

                    Panel(title: "ЦЕЛИ") {
                        Stepper(value: $model.settings.mindfulGoalMinutes, in: 5...120, step: 5) {
                            Text("Осознанность: \(model.settings.mindfulGoalMinutes) мин").font(RingsFont.mono(15))
                        }
                        Stepper(value: $model.settings.sleepNeedHours, in: 6...10, step: 0.5) {
                            Text("Потребность во сне: \(String(format: "%.1f", model.settings.sleepNeedHours)) ч").font(RingsFont.mono(15))
                        }
                        Toggle(isOn: Binding(
                            get: { model.settings.maxHeartRateOverride == nil },
                            set: { model.settings.maxHeartRateOverride = $0 ? nil : model.autoMaxHeartRate })) {
                            Text("Макс. пульс автоматически (\(Int(model.autoMaxHeartRate)))").font(RingsFont.mono(15))
                        }
                        .tint(Phosphor.ph)
                        if let override = model.settings.maxHeartRateOverride {
                            Stepper(value: Binding(get: { override }, set: { model.settings.maxHeartRateOverride = $0 }),
                                    in: 140...220, step: 1) {
                                Text("Макс. пульс: \(Int(override))").font(RingsFont.mono(15))
                            }
                        }
                    }

                    Panel(title: "ВИД") {
                        HStack(spacing: 8) {
                            ForEach(RingPalette.allCases, id: \.self) { palette in
                                Button { model.settings.appearance.palette = palette } label: {
                                    Text(palette.rawValue.uppercased())
                                        .font(RingsFont.mono(13))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
                                        .foregroundStyle(model.settings.appearance.palette == palette ? Phosphor.ink : Phosphor.ph)
                                        .background(model.settings.appearance.palette == palette ? Phosphor.ph : .clear,
                                                    in: RoundedRectangle(cornerRadius: 8))
                                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Phosphor.phd, lineWidth: 1))
                                }
                            }
                        }
                        Toggle(isOn: $model.settings.appearance.scanlines) {
                            Text("Сканлайны").font(RingsFont.mono(15))
                        }
                        .tint(Phosphor.ph)
                        Note(text: "Палитра и сканлайны применяются и на часах.")
                    }

                    Panel(title: "НАПОМИНАНИЕ") {
                        Toggle(isOn: $model.settings.reminderEnabled) {
                            Text("Напоминать о практике").font(RingsFont.mono(15))
                        }
                        .tint(Phosphor.ph)
                        if model.settings.reminderEnabled {
                            DatePicker("Время", selection: reminderTime, displayedComponents: .hourAndMinute)
                                .font(RingsFont.mono(15))
                        }
                    }

                    Panel(title: "О ПРИЛОЖЕНИИ") {
                        Perk(.settings, size: 110).foregroundStyle(Phosphor.phd).frame(maxWidth: .infinity)
                        FoldNote(text: "Кольца — инструмент самоконтроля, а не цель. Нагрузка и Ци опираются на физиологию (пульс, ВСР, сон); осознанность — только на время практики. Духовные понятия здесь — рамка для мотивации, а не то, что можно измерить.")
                        Link("Политика конфиденциальности", destination: URL(string: "https://rings-tracker.vercel.app/privacy")!)
                            .font(RingsFont.mono(14))
                    }

                    Panel(title: "ДАННЫЕ") {
                        Button("Удалить все данные приложения") { confirmDelete = true }
                            .font(RingsFont.mono(14))
                            .foregroundStyle(colors.strain)
                        Note(text: "Удаляет историю колец на iPhone, отключает WHOOP и стирает всё на сервере. Записи в Здоровье остаются — ими управляет приложение «Здоровье». Журнал силовых тренировок не затрагивается.")
                        Divider().overlay(Phosphor.dim)
                        Button("Удалить журнал силовых тренировок") { confirmDeleteLog = true }
                            .font(RingsFont.mono(14))
                            .foregroundStyle(colors.strain)
                            .disabled(training.sessions.isEmpty && training.active == nil)
                        Note(text: "Журнал нельзя восстановить: веса и повторы есть только в нём. Тренировки в Здоровье останутся.")
                    }

                    #if DEBUG
                    Panel(title: "ОТЛАДКА") {
                        Toggle(isOn: $model.settings.demoMode) {
                            Text("Демо-данные прототипа").font(RingsFont.mono(15))
                        }
                        .tint(Phosphor.ph)
                        FoldNote(text: "Показывает и отправляет на часы ровно те значения, что в прототипе (68 · 80 · 9 мин).")
                    }
                    #endif
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
        .navigationBarHidden(true)
        .confirmationDialog("Удалить все данные?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { Task { await model.deleteAllData() } }
        }
        .confirmationDialog("Удалить журнал силовых тренировок?", isPresented: $confirmDeleteLog, titleVisibility: .visible) {
            Button("Удалить \(training.sessions.count) тренировок", role: .destructive) { training.deleteLog() }
        } message: {
            Text("Веса, повторы и прогресс по упражнениям будут стёрты без возможности восстановления.")
        }
        .confirmationDialog("Отключить WHOOP?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Отключить и удалить", role: .destructive) { Task { await model.disconnectWhoop() } }
        } message: {
            Text("Доступ будет отозван у WHOOP, токены и кэш на сервере удалены.")
        }
    }

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: model.settings.reminderHour, minute: model.settings.reminderMinute, second: 0, of: Date()) ?? Date()
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            model.settings.reminderHour = c.hour ?? 20
            model.settings.reminderMinute = c.minute ?? 0
        }
    }
}
