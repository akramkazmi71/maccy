import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var clipboardManager: ClipboardManager!
    private var menuController: MenuController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let configured = UserDefaults.standard.integer(forKey: "historyLimit")
        let limit = configured > 0 ? configured : 100

        clipboardManager = ClipboardManager(historyLimit: limit)
        menuController = MenuController(clipboardManager: clipboardManager)
        clipboardManager.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        clipboardManager?.stop()
    }
}
