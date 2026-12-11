import SwiftUI

/// Code-drawn brand mark — matches the dark-tile PNG brand asset.
/// Dark tile is the primary mark everywhere. Orange appears only as the guard dot.
/// Drawn in code so it needs no asset import.
struct KatanaMark: View {
    var size: CGFloat = 36
    var variant: Variant = .dark
    enum Variant { case brand, dark }

    private var tile: Color {
        switch variant {
        case .brand: return Color.brandOrange
        case .dark: return Color(white: 0.13)
        }
    }
    private var guardColor: Color {
        switch variant {
        case .brand: return Color(white: 0.13)
        case .dark: return Color.brandOrange
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(tile)
            // Horizontal katana, then rotated to diagonal top-left → bottom-right.
            HStack(spacing: 0) {
                // Blade: pointed tip + body.
                HStack(spacing: 0) {
                    // Tip.
                    Triangle()
                        .fill(Color.white)
                        .frame(width: size * 0.10, height: size * 0.16)
                    Capsule()
                        .fill(Color.white)
                        .frame(width: size * 0.38, height: size * 0.16)
                }
                // Guard.
                Circle()
                    .fill(guardColor)
                    .frame(width: size * 0.26, height: size * 0.26)
                // Handle.
                RoundedRectangle(cornerRadius: size * 0.03)
                    .fill(Color(white: 0.10))
                    .frame(width: size * 0.28, height: size * 0.14)
            }
            .rotationEffect(.degrees(45))
        }
        .frame(width: size, height: size)
        .accessibilityLabel("KatanaWorkbench logo")
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct KatanaLogoLockup: View {
    var size: CGFloat = 36
    var body: some View {
        HStack(spacing: 10) {
            KatanaMark(size: size, variant: .dark)
            VStack(alignment: .leading, spacing: 1) {
                Text("KatanaWorkbench").font(.system(size: size * 0.42, weight: .bold)).lineLimit(1)
                Text("Load it. Keep it. Play it.").font(.system(size: size * 0.24)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

struct AppTitleLockup: View {
    var size: CGFloat = 24

    var body: some View {
        HStack(spacing: 8) {
            KatanaMark(size: size, variant: .brand)
            Text("KatanaWorkbench")
                .font(.system(size: size * 0.62, weight: .semibold))
                .lineLimit(1)
            Text(Release.ticker)
                .font(.system(size: size * 0.42, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("KatanaWorkbench \(Release.ticker)")
    }
}
