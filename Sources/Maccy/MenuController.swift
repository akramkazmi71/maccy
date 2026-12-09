import Cocoa

// Borderless NSPanels need this override to accept key-window status,
// otherwise the search field never gets keyboard focus.
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class MenuController: NSObject,
                            NSWindowDelegate,
                            NSTableViewDataSource,
                            NSTableViewDelegate,
                            NSSearchFieldDelegate {
    private let statusItem: NSStatusItem
    private let clipboardManager: ClipboardManager

    private let panel: KeyablePanel
    private let searchField = NSSearchField()
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private let countLabel = NSTextField(labelWithString: "")

    private var filtered: [ClipboardEntry] = []
    private var globalClickMonitor: Any?

    private let textRowHeight: CGFloat = 22
    private let imageRowHeight: CGFloat = 38

    private let panelWidth: CGFloat = 340
    private let panelHeight: CGFloat = 420

    init(clipboardManager: ClipboardManager) {
        self.clipboardManager = clipboardManager
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        super.init()

        setupStatusButton()
        setupPanel()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(historyDidChange),
            name: .clipboardHistoryDidChange,
            object: nil
        )
    }

    deinit {
        removeGlobalClickMonitor()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Setup

    private func setupStatusButton() {
        guard let button = statusItem.button else { return }
        if let img = NSImage(systemSymbolName: "paperclip",
                             accessibilityDescription: "Clipboard") {
            button.image = img
        } else {
            button.title = "📎"
        }
        button.toolTip = "Clipboard History"
        button.target = self
        button.action = #selector(statusButtonClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func setupPanel() {
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.hasShadow = true
        panel.delegate = self
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear

        // Translucent vibrancy backdrop — the standard macOS popup look.
        let blur = NSVisualEffectView(frame: NSRect(x: 0, y: 0,
                                                    width: panelWidth,
                                                    height: panelHeight))
        blur.material = .menu
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = 12
        blur.layer?.masksToBounds = true
        blur.autoresizingMask = [.width, .height]

        let sidePadding: CGFloat = 12

        // Search field at the top.
        let searchHeight: CGFloat = 28
        let searchY = panelHeight - searchHeight - 12
        searchField.frame = NSRect(x: sidePadding, y: searchY,
                                   width: panelWidth - sidePadding * 2,
                                   height: searchHeight)
        searchField.placeholderString = "Search clipboard"
        searchField.delegate = self
        searchField.autoresizingMask = [.width, .minYMargin]
        searchField.sendsWholeSearchString = false
        searchField.sendsSearchStringImmediately = true
        searchField.focusRingType = .none
        searchField.bezelStyle = .roundedBezel
        blur.addSubview(searchField)

        // Footer (count + Clear / Quit buttons).
        let footerHeight: CGFloat = 28
        let footerY: CGFloat = 10

        countLabel.frame = NSRect(x: sidePadding, y: footerY + 6,
                                  width: 160, height: 16)
        countLabel.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        countLabel.textColor = .secondaryLabelColor
        countLabel.autoresizingMask = [.maxXMargin]
        blur.addSubview(countLabel)

        let quitBtn = makeFooterButton(title: "Quit",
                                       action: #selector(quitClicked),
                                       x: panelWidth - sidePadding - 60)
        blur.addSubview(quitBtn)

        let clearBtn = makeFooterButton(title: "Clear",
                                        action: #selector(clearClicked),
                                        x: panelWidth - sidePadding - 60 - 6 - 60)
        blur.addSubview(clearBtn)

        // Hairline divider above the footer.
        let divider = NSBox()
        divider.boxType = .separator
        divider.frame = NSRect(x: sidePadding,
                               y: footerY + footerHeight + 2,
                               width: panelWidth - sidePadding * 2,
                               height: 1)
        divider.autoresizingMask = [.width, .maxYMargin]
        blur.addSubview(divider)

        // Table.
        let tableTop = searchY - 4
        let tableBottom = footerY + footerHeight + 6
        scrollView.frame = NSRect(x: 6, y: tableBottom,
                                  width: panelWidth - 12,
                                  height: tableTop - tableBottom)
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.scrollerStyle = .overlay

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("entry"))
        column.width = panelWidth - 24
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(tableClicked)
        tableView.allowsMultipleSelection = false
        tableView.style = .plain
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        // Keep keyboard focus on the search field — arrow keys are forwarded
        // from the field to the table via the search-field delegate.
        tableView.refusesFirstResponder = true

        scrollView.documentView = tableView
        blur.addSubview(scrollView)

        panel.contentView = blur
    }

    private func makeFooterButton(title: String, action: Selector, x: CGFloat) -> NSButton {
        let btn = NSButton(title: title, target: self, action: action)
        btn.frame = NSRect(x: x, y: 6, width: 60, height: 24)
        btn.bezelStyle = .rounded
        btn.controlSize = .small
        btn.autoresizingMask = [.minXMargin]
        return btn
    }

    // MARK: - Show / hide

    @objc private func statusButtonClicked() {
        if panel.isVisible {
            hidePanel()
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        guard let button = statusItem.button,
              let buttonWindow = button.window else { return }

        let buttonFrame = buttonWindow.convertToScreen(
            button.convert(button.bounds, to: nil)
        )
        var origin = NSPoint(x: buttonFrame.midX - panelWidth / 2,
                             y: buttonFrame.minY - panelHeight - 4)
        if let screen = buttonWindow.screen {
            let visible = screen.visibleFrame
            origin.x = max(visible.minX + 4,
                           min(origin.x, visible.maxX - panelWidth - 4))
            origin.y = max(visible.minY + 4, origin.y)
        }
        panel.setFrameOrigin(origin)

        searchField.stringValue = ""
        refreshFiltered()

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(searchField)

        installGlobalClickMonitor()
    }

    private func hidePanel() {
        removeGlobalClickMonitor()
        panel.orderOut(nil)
    }

    // MARK: - Outside-click handling

    private func installGlobalClickMonitor() {
        guard globalClickMonitor == nil else { return }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            self?.hidePanel()
        }
    }

    private func removeGlobalClickMonitor() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
    }

    // The panel resigns key when the user Cmd-Tabs away.
    func windowDidResignKey(_ notification: Notification) {
        // Ignore the resign that's about to be triggered by clicking the
        // status button — the button action handles toggling instead.
        if let button = statusItem.button,
           let win = button.window {
            let frame = win.convertToScreen(button.frame)
            if frame.contains(NSEvent.mouseLocation) { return }
        }
        hidePanel()
    }

    // MARK: - History changes

    @objc private func historyDidChange() {
        if panel.isVisible {
            refreshFiltered()
        }
    }

    private func refreshFiltered() {
        let q = searchField.stringValue.lowercased()
        if q.isEmpty {
            filtered = clipboardManager.history
        } else {
            // Search only matches text entries; images are hidden while filtering.
            filtered = clipboardManager.history.filter { entry in
                if case .text(let s) = entry {
                    return s.lowercased().contains(q)
                }
                return false
            }
        }
        tableView.reloadData()
        if !filtered.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            tableView.scrollRowToVisible(0)
        }
        updateCountLabel()
    }

    private func updateCountLabel() {
        let total = clipboardManager.history.count
        if searchField.stringValue.isEmpty {
            countLabel.stringValue = "\(total) item\(total == 1 ? "" : "s")"
        } else {
            countLabel.stringValue = "\(filtered.count) of \(total)"
        }
    }

    // MARK: - Search field delegate

    func controlTextDidChange(_ obj: Notification) {
        refreshFiltered()
    }

    func control(_ control: NSControl,
                 textView: NSTextView,
                 doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(by: 1); return true
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(by: -1); return true
        case #selector(NSResponder.insertNewline(_:)):
            activateSelected(); return true
        case #selector(NSResponder.cancelOperation(_:)):
            if !searchField.stringValue.isEmpty {
                searchField.stringValue = ""
                refreshFiltered()
            } else {
                hidePanel()
            }
            return true
        default:
            return false
        }
    }

    // MARK: - Activation

    private func moveSelection(by delta: Int) {
        guard !filtered.isEmpty else { return }
        let current = tableView.selectedRow >= 0 ? tableView.selectedRow : 0
        let next = max(0, min(filtered.count - 1, current + delta))
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }

    private func activateSelected() {
        let row = tableView.selectedRow
        guard row >= 0 && row < filtered.count else { return }
        clipboardManager.copyToPasteboard(filtered[row])
        hidePanel()
    }

    @objc private func tableClicked() {
        activateSelected()
    }

    @objc private func clearClicked() {
        clipboardManager.clearHistory()
        refreshFiltered()
    }

    @objc private func quitClicked() {
        NSApp.terminate(nil)
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        if clipboardManager.history.isEmpty { return 1 }
        if filtered.isEmpty { return 1 }
        return filtered.count
    }

    func tableView(_ tableView: NSTableView,
                   viewFor tableColumn: NSTableColumn?,
                   row: Int) -> NSView? {
        let view = ClipboardRowView()

        if clipboardManager.history.isEmpty {
            view.configurePlaceholder("Clipboard is empty")
            return view
        }
        if filtered.isEmpty {
            view.configurePlaceholder("No matches")
            return view
        }

        switch filtered[row] {
        case .text(let str):
            view.configureText(displayTitle(for: str), tooltip: str)
        case .image(let data):
            let image = NSImage(data: data)
            view.configureImage(image,
                                description: imageDescription(image: image, byteCount: data.count))
        }
        return view
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if clipboardManager.history.isEmpty || filtered.isEmpty {
            return textRowHeight
        }
        if case .image = filtered[row] {
            return imageRowHeight
        }
        return textRowHeight
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        return !clipboardManager.history.isEmpty && !filtered.isEmpty
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        return RoundedRowView()
    }

    // MARK: - Helpers

    private func imageDescription(image: NSImage?, byteCount: Int) -> String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .binary)
        if let dim = image?.size, dim.width > 0, dim.height > 0 {
            return "Image · \(Int(dim.width))×\(Int(dim.height)) · \(size)"
        }
        return "Image · \(size)"
    }

    private func displayTitle(for str: String) -> String {
        var s = str
        s = s.replacingOccurrences(of: "\r\n", with: " ")
        s = s.replacingOccurrences(of: "\n", with: " ")
        s = s.replacingOccurrences(of: "\r", with: " ")
        s = s.replacingOccurrences(of: "\t", with: " ")
        while s.contains("  ") {
            s = s.replacingOccurrences(of: "  ", with: " ")
        }
        return s.trimmingCharacters(in: .whitespaces)
    }
}

