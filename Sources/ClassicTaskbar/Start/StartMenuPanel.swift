import AppKit
import TaskbarCore

/// The Start menu: a narrow rail (user, folders, settings, power) and an alphabetical app
/// list with letter headers. Typing filters immediately; Enter launches the top match; Esc
/// closes. This is the one flyout that takes keyboard focus (without activating the app).
@MainActor
final class StartMenuPanel: FlyoutPanel, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    enum Row: Equatable {
        case header(String)
        case app(AppEntry)
    }

    private let catalog: AppCatalog
    private let settings: SettingsController
    private let searchField = StartSearchField()
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let emptyLabel = NSTextField(labelWithString: "")
    private var allEntries: [AppEntry] = []
    private var rows: [Row] = []
    private var hoverRow = -1

    static let size = NSSize(width: 400, height: 600)
    static let railWidth: CGFloat = 48

    init(catalog: AppCatalog, settings: SettingsController) {
        self.catalog = catalog
        self.settings = settings
        super.init(size: Self.size, keyable: true)
        buildRail()
        buildList()
    }

    // MARK: Layout

    private func buildRail() {
        let rail = FillView(color: NSColor(calibratedWhite: 0, alpha: 0.18))
        rail.frame = NSRect(x: 0, y: 0, width: Self.railWidth, height: Self.size.height)
        body.addSubview(rail)

        let menuButton = GlyphButton(symbol: "line.3.horizontal", size: 15, tooltip: "Start")
        menuButton.frame = NSRect(x: 0, y: Self.size.height - 48, width: 48, height: 48)
        rail.addSubview(menuButton)

        let specs: [(String, String, (GlyphButton) -> Void)] = [
            ("power", "Power", { [weak self] b in self?.showPowerMenu(from: b) }),
            ("gearshape", "Settings", { _ in
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences") {
                    NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil)
                }
                FlyoutManager.shared.dismiss()
            }),
            ("photo", "Pictures", { _ in StartMenuPanel.openFolder(.picturesDirectory) }),
            ("doc", "Documents", { _ in StartMenuPanel.openFolder(.documentDirectory) }),
            ("person.crop.circle", NSFullUserName(), { [weak self] b in self?.showUserMenu(from: b) }),
        ]
        for (i, spec) in specs.enumerated() {
            let b = GlyphButton(symbol: spec.0, size: 16, tooltip: spec.1)
            b.frame = NSRect(x: 0, y: CGFloat(i) * 48 + 4, width: 48, height: 48)
            let handler = spec.2
            b.onClick = { [weak b] _ in if let b { handler(b) } }
            rail.addSubview(b)
        }
    }

    private func buildList() {
        let x = Self.railWidth
        let w = Self.size.width - x
        searchField.frame = NSRect(x: x + 12, y: Self.size.height - 48, width: w - 24, height: 32)
        searchField.delegate = self
        body.addSubview(searchField)

        let column = NSTableColumn(identifier: .init("app"))
        column.width = w - 16
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.headerView = nil
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        table.rowHeight = 36
        table.selectionHighlightStyle = .none
        table.refusesFirstResponder = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)
        table.style = .plain
        table.menu = NSMenu()
        table.menu?.delegate = self

        scroll.frame = NSRect(x: x, y: 8, width: w, height: Self.size.height - 64)
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        body.addSubview(scroll)

        emptyLabel.frame = NSRect(x: x + 16, y: Self.size.height - 100, width: w - 32, height: 40)
        emptyLabel.textColor = Theme.secondaryText
        emptyLabel.isHidden = true
        body.addSubview(emptyLabel)

        let tracking = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        table.addTrackingArea(tracking)
    }

    // MARK: Showing

    func prepare(initialText: String?) {
        searchField.stringValue = initialText ?? ""
        catalog.load { [weak self] entries in
            MainActor.assumeIsolated {
                self?.allEntries = entries
                self?.reloadRows()
            }
        }
        allEntries = catalog.entries
        reloadRows()
        table.scrollRowToVisible(0)
    }

    /// Fills the list synchronously (used by `--render-preview`).
    func showEntries(_ entries: [AppEntry], query: String) {
        allEntries = entries
        searchField.stringValue = query
        reloadRows()
    }

    func focusSearch() {
        makeFirstResponder(searchField)
        // Put the caret after any pre-filled text instead of selecting it.
        if let editor = searchField.currentEditor() {
            editor.selectedRange = NSRange(location: searchField.stringValue.utf16.count, length: 0)
        }
    }

    private var query: String { searchField.stringValue.trimmingCharacters(in: .whitespaces) }

    private func reloadRows() {
        if query.isEmpty {
            rows = AppCatalogLogic.sections(allEntries).flatMap { section in
                [Row.header(section.letter)] + section.apps.map(Row.app)
            }
            emptyLabel.isHidden = true
        } else {
            let results = AppSearch.rank(query: query, entries: allEntries)
            rows = results.isEmpty ? [] : [.header("Best match")] + results.map(Row.app)
            emptyLabel.stringValue = results.isEmpty ? "No results for “\(query)”" : ""
            emptyLabel.isHidden = !results.isEmpty
        }
        table.reloadData()
        let first = rows.firstIndex { if case .app = $0 { return true }; return false }
        if let first, !query.isEmpty {
            table.selectRowIndexes([first], byExtendingSelection: false)
        } else {
            table.deselectAll(nil)
        }
        table.scrollRowToVisible(0)
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if case .header = rows[row] { return 34 }
        return 36
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .app = rows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let v = StartRowView()
        v.isHoverRow = row == hoverRow
        return v
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .header(let title):
            let cell = NSTableCellView()
            let label = NSTextField(labelWithString: title)
            label.font = title.count == 1 ? .systemFont(ofSize: 14, weight: .regular) : .systemFont(ofSize: 12, weight: .semibold)
            label.textColor = Theme.text
            label.frame = NSRect(x: 14, y: 7, width: 300, height: 20)
            cell.addSubview(label)
            return cell
        case .app(let entry):
            let cell = NSTableCellView()
            let icon = NSImageView(frame: NSRect(x: 12, y: 4, width: 28, height: 28))
            icon.image = IconCache.icon(forPath: entry.path, bundleID: entry.bundleID)
            let label = NSTextField(labelWithString: entry.name)
            label.font = .systemFont(ofSize: 13)
            label.textColor = Theme.text
            label.lineBreakMode = .byTruncatingTail
            label.frame = NSRect(x: 50, y: 9, width: tableView.bounds.width - 60, height: 18)
            cell.addSubview(icon)
            cell.addSubview(label)
            return cell
        }
    }

    override func mouseMoved(with event: NSEvent) {
        let p = table.convert(event.locationInWindow, from: nil)
        let r = table.row(at: p)
        setHover(r)
    }

    override func mouseExited(with event: NSEvent) { setHover(-1) }

    private func setHover(_ r: Int) {
        guard r != hoverRow else { return }
        let old = hoverRow
        hoverRow = r
        for i in [old, r] where i >= 0 && i < rows.count {
            (table.rowView(atRow: i, makeIfNecessary: false) as? StartRowView)?.isHoverRow = i == hoverRow
        }
    }

    @objc private func rowClicked() {
        let r = table.clickedRow
        guard r >= 0, r < rows.count, case .app(let entry) = rows[r] else { return }
        launch(entry)
    }

    private func launch(_ entry: AppEntry) {
        FlyoutManager.shared.dismiss()
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: entry.path), configuration: config, completionHandler: nil)
    }

    private func moveSelection(_ delta: Int) {
        let appRows = rows.indices.filter { if case .app = rows[$0] { return true }; return false }
        guard !appRows.isEmpty else { return }
        let current = table.selectedRow
        let pos = appRows.firstIndex(of: current).map { $0 + delta } ?? (delta > 0 ? 0 : appRows.count - 1)
        let next = appRows[max(0, min(appRows.count - 1, pos))]
        table.selectRowIndexes([next], byExtendingSelection: false)
        table.scrollRowToVisible(next)
    }

    // MARK: Search field

    func controlTextDidChange(_ obj: Notification) { reloadRows() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): moveSelection(1); return true
        case #selector(NSResponder.moveUp(_:)): moveSelection(-1); return true
        case #selector(NSResponder.insertNewline(_:)):
            let r = table.selectedRow >= 0 ? table.selectedRow : rows.firstIndex { if case .app = $0 { return true }; return false } ?? -1
            if r >= 0, r < rows.count, case .app(let entry) = rows[r] { launch(entry) }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            if !searchField.stringValue.isEmpty {
                searchField.stringValue = ""
                reloadRows()
            } else {
                FlyoutManager.shared.dismiss()
            }
            return true
        default:
            return false
        }
    }

    // MARK: Rail menus

    private func showPowerMenu(from button: NSView) {
        let menu = NSMenu()
        menu.appearance = Theme.darkAppearance
        menu.addItem(ClosureMenuItem(title: "Lock") { FlyoutManager.shared.dismiss(); PowerActions.lock() })
        menu.addItem(ClosureMenuItem(title: "Sleep") { FlyoutManager.shared.dismiss(); PowerActions.sleep() })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Log out…") { FlyoutManager.shared.dismiss(); PowerActions.logOut() })
        menu.addItem(ClosureMenuItem(title: "Restart…") { FlyoutManager.shared.dismiss(); PowerActions.restart() })
        menu.addItem(ClosureMenuItem(title: "Shut down…") { FlyoutManager.shared.dismiss(); PowerActions.shutDown() })
        menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.maxX, y: 0), in: button)
    }

    private func showUserMenu(from button: NSView) {
        let menu = NSMenu()
        menu.appearance = Theme.darkAppearance
        let name = NSMenuItem(title: NSFullUserName(), action: nil, keyEquivalent: "")
        name.isEnabled = false
        menu.addItem(name)
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Change account settings") {
            FlyoutManager.shared.dismiss()
            if let url = URL(string: "x-apple.systempreferences:com.apple.Users-Groups-Settings.extension") { NSWorkspace.shared.open(url) }
        })
        menu.addItem(ClosureMenuItem(title: "Lock") { FlyoutManager.shared.dismiss(); PowerActions.lock() })
        menu.addItem(ClosureMenuItem(title: "Log out…") { FlyoutManager.shared.dismiss(); PowerActions.logOut() })
        menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.maxX, y: 0), in: button)
    }

    private static func openFolder(_ dir: FileManager.SearchPathDirectory) {
        FlyoutManager.shared.dismiss()
        if let url = FileManager.default.urls(for: dir, in: .userDomainMask).first { NSWorkspace.shared.open(url) }
    }
}

