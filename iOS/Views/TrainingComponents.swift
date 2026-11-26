import RingsCore
import SwiftUI

/// Capsule switch between a few labelled choices (same look as ДЕНЬ | НЕДЕЛЯ).
struct ChoiceToggle<Value: Hashable>: View {
    var choices: [(value: Value, label: String)]
    @Binding var selection: Value
    var color: Color

    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.value) { choice in
                Button { selection = choice.value } label: {
                    Text(choice.label)
                        .font(RingsFont.display(12))
                        .tracking(2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .foregroundStyle(selection == choice.value ? Phosphor.ink : color)
                        .background(selection == choice.value ? color : .clear)
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(selection == choice.value ? .isSelected : [])
            }
        }
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(color, lineWidth: 1))
    }
}

/// Outlined rounded button used for small actions inside panels.
struct BoxButton: View {
    var title: String
    var color: Color
    var filled = false
    var height: CGFloat = 36
    var fontSize: CGFloat = 14
    /// Horizontal inset of the title; narrow buttons in a row pass less.
    var padding: CGFloat = 10
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(RingsFont.mono(fontSize))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, padding)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .foregroundStyle(filled ? Phosphor.ink : color)
                .background(filled ? color : .clear, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(color.opacity(0.7), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
    }
}

/// «−» / «+» square beside a value — the panel-styled stand-in for the grey system Stepper.
struct StepButton: View {
    var title: String
    var color: Color
    var enabled = true
    var action: () -> Void

    var body: some View {
        BoxButton(title: title, color: color, height: 44, fontSize: 20, padding: 0, action: action)
            .frame(width: 44)
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.35)
    }
}

/// «Подпись   [−] значение [+]»: a Stepper drawn like the rest of the panel. The unit goes in the label
/// («Длительность, мин»), so the value box stays one width.
struct ValueStepper<Value: Strideable>: View {
    var label: String
    var text: String
    @Binding var value: Value
    var range: ClosedRange<Value>
    var step: Value.Stride
    var color: Color

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(RingsFont.mono(15))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            StepButton(title: "−", color: color, enabled: value > range.lowerBound) { change(by: -step) }
            Text(text)
                .font(RingsFont.mono(20))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 72, height: 44)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(color.opacity(0.7), lineWidth: 1))
            StepButton(title: "+", color: color, enabled: value < range.upperBound) { change(by: step) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(text)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: change(by: step)
            case .decrement: change(by: -step)
            @unknown default: break
            }
        }
    }

    private func change(by delta: Value.Stride) {
        value = min(max(value.advanced(by: delta), range.lowerBound), range.upperBound)
    }
}

/// One set: number, what to do (tap to change), tick.
struct SetRowView: View {
    var index: Int
    var set: LoggedSet
    var exercise: LoggedExercise
    var color: Color
    var onEdit: () -> Void
    var onToggle: () -> Void

    private var valueText: String {
        let text = TrainingText.set(set, in: exercise)
        if text != "—" {
            // A lone weight still needs its reps: «50 кг × ?»
            if exercise.measure == .reps, set.reps == nil { return text + " × ?" }
            return exercise.measure == .reps && set.weight == nil ? text + " повт" : text
        }
        return exercise.measure == .seconds ? "? с" : (exercise.load == .weighted ? "? кг × ?" : "? повт")
    }

