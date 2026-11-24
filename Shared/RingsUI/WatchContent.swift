import RingsCore
import SwiftUI

/// Navigation targets of the watch app (prototype screens 02–04).
enum WatchRoute: Hashable {
    case strain, energy, mind, workout, meditation
}

// Platform-neutral content of the prototype watch screens. Sizes are prototype pixels × `ringScale`.

/// 01 · КОЛЬЦА
struct RingsHomeContent: View {
    var metrics: DayMetrics
    @Environment(\.ringColors) private var colors
    @Environment(\.ringScale) private var scale

    var body: some View {
        let m = metrics
        VStack(spacing: 0) {
            NavigationLink(value: WatchRoute.strain) {
                RingsView(strain: Double(m.strain.score), energy: Double(m.energy.score ?? 0), mind: Double(m.mindfulness.score))
                    .frame(width: 124 * scale, height: 124 * scale)
            }
            .buttonStyle(.plain)
            .padding(.top, 8 * scale)

            VStack(spacing: 4 * scale) {
                NavigationLink(value: WatchRoute.strain) {
                    LegendRow(label: "НАГРУЗКА", value: "\(m.strain.score)", color: colors.strain)
                }
                NavigationLink(value: WatchRoute.energy) {
                    LegendRow(label: "ЦИ", value: m.energy.score.map(String.init) ?? "—", color: colors.energy)
                }
                NavigationLink(value: WatchRoute.mind) {
                    LegendRow(label: "ОСОЗНАННОСТЬ", value: "\(m.mindfulness.score)", color: colors.mind)
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 10 * scale)
            Spacer(minLength: 0)
        }
    }
}

/// 02 · НАГРУЗКА
struct StrainContent: View {
    var strain: StrainResult
    @Environment(\.ringColors) private var colors
    @Environment(\.ringScale) private var scale

    var body: some View {
        let widths = Display.zoneWidths(strain.zones)
        VStack(alignment: .leading, spacing: 0) {
            ScoreHeader(value: "\(strain.score)", color: colors.strain, lineOne: "/100",
                        lineTwo: strain.whoopStrain.map { "WHOOP \(Display.whoopStrain($0))" } ?? "APPLE HEALTH")
                .padding(.top, 8 * scale)
            SegmentBar(percent: Double(strain.score), color: colors.strain)
                .padding(.top, 8 * scale)
            Caption(text: "ПУЛЬСОВЫЕ ЗОНЫ")
                .padding(.top, 10 * scale)
            VStack(spacing: 4 * scale) {
                ForEach(0..<5, id: \.self) { index in
                    HStack(spacing: 6 * scale) {
                        Text("З\(index + 1)")
                            .foregroundStyle(Phosphor.phd)
                            .frame(width: 18 * scale, alignment: .leading)
                        ZoneBar(fraction: widths[index], color: colors.strain)
                        Text("\(Int(strain.zones.minutes[index + 1].rounded()))м")
                            .frame(width: 30 * scale, alignment: .trailing)
                    }
                    .font(RingsFont.mono(11, scale: scale))
                }
            }
            .padding(.top, 5 * scale)
            Spacer(minLength: 6 * scale)
            ConfidenceFooter(confidence: strain.confidence)
        }
    }
}

/// 03 · ЦИ
struct EnergyContent: View {
    var energy: EnergyResult
    @Environment(\.ringColors) private var colors
    @Environment(\.ringScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScoreHeader(value: energy.score.map(String.init) ?? "—", color: colors.energy,
                        lineOne: "/100", lineTwo: "восстановление")
                .padding(.top, 8 * scale)
            SegmentBar(percent: Double(energy.score ?? 0), color: colors.energy)
                .padding(.top, 8 * scale)
            VStack(spacing: 4 * scale) {
                row("ВСР", value: energy.hrv.map { "\(Int($0.rounded())) мс \(Display.arrow($0, baseline: energy.hrvBaseline))" },
                    side: energy.hrvBaseline.map { "б.\(Int($0.rounded()))" })
                row("ПУЛЬС ПОКОЯ",
                    value: energy.restingHeartRate.map { "\(Int($0.rounded())) \(Display.arrow($0, baseline: energy.restingHeartRateBaseline))" },
                    side: energy.restingHeartRateBaseline.map { "б.\(Int($0.rounded()))" })
                row("СОН", value: energy.sleepAsleep.map { Display.duration($0) },
                    side: energy.sleepQuality.map { "\(Int(($0 * 100).rounded()))%" })
                if let qi = energy.qi, let ratio = qi.pulseBreathRatio {
                    row("ПУЛЬС:ДЫХ", value: String(format: "%.1f", ratio).replacingOccurrences(of: ".", with: ","),
                        side: PulseBreath.grade(ratio: ratio).label.components(separatedBy: " ").first)
                }
                if let qi = energy.qi, qi.practice > 1 {
                    row("ПРАКТИКА", value: qi.practiceCounted.map { "\(Int(($0 / 60).rounded()))м" }, side: QiFactors.effect(qi.practice))
                }
            }
            .padding(.top, 10 * scale)
            Caption(text: "ВСР · 7 ДНЕЙ")
                .padding(.top, 9 * scale)
            MiniBars(heights: Display.hrvBarHeights(energy.hrvWeek, baseline: energy.hrvBaseline),
                     baselineLevel: energy.hrvBaseline == nil ? nil : Display.hrvBaselineLevel,
                     highlight: colors.energy)
                .padding(.top, 4 * scale)
            Spacer(minLength: 6 * scale)
            ConfidenceFooter(confidence: energy.confidence)
        }
    }

