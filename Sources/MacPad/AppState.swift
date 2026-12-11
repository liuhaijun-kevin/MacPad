import Foundation
import SwiftUI
import AppKit
import Combine

// MARK: - Single Open Document Tab

@MainActor
final class DocumentTab: ObservableObject, Identifiable {
    let id = UUID()
    @Published var fileURL: URL?
    @Published var title: String
    @Published var language: String
    @Published var encoding: TextEncodingOption = .utf8
    @Published var lineEnding: LineEndingOption = .lf
    @Published var viewMode: EditorViewMode = .edit
    @Published var isDirty: Bool = false
    @Published var isLargeFile: Bool = false
    @Published var externalChangeDetected: Bool = false

    @Published var content: String = ""
    @Published var cursorLine: Int = 1
    @Published var cursorColumn: Int = 1
    @Published var selectionLength: Int = 0
    @Published var totalLines: Int = 1
    @Published var charCount: Int = 0
    @Published var fileSizeBytes: UInt64 = 0
    @Published var tocItems: [TOCItem] = []

    var largeFileEngine: LargeFileEngine?
    @Published var largeFileReloadToken: UUID = UUID()

    private var fileWatchSource: DispatchSourceFileSystemObject?
    private var watchedFD: Int32 = -1
    var suppressNextWatchEvent: Bool = false

    init(title: String, fileURL: URL? = nil, language: String = "markdown", content: String = "") {
        self.title = title
        self.fileURL = fileURL
        self.language = language
        self.content = content
        self.totalLines = max(1, content.components(separatedBy: "\n").count)
        self.charCount = content.count
        self.viewMode = (language == "markdown") ? .split : .edit
    }

    func startWatching(onExternalChange: @escaping () -> Void) {
        stopWatching()
        guard let url = fileURL else { return }
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        watchedFD = fd
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend],
            queue: DispatchQueue.main
        )
        source.setEventHandler { [weak self] in
            guard let self = self else { return }
            if self.suppressNextWatchEvent {
                self.suppressNextWatchEvent = false
                return
            }
            self.externalChangeDetected = true
            onExternalChange()
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        fileWatchSource = source
    }

    func stopWatching() {
        fileWatchSource?.cancel()
        fileWatchSource = nil
        watchedFD = -1
    }

    deinit {
        fileWatchSource?.cancel()
    }
}

