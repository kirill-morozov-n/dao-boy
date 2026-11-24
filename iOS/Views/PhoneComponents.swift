import RingsCore
import SwiftUI

/// iPhone uses the watch components at 1.45× (prototype px → pt).
let phoneScale: CGFloat = 1.45

/// Striped bar from the prototype canvas header:
/// repeating-linear-gradient(0deg, #22241a 0 2px, oklch(0.58 0.03 100) 2px 4px)
struct StripeBar: View {
    var body: some View {
        Canvas { context, size in
            var y: CGFloat = 0
            while y < size.height {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 2)),
                             with: .color(Color(red: 0x22 / 255, green: 0x24 / 255, blue: 0x1a / 255)))
                context.fill(Path(CGRect(x: 0, y: y + 2, width: size.width, height: 2)),
                             with: .color(Color(.displayP3, red: 0.53, green: 0.53, blue: 0.47)))
                y += 4
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// «▬▬ НАГРУЗКА · ЦИ · ОСОЗНАННОСТЬ ▬▬▬▬▬»
struct TerminalHeader: View {
    var title: String

    var body: some View {
        HStack(spacing: 12) {
            StripeBar().frame(width: 32)
            Text(title)
                .font(RingsFont.display(15))
                .tracking(3)
                .foregroundStyle(Color(.displayP3, red: 0.9, green: 0.89, blue: 0.82))
                .shadow(color: .black, radius: 0, x: 0, y: 1)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .layoutPriority(1)
            StripeBar()
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// Bordered terminal panel (same language as the rectangular complication box).
struct Panel<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(spacing: 7) {
                    CaptionIcon(caption: title, size: 16)
                    Text(title)
                        .font(RingsFont.mono(13))
                        .tracking(1.5)
                }
                .foregroundStyle(Phosphor.phd)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Phosphor.phbg.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Phosphor.phd.opacity(0.55), lineWidth: 1))
    }
}

/// Full-screen phosphor background for iPhone screens.
struct PhoneScreen<Content: View>: View {
    @Environment(\.scanlinesEnabled) private var scanlines
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            PhosphorBackground()
            content
            if scanlines { Scanlines(opacity: 0.22) }
        }
        .foregroundStyle(Phosphor.ph)
        .environment(\.ringScale, phoneScale)
    }
}

/// Custom top bar: «‹ НАГРУЗКА» on the left (like the watch), optional trailing control.
struct BackBar<Trailing: View>: View {
    var title: String
    var color: Color
    @ViewBuilder var trailing: Trailing
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack {
            Button { dismiss() } label: {
                HStack(spacing: 7) {
                    Text("‹").font(RingsFont.mono(16))
                    CaptionIcon(caption: title, size: 19)
                    Text(title)
                        .font(RingsFont.mono(16))
                        .tracking(1.5)
                }
                .foregroundStyle(color)
                .glow(color, radius: 6)
            }
            .accessibilityLabel("Назад")
            Spacer()
            trailing
        }
        .padding(.vertical, 6)
    }
}

/// ДЕНЬ | НЕДЕЛЯ
enum DetailRange: String, CaseIterable {
    case day = "ДЕНЬ"
    case week = "НЕДЕЛЯ"
}

struct RangeToggle: View {
    @Binding var range: DetailRange
    var color: Color

    var body: some View {
        HStack(spacing: 0) {
            ForEach(DetailRange.allCases, id: \.self) { item in
                Button { range = item } label: {
                    Text(item.rawValue)
                        .font(RingsFont.display(12))
                        .tracking(2)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .foregroundStyle(range == item ? Phosphor.ink : color)
                        .background(range == item ? color : .clear)
                }
                .accessibilityAddTraits(range == item ? .isSelected : [])
            }
        }
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(color, lineWidth: 1))
    }
}

/// Week bars with weekday labels; today highlighted.
struct WeekBars: View {
    var values: [Int?]
    var days: [Date]
    var color: Color
    var maxValue: Double = 100

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                let isToday = index == values.count - 1
                VStack(spacing: 6) {
                    Text(value.map(String.init) ?? "—")
                        .font(RingsFont.mono(12))
                        .foregroundStyle(isToday ? color : Phosphor.phd)
                    GeometryReader { geo in
                        VStack {
                            Spacer(minLength: 0)
                            Rectangle()
                                .fill(isToday ? color : Phosphor.phd)
                                .frame(height: max(3, geo.size.height * min(Double(value ?? 0) / maxValue, 1)))
                                .shadow(color: isToday ? color : .clear, radius: 4)
                        }
                    }
                    .frame(height: 120)
                    .background(Phosphor.dim.opacity(0.5))
                    Text(index < days.count ? Display.weekday(days[index]) : "")
                        .font(RingsFont.mono(11))
                        .foregroundStyle(isToday ? color : Phosphor.phd)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Неделя: " + values.map { $0.map(String.init) ?? "нет данных" }.joined(separator: ", "))
    }
}

/// Label · value · baseline row (Energy details), larger than on the watch.
struct MetricRow: View {
    var label: String
    var value: String
    /// Baseline column («б.52», «86%»). `nil` = no column, value sits at the right edge.
    var side: String?

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                CaptionIcon(caption: label, size: 16)
                Text(label)
            }
            .foregroundStyle(Phosphor.phd)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
            if let side {
                Text(side).foregroundStyle(Phosphor.phd).frame(minWidth: 56, alignment: .trailing)
            }
        }
        .font(RingsFont.mono(15))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

/// Small note in dim colour (ethics disclaimers, sources).
struct Note: View {
    var text: String

    var body: some View {
        Text(text)
            .font(RingsFont.mono(12))
            .foregroundStyle(Phosphor.phd)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A long explanation folded under one line: the screen stays light, the text is one tap away.
struct FoldNote: View {
    var title = "ПОДРОБНЕЕ"
    var text: String
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                open.toggle()
            } label: {
                HStack(spacing: 6) {
                    Icon(glyph: .info, size: 15)
                    Text(title).font(RingsFont.mono(12)).tracking(1)
                    Text(open ? "▾" : "▸").font(RingsFont.mono(12))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Phosphor.phd)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(open ? "развёрнуто" : "свёрнуто")
            if open { Note(text: text) }
        }
    }
}

/// One step of a short instruction: an icon and a line.
struct StepRow: View {
    var glyph: Glyph
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Icon(glyph: glyph, size: 20).foregroundStyle(Phosphor.ph)
            Text(text).font(RingsFont.mono(14)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

extension DataSource {
    var label: String {
        switch self {
        case .whoop: return "WHOOP"
        case .appleHealth: return "APPLE HEALTH"
        case .none: return "НЕТ ДАННЫХ"
        }
    }
}
