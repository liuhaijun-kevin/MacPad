import Foundation
import SwiftUI
import WebKit
import AppKit
import UniformTypeIdentifiers

// MARK: - Local Image Scheme Handler (serves relative images in Markdown securely)

final class LocalImageSchemeHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let pathParam = components.queryItems?.first(where: { $0.name == "path" })?.value else {
            urlSchemeTask.didFailWithError(NSError(domain: "MacPad", code: 404))
            return
        }

        let fileURL = URL(fileURLWithPath: pathParam)
        guard let data = try? Data(contentsOf: fileURL) else {
            urlSchemeTask.didFailWithError(NSError(domain: "MacPad", code: 404))
            return
        }

        let mime = mimeType(for: fileURL.pathExtension.lowercased())
        let response = URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil)
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func mimeType(for ext: String) -> String {
        switch ext {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "bmp": return "image/bmp"
        case "ico": return "image/x-icon"
        default: return "application/octet-stream"
        }
    }
}

// MARK: - Persistent WKWebView Controller & Exporter

@MainActor
final class WebEditorController: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate {
    let webView: WKWebView
    weak var appState: AppState?

    private var isWebReady = false
    private var pendingLoadPayload: [String: Any]?
    private var pdfExportWebView: WKWebView?
    private var pendingPdfTitle: String = "Document"

    override init() {
        let config = WKWebViewConfiguration()
        let contentController = WKUserContentController()
        config.userContentController = contentController
        config.setURLSchemeHandler(LocalImageSchemeHandler(), forURLScheme: "macpad-local")
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.setValue(false, forKey: "drawsBackground")
        self.webView = wv

        super.init()
        contentController.add(self, name: "macpad")
        wv.navigationDelegate = self
        loadLocalBundle()
    }

    private func loadLocalBundle() {
        if let webDir = Self.locateWebResourcesDirectory() {
            let indexURL = webDir.appendingPathComponent("index.html")
            webView.loadFileURL(indexURL, allowingReadAccessTo: webDir)
        } else {
            webView.loadHTMLString("<html><body><h3>MacPad 资源加载失败：未找到 web/index.html</h3></body></html>", baseURL: nil)
        }
    }

    static func locateWebResourcesDirectory() -> URL? {
        // 1. Inside MacPad.app/Contents/Resources/web
        if let resURL = Bundle.main.resourceURL {
            let bundled = resURL.appendingPathComponent("web")
            if FileManager.default.fileExists(atPath: bundled.appendingPathComponent("index.html").path) {
                return bundled
            }
        }
        // 2. Next to executable (swift run dev mode)
        let exeDir = Bundle.main.executableURL?.deletingLastPathComponent()
        var cursor = exeDir
        for _ in 0..<5 {
            if let dir = cursor {
                let candidate = dir.appendingPathComponent("Resources/web")
                if FileManager.default.fileExists(atPath: candidate.appendingPathComponent("index.html").path) {
                    return candidate
                }
                cursor = dir.deletingLastPathComponent()
            }
        }
        // 3. Current working directory fallback
        let cwdCandidate = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/web")
        if FileManager.default.fileExists(atPath: cwdCandidate.appendingPathComponent("index.html").path) {
            return cwdCandidate
        }
        return nil
    }

    // MARK: - Swift -> JS Calls

    private func callJS(_ fn: String, arg: Any? = nil) {
        let js: String
        if let arg = arg,
           let jsonData = try? JSONSerialization.data(withJSONObject: arg, options: []),
           let jsonStr = String(data: jsonData, encoding: .utf8) {
            js = "window.MacPadAPI && window.MacPadAPI.\(fn)(\(jsonStr));"
        } else if let str = arg as? String {
            let escaped = str.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
            js = "window.MacPadAPI && window.MacPadAPI.\(fn)(\"\(escaped)\");"
        } else {
            js = "window.MacPadAPI && window.MacPadAPI.\(fn)();"
        }
        webView.evaluateJavaScript(js) { _, err in
            if let err = err {
                print("[MacPad JS Error] \(fn): \(err)")
            }
        }
    }

