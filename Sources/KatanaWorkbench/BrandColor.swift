import SwiftUI

/// Theme colour. Stored in UserDefaults so it survives restart.
/// `Color.brandOrange` reads this, so every orange spot in the app follows the setting.
/// Destructive red stays red — it is not part of the theme.
enum AppThemeColor: String, CaseIterable, Codable, Identifiable {
    case orange = "Orange"
    case amber = "Amber"
    case green = "Green"
    case teal = "Teal"
    case blue = "Blue"
    case purple = "Purple"
    case pink = "Pink"
    var id: String { rawValue }
    var color: Color {
        switch self {
        case .orange: return Color(red: 1.0, green: 106.0/255.0, blue: 0.0)
        case .amber: return Color(hex: 0xFFB300)
        case .green: return Color(hex: 0x34C759)
        case .teal: return Color(hex: 0x00B8A9)
        case .blue: return Color(hex: 0x0A84FF)
        case .purple: return Color(hex: 0xBF5AF2)
        case .pink: return Color(hex: 0xFF375F)
        }
    }
    var hexLabel: String {
        switch self {
        case .orange: return "#FF6A00"
        case .amber: return "#FFB300"
        case .green: return "#34C759"
        case .teal: return "#00B8A9"
        case .blue: return "#0A84FF"
        case .purple: return "#BF5AF2"
        case .pink: return "#FF375F"
        }
    }
    static let defaultsKey = "KatanaWorkbench.themeColor"
    static var current: AppThemeColor {
        get {
            let raw = UserDefaults.standard.string(forKey: defaultsKey) ?? AppThemeColor.orange.rawValue
            return AppThemeColor(rawValue: raw) ?? .orange
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }
}

extension Color {
    /// The current theme accent. Was hard-coded orange (#FF6A00) — now follows Settings.
    /// Use this everywhere for primary / active / connected. Never for destructive.
    static var brandOrange: Color { AppThemeColor.current.color }
    static var themeAccent: Color { AppThemeColor.current.color }
    /// RGB convenience, e.g. `Color(hex: 0xFF6A00)`.
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
