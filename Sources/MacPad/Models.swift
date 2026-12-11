import Foundation
import AppKit

// MARK: - Encoding Support (UTF-8 / UTF-8 BOM / GB18030 / UTF-16 / Latin1)

public enum TextEncodingOption: String, CaseIterable, Identifiable, Codable {
    case utf8 = "UTF-8"
    case utf8Bom = "UTF-8 BOM"
    case gb18030 = "GB18030 / GBK"
    case utf16LE = "UTF-16 LE"
    case utf16BE = "UTF-16 BE"
    case latin1 = "ISO-8859-1"

    public var id: String { rawValue }

    public var shortName: String {
        switch self {
        case .utf8: return "UTF-8"
        case .utf8Bom: return "UTF-8 BOM"
        case .gb18030: return "GBK/GB18030"
        case .utf16LE: return "UTF-16 LE"
        case .utf16BE: return "UTF-16 BE"
        case .latin1: return "Latin-1"
        }
    }

    public var stringEncoding: String.Encoding {
        switch self {
        case .utf8, .utf8Bom:
            return .utf8
        case .gb18030:
            let cfEnc = CFStringEncodings.GB_18030_2000
            let nsEnc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(cfEnc.rawValue))
            return String.Encoding(rawValue: nsEnc)
        case .utf16LE:
            return .utf16LittleEndian
        case .utf16BE:
            return .utf16BigEndian
        case .latin1:
            return .isoLatin1
        }
    }

    public static func detect(data: Data) -> TextEncodingOption {
        if data.count >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF {
            return .utf8Bom
        }
        if data.count >= 2 && data[0] == 0xFF && data[1] == 0xFE {
            return .utf16LE
        }
        if data.count >= 2 && data[0] == 0xFE && data[1] == 0xFF {
            return .utf16BE
        }
        // Sample first 64KB to validate UTF-8
        let sampleLen = min(data.count, 65536)
        let sample = data.prefix(sampleLen)
        if isValidUTF8Prefix(sample) {
            return .utf8
        }
        // Try GB18030 / GBK (very common in Chinese Windows logs/SQL/CSV)
        let gbEnc = TextEncodingOption.gb18030.stringEncoding
        if String(data: sample, encoding: gbEnc) != nil {
            return .gb18030
        }
        return .latin1
    }

    /// Validates UTF-8 allowing a truncated multi-byte sequence at the very end of a prefix sample.
    private static func isValidUTF8Prefix(_ data: Data) -> Bool {
        if String(data: data, encoding: .utf8) != nil {
            return true
        }
        // Trim up to 3 trailing bytes in case sample cut mid-character
        for trim in 1...3 where data.count > trim {
            if String(data: data.dropLast(trim), encoding: .utf8) != nil {
                return true
            }
        }
        return false
    }

    public func decode(_ data: Data) -> String {
        var slice = data
        switch self {
        case .utf8Bom:
            if slice.count >= 3 && slice[slice.startIndex] == 0xEF && slice[slice.index(after: slice.startIndex)] == 0xBB {
                slice = slice.dropFirst(3)
            }
            return String(data: slice, encoding: .utf8) ?? String(decoding: slice, as: UTF8.self)
        case .utf16LE, .utf16BE:
            if slice.count >= 2 {
                let b0 = slice[slice.startIndex]
                let b1 = slice[slice.index(after: slice.startIndex)]
                if (b0 == 0xFF && b1 == 0xFE) || (b0 == 0xFE && b1 == 0xFF) {
                    slice = slice.dropFirst(2)
                }
            }
            return String(data: slice, encoding: stringEncoding) ?? String(decoding: slice, as: UTF8.self)
        case .utf8:
            return String(data: slice, encoding: .utf8) ?? String(decoding: slice, as: UTF8.self)
        case .gb18030, .latin1:
            return String(data: slice, encoding: stringEncoding) ?? String(decoding: slice, as: UTF8.self)
        }
    }

    public func encode(_ string: String) -> Data {
        var result = Data()
        switch self {
        case .utf8Bom:
            result.append(contentsOf: [0xEF, 0xBB, 0xBF])
            result.append(string.data(using: .utf8) ?? Data())
        case .utf16LE:
            result.append(contentsOf: [0xFF, 0xFE])
            result.append(string.data(using: .utf16LittleEndian) ?? Data())
        case .utf16BE:
            result.append(contentsOf: [0xFE, 0xFF])
            result.append(string.data(using: .utf16BigEndian) ?? Data())
        case .utf8:
            result.append(string.data(using: .utf8) ?? Data())
        case .gb18030, .latin1:
            result.append(string.data(using: stringEncoding, allowLossyConversion: true) ?? Data())
        }
        return result
    }
}

// MARK: - Line Endings

public enum LineEndingOption: String, CaseIterable, Identifiable, Codable {
    case lf = "LF"
    case crlf = "CRLF"
    case cr = "CR"

    public var id: String { rawValue }

    public var sequence: String {
        switch self {
        case .lf: return "\n"
        case .crlf: return "\r\n"
        case .cr: return "\r"
        }
    }

    public var label: String {
        switch self {
        case .lf: return "LF (macOS / Linux)"
        case .crlf: return "CRLF (Windows)"
        case .cr: return "CR (Classic Mac)"
        }
    }

    public static func detect(in text: String) -> LineEndingOption {
        let prefix = text.prefix(16384)
        if prefix.contains("\r\n") { return .crlf }
        if prefix.contains("\n") { return .lf }
        if prefix.contains("\r") { return .cr }
        return .lf
    }