// Row container that draws the selected row as a rounded, accent-tinted pill,
// and forces emphasized text style so the cell flips its text color even when
// keyboard focus stays on the search field.
final class RoundedRowView: NSTableRowView {
    override var interiorBackgroundStyle: NSView.BackgroundStyle {
        return isSelected ? .emphasized : .normal
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard isSelected else { return }
        let inset = bounds.insetBy(dx: 6, dy: 1)
        let path = NSBezierPath(roundedRect: inset, xRadius: 6, yRadius: 6)
        NSColor.selectedContentBackgroundColor.setFill()
        path.fill()
    }

    override func drawBackground(in dirtyRect: NSRect) {
        // Transparent — let the visual-effect view show through.
    }
}

// Cell view with optional thumbnail + label. Switches text color on selection.
final class ClipboardRowView: NSTableCellView {
    private var defaultTextColor: NSColor = .labelColor
    private var thumbView = NSImageView()
    private var labelView = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        autoresizingMask = [.width]

        thumbView.imageScaling = .scaleProportionallyDown
        thumbView.imageAlignment = .alignCenter
        thumbView.wantsLayer = true
        thumbView.layer?.cornerRadius = 4
        thumbView.layer?.masksToBounds = true
        addSubview(thumbView)
        self.imageView = thumbView

