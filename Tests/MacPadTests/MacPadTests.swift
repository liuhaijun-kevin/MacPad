import XCTest
import Combine
@testable import MacPad

final class MacPadTests: XCTestCase {
    @MainActor
    func testAppStateForwardsTabMutationsImmediately() {
        let state = AppState()
        var changeCount = 0
        let cancellable = state.objectWillChange.sink {
            changeCount += 1
        }
        defer { cancellable.cancel() }

        guard let tab = state.activeTab else {
            XCTFail("Expected initial tab")
            return
        }

        let beforeViewMode = changeCount
        state.setActiveTabViewMode(.preview)
        XCTAssertEqual(tab.viewMode, .preview)
        XCTAssertGreaterThan(changeCount, beforeViewMode, "Changing tab.viewMode must notify AppState observers")

        let beforeEncoding = changeCount
        state.convertActiveTabEncoding(.gb18030)
        XCTAssertEqual(tab.encoding, .gb18030)
        XCTAssertTrue(tab.isDirty)
        XCTAssertGreaterThan(changeCount, beforeEncoding, "Changing tab.encoding/isDirty must notify AppState observers")

        let beforeCursor = changeCount
        state.handleCursorChanged(tabId: tab.id.uuidString, line: 42, col: 7, selectionLength: 5, totalLines: 100, charCount: 2048)
        XCTAssertEqual(tab.cursorLine, 42)
        XCTAssertGreaterThan(changeCount, beforeCursor, "Cursor updates must notify AppState observers")
    }

    func testEncodingDetectionUTF8AndGBK() {
        let utf8Sample = "你好，MacPad！支持 UTF-8 与 GBK 自动识别。".data(using: .utf8)!
        XCTAssertEqual(TextEncodingOption.detect(data: utf8Sample), .utf8)

        let bomData = TextEncodingOption.utf8Bom.encode("带 BOM 的中文")
        XCTAssertEqual(TextEncodingOption.detect(data: bomData), .utf8Bom)
        XCTAssertEqual(TextEncodingOption.utf8Bom.decode(bomData), "带 BOM 的中文")

        let gbkData = TextEncodingOption.gb18030.encode("医院电子病历日志 GBK 编码测试 2026")
        XCTAssertEqual(TextEncodingOption.detect(data: gbkData), .gb18030)
        XCTAssertEqual(TextEncodingOption.gb18030.decode(gbkData), "医院电子病历日志 GBK 编码测试 2026")
    }

    func testLargeFileEngineStreamingSearchAndReplaceAll() throws {
        // Generate a ~25 MB multi-line log file to verify mmap indexing, search, and replace-all speed & correctness
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("macpad-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let logURL = tmpDir.appendingPathComponent("huge-test.log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        let fh = try FileHandle(forWritingTo: logURL)
        let lineCount = 250_000
        var chunk = Data()
        chunk.reserveCapacity(1024 * 1024)
        for i in 1...lineCount {
            let level = (i % 1000 == 0) ? "ERROR" : "INFO"
            let tag = (i % 500 == 0) ? "OLD_TOKEN_XYZ" : "normal-event"
            let line = "2026-12-11 16:00:00.123 [\(level)] worker-\(i % 8) request=\(i) payload=\(tag) 中文日志内容验证\n"
            chunk.append(line.data(using: .utf8)!)
            if chunk.count >= 512 * 1024 {
                fh.write(chunk)
                chunk.removeAll(keepingCapacity: true)
            }
        }
        if !chunk.isEmpty { fh.write(chunk) }
        try fh.close()

        let tOpen = CFAbsoluteTimeGetCurrent()
        let engine = try LargeFileEngine(url: logURL)
        let openSecs = CFAbsoluteTimeGetCurrent() - tOpen
        print(String(format: "[Bench] Indexed %d lines (%@) in %.3fs", engine.lineCount, formatByteCount(engine.fileSize), openSecs))

        XCTAssertEqual(engine.lineCount, lineCount)
        XCTAssertTrue(engine.lineText(at: 0).contains("request=1 "))
        XCTAssertTrue(engine.lineText(at: 999).contains("[ERROR]") && engine.lineText(at: 999).contains("OLD_TOKEN_XYZ"))
        XCTAssertTrue(engine.lineText(at: lineCount - 1).contains("request=\(lineCount) "))

        // 1. Search test (literal)
        let tSearch = CFAbsoluteTimeGetCurrent()
        let searchRes = try engine.search(
            query: "OLD_TOKEN_XYZ",
            options: .init(caseSensitive: true, wholeWord: false, useRegex: false, maxResults: 5000)
        )
        print(String(format: "[Bench] Found %d matches in %.3fs", searchRes.matches.count, CFAbsoluteTimeGetCurrent() - tSearch))
        XCTAssertEqual(searchRes.matches.count, lineCount / 500) // 500 matches

        // 2. Inline single-line edit + save test
        engine.setLineText(at: 0, text: "2026-12-11 INLINE_EDITED_LINE_1")
        XCTAssertTrue(engine.hasUnsavedEdits)
        XCTAssertEqual(engine.lineText(at: 0), "2026-12-11 INLINE_EDITED_LINE_1")

        // 3. Streaming Replace All (atomic write + re-index)
        let replaceRes = try engine.replaceAllAndSave(
            query: "OLD_TOKEN_XYZ",
            replacement: "NEW_TOKEN_ABC",
            options: .init(caseSensitive: true, wholeWord: true, useRegex: false)
        )
        print(String(format: "[Bench] Replaced %d occurrences in %.3fs", replaceRes.replacedCount, replaceRes.elapsedSeconds))
        XCTAssertEqual(replaceRes.replacedCount, lineCount / 500)
        XCTAssertEqual(engine.lineText(at: 0), "2026-12-11 INLINE_EDITED_LINE_1")
        XCTAssertTrue(engine.lineText(at: 999).contains("NEW_TOKEN_ABC"))
        XCTAssertFalse(engine.lineText(at: 999).contains("OLD_TOKEN_XYZ"))

        let verifyOld = try engine.search(query: "OLD_TOKEN_XYZ", options: .init(caseSensitive: true))
        XCTAssertEqual(verifyOld.matches.count, 0)
        let verifyNew = try engine.search(query: "NEW_TOKEN_ABC", options: .init(caseSensitive: true))
        XCTAssertEqual(verifyNew.matches.count, lineCount / 500)
    }
}
