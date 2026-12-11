import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct MainWindowView: View {
    @ObservedObject var appState: AppState
    @State private var goToLineInput: String = ""

    private var isDark: Bool { appState.effectiveIsDark }

    var body: some View {
        ZStack {
            // Soft outer macOS chrome surface (#F6F7F9 / #14161A)
            SoftTheme.chromeBg(isDark)
                .ignoresSafeArea()

            HStack(spacing: 0) {
                // Left Airy Sidebar (with integrated traffic-light spacing)
                if appState.showSidebar {
                    SidebarPanelView(appState: appState)
                        .frame(width: 232)
                }

                // Right Main Column: Top Floating Header + Rounded White Canvas Card + Subtle Status Bar
                VStack(spacing: 0) {
                    TopChromeBarView(appState: appState)

                    // Floating Rounded Content Card (like modern macOS / Antigravity canvas)
                    VStack(spacing: 0) {
                        if let tab = appState.activeTab, tab.externalChangeDetected {
                            ExternalChangeBanner(tab: tab, appState: appState)
                            Rectangle()
                                .fill(SoftTheme.hairline(isDark))
                                .frame(height: 0.5)
                        }

                        ZStack {
                            if let tab = appState.activeTab {
                                if tab.isLargeFile {
                                    LargeFileWorkspaceView(appState: appState, tab: tab)
                                } else {
                                    WebEditorView(controller: appState.webController)
                                }
                            } else {
                                EmptyStateView(appState: appState)
                            }

                            // Soft Pill Toast Notification
                            if let toast = appState.toastMessage {
                                VStack {
                                    Spacer()
                                    Text(toast)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(SoftTheme.inkPrimaryFg(isDark))
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                        .background(
                                            Capsule()
                                                .fill(SoftTheme.inkPrimaryBg(isDark).opacity(0.92))
                                                .shadow(color: Color.black.opacity(0.18), radius: 12, x: 0, y: 4)
                                        )
                                        .padding(.bottom, 18)
                                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                                }
                                .allowsHitTesting(false)
                            }
                        }

                        if appState.showFindResults {
                            Rectangle()
                                .fill(SoftTheme.hairline(isDark))
                                .frame(height: 0.5)
                            FindResultsDrawerView(appState: appState)
                                .frame(height: 196)
                        }
                    }
                    .background(SoftTheme.canvasBg(isDark))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(SoftTheme.hairline(isDark), lineWidth: 0.75)
                    )
                    .shadow(color: Color.black.opacity(isDark ? 0.24 : 0.045), radius: 10, x: 0, y: 2)
                    .padding(.leading, appState.showSidebar ? 2 : 8)
                    .padding(.trailing, 8)
                    .padding(.top, 2)

                    StatusBarView(appState: appState)
                }
            }
            .ignoresSafeArea(.container, edges: .top)
        }
        .background(WindowChromeConfigurator(isDark: isDark))
        .preferredColorScheme(preferredScheme)
        .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            handleFileDrop(providers: providers)
        }
        .sheet(isPresented: $appState.showGoToLineSheet) {
            GoToLineModal(appState: appState, lineInput: $goToLineInput)
        }
        .frame(minWidth: 860, minHeight: 560)
    }

    private var preferredScheme: ColorScheme? {
        switch appState.themeMode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    private func handleFileDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for p in providers {
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url: URL?
                    if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let u = item as? URL {
                        url = u
                    } else {
                        url = nil
                    }
                    if let fileURL = url, fileURL.isFileURL {
                        Task { @MainActor in
                            appState.openFile(url: fileURL)
                        }
                    }
                }
            }
        }
        return handled
    }
}

// MARK: - Unified Top Header (Soft Pill Tabs + Minimal Ghost Action Bar)

struct TopChromeBarView: View {
    @ObservedObject var appState: AppState
    private var isDark: Bool { appState.effectiveIsDark }

