import RingsCore
import SwiftUI
import WatchKit

/// Prototype pixels → points: the mock screen is 216 px wide (45 mm).
let watchScale: CGFloat = WKInterfaceDevice.current().screenBounds.width / 216

/// Header text centre ≈ centre of the system time.
let watchHeaderTop: CGFloat = 17

/// Screen frame like the prototype: our own header row («‹ НАГРУЗКА») on the same line as the
/// system clock (which watchOS always draws top-right), content below, CRT overlays on top of everything.
struct WatchScreen<Content: View>: View {
    var title: String
    var titleColor: Color
    var isDetail: Bool
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scanlinesEnabled) private var scanlines

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            content.frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.top, watchHeaderTop)
        .padding(.horizontal, 18 * watchScale)
        .padding(.bottom, 14 * watchScale)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay {
            ZStack {
                GlassGlare()
                if scanlines { Scanlines() }
            }
            .allowsHitTesting(false)
        }
        .background(PhosphorBackground())
        .ignoresSafeArea()
        .foregroundStyle(Phosphor.ph)
        .environment(\.ringScale, watchScale)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .modifier(NavigationBackground())
    }

    private var header: some View {
        Button(action: { if isDetail { dismiss() } }) {
            HStack(spacing: 4 * watchScale) {
                if isDetail { Text("‹") }
                CaptionIcon(caption: title, size: 13 * watchScale)
                Text(title).tracking(1 * watchScale)
            }
                .font(RingsFont.mono(11, scale: watchScale))
                .foregroundStyle(titleColor)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(isDetail)
        .accessibilityLabel(isDetail ? "Назад: \(title)" : title)
        // leave room for the system clock on the right
        .padding(.trailing, 56)
    }
}

/// watchOS 10+: the navigation container paints its own (black) background in the bottom safe area;
/// give it the phosphor gradient so the screen is uniform edge to edge.
private struct NavigationBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(watchOS 10, *) {
            content.containerBackground(for: .navigation) { PhosphorBackground() }
        } else {
            content
        }
    }
}

/// Fits the fixed prototype layout; scrolls on small watches instead of clipping.
struct FitOrScroll<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content.fixedSize(horizontal: false, vertical: true) }
        }
    }
}

struct RingsHomeView: View {
    @ObservedObject var model: WatchModel
    @ObservedObject private var recorder = WorkoutRecorder.shared
    @Environment(\.ringColors) private var colors

    var body: some View {
        WatchScreen(title: "ДАО-БОЙ", titleColor: Phosphor.phd, isDetail: false) {
            FitOrScroll {
                VStack(spacing: 0) {
                    if let state = recorder.state, state.phase == .active {
                        NavigationLink(value: WatchRoute.workout) {
                            HStack {
                                Text("\u{25B6}\u{FE0E} \(state.title)")
                                Spacer()
                                Text("\(state.doneSets)/\(state.totalSets) ›")
                            }
                            .font(RingsFont.mono(11, scale: watchScale))
                            .foregroundStyle(colors.strain)
                            .frame(height: 22 * watchScale)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Идёт тренировка \(state.title)")
                    }
                    RingsHomeContent(metrics: model.metrics)
                }
            }
        }
    }
}

struct StrainDetailView: View {
    @ObservedObject var model: WatchModel
    @Environment(\.ringColors) private var colors

    var body: some View {
        WatchScreen(title: "НАГРУЗКА", titleColor: colors.strain, isDetail: true) {
            FitOrScroll { StrainContent(strain: model.metrics.strain) }
        }
    }
}

struct EnergyDetailView: View {
    @ObservedObject var model: WatchModel
    @Environment(\.ringColors) private var colors

    var body: some View {
        WatchScreen(title: "ЦИ", titleColor: colors.energy, isDetail: true) {
            FitOrScroll { EnergyContent(energy: model.metrics.energy) }
        }
    }
}

struct MindfulnessView: View {
    @ObservedObject var model: WatchModel
    @Environment(\.ringColors) private var colors

    var body: some View {
        WatchScreen(title: "ОСОЗНАННОСТЬ", titleColor: colors.mind, isDetail: true) {
            if model.isRunning {
                FitOrScroll {
                    BreathingContent(elapsed: model.elapsed(at: model.tick)) {
                        Task { await model.finishSession() }
                    }
                    .animation(.linear(duration: 0.1), value: model.tick)
                }
            } else {
                FitOrScroll {
                    MindIdleContent(mind: model.metrics.mindfulness, onStart: { model.startSession() },
                                    timerRoute: .meditation)
                }
            }
        }
    }
}