    var body: some View {
        HStack(spacing: 10) {
            Text("\(index + 1)")
                .foregroundStyle(Phosphor.phd)
                .frame(width: 18, alignment: .leading)
            Button(action: onEdit) {
                Text(valueText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .foregroundStyle(set.done ? Phosphor.phd : color)
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Phosphor.phd.opacity(0.6), lineWidth: 1))
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Подход \(index + 1): \(valueText). Изменить")
            Button(action: onToggle) {
                Text(set.done ? "✓" : "")
                    .frame(width: 52, height: 44)
                    .foregroundStyle(Phosphor.ink)
                    .background(set.done ? color : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(color, lineWidth: set.done ? 0 : 1.5))
                    .glow(set.done ? color : .clear, radius: 8)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(set.done ? "Подход \(index + 1) выполнен" : "Отметить подход \(index + 1)")
            .accessibilityAddTraits(set.done ? .isSelected : [])
        }
        .font(RingsFont.mono(17))
    }
}

/// `−  value  +` with a caption; the buttons are large enough for the gym.
struct StepField: View {
    var caption: String
    var value: String
    var color: Color
    var onMinus: () -> Void
    var onPlus: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(caption).font(RingsFont.mono(12)).tracking(1.5).foregroundStyle(Phosphor.phd)
            HStack(spacing: 10) {
                stepButton("−", action: onMinus).accessibilityLabel("\(caption): меньше")
                Text(value)
                    .font(RingsFont.mono(26))
                    .foregroundStyle(color)
                    .glow(color, radius: 6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                stepButton("+", action: onPlus).accessibilityLabel("\(caption): больше")
            }
        }
    }

    private func stepButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(RingsFont.mono(26))
                .frame(width: 64, height: 52)
                .foregroundStyle(color)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color.opacity(0.7), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
    }
}

/// Line with dots over time: estimated 1RM (or best reps / seconds) per session.
struct ProgressChart: View {
    var points: [TrainingProgress.Point]
    var color: Color
    var height: CGFloat = 140

    var body: some View {
        let values = points.map(\.value)
        let low = values.min() ?? 0, high = values.max() ?? 1
        let span = max(high - low, max(high * 0.05, 1))
        GeometryReader { geo in
            let inset: CGFloat = 6
            let width = geo.size.width - inset * 2, heightInside = geo.size.height - inset * 2
            let position: (Int) -> CGPoint = { index in
                let x = points.count > 1 ? CGFloat(index) / CGFloat(points.count - 1) : 0.5
                let y = 1 - CGFloat((values[index] - low) / span)
                return CGPoint(x: inset + x * width, y: inset + y * heightInside)
            }
            ZStack {
                ForEach(0..<4, id: \.self) { line in
                    Path { path in
                        let y = inset + heightInside * CGFloat(line) / 3
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                    .stroke(Phosphor.dim, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                if points.count > 1 {
                    Path { path in
                        path.move(to: position(0))
                        for index in 1..<points.count { path.addLine(to: position(index)) }
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                    .glow(color, radius: 6)
                }
                ForEach(points.indices, id: \.self) { index in
                    Rectangle()
                        .fill(index == points.count - 1 ? color : Phosphor.phd)
                        .frame(width: 7, height: 7)
                        .position(position(index))
                }
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("График: " + values.map { TrainingText.weight(($0 * 10).rounded() / 10) }.joined(separator: ", "))
    }
}

extension TrainingSession {
    /// «ПН · 23 НОЯ»
    var dateTitle: String { "\(Display.weekday(startedAt)) · \(Display.dayMonth(startedAt))" }

    var healthLabel: String {
        switch health {
        case .savedByWatch: return "В ЗДОРОВЬЕ · ЧАСЫ"
        case .savedByPhone: return "В ЗДОРОВЬЕ · IPHONE"
        case .awaitingWatch: return "ЖДЁТ ЗАПИСЬ С ЧАСОВ"
        case .failed: return "НЕ ЗАПИСАНО В ЗДОРОВЬЕ"
        case .none: return "ЗАПИСЫВАЕТСЯ…"
        }
    }
}

extension LoggedExercise {
    /// What a number in the log means for this exercise: «≈1ПМ, кг», «повторы», «секунды».
    var progressUnit: String {
        if load == .weighted && measure == .reps { return "≈1ПМ, КГ" }
        return measure == .seconds ? "СЕКУНДЫ" : "ПОВТОРЫ"
    }
}
