import SwiftUI
import AppKit

enum Release {
    static let version = "1.4.1"
    static var ticker: String { "v" + version }
    static var windowTitle: String { "KatanaWorkbench " + ticker }
}

@main
struct KatanaWorkbenchApp: App {
    @StateObject private var library = LibraryStore(originCatalog: LibraryStore.defaultOriginCatalog)
    @StateObject private var connection = AmpConnection()
    // Observes theme so .tint updates when Settings changes it.
    @AppStorage(AppThemeColor.defaultsKey) private var themeRaw: String = AppThemeColor.orange.rawValue
    var body: some Scene {
        WindowGroup(Release.windowTitle) {
            ContentView(library: library, connection: connection)
                .frame(minWidth: 860, minHeight: 560)
                .tint(Color.brandOrange)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import Liveset…") { library.showImportPanel() }
                    .keyboardShortcut("o")
            }
            CommandGroup(replacing: .appInfo) {
                AboutCommand()
            }
        }
        Window("About KatanaWorkbench", id: "about") {
            AboutView()
        }
        .defaultSize(width: 320, height: 240)
        .windowResizability(.contentSize)
        .commandsRemoved()
    }
}
