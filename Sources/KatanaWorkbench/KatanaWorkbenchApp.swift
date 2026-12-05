import SwiftUI
import AppKit

enum Release {
    static let version = "1.01"
    static var ticker: String { "v " + version }
    static let replacesSystemTitle: Bool = {
        if #available(macOS 15.0, *) { return true }
        return false
    }()
}

@main
struct KatanaWorkbenchApp: App {
    @StateObject private var library = LibraryStore(originCatalog: LibraryStore.defaultOriginCatalog)
    @StateObject private var connection = AmpConnection()

    var body: some Scene {
        WindowGroup("Katana Workbench") {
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