    var body: some View {
        VStack(spacing: 4) {
            // Row 1: Traffic-light clearance (if sidebar hidden) + Soft Pill Tabs + Right Quick Actions
            HStack(spacing: 6) {
                if !appState.showSidebar {
                    Spacer().frame(width: 72)
                    SoftGhostButton(icon: "sidebar.left", isDark: isDark, help: "显示侧边栏 (⌘B)") {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            appState.showSidebar = true
                        }
                    }
                }

                // Multi-Tab Pill Strip
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(appState.tabs) { tab in
                            TabItemChip(
                                tab: tab,
                                isActive: tab.id == appState.activeTabId,
                                onSelect: { appState.selectTab(tab.id) },
                                onClose: { appState.closeTab(tab.id) },
                                appState: appState
                            )
                        }

                        SoftGhostButton(icon: "plus", isDark: isDark, help: "新建标签页 (⌘N)") {
                            appState.newUntitledTab(language: "markdown")
                        }
                    }
                    .padding(.vertical, 2)
                }

                Spacer(minLength: 4)

                // View Mode Soft Pill Switcher (only for Markdown / CSV / HTML)
                if let tab = appState.activeTab {
                    ActiveViewModeSwitcher(tab: tab, appState: appState, isDark: isDark)
                }

                // Compact Action Pills (Clean, Airy, Borderless Ghost Style)
                HStack(spacing: 2) {
                    SoftGhostButton(icon: "magnifyingglass", isDark: isDark, help: "查找 (⌘F)") {
                        appState.triggerFind(showReplace: false)
                    }

                    SoftGhostButton(icon: "arrow.2.squarepath", isDark: isDark, help: "查找与替换 (⌥⌘F)") {
                        appState.triggerFind(showReplace: true)
                    }

                    SoftGhostButton(icon: "arrow.right.to.line", isDark: isDark, help: "跳转到行 (⌘L)") {
                        appState.showGoToLineSheet = true
                    }

                    Menu {
                        Section("结构化格式化") {
                            Button("JSON 格式化（美化）") { appState.transformActiveText("formatJson") }
                            Button("JSON 压缩（单行）") { appState.transformActiveText("minifyJson") }
                            Button("XML / HTML 格式化") { appState.transformActiveText("formatXml") }
                        }
                        Section("行操作") {
                            Button("行升序排序 (A → Z)") { appState.transformActiveText("sortAsc") }
                            Button("行降序排序 (Z → A)") { appState.transformActiveText("sortDesc") }
                            Button("去除重复行") { appState.transformActiveText("dedupeLines") }
                            Button("删除空白行") { appState.transformActiveText("removeEmptyLines") }
                            Button("去除行尾空格") { appState.transformActiveText("trimTrailing") }
                        }
                        Section("文本转换") {
                            Button("全部转大写") { appState.transformActiveText("toUpper") }
                            Button("全部转小写") { appState.transformActiveText("toLower") }
                            Button("Base64 编码") { appState.transformActiveText("base64Encode") }
                            Button("Base64 解码") { appState.transformActiveText("base64Decode") }
                            Button("URL 编码") { appState.transformActiveText("urlEncode") }
                            Button("URL 解码") { appState.transformActiveText("urlDecode") }
                        }
                        Divider()
                        Button(appState.wordWrap ? "✓ 自动换行（点击关闭）" : "开启自动换行") {
                            appState.toggleWordWrap()
                        }
                        Button(appState.showWhitespace ? "✓ 显示空白字符（点击隐藏）" : "显示空白字符") {
                            appState.toggleShowWhitespace()
                        }
                    } label: {
                        SoftMenuLabel(icon: "wand.and.stars", title: "工具", isDark: isDark, showChevron: true)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()

                    Menu {
                        Button {
                            appState.exportActiveDocument(format: "pdf")
                        } label: {
                            Label("导出 PDF…", systemImage: "doc.fill")
                        }
                        Button {
                            appState.exportActiveDocument(format: "docx")
                        } label: {
                            Label("导出 Word (.docx)…", systemImage: "doc.text.fill")
                        }
                        Button {
                            appState.exportActiveDocument(format: "html")
                        } label: {
                            Label("导出独立 HTML…", systemImage: "globe")
                        }
                        Divider()
                        Button {
                            appState.exportActiveDocument(format: "richText")
                        } label: {
                            Label("复制带格式富文本（微信/飞书/Word）", systemImage: "doc.on.clipboard")
                        }
                    } label: {
                        SoftMenuLabel(icon: "square.and.arrow.up", title: "导出", isDark: isDark, showChevron: true)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(appState.activeTab?.isLargeFile == true)

                    Menu {
                        ForEach(AppThemeMode.allCases) { mode in
                            Button {
                                appState.setThemeMode(mode)
                            } label: {
                                if appState.themeMode == mode {
                                    Label(mode.title, systemImage: "checkmark")
                                } else {
                                    Text(mode.title)
                                }
                            }
                        }
                    } label: {
                        SoftMenuLabel(icon: isDark ? "moon.stars" : "sun.max", isDark: isDark, showChevron: false)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("切换外观主题")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
        }
    }
}

struct ActiveViewModeSwitcher: View {
    @ObservedObject var tab: DocumentTab
    @ObservedObject var appState: AppState
    let isDark: Bool

    var body: some View {
        if !tab.isLargeFile && LanguageInfo.supportsPreview(tab.language) {
            SoftSegmentedPill(
                items: EditorViewMode.allCases,
                selection: tab.viewMode,
                titleOf: \.title,
                isDark: isDark,
                onSelect: { appState.setActiveTabViewMode($0) }
            )
        }
    }
}

struct TabItemChip: View {
    @ObservedObject var tab: DocumentTab
    let isActive: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    @ObservedObject var appState: AppState
    @State private var isHovered = false

    private var isDark: Bool { appState.effectiveIsDark }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: iconName)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(tab.isLargeFile ? .orange : (isActive ? .primary.opacity(0.85) : .secondary))

            Text(tab.title)
                .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                .foregroundColor(isActive ? .primary : .secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 165)

            if tab.isDirty {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 5.5, height: 5.5)
            }

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(.secondary)
                    .frame(width: 15, height: 15)
                    .background(isHovered ? SoftTheme.hoverFill(isDark) : Color.clear)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(isActive || isHovered ? 0.85 : 0.0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5.5)
        .background(
            Capsule()
                .fill(
                    isActive
                        ? SoftTheme.elevatedBg(isDark)
                        : (isHovered ? SoftTheme.hoverFill(isDark) : Color.clear)
                )
                .shadow(color: isActive ? Color.black.opacity(isDark ? 0.25 : 0.06) : .clear, radius: 4, x: 0, y: 1)
        )
        .overlay(
            Capsule()
                .stroke(isActive ? SoftTheme.hairline(isDark) : Color.clear, lineWidth: 0.75)
        )
        .contentShape(Capsule())
        .onTapGesture(perform: onSelect)
        .onHover { isHovered = $0 }
        .contextMenu {
            if let url = tab.fileURL {
                Button("在 Finder 中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                Button("复制完整路径") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.path, forType: .string)
                    appState.showToast("已复制路径")
                }
                Divider()
            }
            Button("关闭当前标签页") { appState.closeTab(tab.id) }
            Button("关闭其他标签页") { appState.closeOtherTabs(keeping: tab.id) }
            Button("关闭右侧标签页") { appState.closeTabsToRight(of: tab.id) }
        }
    }

    private var iconName: String {
        if tab.isLargeFile { return "bolt.fill" }
        switch tab.language {
        case "markdown": return "doc.richtext"
        case "json": return "curlybraces"
        case "sql": return "cylinder.split.1x2"
        case "csv": return "tablecells"
        case "log": return "text.alignleft"
        case "html", "xml": return "chevron.left.forwardslash.chevron.right"
        default: return "doc.text"
        }
    }
}