    public static func detect(in data: Data) -> LineEndingOption {
        let limit = min(data.count, 32768)
        var foundCR = false
        for i in 0..<limit {
            let b = data[i]
            if b == 0x0D { // \r
                if i + 1 < limit && data[i + 1] == 0x0A {
                    return .crlf
                }
                foundCR = true
            } else if b == 0x0A { // \n
                return .lf
            }
        }
        return foundCR ? .cr : .lf
    }

    public static func normalizeToLF(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    public func apply(toNormalizedLF text: String) -> String {
        switch self {
        case .lf: return text
        case .crlf: return text.replacingOccurrences(of: "\n", with: "\r\n")
        case .cr: return text.replacingOccurrences(of: "\n", with: "\r")
        }
    }
}

// MARK: - Language & View Modes

public enum EditorViewMode: String, CaseIterable, Identifiable {
    case edit = "edit"
    case split = "split"
    case preview = "preview"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .edit: return "编辑"
        case .split: return "分栏"
        case .preview: return "预览"
        }
    }
}

public enum AppThemeMode: String, CaseIterable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

public struct LanguageInfo: Identifiable, Hashable {
    public let id: String
    public let name: String

    public static let all: [LanguageInfo] = [
        LanguageInfo(id: "markdown", name: "Markdown"),
        LanguageInfo(id: "plaintext", name: "纯文本"),
        LanguageInfo(id: "json", name: "JSON"),
        LanguageInfo(id: "yaml", name: "YAML"),
        LanguageInfo(id: "xml", name: "XML"),
        LanguageInfo(id: "html", name: "HTML"),
        LanguageInfo(id: "sql", name: "SQL"),
        LanguageInfo(id: "javascript", name: "JavaScript"),
        LanguageInfo(id: "typescript", name: "TypeScript"),
        LanguageInfo(id: "python", name: "Python"),
        LanguageInfo(id: "java", name: "Java"),
        LanguageInfo(id: "go", name: "Go"),
        LanguageInfo(id: "rust", name: "Rust"),
        LanguageInfo(id: "cpp", name: "C / C++"),
        LanguageInfo(id: "css", name: "CSS"),
        LanguageInfo(id: "shell", name: "Shell / Bash"),
        LanguageInfo(id: "csv", name: "CSV / 表格"),
        LanguageInfo(id: "log", name: "Log 日志"),
        LanguageInfo(id: "ini", name: "INI / Conf")
    ]

    public static func detect(url: URL?) -> String {
        guard let url = url else { return "markdown" }
        let ext = url.pathExtension.lowercased()
        let fileName = url.lastPathComponent.lowercased()
        if fileName == "dockerfile" || fileName == "makefile" || fileName.hasPrefix(".env") || fileName.hasSuffix("rc") {
            return "shell"
        }
        switch ext {
        case "md", "markdown", "mdx", "mkd", "mdown": return "markdown"
        case "json", "jsonl", "jsonc", "geojson", "arb": return "json"
        case "yaml", "yml": return "yaml"
        case "xml", "plist", "svg", "pom", "xaml", "csproj": return "xml"
        case "html", "htm", "vue", "svelte": return "html"
        case "sql", "ddl", "dml": return "sql"
        case "js", "mjs", "cjs", "jsx": return "javascript"
        case "ts", "mts", "cts", "tsx": return "typescript"
        case "py", "pyw", "pyi": return "python"
        case "java", "kt", "kts", "groovy", "gradle": return "java"
        case "go": return "go"
        case "rs": return "rust"
        case "c", "h", "cc", "cpp", "cxx", "hpp", "m", "mm", "swift": return "cpp"
        case "css", "scss", "sass", "less": return "css"
        case "sh", "zsh", "bash", "fish", "cmd", "bat", "ps1": return "shell"
        case "csv", "tsv": return "csv"
        case "log", "out", "err": return "log"
        case "ini", "conf", "cfg", "properties", "toml", "env": return "ini"
        default: return "plaintext"
        }
    }

    public static func displayName(for id: String) -> String {
        all.first(where: { $0.id == id })?.name ?? "纯文本"
    }

    public static func supportsPreview(_ langId: String) -> Bool {
        langId == "markdown" || langId == "html" || langId == "csv"
    }
}

// MARK: - Search & Outline Models

public struct SearchMatch: Identifiable, Hashable {
    public let id = UUID()
    public let lineNumber: Int      // 1-based
    public let column: Int          // 1-based
    public let length: Int
    public let snippet: String
    public let matchOffsetInSnippet: Int

    public init(lineNumber: Int, column: Int, length: Int, snippet: String, matchOffsetInSnippet: Int) {
        self.lineNumber = lineNumber
        self.column = column
        self.length = length
        self.snippet = snippet
        self.matchOffsetInSnippet = matchOffsetInSnippet
    }
}

public struct TOCItem: Identifiable, Hashable {
    public let id = UUID()
    public let level: Int
    public let text: String
    public let slug: String
    public let line: Int

    public init(level: Int, text: String, slug: String, line: Int) {
        self.level = level
        self.text = text
        self.slug = slug
        self.line = line
    }
}

public struct SiblingFileItem: Identifiable, Hashable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let fileSize: UInt64
}

// MARK: - File Size Formatter

public func formatByteCount(_ bytes: UInt64) -> String {
    if bytes < 1024 { return "\(bytes) B" }
    let kb = Double(bytes) / 1024.0
    if kb < 1024 { return String(format: "%.1f KB", kb) }
    let mb = kb / 1024.0
    if mb < 1024 { return String(format: "%.1f MB", mb) }
    return String(format: "%.2f GB", mb / 1024.0)
}
