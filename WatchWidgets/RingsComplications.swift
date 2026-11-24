import RingsCore
import SwiftUI
import WidgetKit

@main
struct RingsComplicationsBundle: WidgetBundle {
    var body: some Widget {
        RingsComplication()
    }
}

/// Prototype screen 05 «Циферблат» as watch-face complications.
struct RingsComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: AppConstants.complicationKind, provider: RingsProvider()) { entry in
            ComplicationView(entry: entry)
        }
        .configurationDisplayName("Дао-Бой")
        .description("Нагрузка, Ци и осознанность.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    var entry: RingsEntry

    var body: some View {
        switch family {
        case .accessoryRectangular: RectangularSummaryView(entry: entry)
        case .accessoryInline: InlineSummaryView(entry: entry)
        case .accessoryCorner: CornerStrainView(entry: entry)
        default: CircularStrainView(entry: entry)
        }
    }
}
