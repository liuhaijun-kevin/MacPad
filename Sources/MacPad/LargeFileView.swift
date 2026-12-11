import SwiftUI
import AppKit

// MARK: - Virtualized AppKit NSTableView for Large Files (10MB ~ 1GB+)

struct LargeFileTableRepresentable: NSViewRepresentable {
    let engine: LargeFileEngine
    let fontSize: CGFloat
    let isDark: Bool
    let highlightQuery: String
    let caseSensitive: Bool
    let useRegex: Bool
    let scrollToLineRequest: (line: Int, token: UUID)?
    let reloadToken: UUID
    let onSelectLine: (Int) -> Void
    let onDoubleClickLine: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true

        let tableView = CopyableTableView()
        tableView.headerView = nil
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.selectionHighlightStyle = .regular
        tableView.allowsMultipleSelection = true
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.rowHeight = ceil(fontSize * 1.55)
        tableView.gridStyleMask = []
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle

        let gutterCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("lineNo"))
        gutterCol.width = 72
        gutterCol.minWidth = 56
        gutterCol.maxWidth = 110
        gutterCol.isEditable = false
        tableView.addTableColumn(gutterCol)

        let textCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("content"))
        textCol.width = 1600
        textCol.minWidth = 600
        textCol.resizingMask = .autoresizingMask
        textCol.isEditable = false
        tableView.addTableColumn(textCol)

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.target = context.coordinator
        tableView.doubleAction = #selector(Coordinator.handleDoubleClick(_:))
        tableView.onCopyRequested = { [weak coordinator = context.coordinator] in
            coordinator?.copySelectedLines()
        }

        scrollView.documentView = tableView
        context.coordinator.tableView = tableView
        context.coordinator.applyAppearance(scrollView: scrollView, tableView: tableView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coord = context.coordinator
        let oldParent = coord.parent
        coord.parent = self
        coord.updateHighlightRegex()

        guard let tableView = coord.tableView else { return }
        coord.applyAppearance(scrollView: scrollView, tableView: tableView)

        let newRowHeight = ceil(fontSize * 1.55)
        if abs(tableView.rowHeight - newRowHeight) > 0.5 {
            tableView.rowHeight = newRowHeight
        }

        // Dynamic gutter width based on digit count
        let digits = max(4, String(engine.lineCount).count)
        let gutterWidth = CGFloat(digits) * (fontSize * 0.65) + 22
        if let gutterCol = tableView.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("lineNo")),
           abs(gutterCol.width - gutterWidth) > 2 {
            gutterCol.width = gutterWidth
        }

        let needsReload = oldParent.reloadToken != reloadToken ||
            oldParent.engine !== engine ||
            oldParent.fontSize != fontSize ||
            oldParent.isDark != isDark ||
            oldParent.highlightQuery != highlightQuery ||
            oldParent.caseSensitive != caseSensitive ||
            oldParent.useRegex != useRegex

        if needsReload {
            let savedSelection = tableView.selectedRowIndexes
            tableView.reloadData()
            if !savedSelection.isEmpty, let first = savedSelection.first, first < engine.lineCount {
                tableView.selectRowIndexes(IndexSet(integer: first), byExtendingSelection: false)
            }
        }

        if let req = scrollToLineRequest, coord.lastScrollToken != req.token {
            coord.lastScrollToken = req.token
            let row = max(0, min(engine.lineCount - 1, req.line - 1))
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            tableView.scrollRowToVisible(row)
            // Center row in viewport if possible
            let visibleRect = scrollView.contentView.bounds
            let rowRect = tableView.rect(ofRow: row)
            let centeredY = max(0, rowRect.midY - visibleRect.height / 2)
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: centeredY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    final class CopyableTableView: NSTableView {
        var onCopyRequested: (() -> Void)?

        @objc func copy(_ sender: Any?) {
            onCopyRequested?()
        }

        override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
            if item.action == #selector(copy(_:)) {
                return selectedRowIndexes.count > 0
            }
            return super.validateUserInterfaceItem(item)
        }
    }

    final class Coordinator: NSObject, NSTableViewDelegate, NSTableViewDataSource {
        var parent: LargeFileTableRepresentable
        weak var tableView: NSTableView?
        var lastScrollToken: UUID?
        var highlightRegex: NSRegularExpression?

        init(parent: LargeFileTableRepresentable) {
            self.parent = parent
            super.init()
            updateHighlightRegex()
        }

        func updateHighlightRegex() {
            let q = parent.highlightQuery
            guard !q.isEmpty else {
                highlightRegex = nil
                return
            }
            let pattern = parent.useRegex ? q : NSRegularExpression.escapedPattern(for: q)
            var opts: NSRegularExpression.Options = []
            if !parent.caseSensitive { opts.insert(.caseInsensitive) }
            highlightRegex = try? NSRegularExpression(pattern: pattern, options: opts)
        }

        func applyAppearance(scrollView: NSScrollView, tableView: NSTableView) {
            let bg = parent.isDark
                ? NSColor(calibratedRed: 0.086, green: 0.094, blue: 0.114, alpha: 1.0)
                : NSColor.white
            scrollView.backgroundColor = bg
            tableView.backgroundColor = bg
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            parent.engine.lineCount
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let colId = tableColumn?.identifier else { return nil }
            let monoFont = NSFont.monospacedSystemFont(ofSize: parent.fontSize, weight: .regular)

            if colId.rawValue == "lineNo" {
                let id = NSUserInterfaceItemIdentifier("LineNoCell")
                let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView) ?? {
                    let c = NSTableCellView()
                    c.identifier = id
                    let tf = NSTextField(labelWithString: "")
                    tf.alignment = .right
                    tf.lineBreakMode = .byClipping
                    tf.translatesAutoresizingMaskIntoConstraints = false
                    c.addSubview(tf)
                    c.textField = tf
                    NSLayoutConstraint.activate([
                        tf.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 4),
                        tf.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -10),
                        tf.centerYAnchor.constraint(equalTo: c.centerYAnchor)
                    ])
                    return c
                }()

                let isEdited = parent.engine.editedLines[row] != nil
                cell.textField?.font = NSFont.monospacedDigitSystemFont(ofSize: max(11, parent.fontSize - 1.5), weight: isEdited ? .semibold : .regular)
                cell.textField?.stringValue = isEdited ? "● \(row + 1)" : "\(row + 1)"
                cell.textField?.textColor = isEdited
                    ? NSColor.systemOrange
                    : (parent.isDark ? NSColor(white: 0.48, alpha: 1.0) : NSColor(white: 0.55, alpha: 1.0))
                return cell
            } else {
                let id = NSUserInterfaceItemIdentifier("ContentCell")
                let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView) ?? {
                    let c = NSTableCellView()
                    c.identifier = id
                    let tf = NSTextField(labelWithString: "")
                    tf.lineBreakMode = .byClipping
                    tf.maximumNumberOfLines = 1
                    tf.allowsDefaultTighteningForTruncation = false
                    tf.translatesAutoresizingMaskIntoConstraints = false
                    c.addSubview(tf)
                    c.textField = tf
                    NSLayoutConstraint.activate([
                        tf.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 6),
                        tf.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -6),
                        tf.centerYAnchor.constraint(equalTo: c.centerYAnchor)
                    ])
                    return c
                }()

                let text = parent.engine.lineText(at: row, maxChars: 4096)
                cell.textField?.attributedStringValue = styledLine(text, font: monoFont)
                return cell
            }
        }

        private func styledLine(_ text: String, font: NSFont) -> NSAttributedString {
            let fg: NSColor
            let upper = text.prefix(256)
            if upper.contains("ERROR") || upper.contains("FATAL") || upper.contains("Exception") {
                fg = parent.isDark ? NSColor(calibratedRed: 1.0, green: 0.48, blue: 0.45, alpha: 1) : NSColor(calibratedRed: 0.78, green: 0.12, blue: 0.16, alpha: 1)
            } else if upper.contains("WARN") {
                fg = parent.isDark ? NSColor(calibratedRed: 0.95, green: 0.73, blue: 0.28, alpha: 1) : NSColor(calibratedRed: 0.65, green: 0.42, blue: 0.0, alpha: 1)
            } else if upper.contains("INFO") {
                fg = parent.isDark ? NSColor(calibratedRed: 0.88, green: 0.92, blue: 0.96, alpha: 1) : NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.16, alpha: 1)
            } else if upper.contains("DEBUG") || upper.contains("TRACE") {
                fg = parent.isDark ? NSColor(white: 0.62, alpha: 1) : NSColor(white: 0.42, alpha: 1)
            } else {
                fg = parent.isDark ? NSColor(calibratedRed: 0.90, green: 0.93, blue: 0.95, alpha: 1) : NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.16, alpha: 1)
            }

            let attr = NSMutableAttributedString(string: text, attributes: [
                .font: font,
                .foregroundColor: fg
            ])

            if let regex = highlightRegex, !text.isEmpty {
                let nsText = text as NSString
                let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
                let hlBg = NSColor(calibratedRed: 1.0, green: 0.80, blue: 0.0, alpha: parent.isDark ? 0.45 : 0.50)
                let hlFg = parent.isDark ? NSColor.white : NSColor.black
                for m in matches.prefix(100) {
                    attr.addAttributes([.backgroundColor: hlBg, .foregroundColor: hlFg], range: m.range)
                }
            }
            return attr
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let tv = tableView, tv.selectedRow >= 0 else { return }
            parent.onSelectLine(tv.selectedRow + 1)
        }

        @objc func handleDoubleClick(_ sender: Any?) {
            guard let tv = tableView, tv.clickedRow >= 0 else { return }
            parent.onDoubleClickLine(tv.clickedRow + 1)
        }

        func copySelectedLines() {
            guard let tv = tableView, !tv.selectedRowIndexes.isEmpty else { return }
            var lines: [String] = []
            lines.reserveCapacity(min(tv.selectedRowIndexes.count, 5000))
            for idx in tv.selectedRowIndexes.prefix(5000) {
                lines.append(parent.engine.fullLineText(at: idx))
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        }
    }
}

