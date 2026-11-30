import RingsCore
import SwiftUI
import WidgetKit

@main
struct RingsWidgetsBundle: WidgetBundle {
    var body: some Widget {
        RingsHomeWidget()
        RingsLockScreenWidget()
        MeditationLiveActivity()
        WorkoutLiveActivity()
    }
}

/// Home screen: small = rings, medium = rings + three values (spec: iPhone widget).
struct RingsHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: AppConstants.widgetKind, provider: RingsProvider()) { entry in
            HomeWidgetView(entry: entry)
        }
        .configurationDisplayName("Дао-Бой")
        .description("Нагрузка, Ци и осознанность за сегодня.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabledIfAvailable()
    }
}

/// Lock screen: the same accessory views as the watch face.
struct RingsLockScreenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: AppConstants.complicationKind, provider: RingsProvider()) { entry in
            AccessoryWidgetView(entry: entry)
        }
        .configurationDisplayName("Дао-Бой")
        .description("Кольцо нагрузки и сводка.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct AccessoryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: RingsEntry

    var body: some View {
        switch family {
        case .accessoryRectangular: RectangularSummaryView(entry: entry)
        case .accessoryInline: InlineSummaryView(entry: entry)
        default: CircularStrainView(entry: entry)
        }
    }
}

struct HomeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: RingsEntry

    var body: some View {
        let colors = RingColors.of(entry.snapshot.appearance.palette)
        let m = entry.snapshot.metrics
        ZStack {
            HStack(spacing: 16) {
                RingsView(strain: Double(m.strain.score), energy: Double(m.energy.score ?? 0), mind: Double(m.mindfulness.score))
                    .padding(family == .systemSmall ? 18 : 14)
                if family == .systemMedium {
                    VStack(alignment: .leading, spacing: 10) {
                        LegendRow(label: "НАГРУЗКА", value: "\(m.strain.score)", color: colors.strain)
                        LegendRow(label: "ЦИ", value: m.energy.score.map(String.init) ?? "—", color: colors.energy)
                        LegendRow(label: "ОСОЗН.", value: "\(m.mindfulness.minutes)м", color: colors.mind)
                    }
                    .environment(\.ringScale, 1.15)
                    .padding(.trailing, 16)
                }
            }
            if entry.snapshot.appearance.scanlines { Scanlines(opacity: 0.25) }
        }
        .environment(\.ringColors, colors)
        .widgetBackground(Phosphor.phbg)
        .widgetURL(URL(string: "\(AppConstants.urlScheme)://today"))
    }
}

extension WidgetConfiguration {
    func contentMarginsDisabledIfAvailable() -> some WidgetConfiguration {
        if #available(iOSApplicationExtension 17.0, *) {
            return self.contentMarginsDisabled()
        } else {
            return self
        }
    }
}