    private func row(_ label: String, value: String?, side: String?) -> some View {
        HStack(spacing: 6 * scale) {
            Text(label).foregroundStyle(Phosphor.phd).frame(maxWidth: .infinity, alignment: .leading)
            Text((value ?? "—").trimmingCharacters(in: .whitespaces))
            Text(side ?? "")
                .foregroundStyle(Phosphor.phd)
                .frame(width: 44 * scale, alignment: .trailing)
        }
        .font(RingsFont.mono(11, scale: scale))
        .lineLimit(1)
    }
}

/// 04 · ОСОЗНАННОСТЬ (idle)
struct MindIdleContent: View {
    var mind: MindfulnessResult
    var onStart: () -> Void
    /// Route of the meditation timer; `nil` hides its button.
    var timerRoute: WatchRoute?
    @Environment(\.ringColors) private var colors
    @Environment(\.ringScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScoreHeader(value: "\(mind.minutes)", color: colors.mind,
                        lineOne: "/\(mind.goalMinutes) мин", lineTwo: "\(mind.score)% цели")
                .padding(.top, 8 * scale)
            SegmentBar(percent: Double(mind.score), color: colors.mind)
                .padding(.top, 8 * scale)
            Caption(text: "СЕГОДНЯ")
                .padding(.top, 10 * scale)
            VStack(alignment: .leading, spacing: 3 * scale) {
                let recent = Array(mind.sessions.suffix(3).reversed())
                if recent.isEmpty {
                    Text("нет практик").foregroundStyle(Phosphor.phd)
                }
                ForEach(Array(recent.enumerated()), id: \.offset) { _, session in
                    HStack(spacing: 8 * scale) {
                        Text(Display.clock(session.start)).foregroundStyle(Phosphor.phd)
                        Text(session.kind.title).frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(session.minutes)м")
                    }
                }
            }
            .font(RingsFont.mono(11, scale: scale))
            .padding(.top, 4 * scale)
            Spacer(minLength: 8 * scale)
            HStack(spacing: 6 * scale) {
                PillButton(title: "\u{25B6}\u{FE0E} ДЫХАНИЕ", color: colors.mind, filled: true, action: onStart)
                if let timerRoute {
                    NavigationLink(value: timerRoute) {
                        Text("ТАЙМЕР")
                            .font(RingsFont.display(12, scale: scale))
                            .tracking(2 * scale)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32 * scale)
                            .foregroundStyle(colors.mind)
                            .background { Capsule().strokeBorder(colors.mind, lineWidth: 1) }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressScaleStyle())
                }
            }
        }
    }
}

/// 04 · ОСОЗНАННОСТЬ (running): breathing circle, timer, «■ ЗАВЕРШИТЬ».
struct BreathingContent: View {
    var elapsed: TimeInterval
    var onFinish: () -> Void
    @Environment(\.ringColors) private var colors
    @Environment(\.ringScale) private var scale

    var body: some View {
        let state = Breathing.state(elapsed: elapsed)
        VStack(spacing: 0) {
            VStack(spacing: 10 * scale) {
                ZStack {
                    Circle()
                        .strokeBorder(Phosphor.phd, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    Circle()
                        .strokeBorder(colors.mind, lineWidth: 2)
                        .shadow(color: colors.mind, radius: 7)
                        .scaleEffect(state.scale)
                    Text(state.label)
                        .font(RingsFont.display(13, scale: scale))
                        .tracking(2 * scale)
                        .foregroundStyle(colors.mind)
                        .glow(colors.mind, radius: 6)
                }
                .frame(width: 118 * scale, height: 118 * scale)
                HStack(spacing: 10 * scale) {
                    Text(Display.timer(elapsed)).glow(Phosphor.ph)
                    Text("+\(Breathing.addedMinutes(elapsed: elapsed)) мин").foregroundStyle(colors.mind)
                }
                .font(RingsFont.mono(12, scale: scale))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            PillButton(title: "\u{25A0}\u{FE0E} ЗАВЕРШИТЬ", color: colors.mind, filled: false, action: onFinish)
        }
    }
}
