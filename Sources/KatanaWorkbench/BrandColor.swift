import SwiftUI

/// The brand orange from the title art (#FF6A00): primary, active and connected states only.
extension Color {
    static let brandOrange = Color(red: 1.0, green: 106.0 / 255.0, blue: 0.0)

    /// RGB convenience, e.g. `Color(hex: 0xFF6A00)`.
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
