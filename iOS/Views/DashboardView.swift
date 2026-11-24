import RingsCore
import SwiftUI

enum PhoneRoute: Hashable {
    case strain, energy, mind, settings
    case training, workout, trainingHistory, session(UUID), exercise(String), meditation, stretch
}

struct DashboardView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var training = TrainingModel.shared
    @ObservedObject private var meditation = MeditationTimer.shared
    @ObservedObject private var stretch = StretchModel.shared
    @Environment(\.ringColors) private var colors

    var body: some View {
        let m = model.metrics
        PhoneScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    topBar
                    TerminalHeader(title: "НАГРУЗКА · ЦИ · ОСОЗНАННОСТЬ")

                    Panel {
                        VStack(spacing: 22) {
                            NavigationLink(value: PhoneRoute.strain) {
                                RingsView(strain: Double(m.strain.score), energy: Double(m.energy.score ?? 0),
                                          mind: Double(m.mindfulness.score))
                                    .frame(width: 250, height: 250)
                            }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity)

                            VStack(spacing: 16) {
                                ringRow(.strain, label: "НАГРУЗКА", value: "\(m.strain.score)/100",
                                        percent: m.strain.score, color: colors.strain, source: m.strain.source)
                                ringRow(.energy, label: "ЦИ", value: m.energy.score.map { "\($0)/100" } ?? "—",
                                        percent: m.energy.score ?? 0, color: colors.energy, source: m.energy.source)
                                ringRow(.mind, label: "ОСОЗНАННОСТЬ",
                                        value: "\(m.mindfulness.minutes)/\(m.mindfulness.goalMinutes) мин",
                                        percent: m.mindfulness.score, color: colors.mind, source: .appleHealth)
                            }
                        }
                    }

                    Panel(title: "ПРАКТИКА") {
                        VStack(spacing: 14) {
                            practiceRow(.training, label: "СИЛОВАЯ", value: trainingStatus, color: colors.strain)
                            practiceRow(.meditation, label: "МЕДИТАЦИЯ", value: meditationStatus, color: colors.mind)
                            practiceRow(.stretch, label: "РАСТЯЖКА", value: stretchStatus, color: colors.energy)
                        }
                    }

                    Panel(title: "СЕГОДНЯ") {
                        VStack(spacing: 8) {
                            MetricRow(label: "ШАГИ", value: m.steps.map { "\(Int($0))" } ?? "—")
                            MetricRow(label: "ТРЕНИРОВКИ", value: "\(m.strain.workouts.count)")
                            MetricRow(label: "АКТИВНЫЕ ЗОНЫ", value: "\(Int(m.strain.zones.activeMinutes.rounded())) мин")
                            MetricRow(label: "ПРАКТИКИ", value: "\(m.mindfulness.sessions.count)")
                        }
                    }

                    Note(text: "Кольца — ориентир для регулярной практики и бережного отношения к телу, а не мера духовного прогресса.")
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .refreshable { await model.refresh() }
        }
        .navigationBarHidden(true)
    }

    private var topBar: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Display.weekday(Date())) · \(Display.dayMonth(Date()))")
                    .font(RingsFont.mono(15))
                    .glow(Phosphor.ph)
                Text(statusLine)
                    .font(RingsFont.mono(11))
                    .foregroundStyle(Phosphor.phd)
            }
            Spacer()
            NavigationLink(value: PhoneRoute.settings) {
                HStack(spacing: 6) {
                    Icon(glyph: .gear, size: 15)
                    Text("НАСТРОЙКИ")
                        .font(RingsFont.display(11))
                        .tracking(2)
                }
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .overlay(Capsule().strokeBorder(Phosphor.phd, lineWidth: 1))
            }
            .foregroundStyle(Phosphor.ph)
        }
        .padding(.top, 8)
    }

    private var statusLine: String {
        if model.settings.demoMode { return "ДЕМО-ДАННЫЕ ПРОТОТИПА" }
        if model.refreshing { return "СИНХРОНИЗАЦИЯ…" }
        // Shown here instead of a modal alert: without a signal (a gym) every refresh would interrupt the workout.
        if let notice = model.whoopNotice { return notice }
        let sources = model.snapshot.whoopConnected ? "WHOOP + APPLE HEALTH" : "APPLE HEALTH"
        guard let updated = model.lastUpdated else { return sources }
        return "\(sources) · \(Display.clock(updated))"
    }

    private var trainingStatus: String {
        if let active = training.active { return "ИДЁТ · \(active.doneSetCount)/\(active.setCount)" }
        guard let last = training.lastSession else { return "\(training.suggestedDay.letter) СЕГОДНЯ" }
        return "\(last.day.letter) · \(Display.dayMonth(last.startedAt))"
    }

    private var meditationStatus: String {
        if let run = meditation.run { return "ИДЁТ ДО \(Display.clock(run.plannedEnd))" }
        return "ТАЙМЕР · \(training.settings.meditationMinutes) МИН"
    }

    private var stretchStatus: String {
        let total = stretch.exercises.count
        return stretch.doneToday == total ? "СДЕЛАНА СЕГОДНЯ" : "ВЕЧЕР · \(stretch.doneToday)/\(total)"
    }

    @ViewBuilder private func rowArt(_ label: String, color: Color) -> some View {
        if let art = PerkArt.matching(label) {
            Perk(art, size: 64).glow(color, radius: 4)
        } else {
            CaptionIcon(caption: label, size: 22).glow(color)
        }
    }

    private func practiceRow(_ route: PhoneRoute, label: String, value: String, color: Color) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 10) {
                rowArt(label, color: color)
                Text(label)
                Spacer()
                Text(value).font(RingsFont.mono(13)).foregroundStyle(Phosphor.phd)
                Text("›").foregroundStyle(Phosphor.phd)
            }
            .font(RingsFont.mono(17))
            .foregroundStyle(color)
            .frame(minHeight: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label): \(value)")
    }

    private func ringRow(_ route: PhoneRoute, label: String, value: String, percent: Int, color: Color, source: DataSource) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 10) {
                    rowArt(label, color: color)
                    Text(label)
                    Spacer()
                    Text(value).glow(color)
                    Text("›").foregroundStyle(Phosphor.phd)
                }
                .font(RingsFont.mono(17))
                .foregroundStyle(color)
                SegmentBar(percent: Double(percent), color: color)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label): \(value)")
    }
}
