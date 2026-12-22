import SwiftUI

@main
enum Entry {
    static func main() {
        if CommandLine.arguments.contains("--selftest") { exit(selfTest() ? 0 : 1) }
        if CommandLine.arguments.contains("--play") { exit(playTest() ? 0 : 1) }
        KeytoneApp.main()
    }
}

struct KeytoneApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    var body: some Scene {
        MenuBarExtra("Keytone", systemImage: Model.shared.enabled && Model.shared.granted ? "keyboard.fill" : "keyboard") {
            MenuPanel(model: .shared) { delegate.showLibrary() }
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    func applicationDidFinishLaunching(_: Notification) {
        let first = !UserDefaults.standard.bool(forKey: "launched")
        UserDefaults.standard.set(true, forKey: "launched")
        Model.shared.setLoginDefault()
        if first || !Model.shared.granted { showLibrary() }
    }

    // Opening the app again while it runs in the menu bar.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        showLibrary()
        return false
    }

    func showLibrary() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: LibraryView(model: .shared)))
            w.title = "Keytone"
            w.setContentSize(NSSize(width: 820, height: 680))
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
