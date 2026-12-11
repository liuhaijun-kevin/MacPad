import SwiftUI
import AppKit

final class MacPadAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // Open any files passed via command-line arguments (skip Xcode/system args)
        let args = CommandLine.arguments.dropFirst()
        var urlsToOpen: [URL] = []
        for arg in args {
            if arg.hasPrefix("-") { continue }
            let url = URL(fileURLWithPath: arg)
            if FileManager.default.fileExists(atPath: url.path) {
                urlsToOpen.append(url)
            }
        }
        if !urlsToOpen.isEmpty {
            Task { @MainActor in
                for u in urlsToOpen {
                    AppState.shared.openFile(url: u)
                }
            }
        }
    }

    /// Invoked when user double-clicks a file or chooses "Open With -> MacPad" in Finder.
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            for url in urls where url.isFileURL {
                AppState.shared.openFile(url: url)
            }
            NSApp.activate(ignoringOtherApps: true)
            if let win = NSApp.windows.first {
                win.makeKeyAndOrderFront(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let hasDirty = MainActor.assumeIsolated {
            AppState.shared.hasAnyUnsavedTabs()
        }
        if !hasDirty { return .terminateNow }

        let alert = NSAlert()
        alert.messageText = "存在未保存的文档"
        alert.informativeText = "退出 MacPad 将丢失尚未保存的修改，确认退出吗？"
        alert.addButton(withTitle: "取消退出")
        alert.addButton(withTitle: "直接退出")
        let resp = alert.runModal()
        return resp == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}

@main
struct MacPadApp: App {
    @NSApplicationDelegateAdaptor(MacPadAppDelegate.self) var appDelegate
    @StateObject private var appState = AppState.shared

    var body: some Scene {
        Window("MacPad", id: "main") {
            MainWindowView(appState: appState)
                .onAppear {
                    if let tab = appState.activeTab, !tab.isLargeFile {
                        appState.webController.loadTab(
                            tab,
                            fontSize: appState.fontSize,
                            wordWrap: appState.wordWrap,
                            showWhitespace: appState.showWhitespace,
                            isDark: appState.effectiveIsDark
                        )
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1220, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建 Markdown 标签页") {
                    appState.newUntitledTab(language: "markdown")
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("新建纯文本标签页") {
                    appState.newUntitledTab(language: "plaintext")
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Divider()

                Button("打开文件…") {
                    appState.openFileDialog()
                }
                .keyboardShortcut("o", modifiers: .command)

                Menu("最近打开") {
                    if appState.recentFiles.isEmpty {
                        Text("暂无记录")
                    } else {
                        ForEach(appState.recentFiles, id: \.self) { url in
                            Button(url.lastPathComponent) {
                                appState.openFile(url: url)
                            }
                        }
                    }
                }

                Divider()

                Button("保存") {
                    appState.saveActiveTab()
                }
                .keyboardShortcut("s", modifiers: .command)

                Button("另存为…") {
                    appState.saveActiveTabAs()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Button("从磁盘重新加载") {
                    appState.reloadActiveTabFromDisk()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Divider()

                Button("关闭当前标签页") {
                    if let id = appState.activeTabId {
                        appState.closeTab(id)
                    }
                }
                .keyboardShortcut("w", modifiers: .command)

                Button("上一个标签页") {
                    appState.selectNextTab(delta: -1)
                }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])

                Button("下一个标签页") {
                    appState.selectNextTab(delta: 1)
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            }

            CommandMenu("查找") {
                Button("查找…") {
                    appState.triggerFind(showReplace: false)
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("查找并替换…") {
                    appState.triggerFind(showReplace: true)
                }
                .keyboardShortcut("f", modifiers: [.command, .option])

                Divider()

                Button("跳转到行…") {
                    appState.showGoToLineSheet = true
                }
                .keyboardShortcut("l", modifiers: .command)
            }

            CommandMenu("视图") {
                Button("纯文本编辑视图") {
                    appState.setActiveTabViewMode(.edit)
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("左右分栏视图") {
                    appState.setActiveTabViewMode(.split)
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("阅读预览视图") {
                    appState.setActiveTabViewMode(.preview)
                }
                .keyboardShortcut("3", modifiers: .command)

                Divider()

                Button("显示 / 隐藏侧边栏") {
                    appState.showSidebar.toggle()
                }
                .keyboardShortcut("b", modifiers: .command)

                Button(appState.wordWrap ? "关闭自动换行" : "开启自动换行") {
                    appState.toggleWordWrap()
                }
                .keyboardShortcut("z", modifiers: [.option])

                Button(appState.showWhitespace ? "隐藏空白字符" : "显示空白字符") {
                    appState.toggleShowWhitespace()
                }

                Divider()

                Button("放大字体") {
                    appState.adjustFontSize(delta: 1)
                }
                .keyboardShortcut("+", modifiers: .command)

                Button("缩小字体") {
                    appState.adjustFontSize(delta: -1)
                }
                .keyboardShortcut("-", modifiers: .command)

                Button("重置字体大小") {
                    appState.resetFontSize()
                }
                .keyboardShortcut("0", modifiers: .command)
            }

            CommandMenu("工具") {
                Button("JSON 格式化") { appState.transformActiveText("formatJson") }
                Button("JSON 压缩") { appState.transformActiveText("minifyJson") }
                Button("XML 格式化") { appState.transformActiveText("formatXml") }
                Divider()
                Button("行升序排序") { appState.transformActiveText("sortAsc") }
                Button("行降序排序") { appState.transformActiveText("sortDesc") }
                Button("去除重复行") { appState.transformActiveText("dedupeLines") }
                Button("删除空白行") { appState.transformActiveText("removeEmptyLines") }
                Button("去除行尾空格") { appState.transformActiveText("trimTrailing") }
                Divider()
                Button("导出 PDF…") { appState.exportActiveDocument(format: "pdf") }
                Button("导出 Word (.docx)…") { appState.exportActiveDocument(format: "docx") }
                Button("导出 HTML…") { appState.exportActiveDocument(format: "html") }
                Button("复制带格式富文本") { appState.exportActiveDocument(format: "richText") }
            }
        }
    }
}
