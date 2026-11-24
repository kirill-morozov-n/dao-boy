import SwiftUI

/// Icons from Phosphor Icons (MIT, phosphoricons.com), shipped as a font (`Shared/Fonts/Phosphor.ttf`) so that they
/// take the phosphor colours and need no asset catalog.
enum Glyph: String {
    case barbell = "\u{e0b6}", lotus = "\u{e6cc}", yinYang = "\u{e92a}", lightning = "\u{e2de}", fire = "\u{e242}"
    case heartbeat = "\u{e2ac}", timer = "\u{e492}", history = "\u{e1a0}", gear = "\u{e270}", chart = "\u{e156}"
    case moon = "\u{e330}", wind = "\u{e5d2}", house = "\u{e2c2}", buildings = "\u{e102}", watch = "\u{e4e6}"
    case heart = "\u{e2a8}", listChecks = "\u{eadc}", calendar = "\u{e10a}", pulse = "\u{e000}", taiChi = "\u{ed5c}"
    case bell = "\u{e0ce}", plugs = "\u{eb5a}", target = "\u{e47c}", hourglass = "\u{e2b2}", warning = "\u{e4e0}"
    case info = "\u{e2ce}", palette = "\u{e6c8}", database = "\u{e1de}", link = "\u{e2e2}", footprints = "\u{ea88}"
    case trophy = "\u{e67e}", notePencil = "\u{e34c}", bed = "\u{e0cc}", brain = "\u{e74e}", eye = "\u{e220}"
    case shieldCheck = "\u{e40c}", moonStars = "\u{e58e}"

    /// The icon that goes with a caption of the app («ПУЛЬСОВЫЕ ЗОНЫ», «ЦИ», «ИСТОРИЯ» …); `nil` when none fits.
    static func matching(_ caption: String) -> Glyph? {
        let text = caption.uppercased()
        if text == "ЦИ" || text.hasPrefix("ЦИ ") { return .yinYang }
        for (key, glyph) in table where text.contains(key) { return glyph }
        return nil
    }

    /// Checked in order: the more specific captions come first.
    private static let table: [(String, Glyph)] = [
        ("1ПМ", .barbell), ("ПРОГРЕСС", .chart), ("ДОСТОВЕРНОСТЬ", .shieldCheck),
        ("В ПОСТЕЛИ", .bed), ("ГЛУБОКИЙ", .moonStars), ("REM", .brain), ("БАЗОВЫЙ", .moon), ("ПРОБУЖДЕНИЯ", .eye),
        ("РЕЖИМ", .listChecks),
        ("РАСТЯЖК", .taiChi), ("МЕДИТАЦ", .lotus), ("ОСОЗНАНН", .lotus),
        ("ИСТОРИ", .history), ("ПОСЛЕДНИЕ", .history),
        ("ЛУЧШИЙ", .trophy), ("ДИНАМИКА", .chart), ("7 ДНЕЙ", .chart),
        ("ПУЛЬС", .heartbeat), ("ВСР", .pulse), ("ПОКАЗАТЕЛИ", .pulse),
        ("ОТДЫХ", .hourglass), ("ДЛИТЕЛЬНОСТЬ", .timer), ("ВРЕМЯ", .timer), ("НАЧАЛО", .timer),
        ("ДЫХАНИ", .wind), ("САМОЧУВСТВИЕ", .heart), ("APPLE HEALTH", .heart),
        ("WHOOP", .link), ("ИСТОЧНИКИ", .plugs),
        ("ПЛАН", .listChecks), ("ТИП", .listChecks), ("УПРАЖНЕНИЯ", .listChecks),
        ("ЦЕЛ", .target), ("ВИД", .palette), ("НАПОМИНАНИЕ", .bell), ("О ПРИЛОЖЕНИИ", .info),
        ("ДАННЫЕ", .database), ("ОТЛАДКА", .warning), ("ПРАВИЛА", .notePencil),
        ("ККАЛ", .fire), ("ШАГИ", .footprints), ("СОН", .moon), ("ЧАСЫ", .watch),
        ("НАГРУЗК", .lightning), ("АКТИВНЫЕ ЗОНЫ", .lightning),
        ("СИЛОВ", .barbell), ("ТРЕНИРОВ", .barbell), ("ПОДХОД", .barbell),
        ("ПРАКТИК", .taiChi), ("СЕГОДНЯ", .calendar), ("НАСТРОЙКИ", .gear),
        ("ЗАЛ", .buildings), ("ДОМ", .house),
    ]
}

struct Icon: View {
    var glyph: Glyph
    var size: CGFloat

    var body: some View {
        Text(glyph.rawValue)
            .font(.custom("Phosphor", fixedSize: size))
            .accessibilityHidden(true)
    }
}

/// The icon for a caption, or nothing when the caption has none.
struct CaptionIcon: View {
    var caption: String
    var size: CGFloat

    var body: some View {
        if let glyph = Glyph.matching(caption) { Icon(glyph: glyph, size: size) }
    }
}

/// Illustrations of the panda in the style of Pip-Boy perks (`Shared/Perks`, loose PNGs: the asset compiler needs a simulator this Mac lacks, drawn by the owner of the app).
/// One colour on transparent: they take the colour of the text around them. Only the app targets carry the files.
enum PerkArt: String {
    case strain, qi, mind, strength, meditation, gym, home, rest, intro, record, progress, history, empty, sleep, settings
    case session, heart, whoop, scroll, breath, hello, health, error, week, stretch
    case workoutDone = "workout-done"

    /// The illustration for a row of the main screen («НАГРУЗКА», «ЦИ» …).
    static func matching(_ caption: String) -> PerkArt? {
        switch caption.uppercased() {
        case "НАГРУЗКА": return .strain
        case "ЦИ": return .qi
        case "ОСОЗНАННОСТЬ": return .mind
        case "СИЛОВАЯ": return .strength
        case "МЕДИТАЦИЯ": return .meditation
        case "РАСТЯЖКА": return .stretch
        default: return nil
        }
    }
}

/// The picture of a stretching exercise (`perk-stretch-<exercise>`); an icon until the picture is drawn.
struct StretchArt: View {
    var exercise: String
    var size: CGFloat

    var body: some View {
        if let image = UIImage(named: "perk-stretch-" + exercise) {
            Image(uiImage: image)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            Icon(glyph: .taiChi, size: size * 0.6).frame(width: size, height: size)
        }
    }
}

struct Perk: View {
    var art: PerkArt
    var size: CGFloat

    init(_ art: PerkArt, size: CGFloat) {
        self.art = art
        self.size = size
    }

    var body: some View {
        // Loose files are not found by `Image(_:)`; `UIImage(named:)` picks the @2x/@3x file itself.
        Image(uiImage: UIImage(named: "perk-" + art.rawValue) ?? UIImage())
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
