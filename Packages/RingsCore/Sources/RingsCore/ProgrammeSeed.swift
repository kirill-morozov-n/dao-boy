import Foundation

public extension Programme {
    /// The programme as written by the user: three days, each for the gym and for home.
    static let seed: Programme = {
        typealias Row = (id: String, name: String, sets: Int, min: Int, max: Int, measure: SetMeasure, load: LoadKind, side: SideWord?)

        func row(_ id: String, _ name: String, _ sets: Int, _ min: Int, _ max: Int,
                 measure: SetMeasure = .reps, load: LoadKind = .weighted, side: SideWord? = nil) -> Row {
            (id, name, sets, min, max, measure, load, side)
        }

        let table: [(TrainingDay, TrainingLocation, [Row])] = [
            (.a, .gym, [
                row("leg-press", "Жим ногами", 3, 8, 12),
                row("machine-chest-press", "Жим от груди в тренажёре", 3, 6, 10),
                row("supported-row", "Горизонтальная тяга с упором", 3, 8, 12),
                row("seated-leg-curl", "Сгибание ног сидя", 2, 10, 15),
                row("lateral-raise", "Подъём гантелей в стороны", 2, 12, 20),
                row("calf-raise", "Подъём на носки", 2, 10, 15),
                row("pallof-press", "Pallof press", 2, 10, 12, side: .side),
            ]),
            (.a, .home, [
                row("bulgarian-split-squat", "Болгарские сплит-приседания с гантелями", 3, 8, 15, side: .leg),
                row("push-up", "Отжимания", 3, 8, 20, load: .bodyweight),
                row("one-arm-row-chair", "Тяга гантели одной рукой с упором в стул", 3, 10, 15, side: .arm),
                row("towel-leg-curl-lying", "Сгибание ног лёжа на полотенце", 2, 8, 15, load: .bodyweight),
                row("one-arm-lateral-raise", "Подъём гантели в стороны одной рукой", 2, 12, 20, side: .arm),
                row("single-leg-calf-raise-step", "Подъём на носок одной ногой со ступеньки", 2, 10, 20, load: .bodyweight, side: .leg),
                row("side-plank", "Боковая планка", 2, 20, 45, measure: .seconds, load: .bodyweight, side: .side),
            ]),
            (.b, .gym, [
                row("hack-squat", "Гакк-приседания", 2, 8, 12),
                row("dumbbell-rdl", "Румынская тяга с гантелями", 2, 8, 10),
                row("lat-pulldown", "Тяга верхнего блока", 3, 8, 12),
                row("machine-overhead-press", "Жим над головой в тренажёре", 2, 8, 12),
                row("pec-deck", "Сведение рук (pec deck)", 2, 10, 15),
                row("reverse-pec-deck", "Обратная бабочка", 2, 12, 20),
                row("suitcase-carry", "Перенос гантели в одной руке", 2, 30, 45, measure: .seconds, side: .side),
            ]),
            (.b, .home, [
                row("goblet-squat", "Гоблет-присед", 2, 10, 20),
                row("single-leg-rdl", "Румынская тяга на одной ноге", 2, 8, 12, side: .leg),
                row("one-arm-row-hip", "Тяга гантели одной рукой к бедру", 3, 12, 20, side: .arm),
                row("dumbbell-pullover", "Пуловер с гантелью поперёк дивана", 2, 12, 15),
                row("seated-dumbbell-press", "Жим гантелей над головой сидя", 2, 10, 15),
                row("floor-fly", "Разведение гантелей лёжа на полу", 2, 12, 20),
                row("bent-over-reverse-fly", "Обратные разведения в наклоне", 2, 12, 20),
                row("suitcase-carry-home", "Перенос гантели по квартире", 2, 30, 45, measure: .seconds, side: .side),
            ]),
            (.c, .gym, [
                row("reverse-lunge-or-single-leg-press", "Обратные выпады / односторонний жим ногами", 3, 8, 12, side: .side),
                row("hip-thrust", "Ягодичный мост / hip thrust", 2, 8, 12),
                row("incline-machine-press", "Наклонный жим в тренажёре", 3, 8, 12),
                row("row-other-grip", "Горизонтальная тяга другим хватом", 3, 8, 12),
                row("machine-leg-curl", "Сгибание ног в тренажёре", 2, 10, 15),
                row("biceps", "Бицепс", 2, 10, 15),
                row("cable-triceps", "Трицепс на блоке", 2, 10, 15),
                row("calf-raise", "Подъём на носки", 2, 10, 15),
            ]),
            (.c, .home, [
                row("reverse-lunge-or-step-up", "Обратные выпады или зашагивания на стул с гантелями", 3, 8, 15, side: .leg),
                row("single-leg-glute-bridge", "Ягодичный мост на одной ноге, спина на диване", 2, 10, 15, load: .bodyweight, side: .leg),
                row("feet-elevated-push-up", "Отжимания с ногами на стуле", 3, 8, 15, load: .bodyweight),
                row("bent-over-row", "Тяга двух гантелей в наклоне", 3, 12, 20),
                row("towel-leg-curl", "Сгибание ног на полотенце", 2, 8, 15, load: .bodyweight),
                row("dumbbell-curl", "Подъём гантелей на бицепс", 2, 10, 15),
                row("overhead-triceps-extension", "Французский жим гантели из-за головы", 2, 10, 15),
                row("single-leg-calf-raise", "Подъём на носок одной ногой", 2, 10, 20, load: .bodyweight, side: .leg),
            ]),
        ]

        var exercises: [Exercise] = []
        var variants: [ProgrammeVariant] = []
        for (day, location, rows) in table {
            var slots: [ExerciseSlot] = []
            for (index, r) in rows.enumerated() {
                if !exercises.contains(where: { $0.id == r.id }) {
                    exercises.append(Exercise(id: r.id, name: r.name, measure: r.measure, load: r.load, perSide: r.side))
                }
                slots.append(ExerciseSlot(id: "\(day.rawValue).\(location.rawValue).\(index + 1)", exerciseId: r.id,
                                          sets: r.sets, min: r.min, max: r.max))
            }
            variants.append(ProgrammeVariant(day: day, location: location, slots: slots))
        }
        return Programme(exercises: exercises, variants: variants)
    }()
}