    func loadTab(_ tab: DocumentTab, fontSize: CGFloat, wordWrap: Bool, showWhitespace: Bool, isDark: Bool) {
        let payload: [String: Any] = [
            "tabId": tab.id.uuidString,
            "content": tab.content,
            "language": tab.language,
            "viewMode": tab.viewMode.rawValue,
            "fileDir": tab.fileURL?.deletingLastPathComponent().path ?? "",
            "fontSize": Int(fontSize),
            "wordWrap": wordWrap,
            "showWhitespace": showWhitespace,
            "isDark": isDark
        ]
        if isWebReady {
            callJS("loadDocument", arg: payload)
        } else {
            pendingLoadPayload = payload
        }
    }

    func setLanguage(_ lang: String) {
        guard isWebReady else { return }
        webView.evaluateJavaScript("window.MacPadAPI && window.MacPadAPI.setLanguage(\(jsString(lang)));")
    }

    func setViewMode(_ mode: EditorViewMode) {
        guard isWebReady else { return }
        webView.evaluateJavaScript("window.MacPadAPI && window.MacPadAPI.setViewMode(\(jsString(mode.rawValue)));")
    }

    func setTheme(isDark: Bool) {
        guard isWebReady else { return }
        webView.evaluateJavaScript("window.MacPadAPI && window.MacPadAPI.setTheme(\(isDark ? "true" : "false"));")
    }

    func setFontSize(_ size: CGFloat) {
        guard isWebReady else { return }
        webView.evaluateJavaScript("window.MacPadAPI && window.MacPadAPI.setFontSize(\(Int(size)));")
    }

    func setWordWrap(_ enabled: Bool) {
        guard isWebReady else { return }
        webView.evaluateJavaScript("window.MacPadAPI && window.MacPadAPI.setWordWrap(\(enabled ? "true" : "false"));")
    }

    func setShowWhitespace(_ enabled: Bool) {
        guard isWebReady else { return }
        webView.evaluateJavaScript("window.MacPadAPI && window.MacPadAPI.setShowWhitespace(\(enabled ? "true" : "false"));")
    }

    func openFind(showReplace: Bool) {
        guard isWebReady else { return }
        webView.evaluateJavaScript("window.MacPadAPI && window.MacPadAPI.openFind(\(showReplace ? "true" : "false"));")
    }

    func goToLine(_ line: Int, column: Int = 1) {
        guard isWebReady else { return }
        webView.evaluateJavaScript("window.MacPadAPI && window.MacPadAPI.goToLine(\(line), \(column));")
    }

    func scrollToHeading(slug: String, line: Int) {
        guard isWebReady else { return }
        webView.evaluateJavaScript("window.MacPadAPI && window.MacPadAPI.scrollToHeading(\(jsString(slug)), \(line));")
    }

    func transformText(_ action: String) {
        guard isWebReady else { return }
        webView.evaluateJavaScript("window.MacPadAPI && window.MacPadAPI.transformText(\(jsString(action)));")
    }

    func requestExport(format: String, title: String) {
        guard isWebReady else { return }
        webView.evaluateJavaScript("window.MacPadAPI && window.MacPadAPI.exportDocument(\(jsString(format)), \(jsString(title)));")
    }

    func fetchLatestContent(completion: @escaping (String?) -> Void) {
        guard isWebReady else {
            completion(nil)
            return
        }
        webView.evaluateJavaScript("window.MacPadAPI ? window.MacPadAPI.getContent() : null") { val, _ in
            completion(val as? String)
        }
    }

