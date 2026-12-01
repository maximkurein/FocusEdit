import AppKit

/// Links from diagram blocks to source code, written as Mermaid comments in the diagram:
///
///     %% src-root: ../firmware
///     %% src: E1 PriborTL7/SPI.c:104-109
///     %% src: E15 PriborTL7/SPI.c:162
///     %% src: CT PriborTL7/SPI.c#"COUNT_TAKT++"
///     %% src: E0 PriborTL7/SPI.c:110-111#"DATA_CKP << 1"
///
/// A path is relative to `src-root` (itself relative to the document's folder) or to the
/// document's folder. Lines are 1-based; an anchor is text on the first line of the
/// fragment, so the link still finds its code after lines above it moved. The preview
/// marks linked blocks, and a click shows the lines (`diagramCode` → `__feDiagrams.showCode`).
/// Parsing and finding the lines are pure functions, tested in `--selftest`.
enum CodeLinks {

    /// `text` (with \n) given the line endings of `original`: \r\n when it has them.
    static func sameLineEndings(_ text: String, as original: String) -> String {
        guard original.contains("\r\n") else { return text }
        return text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
    }

    struct Link: Equatable {
        var id: String
        var path: String
        var from: Int?
        var to: Int?
        var anchor: String?

        /// The text after the block id: `path:104-109#"anchor"`.
        var target: String {
            var s = path
            if let from { s += ":\(from)" + ((to ?? from) != from ? "-\(to!)" : "") }
            if let anchor { s += "#\"\(anchor)\"" }
            return s
        }
    }

    // MARK: Parsing

