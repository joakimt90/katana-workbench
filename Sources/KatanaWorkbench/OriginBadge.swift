import SwiftUI

struct OriginBadge: View {
    let origin: ToneOrigin
    let note: String?
    init(origin: ToneOrigin, note: String? = nil) {
        self.origin = origin
        self.note = note
    }
    private var tint: Color {
        switch origin {
        case .recovered: return .green
        case .draft: return .brandOrange
        }
    }
    private var helpText: String {
        if let note, !note.isEmpty { return "\(origin.note)\n\(note)" }
        return origin.note
    }
    var body: some View {
        Text(origin.badge)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(tint.opacity(0.14), in: Capsule())
            .foregroundStyle(tint)
            .help(helpText)
            .accessibilityLabel(origin.badge)
    }
}

extension ToneCategory {
    // Owner-approved palette (6 Dec 2026), pinned by CategoryPaletteTests. Do not invent new values.
    var tint: Color {
        switch self {
        case .metal: return Color(hex: 0x58595B)
        case .distortion: return Color(hex: 0xFF2D55)
        case .overdrive: return Color(hex: 0xFFCC00)
        case .fuzz: return Color(hex: 0xAF52DE)
        case .clean: return Color(hex: 0x28CD41)
        case .ambient: return Color(hex: 0x8E8E93)
        case .delay: return Color(hex: 0x7D53C6)
        case .reverb: return Color(hex: 0xA2845E)
        case .modulation: return Color(hex: 0xA7C94F)
        case .synth: return Color(hex: 0xC7A0F5)
        case .octave: return Color(hex: 0xFF9EBD)
        case .uncategorized: return Color.secondary
        }
    }
}
