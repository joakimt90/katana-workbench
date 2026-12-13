import SwiftUI

struct SettingsView: View {
    @AppStorage(AppThemeColor.defaultsKey) private var themeRaw: String = AppThemeColor.orange.rawValue
    private var selected: AppThemeColor { AppThemeColor(rawValue: themeRaw) ?? .orange }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Settings").font(.largeTitle.bold())
                    Text("Theme colour, and what it changes.").font(.callout).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Theme colour").font(.headline)
                    Text("Changes the accent everywhere orange is used — sidebar selection, primary buttons, the connected dot, progress, and effect buttons. Destructive actions stay red. Saved immediately, survives restart.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 10)], spacing: 10) {
                        ForEach(AppThemeColor.allCases) { theme in
                            ThemeSwatch(theme: theme, isSelected: theme == selected) { themeRaw = theme.rawValue }
                        }
                    }
                    HStack(spacing: 8) {
                        Text("Preview:").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Button("Primary button") {}.buttonStyle(.borderedProminent).tint(Color.brandOrange)
                        Text("Sidebar selection").font(.callout).foregroundStyle(Color.brandOrange).padding(.horizontal, 8).padding(.vertical, 4).background(Color.brandOrange.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
                        Circle().fill(Color.brandOrange).frame(width: 8, height: 8)
                        Text("Connected").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if selected != .orange {
                            Button("Reset to Orange") { themeRaw = AppThemeColor.orange.rawValue }.buttonStyle(.bordered)
                        }
                    }
                    Text("Current: \(selected.rawValue) \(selected.hexLabel)").font(.caption).foregroundStyle(.secondary)
                }
                .padding(14).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 6) {
                    Text("Workbench").font(.headline)
                    Text("Workbench saves names and effects only when you press Confirm & Next, Needs work, or Skip. Drafts stay available while this window is open. The .tsl file is never rewritten — your rename is stored as an override in library.json.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(.vertical, 4)
        }
    }
}

private struct ThemeSwatch: View {
    var theme: AppThemeColor
    var isSelected: Bool
    var onTap: () -> Void
    private var labelWeight: Font.Weight { isSelected ? .semibold : .regular }
    private var backgroundColor: Color { isSelected ? theme.color.opacity(0.14) : Color.primary.opacity(0.04) }
    private var borderColor: Color { isSelected ? theme.color : Color.clear }
    private var traits: AccessibilityTraits { isSelected ? [.isButton, .isSelected] : [.isButton] }
    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(theme.color).frame(width: 36, height: 36)
                    if isSelected { Image(systemName: "checkmark").font(.callout.bold()).foregroundStyle(.white) }
                }
                Text(theme.rawValue).font(.callout.weight(labelWeight))
                Text(theme.hexLabel).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(backgroundColor, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(borderColor, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(theme.rawValue) theme")
        .accessibilityAddTraits(traits)
    }
}
