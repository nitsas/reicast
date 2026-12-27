import AppKit
import Carbon
import ReicastCore

@MainActor
public final class LauncherViewController: NSViewController, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    public var onExecuteItem: ((CatalogItem, String) -> Void)?
    public var onRevealInFinder: ((CatalogItem) -> Void)?
    public var onQuitRunningApp: ((CatalogItem) -> Void)?
    public var onOpenSettings: (() -> Void)?
    public var onDismiss: (() -> Void)?
    public var onDesiredHeightChanged: ((CGFloat) -> Void)?
    public var onAliasesUpdated: (() -> Void)?

    private let searchEngine: SearchEngine
    private var catalog: [CatalogItem] = []
    private var rows: [DisplayRow] = []

    // Views
    private let backgroundView = NSVisualEffectView()
    private let searchIconView = NSImageView()
    private let searchField = NSTextField()
    private let topSeparator = NSView()

    // Inline Alias Editor Bar (toggled via Cmd+L)
    private let aliasBar = NSView()
    private let aliasPromptLabel = NSTextField(labelWithString: "")
    private let aliasInputField = NSTextField()
    private let aliasHintLabel = NSTextField(labelWithString: "↵ Save  •  Empty clears  •  ⎋ Cancel")
    private var aliasEditingItem: CatalogItem?
    private var aliasBarHeightConstraint: NSLayoutConstraint!

    // Results Table
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private let emptyStateLabel = NSTextField(labelWithString: "No matching apps, settings, or commands")

    // Footer Bar
    private let footerSeparator = NSView()
    private let footerBrandLabel = NSTextField(labelWithString: "Reicast")
    private let footerHintsLabel = NSTextField(labelWithString: "")

    private var localKeyMonitor: Any?

    private static let searchHeaderHeight: CGFloat = 56
    private static let footerHeight: CGFloat = 34
    private static let standardRowHeight: CGFloat = 46
    private static let calculatorRowHeight: CGFloat = 82
    private static let maxTableHeight: CGFloat = 46 * 8.5

    public init(searchEngine: SearchEngine) {
        self.searchEngine = searchEngine
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 680, height: 420))
        root.wantsLayer = true
        self.view = root
        setupUI()
        installLocalKeyMonitor()
    }

    deinit {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    // MARK: - Public API

    public func updateCatalog(_ items: [CatalogItem]) {
        self.catalog = items
        refreshResults(preserveSelectionID: selectedCatalogItem?.id)
    }

    public func prepareForPresentation() {
        cancelInlineAliasEditing(refocusSearch: false)
        searchField.stringValue = ""
        refreshResults(preserveSelectionID: nil)
        focusSearchField()
    }

    public func focusSearchField() {
        view.window?.makeFirstResponder(searchField)
        if let editor = searchField.currentEditor() {
            editor.selectedRange = NSRange(location: searchField.stringValue.utf16.count, length: 0)
        }
    }

    public var currentDesiredHeight: CGFloat {
        var tableContentHeight: CGFloat = 0
        if rows.isEmpty {
            tableContentHeight = 64
        } else {
            for row in rows {
                switch row {
                case .calculator: tableContentHeight += Self.calculatorRowHeight
                case .item: tableContentHeight += Self.standardRowHeight
                }
            }
            tableContentHeight += 10 // vertical table inset
        }
        let clampedTable = min(tableContentHeight, Self.maxTableHeight)
        let aliasHeight: CGFloat = (aliasEditingItem != nil) ? 44 : 0
        return Self.searchHeaderHeight + aliasHeight + clampedTable + Self.footerHeight
    }

    // MARK: - UI Construction

    private func setupUI() {
        backgroundView.translatesAutoresizingMaskIntoConstraints = false
        backgroundView.material = .hudWindow
        backgroundView.blendingMode = .behindWindow
        backgroundView.state = .active
        backgroundView.wantsLayer = true
        backgroundView.layer?.cornerRadius = 15
        backgroundView.layer?.masksToBounds = true
        backgroundView.layer?.borderWidth = 1.0
        backgroundView.layer?.borderColor = NSColor.white.withAlphaComponent(0.15).cgColor
        view.addSubview(backgroundView)

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        searchIconView.translatesAutoresizingMaskIntoConstraints = false
        searchIconView.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(symbolConfig)
        searchIconView.contentTintColor = NSColor.white.withAlphaComponent(0.50)

        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = .systemFont(ofSize: 20, weight: .regular)
        searchField.textColor = NSColor.white.withAlphaComponent(0.96)
        searchField.placeholderAttributedString = NSAttributedString(
            string: "Search apps, settings, commands, or calculate…",
            attributes: [
                .foregroundColor: NSColor.white.withAlphaComponent(0.34),
                .font: NSFont.systemFont(ofSize: 20, weight: .regular)
            ]
        )
        searchField.delegate = self

        topSeparator.translatesAutoresizingMaskIntoConstraints = false
        topSeparator.wantsLayer = true
        topSeparator.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.09).cgColor

        setupAliasBar()
        setupTableView()
        setupFooter()

        backgroundView.addSubview(searchIconView)
        backgroundView.addSubview(searchField)
        backgroundView.addSubview(topSeparator)
        backgroundView.addSubview(aliasBar)
        backgroundView.addSubview(scrollView)
        backgroundView.addSubview(emptyStateLabel)
        backgroundView.addSubview(footerSeparator)
        backgroundView.addSubview(footerBrandLabel)
        backgroundView.addSubview(footerHintsLabel)

        aliasBarHeightConstraint = aliasBar.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            backgroundView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backgroundView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            backgroundView.topAnchor.constraint(equalTo: view.topAnchor),
            backgroundView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            searchIconView.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor, constant: 20),
            searchIconView.centerYAnchor.constraint(equalTo: backgroundView.topAnchor, constant: Self.searchHeaderHeight / 2.0),
            searchIconView.widthAnchor.constraint(equalToConstant: 22),
            searchIconView.heightAnchor.constraint(equalToConstant: 22),

            searchField.leadingAnchor.constraint(equalTo: searchIconView.trailingAnchor, constant: 12),
            searchField.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor, constant: -20),
            searchField.centerYAnchor.constraint(equalTo: searchIconView.centerYAnchor),

            topSeparator.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
            topSeparator.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),
            topSeparator.topAnchor.constraint(equalTo: backgroundView.topAnchor, constant: Self.searchHeaderHeight),
            topSeparator.heightAnchor.constraint(equalToConstant: 1),

            aliasBar.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
            aliasBar.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),
            aliasBar.topAnchor.constraint(equalTo: topSeparator.bottomAnchor),
            aliasBarHeightConstraint,

            scrollView.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: aliasBar.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: footerSeparator.topAnchor),

            emptyStateLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyStateLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),

            footerSeparator.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
            footerSeparator.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),
            footerSeparator.bottomAnchor.constraint(equalTo: backgroundView.bottomAnchor, constant: -Self.footerHeight),
            footerSeparator.heightAnchor.constraint(equalToConstant: 1),

            footerBrandLabel.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor, constant: 18),
            footerBrandLabel.centerYAnchor.constraint(equalTo: backgroundView.bottomAnchor, constant: -Self.footerHeight / 2.0),

            footerHintsLabel.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor, constant: -18),
            footerHintsLabel.centerYAnchor.constraint(equalTo: footerBrandLabel.centerYAnchor)
        ])
    }

    private func setupAliasBar() {
        aliasBar.translatesAutoresizingMaskIntoConstraints = false
        aliasBar.wantsLayer = true
        aliasBar.layer?.backgroundColor = NSColor(calibratedRed: 0.90, green: 0.30, blue: 0.36, alpha: 0.14).cgColor
        aliasBar.layer?.masksToBounds = true
        aliasBar.isHidden = true

        aliasPromptLabel.translatesAutoresizingMaskIntoConstraints = false
        aliasPromptLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        aliasPromptLabel.textColor = NSColor.white.withAlphaComponent(0.90)

        aliasInputField.translatesAutoresizingMaskIntoConstraints = false
        aliasInputField.isBordered = true
        aliasInputField.bezelStyle = .roundedBezel
        aliasInputField.focusRingType = .none
        aliasInputField.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
        aliasInputField.placeholderString = "e.g. c"
        aliasInputField.delegate = self

        aliasHintLabel.translatesAutoresizingMaskIntoConstraints = false
        aliasHintLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        aliasHintLabel.textColor = NSColor.white.withAlphaComponent(0.55)

        let bottomBorder = NSView()
        bottomBorder.translatesAutoresizingMaskIntoConstraints = false
        bottomBorder.wantsLayer = true
        bottomBorder.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.10).cgColor

        aliasBar.addSubview(aliasPromptLabel)
        aliasBar.addSubview(aliasInputField)
        aliasBar.addSubview(aliasHintLabel)
        aliasBar.addSubview(bottomBorder)

        NSLayoutConstraint.activate([
            aliasPromptLabel.leadingAnchor.constraint(equalTo: aliasBar.leadingAnchor, constant: 18),
            aliasPromptLabel.centerYAnchor.constraint(equalTo: aliasBar.centerYAnchor),

            aliasInputField.leadingAnchor.constraint(equalTo: aliasPromptLabel.trailingAnchor, constant: 10),
            aliasInputField.centerYAnchor.constraint(equalTo: aliasBar.centerYAnchor),
            aliasInputField.widthAnchor.constraint(equalToConstant: 120),

            aliasHintLabel.trailingAnchor.constraint(equalTo: aliasBar.trailingAnchor, constant: -18),
            aliasHintLabel.centerYAnchor.constraint(equalTo: aliasBar.centerYAnchor),

            bottomBorder.leadingAnchor.constraint(equalTo: aliasBar.leadingAnchor),
            bottomBorder.trailingAnchor.constraint(equalTo: aliasBar.trailingAnchor),
            bottomBorder.bottomAnchor.constraint(equalTo: aliasBar.bottomAnchor),
            bottomBorder.heightAnchor.constraint(equalToConstant: 1)
        ])
    }

    private func setupTableView() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.contentInsets = NSEdgeInsets(top: 5, left: 0, bottom: 5, right: 0)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("MainColumn"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.backgroundColor = .clear
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.selectionHighlightStyle = .regular
        tableView.focusRingType = .none
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(handleTableSingleClick)

        if #available(macOS 11.0, *) {
            tableView.style = .plain
        }

        scrollView.documentView = tableView

        emptyStateLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyStateLabel.font = .systemFont(ofSize: 13.5, weight: .medium)
        emptyStateLabel.textColor = NSColor.white.withAlphaComponent(0.38)
        emptyStateLabel.isHidden = true
    }

    private func setupFooter() {
        footerSeparator.translatesAutoresizingMaskIntoConstraints = false
        footerSeparator.wantsLayer = true
        footerSeparator.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor

        footerBrandLabel.translatesAutoresizingMaskIntoConstraints = false
        footerBrandLabel.font = .systemFont(ofSize: 11.5, weight: .semibold)
        footerBrandLabel.textColor = NSColor.white.withAlphaComponent(0.40)

        footerHintsLabel.translatesAutoresizingMaskIntoConstraints = false
        footerHintsLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        footerHintsLabel.textColor = NSColor.white.withAlphaComponent(0.48)
    }

    // MARK: - Search & Selection

    private var selectedRow: DisplayRow? {
        let idx = tableView.selectedRow
        guard idx >= 0 && idx < rows.count else { return nil }
        return rows[idx]
    }

    private var selectedCatalogItem: CatalogItem? {
        if case .item(let scored) = selectedRow {
            return scored.item
        }
        return nil
    }

    public func refreshResults(preserveSelectionID: String? = nil) {
        let maxCount = searchEngine.usageStore.currentPreferences().maxResults
        let response = searchEngine.search(
            query: searchField.stringValue,
            catalog: catalog,
            limit: maxCount
        )

        var newRows: [DisplayRow] = []
        if let calc = response.calculatorResult {
            newRows.append(.calculator(calc))
        }
        for item in response.items {
            newRows.append(.item(item))
        }

        self.rows = newRows
        emptyStateLabel.isHidden = !newRows.isEmpty
        tableView.reloadData()

        if !newRows.isEmpty {
            var targetRow = 0
            if let preserveID = preserveSelectionID,
               let matchIdx = newRows.firstIndex(where: {
                   if case .item(let s) = $0 { return s.id == preserveID }
                   return false
               }) {
                targetRow = matchIdx
            }
            tableView.selectRowIndexes(IndexSet(integer: targetRow), byExtendingSelection: false)
            tableView.scrollRowToVisible(targetRow)
        }

        updateFooterHints()
        onDesiredHeightChanged?(currentDesiredHeight)
    }

    private func updateFooterHints() {
        switch selectedRow {
        case .calculator:
            footerHintsLabel.stringValue = "↵ Use Result   ⇥ Insert   ⌘, Settings"
        case .item(let scored):
            let primaryAction: String
            switch scored.item.kind {
            case .application:
                primaryAction = scored.item.isRunning ? "↵ Switch to App" : "↵ Open App"
            case .systemSetting:
                primaryAction = "↵ Open Settings"
            case .systemCommand, .reicastCommand:
                primaryAction = "↵ Run"
            }
            var parts = [primaryAction, "⌘L Alias"]
            if scored.item.kind == .application && scored.item.isRunning {
                parts.append("⌘Q Quit App")
            }
            if scored.item.kind == .application {
                parts.append("⌘↵ Show in Finder")
            }
            parts.append("⌘, Settings")
            footerHintsLabel.stringValue = parts.joined(separator: "   ")
        case nil:
            footerHintsLabel.stringValue = "⌘, Settings   ⎋ Close"
        }
    }

    private func moveSelection(delta: Int) {
        guard !rows.isEmpty else { return }
        let current = tableView.selectedRow
        let next: Int
        if current < 0 {
            next = 0
        } else {
            next = (current + delta + rows.count) % rows.count
        }
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
        updateFooterHints()
    }

    private func executeRow(at index: Int, revealInFinder: Bool = false) {
        guard index >= 0 && index < rows.count else { return }
        switch rows[index] {
        case .calculator(let calc):
            searchField.stringValue = calc.rawAnswer
            refreshResults(preserveSelectionID: nil)
            focusSearchField()

        case .item(let scored):
            if revealInFinder && scored.item.kind == .application {
                onRevealInFinder?(scored.item)
            } else {
                onExecuteItem?(scored.item, searchField.stringValue)
            }
        }
    }

    @objc private func handleTableSingleClick() {
        let clicked = tableView.clickedRow
        guard clicked >= 0 && clicked < rows.count else { return }
        tableView.selectRowIndexes(IndexSet(integer: clicked), byExtendingSelection: false)
        executeRow(at: clicked)
    }

    // MARK: - Inline Alias Editing (Cmd+L)

    private func beginInlineAliasEditing() {
        guard let item = selectedCatalogItem else { return }
        aliasEditingItem = item
        aliasPromptLabel.stringValue = "Alias for \(item.title):"
        let existing = searchEngine.usageStore.aliases(for: item.id).joined(separator: ", ")
        aliasInputField.stringValue = existing
        aliasBar.isHidden = false
        aliasBarHeightConstraint.constant = 44
        onDesiredHeightChanged?(currentDesiredHeight)

        view.window?.makeFirstResponder(aliasInputField)
        aliasInputField.selectText(nil)
    }

    private func commitInlineAliasEditing() {
        guard let item = aliasEditingItem else { return }
        searchEngine.usageStore.parseAndSetAliases(aliasInputField.stringValue, for: item.id)
        onAliasesUpdated?()
        let itemID = item.id
        cancelInlineAliasEditing(refocusSearch: true)
        refreshResults(preserveSelectionID: itemID)
    }

    private func cancelInlineAliasEditing(refocusSearch: Bool) {
        guard aliasEditingItem != nil else { return }
        aliasEditingItem = nil
        aliasBar.isHidden = true
        aliasBarHeightConstraint.constant = 0
        onDesiredHeightChanged?(currentDesiredHeight)
        if refocusSearch {
            focusSearchField()
        }
    }

    // MARK: - NSTextFieldDelegate & Local Key Handling

    public func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, field === searchField else { return }
        refreshResults(preserveSelectionID: nil)
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if control === aliasInputField {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                commitInlineAliasEditing()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                cancelInlineAliasEditing(refocusSearch: true)
                return true
            }
            return false
        }

        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(delta: 1)
            return true
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(delta: -1)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            executeRow(at: tableView.selectedRow, revealInFinder: flags.contains(.command))
            return true
        case #selector(NSResponder.insertTab(_:)):
            if case .calculator(let calc) = selectedRow {
                searchField.stringValue = calc.rawAnswer
                refreshResults(preserveSelectionID: nil)
                focusSearchField()
                return true
            }
            moveSelection(delta: 1)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            onDismiss?()
            return true
        default:
            return false
        }
    }

    /// Handles window-local Cmd+shortcuts (ONLY receives events delivered to Reicast's own window — zero global keystroke access).
    private func installLocalKeyMonitor() {
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.view.window else { return event }
            if self.handleLocalKeyEvent(event) {
                return nil
            }
            return event
        }
    }

    private func handleLocalKeyEvent(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Ctrl+N / Ctrl+P navigation
        if flags == .control {
            if Int(event.keyCode) == kVK_ANSI_N {
                moveSelection(delta: 1)
                return true
            }
            if Int(event.keyCode) == kVK_ANSI_P {
                moveSelection(delta: -1)
                return true
            }
        }

        if flags == .command {
            switch Int(event.keyCode) {
            case kVK_ANSI_L:
                if aliasEditingItem != nil {
                    cancelInlineAliasEditing(refocusSearch: true)
                } else {
                    beginInlineAliasEditing()
                }
                return true

            case kVK_ANSI_Comma:
                onOpenSettings?()
                return true

            case kVK_ANSI_Q:
                // Quit the highlighted running app instead of quitting Reicast when a running app is selected!
                if let item = selectedCatalogItem, item.kind == .application, item.isRunning {
                    onQuitRunningApp?(item)
                    return true
                }

            case kVK_Return:
                executeRow(at: tableView.selectedRow, revealInFinder: true)
                return true

            case kVK_ANSI_1: return triggerQuickIndex(0)
            case kVK_ANSI_2: return triggerQuickIndex(1)
            case kVK_ANSI_3: return triggerQuickIndex(2)
            case kVK_ANSI_4: return triggerQuickIndex(3)
            case kVK_ANSI_5: return triggerQuickIndex(4)
            case kVK_ANSI_6: return triggerQuickIndex(5)
            case kVK_ANSI_7: return triggerQuickIndex(6)
            case kVK_ANSI_8: return triggerQuickIndex(7)
            case kVK_ANSI_9: return triggerQuickIndex(8)
            default:
                break
            }
        }

        if Int(event.keyCode) == kVK_Escape {
            if aliasEditingItem != nil {
                cancelInlineAliasEditing(refocusSearch: true)
            } else {
                onDismiss?()
            }
            return true
        }

        return false
    }

    private func triggerQuickIndex(_ itemIndexZeroBased: Int) -> Bool {
        // Cmd+1..9 map to catalog item rows (skipping calculator row if present at 0)
        let offset = (rows.first.map {
            if case .calculator = $0 { return 1 }
            return 0
        }) ?? 0
        let target = offset + itemIndexZeroBased
        guard target < rows.count else { return false }
        executeRow(at: target)
        return true
    }

    // MARK: - NSTableViewDataSource & Delegate

    public func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    public func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch rows[row] {
        case .calculator: return Self.calculatorRowHeight
        case .item: return Self.standardRowHeight
        }
    }

    public func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        LauncherTableRowView()
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .calculator(let calc):
            let cell = (tableView.makeView(withIdentifier: CalculatorCellView.identifier, owner: self) as? CalculatorCellView)
                ?? CalculatorCellView()
            cell.identifier = CalculatorCellView.identifier
            cell.configure(with: calc)
            return cell

        case .item(let scored):
            let cell = (tableView.makeView(withIdentifier: CatalogItemCellView.identifier, owner: self) as? CatalogItemCellView)
                ?? CatalogItemCellView()
            cell.identifier = CatalogItemCellView.identifier
            let calcOffset = (rows.first.map {
                if case .calculator = $0 { return 1 }
                return 0
            }) ?? 0
            let shortcutNum = (row - calcOffset) + 1
            cell.configure(with: scored, shortcutIndex: shortcutNum <= 9 ? shortcutNum : nil)
            return cell
        }
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        updateFooterHints()
    }
}
