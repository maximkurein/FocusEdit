import Foundation

/// What changed in a flowchart since an earlier version (Compare with Last Commit):
/// blocks and arrows added, removed, or with another label, and the lines of the text
/// that are new. Pure functions on Mermaid source, tested in `--selftest`.
enum DiagramDiff {

    struct Edge: Hashable {
        var from: String
        var to: String
        var label: String
    }

    /// Blocks (id → label; a block written without a label has its id as label) and
    /// arrows of a flowchart, in the order they appear.
    struct Graph: Equatable {
        var nodes: [String: String] = [:]
        var order: [String] = []
        var edges: [Edge] = []
        /// Subgraph id → title (Claude Whiteboard sections).
        var groups: [String: String] = [:]
        var groupOrder: [String] = []
        /// Block id → the subgraph it is first written in.
        var parent: [String: String] = [:]
        /// `class X name` / `style X fill:` → a fill colour per block, as written.
        var fills: [String: String] = [:]
        /// Block id → its bracket pair as written (`[]`, `{}`, `([])`…); none when only referenced.
        var shapes: [String: String] = [:]
        var direction = "TD"
    }

    struct Result: Equatable {
        var addedNodes: [String] = []
        var removedNodes: [(id: String, label: String)] = []
        var changedNodes: [(id: String, was: String)] = []
        var addedEdges: [Edge] = []
        var removedEdges: [Edge] = []
        var changedEdges: [(edge: Edge, was: String)] = []
        /// 0-based lines of the new text that are not in the old one.
        var addedLines: [Int] = []
        /// 0-based lines of the new text that define a block whose label changed.
        var changedLines: [Int] = []

        var isEmpty: Bool {
            addedNodes.isEmpty && removedNodes.isEmpty && changedNodes.isEmpty
                && addedEdges.isEmpty && removedEdges.isEmpty && changedEdges.isEmpty
        }

        static func == (a: Result, b: Result) -> Bool {
            a.addedNodes == b.addedNodes && a.removedNodes.map { "\($0.id)=\($0.label)" } == b.removedNodes.map { "\($0.id)=\($0.label)" }
                && a.changedNodes.map { "\($0.id)=\($0.was)" } == b.changedNodes.map { "\($0.id)=\($0.was)" }
                && a.addedEdges == b.addedEdges && a.removedEdges == b.removedEdges
                && a.changedEdges.map { "\($0.edge)=\($0.was)" } == b.changedEdges.map { "\($0.edge)=\($0.was)" }
                && a.addedLines == b.addedLines && a.changedLines == b.changedLines
        }

        /// For the preview (`__feDiagrams.compare`).
        var json: [String: Any] {
            [
                "added": addedNodes,
                "removed": removedNodes.map { ["id": $0.id, "label": $0.label] },
                "changed": changedNodes.map { ["id": $0.id, "was": $0.was] },
                "edgesAdded": addedEdges.map { [$0.from, $0.to, $0.label] },
                "edgesRemoved": removedEdges.map { [$0.from, $0.to, $0.label] },
                "edgesChanged": changedEdges.map { [$0.edge.from, $0.edge.to, $0.was] },
            ]
        }
    }

    // MARK: Reading a flowchart

    private static let skipWords: Set<String> = [
        "classDef", "class", "style", "linkStyle", "click", "direction", "end", "accTitle", "accDescr", "title",
    ]

    private static let link = try! NSRegularExpression(pattern:
        #"^\s*(?:(?:--|==|-\.)\s+([^|]*?)\s+)?(<?(?:-{2,}>|-{3,}|={2,}>|={3,}|-?\.+-+>?|-{2,}[ox]|={2,}[ox]|~{3,}))\s*(?:\|([^|]*)\|)?"#)

    /// Opening bracket(s) of a shape → closing ones, longest first.
    private static let shapes: [(String, String)] = [
        ("(((", ")))"), ("([", "])"), ("[[", "]]"), ("[(", ")]"), ("((", "))"), ("{{", "}}"),
        ("[/", "/]"), ("[\\", "\\]"), ("[/", "\\]"), ("[\\", "/]"),
        ("[", "]"), ("(", ")"), ("{", "}"), (">", "]"),
    ]

    /// The flowchart's text without front matter, line by line (0-based index kept).
    private static func bodyLines(_ source: String) -> [(index: Int, text: String)] {
        let lines = source.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        var start = 0
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---",
           let close = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            start = close + 1
        }
        return (start..<lines.count).map { ($0, lines[$0]) }
    }

    static func isFlowchart(_ source: String) -> Bool {
        for (_, l) in bodyLines(source) {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("%%") { continue }
            return t.hasPrefix("flowchart") || t.hasPrefix("graph")
        }
        return false
    }

