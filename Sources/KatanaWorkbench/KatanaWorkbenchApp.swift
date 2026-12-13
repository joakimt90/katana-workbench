import SwiftUI
import AppKit

enum Release {
    static let version = "1.5.0"
    static var ticker: String { "v" + version }
    static var windowTitle: String { "KatanaWorkbench " + ticker }
}

@main
struct KatanaWorkbenchApp: App {
    @StateObject private var library: LibraryStore
    @StateObject private var connection: AmpConnection
    private let screenshotDemo: Bool
    init() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let fixtureFolder = arguments.firstIndex(of: "--screenshot-library").flatMap { index in
            arguments.indices.contains(index + 1) ? URL(fileURLWithPath: arguments[index + 1], isDirectory: true) : nil
        }
        #else
        let fixtureFolder: URL? = nil
        #endif
        screenshotDemo = fixtureFolder != nil
        _library = StateObject(wrappedValue: LibraryStore(folder: fixtureFolder, originCatalog: fixtureFolder == nil ? LibraryStore.defaultOriginCatalog : nil))
        _connection = StateObject(wrappedValue: AmpConnection(backupFolder: fixtureFolder?.appendingPathComponent("Backups")))
    }
    // Observes theme so .tint updates when Settings changes it.
    @AppStorage(AppThemeColor.defaultsKey) private var themeRaw: String = AppThemeColor.orange.rawValue
    var body: some Scene {
        WindowGroup(Release.windowTitle) {
            ContentView(library: library, screenshotDemo: screenshotDemo, connection: connection)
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
        .defaultSize(width: 360, height: 240)
        .windowResizability(.contentSize)
        .commandsRemoved()
    }
}
