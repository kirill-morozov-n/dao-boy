import RingsCore
import SwiftUI

/// Evening stretching: a checklist. A ticked exercise is one second longer from the next time on.
struct StretchScreen: View {
    @ObservedObject var model: StretchModel
    @Environment(\.ringColors) private var colors

    var body: some View {
        let done = model.doneToday
        let total = model.exercises.count
        PhoneScreen {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BackBar(title: "РАСТЯЖКА", color: colors.energy) { EmptyView() }
                    Panel {
                        HStack(spacing: 12) {
                            Perk(.stretch, size: 110).foregroundStyle(colors.energy).glow(colors.energy, radius: 5)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(done)/\(total)")
                                    .font(RingsFont.mono(56))
                                    .foregroundStyle(colors.energy)
                                    .glow(colors.energy, radius: 10)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.5)
                                Text(done == total ? "всё сделано" : "сделано сегодня")
                                    .font(RingsFont.mono(14))
                                    .foregroundStyle(Phosphor.phd)
                                SegmentBar(percent: Double(done) / Double(max(total, 1)) * 100, color: colors.energy)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Сделано сегодня \(done) из \(total)")
                    }
                    Panel(title: "УПРАЖНЕНИЯ") {
                        VStack(spacing: 4) {
                            ForEach(Array(model.exercises.enumerated()), id: \.element.id) { index, exercise in
                                row(index + 1, exercise)
                            }
                        }
                    }
                    Note(text: "Отметьте упражнение, когда сделали. В следующий раз оно станет длиннее на 1 сек (полотенце — на 1 раз). Отметку можно снять — прибавка вернётся. Завтра список снова пустой.")
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
        .navigationBarHidden(true)
    }

    private func row(_ number: Int, _ exercise: StretchExercise) -> some View {
        let doneAmount = model.log.doneAmount(exercise.id, now: Date())
        let amount = exercise.amount(doneAmount ?? model.log.target(exercise.id))
        return Button {
            model.toggle(exercise.id)
        } label: {
            HStack(spacing: 12) {
                StretchArt(exercise: exercise.id, size: 64)
                    .foregroundStyle(colors.energy)
                    .opacity(doneAmount == nil ? 1 : 0.45)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(number). \(exercise.title)")
                        .font(RingsFont.mono(16))
                        .foregroundStyle(doneAmount == nil ? colors.energy : Phosphor.phd)
                        .multilineTextAlignment(.leading)
                    Text(doneAmount == nil ? amount : "\(amount) · дальше \(exercise.amount(model.log.target(exercise.id)))")
                        .font(RingsFont.mono(13))
                        .foregroundStyle(doneAmount == nil ? Phosphor.ph : Phosphor.phd)
                }
                Spacer(minLength: 4)
                Text(doneAmount == nil ? " " : "\u{2713}")
                    .font(RingsFont.mono(22))
                    .foregroundStyle(Phosphor.ink)
                    .frame(width: 40, height: 40)
                    .background(doneAmount == nil ? .clear : colors.energy, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(colors.energy.opacity(0.8), lineWidth: 1))
            }
            .frame(minHeight: 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel("\(exercise.title), \(amount)")
        .accessibilityValue(doneAmount == nil ? "не сделано" : "сделано")
    }
}