// MARK: - External File Change Notification Banner (Soft Pill Style)

struct ExternalChangeBanner: View {
    @ObservedObject var tab: DocumentTab
    @ObservedObject var appState: AppState
    private var isDark: Bool { appState.effectiveIsDark }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .foregroundColor(.orange)
            Text("「\(tab.title)」已在外部程序发生修改")
                .font(.system(size: 12, weight: .medium))
            Spacer()
            SoftPillButton(title: "重新加载", prominent: true, isDark: isDark) {
                appState.reloadActiveTabFromDisk()
            }
            SoftPillButton(title: "忽略", isDark: isDark) {
                tab.externalChangeDetected = false
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(isDark ? 0.14 : 0.08))
    }
}

// MARK: - Left Airy Sidebar (Matching Reference Screenshot Feel)

struct SidebarPanelView: View {
    @ObservedObject var appState: AppState
    private var isDark: Bool { appState.effectiveIsDark }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top Traffic-Light Row + Sidebar Toggle & Quick Search
            HStack(spacing: 4) {
                Spacer().frame(width: 72) // Leave clean room for macOS red/yellow/green traffic lights
                SoftGhostButton(icon: "sidebar.left", isDark: isDark, help: "收起侧边栏 (⌘B)") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        appState.showSidebar = false
                    }
                }
                Spacer()
                SoftGhostButton(icon: "magnifyingglass", isDark: isDark, help: "查找 (⌘F)") {
                    appState.triggerFind(showReplace: false)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 38)
            .padding(.bottom, 6)

            // Primary Quick Actions (Clean Pill Rows like "+ New Conversation")
            VStack(spacing: 2) {
                SidebarQuickActionRow(icon: "plus", title: "新建文档", isDark: isDark) {
                    appState.newUntitledTab(language: "markdown")
                }
                SidebarQuickActionRow(icon: "folder", title: "打开文件…", isDark: isDark) {
                    appState.openFileDialog()
                }
                SidebarQuickActionRow(icon: "square.and.arrow.down", title: "保存当前", trailingBadge: appState.activeTab?.isDirty == true ? "未保存" : nil, isDark: isDark) {
                    appState.saveActiveTab()
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)

            // Soft Pill Switcher: 大纲 / 文件
            HStack {
                SoftSegmentedPill(
                    items: SidebarTabItem.allCases,
                    selection: appState.sidebarMode == .outline ? .outline : .files,
                    titleOf: \.title,
                    isDark: isDark,
                    onSelect: { item in
                        appState.sidebarMode = (item == .outline) ? .outline : .files
                    }
                )
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            if appState.sidebarMode == .outline {
                outlineList
            } else {
                filesList
            }

            Spacer(minLength: 0)

            // Bottom subtle settings/stats footer
            HStack(spacing: 6) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                Text("MacPad")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                Text("直连原文件")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary.opacity(0.75))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(SoftTheme.subtlePillFill(isDark)))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private enum SidebarTabItem: String, CaseIterable, Identifiable {
        case outline, files
        var id: String { rawValue }
        var title: String { self == .outline ? "目录大纲" : "文件列表" }
    }

    @ViewBuilder
    private var outlineList: some View {
        if let tab = appState.activeTab, !tab.tocItems.isEmpty {
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(tab.tocItems) { item in
                        SidebarListRow(
                            title: item.text,
                            icon: nil,
                            indent: CGFloat(max(0, item.level - 1) * 11),
                            isSelected: false,
                            isBold: item.level == 1,
                            trailingText: nil,
                            truncation: .tail,
                            isDark: isDark
                        ) {
                            appState.webController.scrollToHeading(slug: item.slug, line: item.line)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 2)
                .padding(.bottom, 12)
            }
        } else {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "list.bullet.indent")
                    .font(.system(size: 20, weight: .light))
                    .foregroundColor(.secondary.opacity(0.45))
                Text("暂无目录大纲")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary.opacity(0.75))
                Spacer()
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var filesList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 2) {
                Text("已打开")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary.opacity(0.85))
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    .padding(.bottom, 4)

                ForEach(appState.tabs) { t in
                    SidebarListRow(
                        title: t.title,
                        icon: t.isLargeFile ? "bolt.fill" : "doc.text",
                        indent: 0,
                        isSelected: t.id == appState.activeTabId,
                        isBold: t.id == appState.activeTabId,
                        trailingText: t.isDirty ? "●" : nil,
                        isDark: isDark
                    ) {
                        appState.selectTab(t.id)
                    }
                }

                if !appState.siblingFiles.isEmpty {
                    Text("同目录文件")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.85))
                        .padding(.horizontal, 12)
                        .padding(.top, 14)
                        .padding(.bottom, 4)

                    ForEach(appState.siblingFiles) { item in
                        SidebarListRow(
                            title: item.name,
                            icon: "doc",
                            indent: 0,
                            isSelected: item.url.standardizedFileURL == appState.activeTab?.fileURL?.standardizedFileURL,
                            isBold: false,
                            trailingText: formatByteCount(item.fileSize),
                            isDark: isDark
                        ) {
                            appState.openFile(url: item.url)
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
        }
    }
}

