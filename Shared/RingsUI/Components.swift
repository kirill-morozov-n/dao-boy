import SwiftUI
import RingsCore

// MARK: - Rings

/// Three concentric rings (prototype screen 01). Geometry from the SVG: viewBox 120, r = 53/40/27, stroke 11.
struct RingsView: View {
    var strain: Double
    var energy: Double
    var mind: Double
    @Environment(\.ringColors) private var colors

    private struct Spec {
        let radius: CGFloat
        let percent: Double
        let color: Color
        /// stroke-dasharray of the dark tick overlay (pathLength 100)
        let tick: (dash: CGFloat, gap: CGFloat)
    }

    var body: some View {
        GeometryReader { geo in
            let unit = min(geo.size.width, geo.size.height) / 120
            let specs = [
                Spec(radius: 53, percent: strain, color: colors.strain, tick: (0.45, 2.05)),
                Spec(radius: 40, percent: energy, color: colors.energy, tick: (0.6, 1.9)),
                Spec(radius: 27, percent: mind, color: colors.mind, tick: (0.9, 1.6)),
            ]
            ZStack {
                ForEach(0..<specs.count, id: \.self) { index in
                    ring(specs[index], unit: unit)
                }
                YinYang().frame(width: 30 * unit, height: 30 * unit)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            // drop-shadow(0 0 3px rgba(160,255,190,.35))
            .shadow(color: Color(red: 160 / 255, green: 1, blue: 190 / 255).opacity(0.35), radius: 1.5)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Нагрузка \(Int(strain)), Ци \(Int(energy)), Осознанность \(Int(mind)) процентов")
    }

    @ViewBuilder
    private func ring(_ spec: Spec, unit: CGFloat) -> some View {
        let diameter = spec.radius * 2 * unit
        let circumference = 2 * .pi * spec.radius * unit
        ZStack {
            Circle()
                .stroke(spec.color.opacity(0.18), lineWidth: 11 * unit)
            Circle()
                .trim(from: 0, to: min(max(spec.percent, 0), 100) / 100)
                .stroke(spec.color, style: StrokeStyle(lineWidth: 11 * unit, lineCap: .butt))
            Circle()
                .stroke(Phosphor.tick, style: StrokeStyle(
                    lineWidth: 12 * unit,
                    dash: [spec.tick.dash / 100 * circumference, spec.tick.gap / 100 * circumference]))
        }
        .frame(width: diameter, height: diameter)
        .rotationEffect(.degrees(-90))
    }
}

/// Yin–yang drawn in phosphor: the light half glows, the dark half is the screen itself.
struct YinYang: View {
    var body: some View {
        GeometryReader { geo in
            let radius = min(geo.size.width, geo.size.height) / 2
            let centre = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let point: (CGFloat, CGFloat, CGFloat, CGFloat) -> CGPoint = { cy, r, degrees, _ in
                let angle = degrees * .pi / 180
                return CGPoint(x: centre.x + r * cos(angle), y: centre.y + cy + r * sin(angle))
            }
            ZStack {
                // light half: the right side, plus the upper lobe, minus the lower one
                Path { path in
                    var points: [CGPoint] = []
                    for step in 0...36 { points.append(point(0, radius, -90 + CGFloat(step) * 5, 0)) }           // top → right → bottom
                    for step in 1...36 { points.append(point(radius / 2, radius / 2, 90 - CGFloat(step) * 5, 0)) } // bottom → centre, bulging right
                    for step in 1...36 { points.append(point(-radius / 2, radius / 2, 90 + CGFloat(step) * 5, 0)) } // centre → top, bulging left
                    path.addLines(points)
                    path.closeSubpath()
                }
                .fill(Phosphor.ph)
                Circle().strokeBorder(Phosphor.ph, lineWidth: max(radius * 0.07, 0.75))
                    .frame(width: radius * 2, height: radius * 2)
                    .position(centre)
                Circle().fill(Phosphor.ink)
                    .frame(width: radius / 3, height: radius / 3)
                    .position(x: centre.x, y: centre.y - radius / 2)
                Circle().fill(Phosphor.ph)
                    .frame(width: radius / 3, height: radius / 3)
                    .position(x: centre.x, y: centre.y + radius / 2)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// One large ring in the style of the three rings, with content in the middle — the meditation timer.
struct TimerRing<Center: View>: View {
    /// 0…100
    var percent: Double
    var color: Color
    @ViewBuilder var center: Center

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let line = side * 0.085
            let diameter = side - line * 1.1
            let circumference = .pi * diameter
            ZStack {
                ZStack {
                    Circle().stroke(color.opacity(0.18), lineWidth: line)
                    Circle()
                        .trim(from: 0, to: min(max(percent, 0), 100) / 100)
                        .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .butt))
                    Circle()
                        .stroke(Phosphor.tick, style: StrokeStyle(lineWidth: line * 1.1,
                                                                  dash: [0.45 / 100 * circumference, 2.05 / 100 * circumference]))
                }
                .frame(width: diameter, height: diameter)
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(0.45), radius: side * 0.02)
                center.frame(width: diameter - line * 2.2, height: diameter - line * 2.2)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// A single ring with tick separators, used by the circular complication (screen 05, top-left).
struct SingleRing: View {
    var percent: Double
    var color: Color
    /// prototype: viewBox 46, r 19, stroke 5, ticks "1 4"
    var body: some View {
        GeometryReader { geo in
            let unit = min(geo.size.width, geo.size.height) / 46
            let circumference = 2 * .pi * 19 * unit
            ZStack {
                Circle().stroke(color.opacity(0.2), lineWidth: 5 * unit)
                Circle()
                    .trim(from: 0, to: min(max(percent, 0), 100) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 5 * unit, lineCap: .butt))
                Circle().stroke(Phosphor.tick, style: StrokeStyle(lineWidth: 6 * unit,
                                                                  dash: [1 / 100 * circumference, 4 / 100 * circumference]))
            }
            .frame(width: 38 * unit, height: 38 * unit)
            .rotationEffect(.degrees(-90))
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - Bars

/// 20 (or 10) cells, 2 px gaps; lit cells glow (prototype `cells()`).
struct SegmentBar: View {
    var percent: Double
    var count: Int = 20
    var color: Color
    var height: CGFloat = 7
    var glow = true
    @Environment(\.ringScale) private var scale

    var body: some View {
        let lit = Display.litCells(percent: percent, count: count)
        HStack(spacing: 2 * scale) {
            ForEach(0..<count, id: \.self) { index in
                Rectangle()
                    .fill(index < lit ? color : Phosphor.dim)
                    .shadow(color: index < lit && glow ? color : .clear, radius: 2)
            }
        }
        .frame(height: height * scale)
        .accessibilityHidden(true)
    }
}

/// Heart-rate zone bar: dim track, striped fill (3 px on / 1 px off) with glow.
struct ZoneBar: View {
    var fraction: Double
    var color: Color
    var height: CGFloat = 8
    @Environment(\.ringScale) private var scale

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Phosphor.dim)
                Canvas { context, size in
                    var path = Path()
                    var x: CGFloat = 0
                    let on = 3 * scale, period = 4 * scale
                    while x < size.width {
                        path.addRect(CGRect(x: x, y: 0, width: min(on, size.width - x), height: size.height))
                        x += period
                    }
                    context.fill(path, with: .color(color))
                }
                .frame(width: geo.size.width * min(max(fraction, 0), 1))
                .shadow(color: color, radius: 2.5)
            }
        }
        .frame(height: height * scale)
    }
}

/// «ДОСТОВЕРНОСТЬ» — five 6×8 blocks.
struct ConfidenceMeter: View {
    var blocks: Int
    @Environment(\.ringScale) private var scale

    var body: some View {
        HStack(spacing: 2 * scale) {
            ForEach(0..<Confidence.blockCount, id: \.self) { index in
                Rectangle()
                    .fill(index < blocks ? Phosphor.ph : Phosphor.dim)
                    .frame(width: 6 * scale, height: 8 * scale)
            }
        }
        .accessibilityLabel("Достоверность \(blocks) из 5")
    }
}

/// «ВСР · 7 ДНЕЙ» mini chart with dashed baseline.
struct MiniBars: View {
    var heights: [Double]
    var baselineLevel: Double?
    var highlight: Color
    var height: CGFloat = 30
    @Environment(\.ringScale) private var scale

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                HStack(alignment: .bottom, spacing: 4 * scale) {
                    ForEach(Array(heights.enumerated()), id: \.offset) { index, value in
                        let isLast = index == heights.count - 1
                        Rectangle()
                            .fill(isLast ? highlight : Phosphor.phd)
                            .frame(height: geo.size.height * value)
                            .shadow(color: isLast ? highlight : .clear, radius: 3)
                    }
                }
                if let baselineLevel {
                    Path { path in
                        let y = geo.size.height * (1 - baselineLevel)
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                    .stroke(Phosphor.phd, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            }
        }
        .frame(height: height * scale)
        .accessibilityHidden(true)
    }
}

// MARK: - Text pieces

/// Small caps caption: «ПУЛЬСОВЫЕ ЗОНЫ», «СЕГОДНЯ», …
struct Caption: View {
    var text: String
    var color: Color = Phosphor.phd
    @Environment(\.ringScale) private var scale

    var body: some View {
        Text(text)
            .font(RingsFont.mono(10, scale: scale))
            .tracking(1 * scale)
            .foregroundStyle(color)
    }
}

/// Big score + two small lines on the right (screens 02–04).
struct ScoreHeader: View {
    var value: String
    var color: Color
    var lineOne: String
    var lineTwo: String
    @Environment(\.ringScale) private var scale

    var body: some View {
        HStack(alignment: .bottom, spacing: 8 * scale) {
            Text(value)
                .font(RingsFont.mono(44, scale: scale))
                .foregroundStyle(color)
                .glow(color, radius: 10)
                .lineLimit(1)
                .fixedSize()
            VStack(alignment: .leading, spacing: 1 * scale) {
                Text(lineOne)
                Text(lineTwo)
            }
            .font(RingsFont.mono(10, scale: scale))
            .foregroundStyle(Phosphor.phd)
            .padding(.bottom, 2 * scale)
            Spacer(minLength: 0)
        }
    }
}

/// Legend row on screen 01: 8×8 square, label, value.
struct LegendRow: View {
    var label: String
    var value: String
    var color: Color
    @Environment(\.ringScale) private var scale

    var body: some View {
        HStack(spacing: 7 * scale) {
            if let glyph = Glyph.matching(label) {
                Icon(glyph: glyph, size: 14 * scale).glow(color)
            } else {
                Rectangle()
                    .fill(color)
                    .frame(width: 8 * scale, height: 8 * scale)
                    .glow(color)
            }
            Text(label)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .glow(color)
        }
        .font(RingsFont.mono(12, scale: scale))
        .foregroundStyle(color)
        .contentShape(Rectangle())
    }
}

/// «ДОСТОВЕРНОСТЬ ▮▮▮▮▯» footer.
struct ConfidenceFooter: View {
    var confidence: Double
    @Environment(\.ringScale) private var scale

    var body: some View {
        HStack(spacing: 6 * scale) {
            Text("ДОСТОВЕРНОСТЬ")
                .tracking(1 * scale)
                .frame(maxWidth: .infinity, alignment: .leading)
            ConfidenceMeter(blocks: Confidence.blocks(confidence))
        }
        .font(RingsFont.mono(10, scale: scale))
        .foregroundStyle(Phosphor.phd)
    }
}

/// Pill button: filled (`▶ НАЧАТЬ`) or outlined (`■ ЗАВЕРШИТЬ`).
struct PillButton: View {
    var title: String
    var color: Color
    var filled: Bool
    var action: () -> Void
    @Environment(\.ringScale) private var scale

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(RingsFont.display(12, scale: scale))
                .tracking(2 * scale)
                .frame(maxWidth: .infinity)
                .frame(height: 32 * scale)
                .foregroundStyle(filled ? Phosphor.ink : color)
                .background {
                    if filled {
                        Capsule().fill(color).glow(color, radius: 12)
                    } else {
                        Capsule().strokeBorder(color, lineWidth: 1)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }
}

/// style-active="transform:scale(.97)"
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}
