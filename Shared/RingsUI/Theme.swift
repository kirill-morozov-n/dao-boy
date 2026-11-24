import SwiftUI
import RingsCore

/// Colours from the prototype («Часы Кольца»), converted from oklch to Display P3.
enum Phosphor {
    /// --ph  oklch(0.9 0.2 150)
    static let ph = Color(.displayP3, red: 0.577, green: 0.9984, blue: 0.6215)
    /// --phd oklch(0.64 0.14 150)
    static let phd = Color(.displayP3, red: 0.3615, green: 0.6317, blue: 0.3895)
    /// --phbg oklch(0.17 0.04 150)
    static let phbg = Color(.displayP3, red: 0.0233, green: 0.077, blue: 0.0283)
    /// --dim oklch(0.27 0.05 150)
    static let dim = Color(.displayP3, red: 0.0984, green: 0.1747, blue: 0.1051)
    /// #050705 — outer edge of the screen gradient
    static let screenEdge = Color(red: 5 / 255, green: 7 / 255, blue: 5 / 255)
    /// #071008 — ring tick separators
    static let tick = Color(red: 7 / 255, green: 16 / 255, blue: 8 / 255)
    /// #061010 — text on filled buttons
    static let ink = Color(red: 6 / 255, green: 16 / 255, blue: 16 / 255)
    /// oklch(0.82 0.03 95) — captions outside the screen (iPhone chrome)
    static let label = Color(.displayP3, red: 0.80, green: 0.79, blue: 0.70)
}

struct RingColors: Equatable {
    var strain: Color
    var energy: Color
    var mind: Color

    /// «Цветные»: --c1 oklch(0.76 0.19 42), --c2 oklch(0.9 0.2 150), --c3 oklch(0.86 0.11 210)
    static let colored = RingColors(
        strain: Color(.displayP3, red: 0.9995, green: 0.5346, blue: 0.323),
        energy: Phosphor.ph,
        mind: Color(.displayP3, red: 0.5538, green: 0.8865, blue: 0.9636)
    )
    /// «Монохром»: oklch(0.92 0.2 150), (0.78 0.17 150), (0.66 0.14 150)
    static let mono = RingColors(
        strain: Color(.displayP3, red: 0.6029, green: 1.0, blue: 0.6464),
        energy: Color(.displayP3, red: 0.4795, green: 0.824, blue: 0.5151),
        mind: Color(.displayP3, red: 0.3852, green: 0.6564, blue: 0.4125)
    )

    static func of(_ palette: RingPalette) -> RingColors {
        palette == .mono ? .mono : .colored
    }
}

enum RingsFont {
    static let mono = "PTMono-Regular"
    static let display = "RussoOne-Regular"

    /// PT Mono at prototype size × layout scale.
    static func mono(_ size: CGFloat, scale: CGFloat = 1) -> Font {
        .custom(mono, fixedSize: size * scale)
    }

    /// Russo One (buttons, captions).
    static func display(_ size: CGFloat, scale: CGFloat = 1) -> Font {
        .custom(display, fixedSize: size * scale)
    }
}

// MARK: - Environment

private struct RingScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

private struct RingColorsKey: EnvironmentKey {
    static let defaultValue = RingColors.colored
}

private struct ScanlinesKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// Prototype pixels → points. Watch: screen width / 216 (the 45 mm mock).
    var ringScale: CGFloat {
        get { self[RingScaleKey.self] }
        set { self[RingScaleKey.self] = newValue }
    }

    var ringColors: RingColors {
        get { self[RingColorsKey.self] }
        set { self[RingColorsKey.self] = newValue }
    }

    var scanlinesEnabled: Bool {
        get { self[ScanlinesKey.self] }
        set { self[ScanlinesKey.self] = newValue }
    }
}

extension View {
    /// CSS `text-shadow: 0 0 Npx color` / `box-shadow: 0 0 Npx color`.
    func glow(_ color: Color, radius: CGFloat = 5) -> some View {
        shadow(color: color, radius: radius / 2)
    }

    func appearance(_ appearance: Appearance) -> some View {
        environment(\.ringColors, RingColors.of(appearance.palette))
            .environment(\.scanlinesEnabled, appearance.scanlines)
    }
}