// MARK: - Complete Large File Workspace (Banner + Find/Replace/Replace-All + Inline Line Editor)

struct LargeFileWorkspaceView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var tab: DocumentTab

    @State private var query: String = ""
    @State private var replacement: String = ""
    @State private var caseSensitive: Bool = false
    @State private var wholeWord: Bool = false
    @State private var useRegex: Bool = false
    @State private var showReplaceRow: Bool = false

    @State private var isSearching: Bool = false
    @State private var isReplacingAll: Bool = false
    @State private var replaceProgress: Double = 0
    @State private var currentMatchIndex: Int = 0
    @State private var matches: [SearchMatch] = []
    @State private var matchesTruncated: Bool = false

    @State private var editingLineNumber: Int? = nil
    @State private var editingLineText: String = ""
    @State private var showReplaceAllConfirm: Bool = false

    private var isDark: Bool { appState.effectiveIsDark }

    var body: some View {
        VStack(spacing: 0) {
            // Top Large File Info & Action Banner (Soft Rounded Pill Style)
            if let engine = tab.largeFileEngine {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 11))
                        Text("大文件极速模式")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundColor(.orange)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(Color.orange.opacity(isDark ? 0.18 : 0.12)))

                    Text("\(formatByteCount(engine.fileSize)) · \(engine.lineCount.formatted()) 行 · 双击任意行可编辑")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)

                    Spacer()

                    SoftPillButton(title: "顶部", isDark: isDark) {
                        appState.jumpToLine(1)
                    }

                    SoftPillButton(title: "末尾 Tail", isDark: isDark) {
                        appState.jumpToLine(engine.lineCount)
                    }

                    SoftPillButton(icon: "magnifyingglass", title: "查找 / 替换", isDark: isDark) {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            appState.showLargeFileFindBar.toggle()
                        }
                    }

                    if engine.hasUnsavedEdits {
                        SoftPillButton(icon: "checkmark", title: "保存修改 (\(engine.editedLines.count))", prominent: true, isDark: isDark) {
                            appState.saveActiveTab()
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(SoftTheme.chromeBg(isDark).opacity(0.45))

                Rectangle().fill(SoftTheme.hairline(isDark)).frame(height: 0.5)

                // Large-File Find & Replace Bar (Soft Rounded Card Style)
                if appState.showLargeFileFindBar {
                    VStack(spacing: 8) {
                        HStack(spacing: 6) {
                            SoftGhostButton(icon: showReplaceRow ? "chevron.down" : "chevron.right", isDark: isDark, help: "展开/收起替换") {
                                withAnimation(.easeInOut(duration: 0.14)) {
                                    showReplaceRow.toggle()
                                }
                            }

                            TextField("在大文件中查找（回车搜索）...", text: $query)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12.5, design: .monospaced))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(SoftTheme.canvasBg(isDark)))
                                .overlay(Capsule().stroke(SoftTheme.hairline(isDark), lineWidth: 1))
                                .onSubmit { runSearch(jumpFirst: true) }

                            SoftPillToggle(label: "Aa", isOn: $caseSensitive, isDark: isDark, helpText: "区分大小写")
                            SoftPillToggle(label: "W", isOn: $wholeWord, isDark: isDark, helpText: "全词匹配")
                            SoftPillToggle(label: ".*", isOn: $useRegex, isDark: isDark, helpText: "正则表达式")

                            if isSearching {
                                ProgressView().controlSize(.small)
                            } else if !matches.isEmpty {
                                Text("\(currentMatchIndex + 1)/\(matches.count)\(matchesTruncated ? "+" : "")")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 6)
                            }

                            SoftGhostButton(icon: "arrow.up", isDark: isDark, help: "上一个") {
                                navigateMatch(delta: -1)
                            }
                            .disabled(matches.isEmpty)

                            SoftGhostButton(icon: "arrow.down", isDark: isDark, help: "下一个") {
                                navigateMatch(delta: 1)
                            }
                            .disabled(matches.isEmpty)

                            SoftPillButton(title: "查找全部", isDark: isDark) {
                                runSearch(jumpFirst: true)
                            }
                            .disabled(query.isEmpty || isSearching)

                            SoftGhostButton(icon: "xmark", isDark: isDark, help: "关闭") {
                                appState.showLargeFileFindBar = false
                            }
                        }

                        if showReplaceRow || appState.largeFileReplaceExpanded {
                            HStack(spacing: 6) {
                                Spacer().frame(width: 28)
                                TextField("替换为...", text: $replacement)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(SoftTheme.canvasBg(isDark)))
                                    .overlay(Capsule().stroke(SoftTheme.hairline(isDark), lineWidth: 1))

                                SoftPillButton(title: "替换当前行", isDark: isDark) {
                                    replaceCurrentLine()
                                }
                                .disabled(query.isEmpty || isReplacingAll)

                                SoftPillButton(title: "全部替换并保存", prominent: true, isDark: isDark) {
                                    showReplaceAllConfirm = true
                                }
                                .disabled(query.isEmpty || isReplacingAll)

                                if isReplacingAll {
                                    ProgressView(value: replaceProgress)
                                        .frame(width: 90)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(SoftTheme.chromeBg(isDark).opacity(0.65))
                    .onChange(of: appState.largeFileReplaceExpanded) { _, val in
                        if val { showReplaceRow = true }
                    }
                    .alert("大文件流式全部替换", isPresented: $showReplaceAllConfirm) {
                        Button("取消", role: .cancel) {}
                        Button("确认全部替换", role: .destructive) {
                            runReplaceAll()
                        }
                    } message: {
                        Text("将在「\(tab.title)」中以流式低内存方式将所有匹配「\(query)」的内容替换为「\(replacement)」并原子写入原文件，确认执行吗？")
                    }

                    Rectangle().fill(SoftTheme.hairline(isDark)).frame(height: 0.5)
                }

                // Virtualized Native NSTableView
                LargeFileTableRepresentable(
                    engine: engine,
                    fontSize: appState.fontSize,
                    isDark: appState.effectiveIsDark,
                    highlightQuery: appState.showLargeFileFindBar ? query : "",
                    caseSensitive: caseSensitive,
                    useRegex: useRegex,
                    scrollToLineRequest: appState.largeFileScrollRequest,
                    reloadToken: tab.largeFileReloadToken,
                    onSelectLine: { lineNum in
                        tab.cursorLine = lineNum
                        tab.cursorColumn = 1
                    },
                    onDoubleClickLine: { lineNum in
                        editingLineNumber = lineNum
                        editingLineText = engine.fullLineText(at: lineNum - 1)
                    }
                )

                // Inline Line Editor Bar (Soft Rounded Bar)
                if let editLine = editingLineNumber {
                    Rectangle().fill(SoftTheme.hairline(isDark)).frame(height: 0.5)
                    HStack(spacing: 8) {
                        Text("编辑第 \(editLine) 行")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.accentColor)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.accentColor.opacity(isDark ? 0.18 : 0.10)))

                        TextField("", text: $editingLineText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5, design: .monospaced))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(SoftTheme.canvasBg(isDark)))
                            .overlay(Capsule().stroke(SoftTheme.hairline(isDark), lineWidth: 1))
                            .onSubmit { commitInlineEdit(lineNum: editLine) }

                        SoftPillButton(title: "应用", prominent: true, isDark: isDark) {
                            commitInlineEdit(lineNum: editLine)
                        }
                        SoftPillButton(title: "取消", isDark: isDark) {
                            editingLineNumber = nil
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(SoftTheme.chromeBg(isDark).opacity(0.65))
                }
            }
        }
    }

    private func commitInlineEdit(lineNum: Int) {
        guard let engine = tab.largeFileEngine else { return }
        engine.setLineText(at: lineNum - 1, text: editingLineText)
        tab.isDirty = true
        tab.largeFileReloadToken = UUID()
        editingLineNumber = nil
        appState.showToast("第 \(lineNum) 行已暂存修改（按 ⌘S 保存到文件）")
    }

    private func runSearch(jumpFirst: Bool) {
        guard let engine = tab.largeFileEngine, !query.isEmpty else { return }
        isSearching = true
        let q = query
        let opts = LargeFileEngine.SearchOptions(
            caseSensitive: caseSensitive,
            wholeWord: wholeWord,
            useRegex: useRegex,
            maxResults: 5000
        )
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let res = try engine.search(query: q, options: opts)
                DispatchQueue.main.async {
                    self.isSearching = false
                    self.matches = res.matches
                    self.matchesTruncated = res.truncated
                    self.currentMatchIndex = 0
                    appState.setFindAllResults(query: q, matches: res.matches, truncated: res.truncated)
                    if jumpFirst, let first = res.matches.first {
                        appState.jumpToLine(first.lineNumber)
                    } else if res.matches.isEmpty {
                        appState.showToast("未找到匹配项「\(q)」")
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.isSearching = false
                    appState.showToast("查找失败：\(error.localizedDescription)")
                }
            }
        }
    }

    private func navigateMatch(delta: Int) {
        guard !matches.isEmpty else { return }
        currentMatchIndex = (currentMatchIndex + delta + matches.count) % matches.count
        appState.jumpToLine(matches[currentMatchIndex].lineNumber)
    }

    private func replaceCurrentLine() {
        guard let engine = tab.largeFileEngine, !query.isEmpty else { return }
        let lineToReplace = !matches.isEmpty ? matches[currentMatchIndex].lineNumber : max(1, tab.cursorLine)
        let col = !matches.isEmpty ? matches[currentMatchIndex].column : 1
        let opts = LargeFileEngine.SearchOptions(caseSensitive: caseSensitive, wholeWord: wholeWord, useRegex: useRegex)
        do {
            let ok = try engine.replaceInLine(lineNumber: lineToReplace, column: col, query: query, replacement: replacement, options: opts)
            if ok {
                tab.isDirty = true
                tab.largeFileReloadToken = UUID()
                appState.showToast("已替换第 \(lineToReplace) 行（按 ⌘S 保存）")
                if !matches.isEmpty {
                    navigateMatch(delta: 1)
                }
            } else {
                appState.showToast("当前行未匹配到内容")
            }
        } catch {
            appState.showToast("替换失败：\(error.localizedDescription)")
        }
    }

    private func runReplaceAll() {
        guard let engine = tab.largeFileEngine, !query.isEmpty else { return }
        isReplacingAll = true
        replaceProgress = 0
        let q = query
        let r = replacement
        let opts = LargeFileEngine.SearchOptions(caseSensitive: caseSensitive, wholeWord: wholeWord, useRegex: useRegex)
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let res = try engine.replaceAllAndSave(query: q, replacement: r, options: opts) { p in
                    DispatchQueue.main.async { self.replaceProgress = p }
                }
                DispatchQueue.main.async {
                    self.isReplacingAll = false
                    self.matches = []
                    tab.isDirty = false
                    tab.totalLines = engine.lineCount
                    tab.fileSizeBytes = engine.fileSize
                    tab.largeFileReloadToken = UUID()
                    appState.showFindResults = false
                    appState.showToast(String(format: "已全部替换 %d 处并保存（耗时 %.2f 秒）", res.replacedCount, res.elapsedSeconds))
                }
            } catch {
                DispatchQueue.main.async {
                    self.isReplacingAll = false
                    appState.showToast("全部替换失败：\(error.localizedDescription)")
                }
            }
        }
    }
}