struct SidebarQuickActionRow: View {
    let icon: String
    let title: String
    var trailingBadge: String? = nil
    let isDark: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.primary.opacity(0.72))
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(.primary.opacity(0.88))
                Spacer()
                if let badge = trailingBadge {
                    Text(badge)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.orange.opacity(0.14)))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(hovered ? SoftTheme.hoverFill(isDark) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

struct SidebarListRow: View {
    let title: String
    let icon: String?
    let indent: CGFloat
    let isSelected: Bool
    let isBold: Bool
    let trailingText: String?
    var truncation: Text.TruncationMode = .middle
    let isDark: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 11.5))
                        .foregroundColor(isSelected ? .primary.opacity(0.85) : .secondary.opacity(0.75))
                        .frame(width: 14)
                }
                Text(title)
                    .font(.system(size: 12.5, weight: isBold ? .medium : .regular))
                    .foregroundColor(isSelected ? .primary : .primary.opacity(0.78))
                    .lineLimit(1)
                    .truncationMode(truncation)
                Spacer(minLength: 4)
                if let trailing = trailingText {
                    Text(trailing)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(trailing == "●" ? .orange : .secondary.opacity(0.65))
                }
            }
            .padding(.leading, 10 + indent)
            .padding(.trailing, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .fill(
                        isSelected
                            ? SoftTheme.activePillFill(isDark)
                            : (hovered ? SoftTheme.hoverFill(isDark) : Color.clear)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(title)
    }
}

