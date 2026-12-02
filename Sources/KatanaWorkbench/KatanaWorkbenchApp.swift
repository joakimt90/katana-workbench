import SwiftUI
import AppKit

@main
struct KatanaWorkbenchApp: App {
    @StateObject private var library = LibraryStore()

    var body: some Scene {
        WindowGroup("Katana Workbench") {
            ContentView(library: library)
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
