import Cocoa

extension Notification.Name {
    static let clipboardHistoryDidChange = Notification.Name("clipboardHistoryDidChange")
}

final class ClipboardManager {
    private let pasteboard = NSPasteboard.general
    private var lastChangeCount: Int
    private var timer: Timer?
    private let storeURL: URL?

    // Drop pasteboard images larger than this. Prevents a single huge
    // screenshot from blowing up memory.
    private let imageSizeLimit = 10 * 1024 * 1024  // 10 MB

    let historyLimit: Int
    private(set) var history: [ClipboardEntry] = []

    init(historyLimit: Int) {
        self.historyLimit = historyLimit
        self.lastChangeCount = NSPasteboard.general.changeCount
        self.storeURL = ClipboardManager.prepareStoreURL()
        loadHistory()
    }

    func start() {
        timer?.invalidate()
        let t = Timer(timeInterval: 0.5,
                      target: self,
                      selector: #selector(poll),
                      userInfo: nil,
                      repeats: true)
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    @objc private func poll() {
        let cc = pasteboard.changeCount
        if cc == lastChangeCount { return }
        lastChangeCount = cc

        let types = pasteboard.types ?? []

        // Prefer text — most "Copy" actions intend the textual representation.
        if types.contains(.string),
           let str = pasteboard.string(forType: .string),
           !str.isEmpty {
            addToHistory(.text(str))
            return
        }

        // Otherwise capture image data, if any.
        if let imgData = readImageData(types: types),
           imgData.count <= imageSizeLimit {
            addToHistory(.image(imgData))
        }
    }

    private func readImageData(types: [NSPasteboard.PasteboardType]) -> Data? {
        if types.contains(.png), let png = pasteboard.data(forType: .png) {
            return png
        }
        if types.contains(.tiff),
           let tiff = pasteboard.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            return png
        }
        return nil
    }

    private func addToHistory(_ entry: ClipboardEntry) {
        if let idx = history.firstIndex(of: entry) {
            history.remove(at: idx)
        }
        history.insert(entry, at: 0)
        if history.count > historyLimit {
            history.removeLast(history.count - historyLimit)
        }
        saveHistory()
        NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil)
    }

    func copyToPasteboard(_ entry: ClipboardEntry) {
        pasteboard.clearContents()
        switch entry {
        case .text(let str):
            pasteboard.setString(str, forType: .string)
        case .image(let data):
            pasteboard.setData(data, forType: .png)
        }
        // Suppress re-ingest of our own write on next poll.
        lastChangeCount = pasteboard.changeCount
        addToHistory(entry)
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
        NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil)
    }

    // MARK: - Persistence (text only)

    // Returns ~/Library/Application Support/Maccy/history.json, creating the
    // directory with 0700 perms (owner only). Returns nil if the path can't
    // be prepared, in which case persistence is silently disabled.
    private static func prepareStoreURL() -> URL? {
        let fm = FileManager.default
        guard let appSupport = fm.urls(for: .applicationSupportDirectory,
                                       in: .userDomainMask).first else {
            return nil
        }
        let dir = appSupport.appendingPathComponent("Maccy", isDirectory: true)
        do {
            try fm.createDirectory(at: dir,
                                   withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        } catch {
            return nil
        }
        return dir.appendingPathComponent("history.json")
    }

    private func loadHistory() {
        guard let url = storeURL,
              FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let arr = try? JSONDecoder().decode([String].self, from: data) else {
            return
        }
        history = Array(arr.prefix(historyLimit)).map { .text($0) }
    }

    private func saveHistory() {
        guard let url = storeURL else { return }
        let textEntries: [String] = history.compactMap { entry in
            if case .text(let s) = entry { return s }
            return nil
        }
        do {
            let data = try JSONEncoder().encode(textEntries)
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600],
                                                  ofItemAtPath: url.path)
        } catch {
            // Best-effort: persistence failures should not crash the app.
        }
    }
}