// MARK: - Bottom Find-All Results Drawer

struct FindResultsDrawerView: View {
    @ObservedObject var appState: AppState
    private var isDark: Bool { appState.effectiveIsDark }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundColor(.accentColor)
                Text("查找结果：「\(appState.findResultsQuery)」共 \(appState.findResults.count)\(appState.findResultsTruncated ? "+" : "") 处")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                SoftGhostButton(icon: "xmark", isDark: isDark, help: "关闭查找结果") {
                    appState.showFindResults = false
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(SoftTheme.chromeBg(isDark).opacity(0.55))

            if appState.findResults.isEmpty {
                VStack {
                    Spacer()
                    Text("未找到匹配内容")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(appState.findResults) { match in
                            FindResultRow(match: match, isDark: isDark) {
                                appState.jumpToLine(match.lineNumber, column: match.column)
                            }
                        }
                    }
                    .padding(6)
                }
            }
        }
        .background(SoftTheme.canvasBg(isDark))
    }
}

struct FindResultRow: View {
    let match: SearchMatch
    let isDark: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text("L\(match.lineNumber)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(.accentColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor.opacity(isDark ? 0.16 : 0.09)))
                    .frame(minWidth: 54, alignment: .center)

                highlightedSnippet(match)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hovered ? SoftTheme.hoverFill(isDark) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }

    private func highlightedSnippet(_ m: SearchMatch) -> Text {
        let s = m.snippet
        let ns = s as NSString
        let start = max(0, min(ns.length, m.matchOffsetInSnippet))
        let len = max(0, min(ns.length - start, m.length))
        let prefix = ns.substring(to: start)
        let hit = ns.substring(with: NSRange(location: start, length: len))
        let suffix = ns.substring(from: start + len)
        return Text(prefix).foregroundColor(.secondary)
            + Text(hit).bold().foregroundColor(.orange)
            + Text(suffix).foregroundColor(.secondary)
    }
}

// MARK: - Subtle Airy Bottom Status Bar

struct StatusBarView: View {
    @ObservedObject var appState: AppState
    private var isDark: Bool { appState.effectiveIsDark }