extension StartMenuPanel: NSMenuDelegate {
    /// Right-click on an app: Open, Pin/Unpin, Show in Finder.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.appearance = Theme.darkAppearance
        let r = table.clickedRow
        guard r >= 0, r < rows.count, case .app(let entry) = rows[r] else { return }
        menu.addItem(ClosureMenuItem(title: "Open") { [weak self] in self?.launch(entry) })
        let pin = PinnedApp(bundleID: entry.bundleID, path: entry.path, name: entry.name)
        if settings.isPinned(key: pin.key) {
            menu.addItem(ClosureMenuItem(title: "Unpin from taskbar") { [weak self] in self?.settings.unpin(key: pin.key) })
        } else {
            menu.addItem(ClosureMenuItem(title: "Pin to taskbar") { [weak self] in self?.settings.pin(pin) })
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Show in Finder") {
            FlyoutManager.shared.dismiss()
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entry.path)])
        })
    }
}

/// Gray Win10-style hover and selection instead of the blue system highlight.
final class StartRowView: NSTableRowView {
    var isHoverRow = false { didSet { if oldValue != isHoverRow { needsDisplay = true } } }

    override func drawBackground(in dirtyRect: NSRect) {
        if isSelected {
            NSColor(calibratedWhite: 1, alpha: 0.16).setFill()
            bounds.fill()
        } else if isHoverRow {
            NSColor(calibratedWhite: 1, alpha: 0.09).setFill()
            bounds.fill()
        }
    }

    override func drawSelection(in dirtyRect: NSRect) { drawBackground(in: dirtyRect) }
}

/// The dark "Type here to search" field at the top of Start.
final class StartSearchField: NSTextField {
    override class var cellClass: AnyClass? {
        get { CenteredTextFieldCell.self }
        set {}
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBezeled = false
        drawsBackground = false
        textColor = Theme.text
        font = .systemFont(ofSize: 14)
        focusRingType = .none
        placeholderAttributedString = NSAttributedString(string: "Type here to search",
                                                         attributes: [.foregroundColor: Theme.secondaryText, .font: NSFont.systemFont(ofSize: 14)])
        cell?.usesSingleLineMode = true
        cell?.isScrollable = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedWhite: 1, alpha: 0.1).setFill()
        bounds.fill()
        super.draw(dirtyRect)
        NSColor(calibratedWhite: 1, alpha: 0.18).setStroke()
        NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Vertically centers single-line text and adds side padding.
final class CenteredTextFieldCell: NSTextFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        var r = super.drawingRect(forBounds: rect).insetBy(dx: 8, dy: 0)
        let h = cellSize(forBounds: rect).height
        r.origin.y += max(0, (r.height - h) / 2)
        r.size.height = h
        return r
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }
}