    private static let srcLine = try! NSRegularExpression(pattern: #"^\s*%%\s*src:\s*(\S+)\s+(.+?)\s*$"#)
    private static let rootLine = try! NSRegularExpression(pattern: #"^\s*%%\s*src-root:\s*(.+?)\s*$"#)
    private static let targetPattern = try! NSRegularExpression(
        pattern: #"^(.+?)(?::(\d+)(?:\s*-\s*(\d+))?)?(?:#"(.*)")?$"#)

    /// `PriborTL7/SPI.c:104-109#"anchor"` → path, lines, anchor.
    static func parseTarget(_ text: String, id: String) -> Link? {
        let ns = text as NSString
        guard let m = targetPattern.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        func group(_ i: Int) -> String? {
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
        guard let path = group(1)?.trimmingCharacters(in: .whitespaces), !path.isEmpty else { return nil }
        let from = group(2).flatMap { Int($0) }
        var to = group(3).flatMap { Int($0) }
        if let f = from, let t = to, t < f { to = f }
        let anchor = group(4).flatMap { $0.isEmpty ? nil : $0 }
        return Link(id: id, path: path, from: from, to: to ?? from, anchor: anchor)
    }

    /// Every `%% src:` line of a diagram (the last one wins for a block) and its `src-root`.
    static func parse(_ source: String) -> (root: String?, links: [String: Link]) {
        var root: String?
        var links: [String: Link] = [:]
        for line in source.components(separatedBy: "\n") {
            let l = line.replacingOccurrences(of: "\r", with: "")
            let ns = l as NSString
            let all = NSRange(location: 0, length: ns.length)
            if let m = rootLine.firstMatch(in: l, range: all) {
                root = ns.substring(with: m.range(at: 1))
            } else if let m = srcLine.firstMatch(in: l, range: all) {
                let id = ns.substring(with: m.range(at: 1))
                if let link = parseTarget(ns.substring(with: m.range(at: 2)), id: id) { links[id] = link }
            }
        }
        return (root, links)
    }

    /// The block ids that have a link (for the badges in the preview).
    static func linkedIDs(_ source: String) -> [String] { parse(source).links.keys.sorted() }

    // MARK: Files

    /// Where the link's file is: `src-root` and the path, from the document's folder.
    static func resolve(_ link: Link, root: String?, documentURL: URL?) -> URL? {
        let expanded = (link.path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded).standardizedFileURL }
        guard let folder = documentURL?.deletingLastPathComponent() else { return nil }
        var base = folder
        if let root, !root.isEmpty {
            let r = (root as NSString).expandingTildeInPath
            base = r.hasPrefix("/") ? URL(fileURLWithPath: r, isDirectory: true)
                                    : folder.appendingPathComponent(r, isDirectory: true)
        }
        return base.appendingPathComponent(link.path).standardizedFileURL
    }

    /// Text of a source file: UTF-8 if it is valid UTF-8, else Windows-1251 (firmware
    /// sources), else Latin-1. Returns the name of the encoding too.
    static func decode(_ data: Data) -> (text: String, encoding: String.Encoding) {
        if let s = String(data: data, encoding: .utf8) { return (s, .utf8) }
        if let s = String(data: data, encoding: .windowsCP1251) { return (s, .windowsCP1251) }
        return (String(decoding: data, as: UTF8.self), .isoLatin1)
    }

    static func encodingName(_ e: String.Encoding) -> String {
        switch e {
        case .utf8: return "UTF-8"
        case .windowsCP1251: return "cp1251"
        default: return "Latin-1"
        }
    }

    // MARK: The lines of a link

    struct Snippet: Equatable {
        struct Line: Equatable {
            var number: Int
            var text: String
            var linked: Bool
        }
        /// First and last linked line as found (after an anchor moved them).
        var from: Int
        var to: Int
        var lines: [Line]
        /// The lines the link names, when its anchor was found elsewhere.
        var movedFrom: Int?
        /// The anchor was not found: the numbered lines are shown as they are.
        var anchorMissing = false
    }

    /// Lines around a fragment shown with a link.
    static let context = 1
    /// Lines shown for a link with an anchor and no line numbers.
    static let anchorSpan = 6

    /// The linked lines of `text` with one line of context around them; nil when the
    /// link points past the end of the file or its anchor is nowhere in it.
    static func snippet(_ link: Link, in text: String) -> Snippet? {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        let count = lines.count - (lines.last == "" ? 1 : 0)
        guard count > 0 else { return nil }
        var from = link.from
        var to = link.to ?? link.from
        var movedFrom: Int?
        var anchorMissing = false
        if let anchor = link.anchor {
            let hits = (0..<count).filter { lines[$0].contains(anchor) }.map { $0 + 1 }
            if let wanted = from {
                if !hits.contains(wanted) {
                    if let near = hits.min(by: { abs($0 - wanted) < abs($1 - wanted) }) {
                        movedFrom = wanted
                        let span = (to ?? wanted) - wanted
                        from = near
                        to = near + span
                    } else {
                        anchorMissing = true
                    }
                }
            } else if let first = hits.first {
                from = first
                to = min(count, first + anchorSpan - 1)
            } else {
                return nil
            }
        }
        guard let f = from, f >= 1, f <= count else { return nil }
        let t = min(max(to ?? f, f), count)
        let start = max(1, f - context), end = min(count, t + context)
        let shown = (start...end).map { Snippet.Line(number: $0, text: lines[$0 - 1], linked: $0 >= f && $0 <= t) }
        return Snippet(from: f, to: t, lines: shown, movedFrom: movedFrom, anchorMissing: anchorMissing)
    }

    // MARK: Writing a link

    /// The diagram with `%% src: id target` for the block: an existing line for it is
    /// replaced, else the comment goes after the line that defines the block, with its indent.
    static func settingLink(_ source: String, id: String, target: String) -> String? {
        var lines = source.components(separatedBy: "\n")
        let comment = "%% src: \(id) \(target)"
        for (i, line) in lines.enumerated() {
            let l = line.replacingOccurrences(of: "\r", with: "")
            let ns = l as NSString
            if let m = srcLine.firstMatch(in: l, range: NSRange(location: 0, length: ns.length)),
               ns.substring(with: m.range(at: 1)) == id {
                let indent = String(l.prefix(while: { $0 == " " || $0 == "\t" }))
                lines[i] = indent + comment + (line.hasSuffix("\r") ? "\r" : "")
                return lines.joined(separator: "\n")
            }
        }
        guard let lineRange = MermaidEdit.lineRange(in: source, nodeID: id, label: "") else { return nil }
        let index = (source as NSString).substring(to: lineRange.location).components(separatedBy: "\n").count - 1
        guard lines.indices.contains(index) else { return nil }
        let indent = String(lines[index].prefix(while: { $0 == " " || $0 == "\t" }))
        let cr = lines[index].hasSuffix("\r") ? "\r" : ""
        lines.insert(indent + comment + cr, at: index + 1)
        return lines.joined(separator: "\n")
    }

    /// A path for the comment: relative to `src-root` or the document's folder when the
    /// file is inside it, else absolute.
    static func relativePath(of file: URL, root: String?, documentURL: URL?) -> String {
        let target = file.standardizedFileURL.path
        guard let folder = documentURL?.deletingLastPathComponent() else { return target }
        var base = folder.standardizedFileURL
        if let root, !root.isEmpty {
            let r = (root as NSString).expandingTildeInPath
            base = (r.hasPrefix("/") ? URL(fileURLWithPath: r) : folder.appendingPathComponent(r)).standardizedFileURL
        }
        let prefix = base.path.hasSuffix("/") ? base.path : base.path + "/"
        return target.hasPrefix(prefix) ? String(target.dropFirst(prefix.count)) : target
    }

    /// `104-109` or `104` (also with spaces or an en dash) → lines.
    static func parseLines(_ text: String) -> (from: Int?, to: Int?) {
        let parts = text.replacingOccurrences(of: "–", with: "-").split(separator: "-")
            .map { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard let first = parts.first ?? nil else { return (nil, nil) }
        let last = parts.count > 1 ? (parts[1] ?? first) : first
        return (first, max(first, last))
    }
}

// MARK: - Editors for "Open in…"

/// Apps that can open a source file at a line. The choice is remembered
/// (`Preferences.codeEditor`); FocusEdit itself is always there.
enum CodeEditor: String, CaseIterable {
    case focusEdit = "focusedit"
    case vscode = "com.microsoft.VSCode"
    case cursor = "com.todesktop.230313mzl4w4u92"
    case xcode = "com.apple.dt.Xcode"
    case sublime = "com.sublimetext.4"
    case system = "default"

    var title: String {
        switch self {
        case .focusEdit: return "FocusEdit"
        case .vscode: return "VS Code"
        case .cursor: return "Cursor"
        case .xcode: return "Xcode"
        case .sublime: return "Sublime Text"
        case .system: return "Default App"
        }
    }

    var appURL: URL? {
        switch self {
        case .focusEdit, .system: return nil
        default: return NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue)
        }
    }

    /// The external editors that are installed, then the default app.
    static var available: [CodeEditor] {
        allCases.filter { $0 != .focusEdit && ($0 == .system || $0.appURL != nil) }
    }

    /// The remembered external editor, or the first installed one.
    static var preferred: CodeEditor {
        if let saved = Preferences.codeEditor.flatMap(CodeEditor.init(rawValue:)), available.contains(saved) { return saved }
        return available.first ?? .system
    }

    /// Opens `file` at `line` in this app (not for `.focusEdit`).
    func open(_ file: URL, line: Int) {
        switch self {
        case .vscode, .cursor:
            let scheme = self == .vscode ? "vscode" : "cursor"
            var c = URLComponents()
            c.scheme = scheme
            c.host = "file"
            c.path = file.path + ":\(line):1"
            if let url = c.url, NSWorkspace.shared.open(url) { return }
        case .xcode:
            let xed = Process()
            xed.executableURL = URL(fileURLWithPath: "/usr/bin/xed")
            xed.arguments = ["-l", String(line), file.path]
            if (try? xed.run()) != nil { return }
        case .sublime:
            if let app = appURL {
                let subl = app.appendingPathComponent("Contents/SharedSupport/bin/subl")
                let p = Process()
                p.executableURL = subl
                p.arguments = ["\(file.path):\(line)"]
                if (try? p.run()) != nil { return }
            }
        case .focusEdit, .system:
            break
        }
        NSWorkspace.shared.open(file)
    }
}