    /// A node reference at `i`: id and label (nil when written without a shape).
    private static func readNode(_ c: [Character], _ i: inout Int) -> (id: String, label: String?, shape: String)? {
        let start = i
        while i < c.count, !c[i].isWhitespace, !"[({>&;:|".contains(c[i]),
              !(c[i] == "-" && i + 1 < c.count && "-.>xo".contains(c[i + 1]) && i > start
                && (c[i + 1] != "o" && c[i + 1] != "x" || i + 2 >= c.count || !c[i + 2].isLetter)),
              !(c[i] == "=" && i + 1 < c.count && c[i + 1] == "="),
              !(c[i] == "~" && i + 1 < c.count && c[i + 1] == "~") {
            i += 1
        }
        guard i > start else { return nil }
        let id = String(c[start..<i])
        var label: String?
        var shape = ""
        let rest = String(c[i...])
        for (open, close) in shapes where rest.hasPrefix(open) {
            var j = i + open.count
            var inQuote = false
            var text = ""
            while j < c.count {
                if c[j] == "\"" { inQuote.toggle() }
                if !inQuote, String(c[j...]).hasPrefix(close) { break }
                text.append(c[j])
                j += 1
            }
            guard j < c.count else { break }
            i = j + close.count
            label = cleanLabel(text)
            shape = open + close
            break
        }
        // `:::className`
        if i + 2 < c.count, c[i] == ":", c[i + 1] == ":", c[i + 2] == ":" {
            i += 3
            while i < c.count, !c[i].isWhitespace, c[i] != "&", c[i] != ";" { i += 1 }
        }
        return (id, label, shape)
    }

