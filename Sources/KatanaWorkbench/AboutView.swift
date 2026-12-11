import SwiftUI
import AppKit

struct AboutView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 6) {
            KatanaMark(size: 64, variant: .dark)
            TitleImage(asset: colorScheme == .dark ? .cDark : .dWordmark)
                .frame(width: 200)
            Text(Release.ticker).font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 4)
            Text("Unofficial community tool · Not affiliated with BOSS / Roland")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("Temporary vs Permanent: Load tries it, Save overwrites it.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(width: 320)
        .background(NotRestorable())
    }
}

/// Stops macOS from reopening the About window at the next launch.
private struct NotRestorable: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Anchor() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.isRestorable = false
        }
    }
}

/// Takes the place of the built-in About box, which cannot show the title image.
struct AboutCommand: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("About KatanaWorkbench") { openWindow(id: "about") }
    }
}