    var body: some View {
        HStack(spacing: 10) {
            if let tab = appState.activeTab {
                Text("行 \(tab.cursorLine), 列 \(tab.cursorColumn)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)

                if tab.selectionLength > 0 {
                    Text("已选 \(tab.selectionLength)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(.accentColor)
                }

                Text("· \(tab.totalLines.formatted()) 行")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary.opacity(0.85))

                if tab.fileSizeBytes > 0 {
                    Text("· \(formatByteCount(tab.fileSizeBytes))")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary.opacity(0.85))
                }

                if let path = tab.fileURL?.path {
                    Text("· \(path)")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary.opacity(0.65))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .onTapGesture {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(path, forType: .string)
                            appState.showToast("已复制文件路径")
                        }
                        .help("点击复制文件路径")
                }

                Spacer()

                Menu {
                    ForEach(LanguageInfo.all) { lang in
                        Button {
                            appState.setActiveTabLanguage(lang.id)
                        } label: {
                            if tab.language == lang.id {
                                Label(lang.name, systemImage: "checkmark")
                            } else {
                                Text(lang.name)
                            }
                        }
                    }
                } label: {
                    StatusPillLabel(text: LanguageInfo.displayName(for: tab.language), isDark: isDark)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                Menu {
                    ForEach(LineEndingOption.allCases) { le in
                        Button {
                            appState.setActiveTabLineEnding(le)
                        } label: {
                            if tab.lineEnding == le {
                                Label(le.label, systemImage: "checkmark")
                            } else {
                                Text(le.label)
                            }
                        }
                    }
                } label: {
                    StatusPillLabel(text: tab.lineEnding.rawValue, isDark: isDark, mono: true)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                Menu {
                    Section("按编码重新读取文件") {
                        ForEach(TextEncodingOption.allCases) { enc in
                            Button("以 \(enc.shortName) 重新打开") {
                                appState.reopenActiveTabWithEncoding(enc)
                            }
                        }
                    }
                    Section("转换为编码保存") {
                        ForEach(TextEncodingOption.allCases) { enc in
                            Button("转为 \(enc.shortName)") {
                                appState.convertActiveTabEncoding(enc)
                            }
                        }
                    }
                } label: {
                    StatusPillLabel(text: tab.encoding.shortName, isDark: isDark, mono: true)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                Text("\(Int(appState.fontSize))px")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary.opacity(0.8))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 28)
    }
}

struct StatusPillLabel: View {
    let text: String
    let isDark: Bool
    var mono: Bool = false
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 3) {
            Text(text)
                .font(.system(size: 11, weight: .medium, design: mono ? .monospaced : .default))
            Image(systemName: "chevron.down")
                .font(.system(size: 7.5, weight: .semibold))
                .opacity(0.5)
        }
        .foregroundColor(.secondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(Capsule().fill(hovered ? SoftTheme.hoverFill(isDark) : Color.clear))
        .onHover { hovered = $0 }
    }
}

// MARK: - Go To Line Sheet & Empty View

struct GoToLineModal: View {
    @ObservedObject var appState: AppState
    @Binding var lineInput: String
    private var isDark: Bool { appState.effectiveIsDark }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("跳转到指定行")
                .font(.system(size: 15, weight: .semibold))
            if let tab = appState.activeTab {
                Text("输入行号（1 ~ \(tab.totalLines.formatted())），支持 行:列 格式")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            TextField("例如：120 或 120:15", text: $lineInput)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(SoftTheme.subtlePillFill(isDark))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(SoftTheme.hairline(isDark), lineWidth: 1)
                )
                .onSubmit { performJump() }

            HStack(spacing: 8) {
                Spacer()
                SoftPillButton(title: "取消", isDark: isDark) {
                    appState.showGoToLineSheet = false
                }
                SoftPillButton(title: "跳转", prominent: true, isDark: isDark) {
                    performJump()
                }
            }
        }
        .padding(20)
        .frame(width: 340)
        .onExitCommand {
            appState.showGoToLineSheet = false
        }
        .onAppear {
            lineInput = "\(appState.activeTab?.cursorLine ?? 1)"
        }
    }

    private func performJump() {
        let parts = lineInput.trimmingCharacters(in: .whitespaces).split(separator: ":")
        let line = Int(parts.first ?? "") ?? 1
        let col = parts.count > 1 ? (Int(parts[1]) ?? 1) : 1
        appState.showGoToLineSheet = false
        appState.jumpToLine(line, column: col)
    }
}

struct EmptyStateView: View {
    @ObservedObject var appState: AppState
    private var isDark: Bool { appState.effectiveIsDark }

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 40, weight: .light))
                .foregroundColor(.secondary.opacity(0.5))
            Text("拖入任意文本 / Markdown / 日志文件，或点击打开")
                .font(.system(size: 13.5))
                .foregroundColor(.secondary)
            HStack(spacing: 10) {
                SoftPillButton(icon: "folder", title: "打开文件 (⌘O)", prominent: true, isDark: isDark) {
                    appState.openFileDialog()
                }
                SoftPillButton(icon: "plus", title: "新建 Markdown (⌘N)", isDark: isDark) {
                    appState.newUntitledTab(language: "markdown")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