    /// A label as Mermaid shows it: no quotes, `<br/>` as a space, entities decoded.
    static func cleanLabel(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.count >= 2, t.hasPrefix("\""), t.hasSuffix("\"") { t = String(t.dropFirst().dropLast()) }
        if t.hasPrefix("`"), t.hasSuffix("`"), t.count >= 2 { t = String(t.dropFirst().dropLast()) }
        for (from, to) in [("<br/>", " "), ("<br>", " "), ("<br />", " "), ("#quot;", "\""), ("#lt;", "<"), ("#gt;", ">"),
                           ("#amp;", "&"), ("#35;", "#")] {
            t = t.replacingOccurrences(of: from, with: to)
        }
        return t.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    /// Blocks and arrows of a flowchart; `lineOf` gets the 0-based line where each block
    /// gets its label (or first appears).
    static func graph(_ source: String, lineOf: inout [String: Int]) -> Graph {
        var g = Graph()
        var stack: [String] = []
        var seenHeader = false
        func note(_ id: String, _ label: String?, _ line: Int, shape: String = "") {
            if !shape.isEmpty { g.shapes[id] = shape }
            if g.nodes[id] == nil {
                g.order.append(id)
                g.nodes[id] = label ?? id
                lineOf[id] = line
                if let top = stack.last, g.parent[id] == nil { g.parent[id] = top }
            } else if let label {
                if g.nodes[id] == id || lineOf[id] == nil { lineOf[id] = line }
                g.nodes[id] = label
            }
        }
        for (index, raw) in bodyLines(source) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if let r = line.range(of: "%%"), !line.hasPrefix("%%") {
                // `%%` after code is not a comment in Mermaid, but keep the code part only.
                line = String(line[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            }
            if line.isEmpty || line.hasPrefix("%%") { continue }
            if !seenHeader {
                seenHeader = true
                let parts = line.split(separator: " ")
                if parts.count > 1 { g.direction = String(parts[1]) }
                continue
            }
            let first = String(line.split(separator: " ").first ?? "")
            if first == "subgraph" {
                let rest = String(line.dropFirst("subgraph".count)).trimmingCharacters(in: .whitespaces)
                var c = Array(rest), i = 0
                if let n = readNode(c, &i) {
                    var title = n.label ?? n.id
                    if n.label == nil {
                        // `subgraph Title with spaces` has no id: the title is the id.
                        let whole = cleanLabel(rest)
                        if !whole.isEmpty { title = whole }
                        c = []
                    }
                    let id = n.label == nil ? title : n.id
                    if g.groups[id] == nil { g.groupOrder.append(id) }
                    g.groups[id] = title
                    if let top = stack.last, g.parent[id] == nil { g.parent[id] = top }
                    stack.append(id)
                }
                continue
            }
            if first == "end" { _ = stack.popLast(); continue }
            if first == "class" {
                let parts = line.split(separator: " ")
                if parts.count >= 3 {
                    for id in parts[1].split(separator: ",") { g.fills[String(id)] = "class:" + parts[2] }
                }
                continue
            }
            if first == "style" {
                let parts = line.split(separator: " ", maxSplits: 2)
                if parts.count == 3, let fill = parts[2].split(separator: ",").first(where: { $0.hasPrefix("fill:") }) {
                    g.fills[String(parts[1])] = String(fill.dropFirst(5))
                }
                continue
            }
            if skipWords.contains(first) || first.hasPrefix("classDef") || first.hasPrefix("linkStyle") { continue }

            for statement in statements(line) {
                let c = Array(String(statement))
                var i = 0
                var previous: [String] = []
                var pending: String?
                while i < c.count {
                    while i < c.count, c[i].isWhitespace { i += 1 }
                    guard i < c.count else { break }
                    var group: [String] = []
                    while true {
                        guard let n = readNode(c, &i) else { break }
                        note(n.id, n.label, index, shape: n.shape)
                        group.append(n.id)
                        var k = i
                        while k < c.count, c[k].isWhitespace { k += 1 }
                        if k < c.count, c[k] == "&" { i = k + 1; while i < c.count, c[i].isWhitespace { i += 1 }; continue }
                        break
                    }
                    if group.isEmpty { break }
                    if let label = pending {
                        for a in previous { for b in group { g.edges.append(Edge(from: a, to: b, label: label)) } }
                    }
                    previous = group
                    pending = nil
                    let s = String(c[i...]) as NSString
                    guard let m = link.firstMatch(in: s as String, range: NSRange(location: 0, length: s.length)) else { break }
                    let text = [1, 3].compactMap { idx -> String? in
                        let r = m.range(at: idx)
                        return r.location == NSNotFound ? nil : cleanLabel(s.substring(with: r))
                    }.first ?? ""
                    pending = text
                    i += m.range.length
                }
            }
        }
        return g
    }

    /// A line split at `;` outside quotes and brackets (`#quot;` is not a separator).
    private static func statements(_ line: String) -> [String] {
        var out: [String] = [], current = ""
        var inQuote = false, depth = 0
        let c = Array(line)
        var i = 0
        while i < c.count {
            let ch = c[i]
            if ch == "\"" { inQuote.toggle() }
            if !inQuote {
                if "[({".contains(ch) { depth += 1 } else if "])}".contains(ch) { depth = max(0, depth - 1) }
            }
            if ch == "#", let end = c[i...].firstIndex(of: ";"), end - i <= 6,
               c[(i + 1)..<end].allSatisfy({ $0.isLetter || $0.isNumber }) {
                current += String(c[i...end]); i = end + 1; continue
            }
            if ch == ";", !inQuote, depth == 0 { out.append(current); current = "" } else { current.append(ch) }
            i += 1
        }
        out.append(current)
        return out
    }

    static func graph(_ source: String) -> Graph {
        var lines: [String: Int] = [:]
        return graph(source, lineOf: &lines)
    }

    // MARK: Comparing

    /// Lines of `new` not in `old`, by a longest common subsequence of trimmed lines.
    static func addedLines(old: String, new: String) -> [Int] {
        let a = old.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let b = new.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let n = a.count, m = b.count
        guard n * m <= 4_000_000 else { return [] }
        var dp = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                dp[i][j] = a[i] == b[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1])
            }
        }
        var i = 0, j = 0
        var added: [Int] = []
        while j < m {
            if i < n, a[i] == b[j] { i += 1; j += 1 }
            else if i < n, dp[i + 1][j] >= dp[i][j + 1] { i += 1 }
            else { if !b[j].isEmpty { added.append(j) }; j += 1 }
        }
        return added
    }

    static func compare(old: String, new: String) -> Result {
        var oldLines: [String: Int] = [:], newLines: [String: Int] = [:]
        let a = graph(old, lineOf: &oldLines), b = graph(new, lineOf: &newLines)
        var r = Result()
        r.addedNodes = b.order.filter { a.nodes[$0] == nil }
        r.removedNodes = a.order.filter { b.nodes[$0] == nil }.map { ($0, a.nodes[$0] ?? $0) }
        r.changedNodes = b.order.compactMap { id in
            guard let was = a.nodes[id], let now = b.nodes[id], was != now else { return nil }
            return (id, was)
        }
        // Arrows: the same pair of blocks is the same arrow; its label may change.
        var oldByPair: [String: [Edge]] = [:]
        for e in a.edges { oldByPair["\(e.from)\u{1}\(e.to)", default: []].append(e) }
        var unmatched = oldByPair
        for e in b.edges {
            let key = "\(e.from)\u{1}\(e.to)"
            if var list = unmatched[key], !list.isEmpty {
                if let same = list.firstIndex(where: { $0.label == e.label }) {
                    list.remove(at: same)
                } else {
                    r.changedEdges.append((e, list.removeFirst().label))
                }
                unmatched[key] = list
            } else {
                r.addedEdges.append(e)
            }
        }
        for e in a.edges {
            let key = "\(e.from)\u{1}\(e.to)"
            if var list = unmatched[key], let k = list.firstIndex(of: e) {
                r.removedEdges.append(e)
                list.remove(at: k)
                unmatched[key] = list
            }
        }
        r.addedLines = addedLines(old: old, new: new)
        r.changedLines = r.changedNodes.compactMap { newLines[$0.id] }
        r.addedLines.removeAll { r.changedLines.contains($0) }
        return r
    }

    // MARK: Diagrams of a document

    /// The diagrams of a document's text: the whole text of a `.mmd`, else each
    /// ```mermaid block, in order.
    static func diagrams(in text: String, kind: DocumentKind) -> [(range: NSRange, source: String)] {
        let ns = text as NSString
        if kind == .mermaid { return [(NSRange(location: 0, length: ns.length), text)] }
        return MermaidEdit.diagrams(in: ns, kind: kind).map { ($0.range, ns.substring(with: $0.range)) }
    }
}
