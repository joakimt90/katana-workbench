import SwiftUI

struct AboutView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 6) {
            TitleImage(asset: colorScheme == .dark ? .cDark : .dWordmark)
                .frame(width: 200)
            Text("KatanaWorkbench").font(.headline).padding(.top, 4)
            Text(Release.ticker).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(width: 320)
    }
}

/// Takes the place of the built-in About box, which cannot show the title image.
struct AboutCommand: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("About KatanaWorkbench") { openWindow(id: "about") }
    }
}
