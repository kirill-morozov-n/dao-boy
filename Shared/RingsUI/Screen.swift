import SwiftUI

/// The phosphor CRT screen: radial gradient, glass glare, optional scanlines (prototype screen box).
struct PhosphorBackground: View {
    var body: some View {
        // CSS: radial-gradient(ellipse at 50% 40%, var(--phbg) 0%, #050705 100%) — farthest-corner ellipse
        EllipticalGradient(colors: [Phosphor.phbg, Phosphor.screenEdge],
                           center: UnitPoint(x: 0.5, y: 0.4),
                           startRadiusFraction: 0, endRadiusFraction: 0.781)
            .ignoresSafeArea()
    }
}

/// linear-gradient(160deg, rgba(255,255,255,.06) 0%, rgba(255,255,255,.01) 32%, transparent 33%)
struct GlassGlare: View {
    var body: some View {
        LinearGradient(stops: [
            .init(color: .white.opacity(0.06), location: 0),
            .init(color: .white.opacity(0.01), location: 0.32),
            .init(color: .clear, location: 0.33),
        ], startPoint: UnitPoint(x: 0.329, y: 0.03), endPoint: UnitPoint(x: 0.671, y: 0.97))
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

/// repeating-linear-gradient(0deg, rgba(0,0,0,.32) 0 1px, transparent 1px 3px)
struct Scanlines: View {
    var opacity: Double = 0.32

    var body: some View {
        Canvas { context, size in
            var path = Path()
            var y: CGFloat = 0
            while y < size.height {
                path.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
                y += 3
            }
            context.fill(path, with: .color(.black.opacity(opacity)))
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

/// Inner vignette: box-shadow inset 0 0 28px rgba(0,0,0,.95).
/// A band just *outside* the edge, blurred inwards — dark at the very edge, gone ~28 px in.
struct Vignette: View {
    var radius: CGFloat = 28

    var body: some View {
        Rectangle()
            .strokeBorder(Color.black.opacity(0.95), lineWidth: radius)
            .padding(-radius)
            .blur(radius: radius / 3)
            .allowsHitTesting(false)
            .ignoresSafeArea()
    }
}

/// Wraps content into the phosphor screen with all overlays.
struct PhosphorScreen<Content: View>: View {
    @Environment(\.scanlinesEnabled) private var scanlines
    var vignette = true
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            PhosphorBackground()
            content
            GlassGlare()
            if vignette { Vignette() }
            if scanlines { Scanlines() }
        }
        .foregroundStyle(Phosphor.ph)
    }
}
