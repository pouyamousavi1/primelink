import SwiftUI
import AppKit

@main
struct PrimeLinkApplication: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel.shared

    var body: some Scene {
        Window("PrimeLink", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 680, minHeight: 560)
                .task { await model.refresh() }
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open PDF…") { openPanel() }
                    .keyboardShortcut("o")
            }
        }
    }

    private func openPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            model.open(url)
        }
    }
}

/// Handles PDFs dropped on the Dock icon or opened from the Finder.
///
/// `CFBundleDocumentTypes` in Info.plist is necessary but not sufficient —
/// without this delegate the drop is accepted and then silently discarded,
/// because a plain `Window` scene has nothing to route the file to.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { $0.pathExtension.lowercased() == "pdf" }) else { return }
        Task { @MainActor in AppModel.shared.open(url) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

extension AppModel {
    @MainActor static let shared = AppModel()
}
