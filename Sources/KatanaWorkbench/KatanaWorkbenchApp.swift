import SwiftUI
import AppKit

enum Release {
    static let version = "1.21"
    static var ticker: String { "v" + version }
    static var windowTitle: String { "Katana Workbench " + ticker }
}

@main
struct KatanaWorkbenchApp: App {
    @StateObject private var library = LibraryStore(originCatalog: LibraryStore.defaultOriginCatalog)
    @StateObject private var connection = AmpConnection()

    var body: some Scene {
        WindowGroup(Release.windowTitle) {
            ContentView(library: library, connection: connection)
                .frame(minWidth: 860, minHeight: 560)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import Liveset…") { library.showImportPanel() }
                    .keyboardShortcut("o")
            }
        }
    }
}