    private func jsString(_ s: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [s], options: []),
           let arrStr = String(data: data, encoding: .utf8) {
            return String(arrStr.dropFirst().dropLast())
        }
        return "\"\""
    }

    // MARK: - JS -> Swift Messages

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "macpad",
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }

        switch type {
        case "webReady":
            isWebReady = true
            if let pending = pendingLoadPayload {
                callJS("loadDocument", arg: pending)
                pendingLoadPayload = nil
            } else if let tab = appState?.activeTab, !tab.isLargeFile, let st = appState {
                loadTab(tab, fontSize: st.fontSize, wordWrap: st.wordWrap, showWhitespace: st.showWhitespace, isDark: st.effectiveIsDark)
            }

        case "contentChanged":
            guard let tabIdStr = body["tabId"] as? String,
                  let content = body["content"] as? String else { return }
            let lines = body["totalLines"] as? Int
            let chars = body["charCount"] as? Int
            appState?.handleWebContentChanged(tabId: tabIdStr, content: content, totalLines: lines, charCount: chars)

        case "cursorChanged":
            guard let tabIdStr = body["tabId"] as? String else { return }
            let line = body["line"] as? Int ?? 1
            let col = body["col"] as? Int ?? 1
            let selLen = body["selectionLength"] as? Int ?? 0
            let totalLines = body["totalLines"] as? Int
            let charCount = body["charCount"] as? Int
            appState?.handleCursorChanged(tabId: tabIdStr, line: line, col: col, selectionLength: selLen, totalLines: totalLines, charCount: charCount)

        case "tocUpdated":
            guard let tabIdStr = body["tabId"] as? String,
                  let rawToc = body["toc"] as? [[String: Any]] else { return }
            let items: [TOCItem] = rawToc.compactMap { item in
                guard let level = item["level"] as? Int,
                      let text = item["text"] as? String,
                      let slug = item["slug"] as? String,
                      let line = item["line"] as? Int else { return nil }
                return TOCItem(level: level, text: text, slug: slug, line: line)
            }
            appState?.handleTOCUpdated(tabId: tabIdStr, items: items)

        case "findAllResults":
            let query = body["query"] as? String ?? ""
            let truncated = body["truncated"] as? Bool ?? false
            let rawMatches = body["matches"] as? [[String: Any]] ?? []
            let matches: [SearchMatch] = rawMatches.compactMap { m in
                guard let line = m["lineNumber"] as? Int,
                      let col = m["column"] as? Int,
                      let len = m["length"] as? Int,
                      let snippet = m["snippet"] as? String,
                      let offset = m["matchOffsetInSnippet"] as? Int else { return nil }
                return SearchMatch(lineNumber: line, column: col, length: len, snippet: snippet, matchOffsetInSnippet: offset)
            }
            appState?.setFindAllResults(query: query, matches: matches, truncated: truncated)

        case "copyPlainText":
            if let text = body["text"] as? String {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }

        case "openExternalURL":
            if let urlStr = body["url"] as? String, let url = URL(string: urlStr) {
                NSWorkspace.shared.open(url)
            }

        case "saveRequested":
            if let tabIdStr = body["tabId"] as? String,
               let content = body["content"] as? String {
                appState?.handleWebContentChanged(tabId: tabIdStr, content: content, totalLines: nil, charCount: nil)
            }
            appState?.saveActiveTab()

        case "viewModeChanged":
            if let tabIdStr = body["tabId"] as? String,
               let modeStr = body["viewMode"] as? String,
               let mode = EditorViewMode(rawValue: modeStr),
               let tab = appState?.tabs.first(where: { $0.id.uuidString == tabIdStr }) {
                tab.viewMode = mode
            }

        case "toast":
            if let msg = body["message"] as? String {
                appState?.showToast(msg)
            }

        case "exportReady":
            handleExportReady(body: body)

        default:
            break
        }
    }

    // MARK: - Native Export Handlers (PDF / DOCX / HTML / Rich Clipboard)

    private func handleExportReady(body: [String: Any]) {
        guard let format = body["format"] as? String else { return }
        let title = (body["title"] as? String ?? "Document").replacingOccurrences(of: ".md", with: "")

        switch format {
        case "richText":
            let html = body["html"] as? String ?? ""
            let plain = body["plain"] as? String ?? ""
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(html, forType: .html)
            pb.setString(plain, forType: .string)
            if let htmlData = html.data(using: .utf8),
               let attrStr = try? NSAttributedString(
                data: htmlData,
                options: [
                    .documentType: NSAttributedString.DocumentType.html,
                    .characterEncoding: String.Encoding.utf8.rawValue
                ],
                documentAttributes: nil
               ),
               let rtfData = try? attrStr.data(from: NSRange(location: 0, length: attrStr.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]) {
                pb.setData(rtfData, forType: .rtf)
            }
            appState?.showToast("已复制带格式富文本，可直接粘贴到微信 / 飞书 / Word")

        case "html":
            guard let html = body["data"] as? String else { return }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "\(title).html"
            panel.allowedContentTypes = [.html]
            panel.begin { resp in
                guard resp == .OK, let url = panel.url else { return }
                do {
                    try html.write(to: url, atomically: true, encoding: .utf8)
                    self.appState?.showToast("已导出 HTML：\(url.lastPathComponent)")
                } catch {
                    self.appState?.showToast("导出 HTML 失败：\(error.localizedDescription)")
                }
            }

        case "docx":
            guard let b64 = body["data"] as? String,
                  let data = Data(base64Encoded: b64) else {
                appState?.showToast("生成 Word 文件失败")
                return
            }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "\(title).docx"
            if let docxType = UTType(filenameExtension: "docx") {
                panel.allowedContentTypes = [docxType]
            }
            panel.begin { resp in
                guard resp == .OK, let url = panel.url else { return }
                do {
                    try data.write(to: url, options: .atomic)
                    self.appState?.showToast("已导出 Word：\(url.lastPathComponent)")
                } catch {
                    self.appState?.showToast("导出 Word 失败：\(error.localizedDescription)")
                }
            }

        case "pdf":
            guard let html = body["data"] as? String else { return }
            exportHTMLToPDF(html: html, title: title)

        default:
            break
        }
    }

    private func exportHTMLToPDF(html: String, title: String) {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(LocalImageSchemeHandler(), forURLScheme: "macpad-local")
        let printWV = WKWebView(frame: NSRect(x: 0, y: 0, width: 794, height: 1123), configuration: config)
        printWV.navigationDelegate = self
        self.pdfExportWebView = printWV
        self.pendingPdfTitle = title
        printWV.loadHTMLString(html, baseURL: Self.locateWebResourcesDirectory())
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === pdfExportWebView else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self = self, let printWV = self.pdfExportWebView else { return }
            let pdfConfig = WKPDFConfiguration()
            printWV.createPDF(configuration: pdfConfig) { result in
                DispatchQueue.main.async {
                    self.pdfExportWebView = nil
                    switch result {
                    case .success(let pdfData):
                        let panel = NSSavePanel()
                        panel.nameFieldStringValue = "\(self.pendingPdfTitle).pdf"
                        panel.allowedContentTypes = [.pdf]
                        panel.begin { resp in
                            guard resp == .OK, let url = panel.url else { return }
                            do {
                                try pdfData.write(to: url, options: .atomic)
                                self.appState?.showToast("已导出 PDF：\(url.lastPathComponent)")
                            } catch {
                                self.appState?.showToast("导出 PDF 失败：\(error.localizedDescription)")
                            }
                        }
                    case .failure(let err):
                        self.appState?.showToast("生成 PDF 失败：\(err.localizedDescription)")
                    }
                }
            }
        }
    }
}

struct WebEditorView: NSViewRepresentable {
    let controller: WebEditorController

    func makeNSView(context: Context) -> WKWebView {
        controller.webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
