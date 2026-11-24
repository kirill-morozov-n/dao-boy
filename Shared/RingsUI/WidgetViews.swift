import RingsCore
import SwiftUI
import WidgetKit

/// Timeline provider shared by watch complications and iPhone widgets: reads the App Group snapshot.
struct RingsEntry: TimelineEntry {
    var date: Date
    var snapshot: DaySnapshot
}

struct RingsProvider: TimelineProvider {
    func placeholder(in context: Context) -> RingsEntry {
        RingsEntry(date: Date(), snapshot: .prototype())
    }

    func getSnapshot(in context: Context, completion: @escaping (RingsEntry) -> Void) {
        completion(RingsEntry(date: Date(), snapshot: context.isPreview ? .prototype() : current()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RingsEntry>) -> Void) {
        let now = Date()
        // Complication budget: refresh every 30 min; the apps also reload on new data.
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))
        completion(Timeline(entries: [RingsEntry(date: now, snapshot: current())], policy: .after(min(next, midnight))))
    }

    private func current() -> DaySnapshot {
        guard let snapshot = SnapshotStore.load(),
              Calendar.current.isDateInToday(snapshot.metrics.dayStart) else {
            return .empty(appearance: SnapshotStore.load()?.appearance ?? Appearance())
        }
        return snapshot
    }
}

// MARK: - Accessory views (watch face + iPhone lock screen)

/// Prototype 05, top-left: strain ring with the value inside.
struct CircularStrainView: View {
    var entry: RingsEntry

    var body: some View {
        let colors = RingColors.of(entry.snapshot.appearance.palette)
        let strain = entry.snapshot.metrics.strain.score
        ZStack {
            SingleRing(percent: Double(strain), color: colors.strain)
                .widgetAccentable()
            Text("\(strain)")
                .font(RingsFont.mono(13))
                .minimumScaleFactor(0.6)
                .foregroundStyle(colors.strain)
                .glow(colors.strain)
        }
        .widgetBackground(Phosphor.screenEdge)
        .accessibilityLabel("Нагрузка \(strain)")
    }
}

/// Prototype 05, bottom box: «НАГР 68 · ЦИ 80 / ОСОЗН ▮▮▮ 9м».
struct RectangularSummaryView: View {
    var entry: RingsEntry

    var body: some View {
        let colors = RingColors.of(entry.snapshot.appearance.palette)
        let m = entry.snapshot.metrics
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("НАГР \(m.strain.score)").foregroundStyle(colors.strain)
                Spacer(minLength: 0)
                Text("ЦИ \(m.energy.score.map(String.init) ?? "—")").foregroundStyle(colors.energy)
            }
            HStack(spacing: 6) {
                Text("ОСОЗН")
                HStack(spacing: 2) {
                    let lit = Display.litCells(percent: Double(m.mindfulness.score), count: 10)
                    ForEach(0..<10, id: \.self) { index in
                        Rectangle()
                            .fill(index < lit ? colors.mind : Phosphor.dim)
                            .widgetAccentable(index < lit)
                    }
                }
                .frame(height: 6)
                Text("\(m.mindfulness.minutes)м")
            }
            .foregroundStyle(colors.mind)
        }
        .font(RingsFont.mono(11))
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Phosphor.phd, lineWidth: 1))
        .widgetBackground(Phosphor.screenEdge)
    }
}

struct InlineSummaryView: View {
    var entry: RingsEntry

    var body: some View {
        let m = entry.snapshot.metrics
        Text("НАГР \(m.strain.score) · ЦИ \(m.energy.score.map(String.init) ?? "—") · \(m.mindfulness.minutes)м")
            .widgetBackground(.clear)
    }
}

#if os(watchOS)
struct CornerStrainView: View {
    var entry: RingsEntry

    var body: some View {
        let colors = RingColors.of(entry.snapshot.appearance.palette)
        let strain = entry.snapshot.metrics.strain.score
        Text("\(strain)")
            .font(RingsFont.mono(16))
            .foregroundStyle(colors.strain)
            .widgetLabel {
                Gauge(value: Double(strain), in: 0...100) { Text("НАГР") }
                    .tint(colors.strain)
            }
            .widgetBackground(.clear)
    }
}
#endif

extension View {
    /// `containerBackground` is required from iOS 17 / watchOS 10 on.
    @ViewBuilder
    func widgetBackground(_ color: Color) -> some View {
        if #available(iOS 17.0, watchOS 10.0, *) {
            containerBackground(for: .widget) { color }
        } else {
            background(color)
        }
    }
}
