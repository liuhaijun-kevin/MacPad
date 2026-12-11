import Foundation

/// High-performance memory-mapped large file engine capable of opening, browsing,
/// searching (literal / regex), inline-editing, and streaming replace-all on files
/// from tens of MB up to 1GB+ without loading the full text into memory or DOM.
public final class LargeFileEngine {
    public let url: URL
    public private(set) var encoding: TextEncodingOption
    public private(set) var lineEnding: LineEndingOption
    public private(set) var fileSize: UInt64 = 0

    /// Byte offset of the start of each line (0-based line index -> byte offset in mapped file).
    /// 1,000,000 lines takes only ~8 MB of RAM.
    private var lineOffsets: [UInt64] = [0]
    private var mappedData: Data = Data()

    /// Sparse overlay of user-edited lines (0-based lineIndex -> replacement text without trailing newline).
    public private(set) var editedLines: [Int: String] = [:]

    private let lock = NSLock()

    public var lineCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return max(1, lineOffsets.count)
    }

    public var hasUnsavedEdits: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !editedLines.isEmpty
    }

    public init(url: URL, encoding: TextEncodingOption? = nil) throws {
        self.url = url
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        self.fileSize = (attrs[.size] as? UInt64) ?? 0

        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        self.mappedData = data
        self.encoding = encoding ?? TextEncodingOption.detect(data: data)
        self.lineEnding = LineEndingOption.detect(in: data)
        buildLineIndex()
    }

    /// Re-maps the file from disk (e.g., after Replace All or external reload) and rebuilds line offsets.
    public func reload(encoding newEncoding: TextEncodingOption? = nil) throws {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs[.size] as? UInt64) ?? 0
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])

        lock.lock()
        self.fileSize = size
        self.mappedData = data
        if let enc = newEncoding {
            self.encoding = enc
        } else {
            self.encoding = TextEncodingOption.detect(data: data)
        }
        self.lineEnding = LineEndingOption.detect(in: data)
        self.editedLines.removeAll()
        lock.unlock()

        buildLineIndex()
    }

    public func changeEncoding(_ newEncoding: TextEncodingOption) {
        lock.lock()
        self.encoding = newEncoding
        lock.unlock()
        buildLineIndex()
    }

    /// Scans raw mapped bytes in C-speed loop to record every line start byte offset.
    private func buildLineIndex() {
        lock.lock()
        let data = self.mappedData
        let enc = self.encoding
        lock.unlock()

        var offsets: [UInt64] = []
        let estimatedLines = max(16, data.count / 64)
        offsets.reserveCapacity(min(estimatedLines, 4_000_000))

        let bomOffset: Int
        if enc == .utf8Bom && data.count >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF {
            bomOffset = 3
        } else if (enc == .utf16LE || enc == .utf16BE) && data.count >= 2 &&
                    ((data[0] == 0xFF && data[1] == 0xFE) || (data[0] == 0xFE && data[1] == 0xFF)) {
            bomOffset = 2
        } else {
            bomOffset = 0
        }

        offsets.append(UInt64(bomOffset))

        if data.count > bomOffset {
            data.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return }
                let count = rawBuf.count
                if enc == .utf16LE {
                    var i = bomOffset
                    while i + 1 < count {
                        if base[i] == 0x0A && base[i + 1] == 0x00 {
                            if i + 2 < count {
                                offsets.append(UInt64(i + 2))
                            }
                        }
                        i += 2
                    }
                } else if enc == .utf16BE {
                    var i = bomOffset
                    while i + 1 < count {
                        if base[i] == 0x00 && base[i + 1] == 0x0A {
                            if i + 2 < count {
                                offsets.append(UInt64(i + 2))
                            }
                        }
                        i += 2
                    }
                } else {
                    // UTF-8, GB18030, Latin1: 0x0A ('\n') never appears inside multi-byte GB18030/UTF-8 sequences.
                    var i = bomOffset
                    while i < count {
                        if base[i] == 0x0A {
                            if i + 1 < count {
                                offsets.append(UInt64(i + 1))
                            }
                        }
                        i += 1
                    }
                }
            }
        }

        lock.lock()
        self.lineOffsets = offsets
        lock.unlock()
    }

    /// Reads a single line (0-based index) cleanly without trailing \r or \n.
    /// Applies any edited overlay first.
    public func lineText(at index: Int, maxChars: Int = 32768) -> String {
        lock.lock()
        if let edited = editedLines[index] {
            lock.unlock()
            return edited
        }
        guard index >= 0 && index < lineOffsets.count else {
            lock.unlock()
            return ""
        }
        let start = Int(lineOffsets[index])
        let end = (index + 1 < lineOffsets.count) ? Int(lineOffsets[index + 1]) : mappedData.count
        let data = mappedData
        let enc = encoding
        lock.unlock()

        guard start < end && start >= 0 && end <= data.count else { return "" }

        var sliceEnd = end
        // Strip trailing \n and \r
        if enc == .utf16LE {
            if sliceEnd - start >= 2 && data[sliceEnd - 2] == 0x0A && data[sliceEnd - 1] == 0x00 {
                sliceEnd -= 2
            }
            if sliceEnd - start >= 2 && data[sliceEnd - 2] == 0x0D && data[sliceEnd - 1] == 0x00 {
                sliceEnd -= 2
            }
        } else if enc == .utf16BE {
            if sliceEnd - start >= 2 && data[sliceEnd - 2] == 0x00 && data[sliceEnd - 1] == 0x0A {
                sliceEnd -= 2
            }
            if sliceEnd - start >= 2 && data[sliceEnd - 2] == 0x00 && data[sliceEnd - 1] == 0x0D {
                sliceEnd -= 2
            }
        } else {
            if sliceEnd > start && data[sliceEnd - 1] == 0x0A {
                sliceEnd -= 1
            }
            if sliceEnd > start && data[sliceEnd - 1] == 0x0D {
                sliceEnd -= 1
            }
        }

        guard sliceEnd > start else { return "" }

        // Cap extremely long single lines (e.g. minified 10MB single-line JSON) for display responsiveness
        let cappedEnd = min(sliceEnd, start + maxChars * 4)
        let subdata = data.subdata(in: start..<cappedEnd)
        let decoded = decodeSlice(subdata, encoding: enc)
        if cappedEnd < sliceEnd {
            return String(decoded.prefix(maxChars)) + " … [行过长，已截断显示，共 \(formatByteCount(UInt64(sliceEnd - start)))]"
        }
        return decoded
    }

    /// Reads exact raw full line without truncation (for editing / replacing).
    public func fullLineText(at index: Int) -> String {
        lock.lock()
        if let edited = editedLines[index] {
            lock.unlock()
            return edited
        }
        guard index >= 0 && index < lineOffsets.count else {
            lock.unlock()
            return ""
        }
        let start = Int(lineOffsets[index])
        let end = (index + 1 < lineOffsets.count) ? Int(lineOffsets[index + 1]) : mappedData.count
        let data = mappedData
        let enc = encoding
        lock.unlock()

        guard start < end && start >= 0 && end <= data.count else { return "" }
        var sliceEnd = end
        if enc == .utf16LE {
            if sliceEnd - start >= 2 && data[sliceEnd - 2] == 0x0A && data[sliceEnd - 1] == 0x00 { sliceEnd -= 2 }
            if sliceEnd - start >= 2 && data[sliceEnd - 2] == 0x0D && data[sliceEnd - 1] == 0x00 { sliceEnd -= 2 }
        } else if enc == .utf16BE {
            if sliceEnd - start >= 2 && data[sliceEnd - 2] == 0x00 && data[sliceEnd - 1] == 0x0A { sliceEnd -= 2 }
            if sliceEnd - start >= 2 && data[sliceEnd - 2] == 0x00 && data[sliceEnd - 1] == 0x0D { sliceEnd -= 2 }
        } else {
            if sliceEnd > start && data[sliceEnd - 1] == 0x0A { sliceEnd -= 1 }
            if sliceEnd > start && data[sliceEnd - 1] == 0x0D { sliceEnd -= 1 }
        }
        guard sliceEnd > start else { return "" }
        return decodeSlice(data.subdata(in: start..<sliceEnd), encoding: enc)
    }

    private func decodeSlice(_ data: Data, encoding enc: TextEncodingOption) -> String {
        switch enc {
        case .utf8, .utf8Bom:
            return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        default:
            return String(data: data, encoding: enc.stringEncoding) ?? String(decoding: data, as: UTF8.self)
        }
    }

    public func setLineText(at index: Int, text: String) {
        lock.lock()
        editedLines[index] = text
        lock.unlock()
    }

    // MARK: - Search (Literal / Case-Insensitive / Whole-Word / Regex)

    public struct SearchOptions {
        public var caseSensitive: Bool
        public var wholeWord: Bool
        public var useRegex: Bool
        public var maxResults: Int

        public init(caseSensitive: Bool = false, wholeWord: Bool = false, useRegex: Bool = false, maxResults: Int = 5000) {
            self.caseSensitive = caseSensitive
            self.wholeWord = wholeWord
            self.useRegex = useRegex
            self.maxResults = maxResults
        }
    }

    private func compileRegex(query: String, options: SearchOptions) throws -> NSRegularExpression {
        var pattern = options.useRegex ? query : NSRegularExpression.escapedPattern(for: query)
        if options.wholeWord {
            pattern = "\\b(?:\(pattern))\\b"
        }
        var regexOpts: NSRegularExpression.Options = []
        if !options.caseSensitive {
            regexOpts.insert(.caseInsensitive)
        }
        return try NSRegularExpression(pattern: pattern, options: regexOpts)
    }

    /// Streams line-by-line across the mapped file without loading DOM, returning up to `maxResults` matches.
    public func search(query: String, options: SearchOptions, isCancelled: () -> Bool = { false }) throws -> (matches: [SearchMatch], truncated: Bool) {
        guard !query.isEmpty else { return ([], false) }
        let regex = try compileRegex(query: query, options: options)
        let total = self.lineCount
        var results: [SearchMatch] = []
        results.reserveCapacity(min(options.maxResults, 1024))
        var truncated = false

        // Fast literal ASCII pre-filter for UTF-8/GBK/Latin1 when not regex and ASCII-only
        let canFastFilter = !options.useRegex && options.caseSensitive && query.utf8.count > 0 &&
            (encoding == .utf8 || encoding == .utf8Bom || encoding == .gb18030 || encoding == .latin1)
        let needleBytes = Array(query.utf8)

        for idx in 0..<total {
            if idx % 4096 == 0 && isCancelled() {
                break
            }

            if canFastFilter && !hasEditedLine(idx) {
                if !rawLineContainsBytes(idx, needle: needleBytes) {
                    continue
                }
            }

            let line = fullLineText(at: idx)
            if line.isEmpty { continue }
            let nsLine = line as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)
            let matches = regex.matches(in: line, options: [], range: fullRange)
            for m in matches {
                if results.count >= options.maxResults {
                    truncated = true
                    return (results, truncated)
                }
                let snippetStart = max(0, m.range.location - 30)
                let snippetEnd = min(nsLine.length, m.range.location + m.range.length + 70)
                let snippetRange = NSRange(location: snippetStart, length: snippetEnd - snippetStart)
                let snippet = nsLine.substring(with: snippetRange)
                let matchOffset = m.range.location - snippetStart
                results.append(SearchMatch(
                    lineNumber: idx + 1,
                    column: m.range.location + 1,
                    length: m.range.length,
                    snippet: snippet,
                    matchOffsetInSnippet: matchOffset
                ))
            }
        }
        return (results, truncated)
    }

    private func hasEditedLine(_ idx: Int) -> Bool {
        lock.lock()
        let exists = editedLines[idx] != nil
        lock.unlock()
        return exists
    }

    private func rawLineContainsBytes(_ idx: Int, needle: [UInt8]) -> Bool {
        guard !needle.isEmpty else { return true }
        lock.lock()
        guard idx >= 0 && idx < lineOffsets.count else {
            lock.unlock()
            return false
        }
        let start = Int(lineOffsets[idx])
        let end = (idx + 1 < lineOffsets.count) ? Int(lineOffsets[idx + 1]) : mappedData.count
        let data = mappedData
        lock.unlock()

        let len = end - start
        let nLen = needle.count
        guard len >= nLen else { return false }

        return data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return false }
            let first = needle[0]
            let limit = end - nLen
            var i = start
            while i <= limit {
                if base[i] == first {
                    var matched = true
                    var j = 1
                    while j < nLen {
                        if base[i + j] != needle[j] {
                            matched = false
                            break
                        }
                        j += 1
                    }
                    if matched { return true }
                }
                i += 1
            }
            return false
        }
    }

    // MARK: - Replace One & Streaming Replace All

    /// Replaces the first match on a given 1-based line (at optional 1-based column) in the edit overlay.
    @discardableResult
    public func replaceInLine(lineNumber: Int, column: Int? = nil, query: String, replacement: String, options: SearchOptions) throws -> Bool {
        let idx = lineNumber - 1
        guard idx >= 0 && idx < lineCount else { return false }
        let regex = try compileRegex(query: query, options: options)
        let line = fullLineText(at: idx)
        let nsLine = line as NSString
        let startLoc = max(0, min(nsLine.length, (column ?? 1) - 1))
        let searchRange = NSRange(location: startLoc, length: nsLine.length - startLoc)
        guard let match = regex.firstMatch(in: line, options: [], range: searchRange) ??
                regex.firstMatch(in: line, options: [], range: NSRange(location: 0, length: nsLine.length)) else {
            return false
        }
        let replaced = regex.replacementString(for: match, in: line, offset: 0, template: options.useRegex ? replacement : NSRegularExpression.escapedTemplate(for: replacement))
        let newLine = nsLine.replacingCharacters(in: match.range, with: replaced)
        setLineText(at: idx, text: newLine)
        return true
    }

    /// Streams the entire file line-by-line into a temporary file while performing Replace All,
    /// then atomically replaces the target file and re-indexes. Constant low memory usage!
    public func replaceAllAndSave(
        query: String,
        replacement: String,
        options: SearchOptions,
        targetURL: URL? = nil,
        progress: ((Double) -> Void)? = nil
    ) throws -> (replacedCount: Int, elapsedSeconds: Double) {
        let t0 = CFAbsoluteTimeGetCurrent()
        let regex = try compileRegex(query: query, options: options)
        let template = options.useRegex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
        let destURL = targetURL ?? self.url

        let tempURL = destURL.deletingLastPathComponent()
            .appendingPathComponent(".macpad-tmp-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: tempURL.path, contents: nil)
        let outHandle = try FileHandle(forWritingTo: tempURL)

        var totalReplaced = 0
        let total = self.lineCount
        let enc = self.encoding
        let nlBytes = encodeNoBOM(self.lineEnding.sequence, encoding: enc)

        do {
            // Write BOM if needed
            if enc == .utf8Bom {
                outHandle.write(Data([0xEF, 0xBB, 0xBF]))
            } else if enc == .utf16LE {
                outHandle.write(Data([0xFF, 0xFE]))
            } else if enc == .utf16BE {
                outHandle.write(Data([0xFE, 0xFF]))
            }

            // Preserve whether original file ended with a newline
            let endsWithNewline = originalEndsWithNewline()

            var writeBuffer = Data()
            writeBuffer.reserveCapacity(1024 * 1024)

            for idx in 0..<total {
                let line = fullLineText(at: idx)
                let nsLine = line as NSString
                let fullRange = NSRange(location: 0, length: nsLine.length)
                let matches = regex.matches(in: line, options: [], range: fullRange)

                let finalLine: String
                if matches.isEmpty {
                    finalLine = line
                } else {
                    totalReplaced += matches.count
                    finalLine = regex.stringByReplacingMatches(in: line, options: [], range: fullRange, withTemplate: template)
                }

                writeBuffer.append(encodeNoBOM(finalLine, encoding: enc))
                if idx + 1 < total || endsWithNewline {
                    writeBuffer.append(nlBytes)
                }

                if writeBuffer.count >= 512 * 1024 {
                    outHandle.write(writeBuffer)
                    writeBuffer.removeAll(keepingCapacity: true)
                }

                if idx % 8192 == 0 {
                    progress?(Double(idx) / Double(max(1, total)))
                }
            }

            if !writeBuffer.isEmpty {
                outHandle.write(writeBuffer)
            }
            try outHandle.synchronize()
            try outHandle.close()

            if destURL == self.url {
                _ = try FileManager.default.replaceItemAt(destURL, withItemAt: tempURL)
                try self.reload(encoding: enc)
            } else {
                if FileManager.default.fileExists(atPath: destURL.path) {
                    _ = try FileManager.default.replaceItemAt(destURL, withItemAt: tempURL)
                } else {
                    try FileManager.default.moveItem(at: tempURL, to: destURL)
                }
            }
        } catch {
            try? outHandle.close()
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }

        progress?(1.0)
        return (totalReplaced, CFAbsoluteTimeGetCurrent() - t0)
    }

    /// Streams any inline line edits (from `editedLines`) to disk atomically and re-indexes.
    public func saveEdits(to targetURL: URL? = nil, newEncoding: TextEncodingOption? = nil, newLineEnding: LineEndingOption? = nil) throws {
        let destURL = targetURL ?? self.url
        let enc = newEncoding ?? self.encoding
        let le = newLineEnding ?? self.lineEnding
        let nlBytes = encodeNoBOM(le.sequence, encoding: enc)
        let endsWithNewline = originalEndsWithNewline()

        let tempURL = destURL.deletingLastPathComponent()
            .appendingPathComponent(".macpad-tmp-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: tempURL.path, contents: nil)
        let outHandle = try FileHandle(forWritingTo: tempURL)

        do {
            if enc == .utf8Bom { outHandle.write(Data([0xEF, 0xBB, 0xBF])) }
            else if enc == .utf16LE { outHandle.write(Data([0xFF, 0xFE])) }
            else if enc == .utf16BE { outHandle.write(Data([0xFE, 0xFF])) }

            var writeBuffer = Data()
            writeBuffer.reserveCapacity(1024 * 1024)
            let total = self.lineCount

            for idx in 0..<total {
                let line = fullLineText(at: idx)
                writeBuffer.append(encodeNoBOM(line, encoding: enc))
                if idx + 1 < total || endsWithNewline {
                    writeBuffer.append(nlBytes)
                }
                if writeBuffer.count >= 512 * 1024 {
                    outHandle.write(writeBuffer)
                    writeBuffer.removeAll(keepingCapacity: true)
                }
            }
            if !writeBuffer.isEmpty {
                outHandle.write(writeBuffer)
            }
            try outHandle.synchronize()
            try outHandle.close()

            if destURL == self.url {
                _ = try FileManager.default.replaceItemAt(destURL, withItemAt: tempURL)
                try self.reload(encoding: enc)
                self.lineEnding = le
            } else {
                if FileManager.default.fileExists(atPath: destURL.path) {
                    _ = try FileManager.default.replaceItemAt(destURL, withItemAt: tempURL)
                } else {
                    try FileManager.default.moveItem(at: tempURL, to: destURL)
                }
            }
        } catch {
            try? outHandle.close()
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }
    }

    private func originalEndsWithNewline() -> Bool {
        lock.lock()
        let data = mappedData
        let enc = encoding
        lock.unlock()
        guard !data.isEmpty else { return false }
        if enc == .utf16LE && data.count >= 2 {
            return data[data.count - 2] == 0x0A && data[data.count - 1] == 0x00
        }
        if enc == .utf16BE && data.count >= 2 {
            return data[data.count - 2] == 0x00 && data[data.count - 1] == 0x0A
        }
        return data[data.count - 1] == 0x0A
    }

    private func encodeNoBOM(_ string: String, encoding enc: TextEncodingOption) -> Data {
        switch enc {
        case .utf8, .utf8Bom:
            return string.data(using: .utf8) ?? Data()
        case .utf16LE:
            return string.data(using: .utf16LittleEndian) ?? Data()
        case .utf16BE:
            return string.data(using: .utf16BigEndian) ?? Data()
        case .gb18030, .latin1:
            return string.data(using: enc.stringEncoding, allowLossyConversion: true) ?? Data()
        }
    }
}