// MARK: - Global App State

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    /// Files larger than 8 MB automatically open in ultra-fast native mmap Large File Mode.
    let largeFileThresholdBytes: UInt64 = 8 * 1024 * 1024

    @Published var tabs: [DocumentTab] = []
    @Published var activeTabId: UUID?

    @Published var showSidebar: Bool = true
    @Published var sidebarMode: SidebarMode = .outline
    @Published var siblingFiles: [SiblingFileItem] = []

    @Published var themeMode: AppThemeMode = .system
    @Published var systemIsDark: Bool = false
    @Published var fontSize: CGFloat = 14
    @Published var wordWrap: Bool = true
    @Published var showWhitespace: Bool = false

    // Find-All bottom results drawer
    @Published var showFindResults: Bool = false
    @Published var findResultsQuery: String = ""
    @Published var findResults: [SearchMatch] = []
    @Published var findResultsTruncated: Bool = false

    // Large file UI state
    @Published var showLargeFileFindBar: Bool = false
    @Published var largeFileReplaceExpanded: Bool = false
    @Published var largeFileScrollRequest: (line: Int, token: UUID)? = nil

    // Modals & notifications
    @Published var showGoToLineSheet: Bool = false
    @Published var toastMessage: String? = nil
    @Published var recentFiles: [URL] = []

    let webController: WebEditorController
    private var toastTask: Task<Void, Never>?
    private var tabCancellables: [UUID: AnyCancellable] = [:]
    private var untitledCounter = 1
    private let recentFilesKey = "MacPad.RecentFiles"

    enum SidebarMode: String, CaseIterable {
        case outline = "大纲"
        case files = "文件"
    }

    var effectiveIsDark: Bool {
        switch themeMode {
        case .system: return systemIsDark
        case .light: return false
        case .dark: return true
        }
    }

    var activeTab: DocumentTab? {
        guard let id = activeTabId else { return tabs.first }
        return tabs.first(where: { $0.id == id })
    }

    init() {
        self.webController = WebEditorController()
        self.webController.appState = self
        self.systemIsDark = Self.detectSystemDarkMode()
        loadRecentFiles()
        observeSystemAppearance()
        // Open welcome/scratch tab if nothing opened from Finder
        let initial = DocumentTab(title: "未命名 1.md", fileURL: nil, language: "markdown", content: Self.welcomeMarkdown)
        tabs = [initial]
        bindTabObservation(initial)
        activeTabId = initial.id
    }

    private func bindTabObservation(_ tab: DocumentTab) {
        tabCancellables[tab.id] = tab.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
    }

    private static func detectSystemDarkMode() -> Bool {
        NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private func observeSystemAppearance() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.systemIsDark = Self.detectSystemDarkMode()
                self.webController.setTheme(isDark: self.effectiveIsDark)
            }
        }
    }

    // MARK: - Tab Lifecycle

    func newUntitledTab(language: String = "plaintext") {
        untitledCounter += 1
        let ext = language == "markdown" ? ".md" : ".txt"
        let tab = DocumentTab(title: "未命名 \(untitledCounter)\(ext)", fileURL: nil, language: language, content: "")
        tabs.append(tab)
        bindTabObservation(tab)
        selectTab(tab.id)
    }

    func selectTab(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        activeTabId = id
        showLargeFileFindBar = false
        largeFileReplaceExpanded = false
        if !tab.isLargeFile {
            webController.loadTab(tab, fontSize: fontSize, wordWrap: wordWrap, showWhitespace: showWhitespace, isDark: effectiveIsDark)
        }
        refreshSiblingFiles(for: tab.fileURL)
        if tab.language == "markdown" {
            sidebarMode = .outline
        } else if tab.fileURL != nil {
            sidebarMode = .files
        }
    }

    func selectNextTab(delta: Int) {
        guard tabs.count > 1, let activeId = activeTabId,
              let idx = tabs.firstIndex(where: { $0.id == activeId }) else { return }
        let next = (idx + delta + tabs.count) % tabs.count
        selectTab(tabs[next].id)
    }

    func closeTab(_ id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs[idx]
        if tab.isDirty {
            let alert = NSAlert()
            alert.messageText = "是否保存对「\(tab.title)」的更改？"
            alert.informativeText = "如果不保存，未保存的更改将会丢失。"
            alert.addButton(withTitle: "保存")
            alert.addButton(withTitle: "不保存")
            alert.addButton(withTitle: "取消")
            let resp = alert.runModal()
            if resp == .alertThirdButtonReturn { return }
            if resp == .alertFirstButtonReturn {
                selectTab(id)
                if !saveActiveTabSync() { return }
            }
        }
        tab.stopWatching()
        tabCancellables.removeValue(forKey: id)
        tabs.remove(at: idx)
        if tabs.isEmpty {
            let fresh = DocumentTab(title: "未命名.txt", fileURL: nil, language: "plaintext", content: "")
            tabs = [fresh]
            bindTabObservation(fresh)
            selectTab(fresh.id)
        } else if activeTabId == id {
            let nextIdx = min(idx, tabs.count - 1)
            selectTab(tabs[nextIdx].id)
        }
    }

    func closeOtherTabs(keeping id: UUID) {
        let others = tabs.filter { $0.id != id }.map(\.id)
        for oid in others { closeTab(oid) }
    }

    func closeTabsToRight(of id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }), idx + 1 < tabs.count else { return }
        let rightIds = tabs[(idx + 1)...].map(\.id)
        for rid in rightIds { closeTab(rid) }
    }

    // MARK: - Open / Save Files

    func openFileDialog() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.title = "打开文件"
        panel.begin { [weak self] resp in
            guard resp == .OK else { return }
            Task { @MainActor in
                for url in panel.urls {
                    self?.openFile(url: url)
                }
            }
        }
    }

    func openFile(url: URL, forceLargeMode: Bool = false) {
        let standardized = url.standardizedFileURL

        // If already open, activate existing tab
        if !forceLargeMode, let existing = tabs.first(where: { $0.fileURL?.standardizedFileURL == standardized }) {
            selectTab(existing.id)
            return
        }

        // Remove untouched initial welcome tab when user opens first real file
        if tabs.count == 1 && tabs[0].fileURL == nil && !tabs[0].isDirty && tabs[0].content == Self.welcomeMarkdown {
            tabCancellables.removeValue(forKey: tabs[0].id)
            tabs.removeAll()
        }

        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: standardized.path)
            let size = (attrs[.size] as? UInt64) ?? 0
            let lang = LanguageInfo.detect(url: standardized)
            let tab = DocumentTab(title: standardized.lastPathComponent, fileURL: standardized, language: lang)
            tab.fileSizeBytes = size

            if forceLargeMode || size > largeFileThresholdBytes {
                let engine = try LargeFileEngine(url: standardized)
                tab.isLargeFile = true
                tab.largeFileEngine = engine
                tab.encoding = engine.encoding
                tab.lineEnding = engine.lineEnding
                tab.totalLines = engine.lineCount
                tab.viewMode = .edit
                tab.startWatching { [weak self] in
                    self?.objectWillChange.send()
                }
                tabs.append(tab)
                bindTabObservation(tab)
                selectTab(tab.id)
                addRecentFile(standardized)
                showToast("大文件模式已秒开（\(formatByteCount(size)) · \(engine.lineCount.formatted()) 行）")
            } else {
                let data = try Data(contentsOf: standardized)
                let encoding = TextEncodingOption.detect(data: data)
                let decoded = encoding.decode(data)
                let lineEnding = LineEndingOption.detect(in: decoded)
                let normalized = LineEndingOption.normalizeToLF(decoded)

                tab.isLargeFile = false
                tab.encoding = encoding
                tab.lineEnding = lineEnding
                tab.content = normalized
                tab.totalLines = max(1, normalized.components(separatedBy: "\n").count)
                tab.charCount = normalized.count
                tab.viewMode = (lang == "markdown") ? .split : .edit
                tab.startWatching { [weak self] in
                    self?.objectWillChange.send()
                }
                tabs.append(tab)
                bindTabObservation(tab)
                selectTab(tab.id)
                addRecentFile(standardized)
            }
        } catch {
            showToast("打开失败：\(error.localizedDescription)")
        }
    }

    func reloadActiveTabFromDisk() {
        guard let tab = activeTab, let url = tab.fileURL else { return }
        do {
            if tab.isLargeFile, let engine = tab.largeFileEngine {
                try engine.reload(encoding: tab.encoding)
                tab.fileSizeBytes = engine.fileSize
                tab.totalLines = engine.lineCount
                tab.isDirty = false
                tab.externalChangeDetected = false
                tab.largeFileReloadToken = UUID()
                showToast("已重新加载文件")
            } else {
                let data = try Data(contentsOf: url)
                let decoded = tab.encoding.decode(data)
                tab.lineEnding = LineEndingOption.detect(in: decoded)
                let normalized = LineEndingOption.normalizeToLF(decoded)
                tab.content = normalized
                tab.fileSizeBytes = UInt64(data.count)
                tab.totalLines = max(1, normalized.components(separatedBy: "\n").count)
                tab.charCount = normalized.count
                tab.isDirty = false
                tab.externalChangeDetected = false
                webController.loadTab(tab, fontSize: fontSize, wordWrap: wordWrap, showWhitespace: showWhitespace, isDark: effectiveIsDark)
                showToast("已重新加载文件")
            }
        } catch {
            showToast("重新加载失败：\(error.localizedDescription)")
        }
    }

    func saveActiveTab() {
        guard let tab = activeTab else { return }
        if tab.isLargeFile {
            _ = saveActiveTabSync()
        } else {
            webController.fetchLatestContent { [weak self] latest in
                Task { @MainActor in
                    guard let self = self else { return }
                    if let latest = latest {
                        tab.content = latest
                    }
                    _ = self.saveActiveTabSync()
                }
            }
        }
    }

    @discardableResult
    func saveActiveTabSync() -> Bool {
        guard let tab = activeTab else { return false }
        guard let url = tab.fileURL else {
            return saveActiveTabAsSync()
        }
        return writeTab(tab, to: url)
    }

    func saveActiveTabAs() {
        guard let tab = activeTab else { return }
        if tab.isLargeFile {
            _ = saveActiveTabAsSync()
        } else {
            webController.fetchLatestContent { [weak self] latest in
                Task { @MainActor in
                    guard let self = self else { return }
                    if let latest = latest { tab.content = latest }
                    _ = self.saveActiveTabAsSync()
                }
            }
        }
    }

    @discardableResult
    private func saveActiveTabAsSync() -> Bool {
        guard let tab = activeTab else { return false }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = tab.title
        panel.title = "另存为"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        let ok = writeTab(tab, to: url)
        if ok {
            tab.fileURL = url
            tab.title = url.lastPathComponent
            let newLang = LanguageInfo.detect(url: url)
            tab.language = newLang
            if !tab.isLargeFile {
                webController.setLanguage(newLang)
            }
            tab.startWatching { [weak self] in self?.objectWillChange.send() }
            refreshSiblingFiles(for: url)
            addRecentFile(url)
        }
        return ok
    }

    private func writeTab(_ tab: DocumentTab, to url: URL) -> Bool {
        do {
            tab.suppressNextWatchEvent = true
            if tab.isLargeFile, let engine = tab.largeFileEngine {
                try engine.saveEdits(to: url, newEncoding: tab.encoding, newLineEnding: tab.lineEnding)
                tab.fileSizeBytes = engine.fileSize
                tab.totalLines = engine.lineCount
                tab.isDirty = false
                tab.externalChangeDetected = false
                tab.largeFileReloadToken = UUID()
                showToast("大文件已保存：\(url.lastPathComponent)")
                return true
            } else {
                let withLineEnding = tab.lineEnding.apply(toNormalizedLF: tab.content)
                let data = tab.encoding.encode(withLineEnding)
                try data.write(to: url, options: .atomic)
                tab.fileSizeBytes = UInt64(data.count)
                tab.isDirty = false
                tab.externalChangeDetected = false
                showToast("已保存：\(url.lastPathComponent)")
                return true
            }
        } catch {
            tab.suppressNextWatchEvent = false
            showToast("保存失败：\(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Encoding & Line Ending Operations

    func reopenActiveTabWithEncoding(_ encoding: TextEncodingOption) {
        guard let tab = activeTab, let url = tab.fileURL else {
            activeTab?.encoding = encoding
            return
        }
        tab.encoding = encoding
        if tab.isLargeFile, let engine = tab.largeFileEngine {
            engine.changeEncoding(encoding)
            tab.totalLines = engine.lineCount
            tab.largeFileReloadToken = UUID()
            showToast("已切换编码重新读取：\(encoding.shortName)")
        } else {
            do {
                let data = try Data(contentsOf: url)
                let decoded = encoding.decode(data)
                tab.content = LineEndingOption.normalizeToLF(decoded)
                tab.isDirty = false
                webController.loadTab(tab, fontSize: fontSize, wordWrap: wordWrap, showWhitespace: showWhitespace, isDark: effectiveIsDark)
                showToast("已按 \(encoding.shortName) 重新读取")
            } catch {
                showToast("重新读取失败：\(error.localizedDescription)")
            }
        }
    }

    func convertActiveTabEncoding(_ encoding: TextEncodingOption) {
        guard let tab = activeTab else { return }
        tab.encoding = encoding
        tab.isDirty = true
        showToast("已将保存编码设为 \(encoding.shortName)（按 ⌘S 保存生效）")
    }

    func setActiveTabLineEnding(_ le: LineEndingOption) {
        guard let tab = activeTab else { return }
        tab.lineEnding = le
        tab.isDirty = true
        showToast("换行符已切换为 \(le.rawValue)（按 ⌘S 保存生效）")
    }

    func setActiveTabLanguage(_ lang: String) {
        guard let tab = activeTab else { return }
        tab.language = lang
        if !LanguageInfo.supportsPreview(lang) && tab.viewMode != .edit {
            tab.viewMode = .edit
            webController.setViewMode(.edit)
        }
        if !tab.isLargeFile {
            webController.setLanguage(lang)
        }
    }

    func setActiveTabViewMode(_ mode: EditorViewMode) {
        guard let tab = activeTab, !tab.isLargeFile else { return }
        tab.viewMode = mode
        webController.setViewMode(mode)
    }

    // MARK: - Appearance & Editor Actions

    func setThemeMode(_ mode: AppThemeMode) {
        themeMode = mode
        webController.setTheme(isDark: effectiveIsDark)
    }

    func adjustFontSize(delta: CGFloat) {
        fontSize = max(10, min(28, fontSize + delta))
        webController.setFontSize(fontSize)
    }

    func resetFontSize() {
        fontSize = 14
        webController.setFontSize(fontSize)
    }

    func toggleWordWrap() {
        wordWrap.toggle()
        webController.setWordWrap(wordWrap)
    }

    func toggleShowWhitespace() {
        showWhitespace.toggle()
        webController.setShowWhitespace(showWhitespace)
    }

    func triggerFind(showReplace: Bool) {
        guard let tab = activeTab else { return }
        if tab.isLargeFile {
            showLargeFileFindBar = true
            if showReplace { largeFileReplaceExpanded = true }
        } else {
            webController.openFind(showReplace: showReplace)
        }
    }

    func jumpToLine(_ line: Int, column: Int = 1) {
        guard let tab = activeTab else { return }
        if tab.isLargeFile {
            largeFileScrollRequest = (line: line, token: UUID())
            tab.cursorLine = line
        } else {
            webController.goToLine(line, column: column)
        }
    }

    func transformActiveText(_ action: String) {
        guard let tab = activeTab else { return }
        if tab.isLargeFile {
            showToast("大文件模式暂不支持整文格式化，请使用查找/全部替换")
            return
        }
        webController.transformText(action)
    }

    func exportActiveDocument(format: String) {
        guard let tab = activeTab else { return }
        if tab.isLargeFile {
            showToast("大文件模式不支持渲染导出")
            return
        }
        webController.requestExport(format: format, title: tab.title)
    }

    // MARK: - Bridge Callbacks

    func handleWebContentChanged(tabId: String, content: String, totalLines: Int?, charCount: Int?) {
        guard let tab = tabs.first(where: { $0.id.uuidString == tabId }) else { return }
        tab.content = content
        tab.isDirty = true
        if let l = totalLines { tab.totalLines = l }
        if let c = charCount { tab.charCount = c }
    }

    func handleCursorChanged(tabId: String, line: Int, col: Int, selectionLength: Int, totalLines: Int?, charCount: Int?) {
        guard let tab = tabs.first(where: { $0.id.uuidString == tabId }) else { return }
        tab.cursorLine = line
        tab.cursorColumn = col
        tab.selectionLength = selectionLength
        if let l = totalLines { tab.totalLines = l }
        if let c = charCount { tab.charCount = c }
    }

    func handleTOCUpdated(tabId: String, items: [TOCItem]) {
        guard let tab = tabs.first(where: { $0.id.uuidString == tabId }) else { return }
        tab.tocItems = items
    }

    func setFindAllResults(query: String, matches: [SearchMatch], truncated: Bool) {
        findResultsQuery = query
        findResults = matches
        findResultsTruncated = truncated
        showFindResults = true
    }

    // MARK: - Sibling File Browser & Recent Files

    func refreshSiblingFiles(for url: URL?) {
        guard let dir = url?.deletingLastPathComponent() else {
            siblingFiles = []
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            guard let urls = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else {
                DispatchQueue.main.async { self.siblingFiles = [] }
                return
            }
            let items: [SiblingFileItem] = urls.compactMap { u in
                let vals = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                let isDir = vals?.isDirectory ?? false
                if isDir { return nil }
                let size = UInt64(vals?.fileSize ?? 0)
                return SiblingFileItem(url: u, name: u.lastPathComponent, isDirectory: false, fileSize: size)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

            DispatchQueue.main.async {
                self.siblingFiles = Array(items.prefix(200))
            }
        }
    }

    private func addRecentFile(_ url: URL) {
        recentFiles.removeAll(where: { $0.standardizedFileURL == url.standardizedFileURL })
        recentFiles.insert(url, at: 0)
        if recentFiles.count > 15 {
            recentFiles = Array(recentFiles.prefix(15))
        }
        UserDefaults.standard.set(recentFiles.map(\.path), forKey: recentFilesKey)
    }

    private func loadRecentFiles() {
        let paths = UserDefaults.standard.stringArray(forKey: recentFilesKey) ?? []
        recentFiles = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if !Task.isCancelled {
                await MainActor.run { self.toastMessage = nil }
            }
        }
    }

    func hasAnyUnsavedTabs() -> Bool {
        tabs.contains(where: { $0.isDirty })
    }

    static let welcomeMarkdown = """
    # 欢迎使用 MacPad

    > [!TIP]
    > **Mac 版轻量 Notepad--**：纯原生 Swift 构建，**直接读写原文件（不建库、不拷副本）**，支持大文件极速阅读/流式全部替换、多标签页、多编码（UTF-8 / GBK / UTF-16）与完整 Markdown 渲染导出。

    ## 核心能力速览

    | 功能模块 | 说明 | 快捷键 |
    | --- | --- | --- |
    | **查找 / 替换 / 全部替换** | 支持正则、大小写、全词匹配与底部「查找全部」列表 | `⌘F` / `⌥⌘F` |
    | **大文件极速模式** | 超过 8MB 自动启用原生 `mmap` 虚拟滚动，百兆日志秒开且支持流式全部替换 | `⌘L` 跳转行 |
    | **Markdown 视图切换** | 顶栏一键切换「编辑 / 分栏 / 预览」，支持大纲跳转 | `⌘1` / `⌘2` / `⌘3` |
    | **编码与换行符** | 自动识别 UTF-8 / GBK(GB18030) / UTF-16，状态栏一键转换 | 点击底部状态栏 |
    | **一键导出** | 支持导出 **PDF**、**Word（.docx）**、**HTML** 及 **复制带格式富文本** | 顶栏「导出」菜单 |

    ## Markdown 全结构示例

    ### 1. Mermaid 流程图（点击图表可放大）

    ```mermaid
    flowchart LR
        A["双击打开文件"] --> B{"大小 > 8MB ?"}
        B -->|"是"| C["原生 Swift mmap 大文件引擎"]
        B -->|"否"| D["CodeMirror 6 + 实时渲染"]
        C --> E["流式查找 / 全部替换 / 跳转行"]
        D --> F["表格 · Mermaid · 公式 · 导出 PDF/Word"]
    ```

    ### 2. 数学公式与代码高亮

    行内公式：$E = mc^2$，块级公式：

    $$
    \\text{Throughput} = \\frac{\\text{Tokens}}{\\text{TTFT} + \\text{DecodeTime}}
    $$

    ```json
    {
      "app": "MacPad",
      "mode": "direct-file-edit",
      "encodings": ["UTF-8", "GB18030", "UTF-16"],
      "exports": ["PDF", "DOCX", "HTML", "RichText"]
    }
    ```

    - [x] 把任意 `.md` / `.log` / `.json` / `.sql` / `.txt` 文件拖进窗口即可打开
    - [x] 在 Finder 右键任意文本文件 → **打开方式 → MacPad**
    """
}