        labelView.lineBreakMode = .byTruncatingTail
        labelView.drawsBackground = false
        labelView.isBezeled = false
        labelView.isEditable = false
        labelView.font = NSFont.systemFont(ofSize: 13)
        addSubview(labelView)
        self.textField = labelView
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    convenience init() {
        self.init(frame: .zero)
    }

    func configureText(_ text: String, tooltip: String) {
        defaultTextColor = .labelColor
        thumbView.image = nil
        thumbView.isHidden = true
        labelView.stringValue = text
        toolTip = tooltip
        applyDefaultColor()
        needsLayout = true
    }

    func configureImage(_ image: NSImage?, description: String) {
        defaultTextColor = .secondaryLabelColor
        thumbView.image = image
        thumbView.isHidden = false
        labelView.stringValue = description
        toolTip = description
        applyDefaultColor()
        needsLayout = true
    }

    func configurePlaceholder(_ text: String) {
        defaultTextColor = .secondaryLabelColor
        thumbView.image = nil
        thumbView.isHidden = true
        labelView.stringValue = text
        toolTip = nil
        applyDefaultColor()
        needsLayout = true
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            if backgroundStyle == .emphasized {
                labelView.textColor = .alternateSelectedControlTextColor
            } else {
                applyDefaultColor()
            }
        }
    }

    private func applyDefaultColor() {
        labelView.textColor = defaultTextColor
    }

    override func layout() {
        super.layout()
        let h = bounds.height
        if thumbView.isHidden {
            labelView.frame = NSRect(x: 12, y: 0,
                                     width: max(0, bounds.width - 24),
                                     height: h)
        } else {
            let inset: CGFloat = 4
            let thumb = max(0, h - inset * 2)
            thumbView.frame = NSRect(x: 10, y: inset,
                                     width: thumb, height: thumb)
            labelView.frame = NSRect(x: thumb + 18, y: 0,
                                     width: max(0, bounds.width - thumb - 28),
                                     height: h)
        }
    }
}
