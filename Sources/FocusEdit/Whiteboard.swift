import Foundation

/// A flowchart as a Claude Whiteboard board (JSON) and back. The board is one object:
/// `board/meta` ({v, title, order}) and one `elements/<id>` entry per element —
/// `shape` (kind, x, y, w, h, color, text, parent), `container` (a group, same box
/// fields), `text` (a note) and `arrow` (from, to, fromSide, toSide, label). Pure
/// functions on Mermaid source, tested in `--selftest`.
enum Whiteboard {

    struct Box: Equatable {
        var x: Double, y: Double, w: Double, h: Double
        var midX: Double { x + w / 2 }
        var midY: Double { y + h / 2 }
        func contains(_ b: Box) -> Bool {
            b.midX >= x && b.midX <= x + w && b.midY >= y && b.midY <= y + h
        }
    }

    /// Where the blocks and groups are: from the drawn picture, or `autoLayout`.
    struct Layout {
        var nodes: [String: Box] = [:]
        var groups: [String: Box] = [:]

        /// From `__feDiagrams.layoutOf` (`{nodes: {id: {x,y,w,h}}, groups: {…}}`).
        init(json: Any?) {
            func boxes(_ any: Any?) -> [String: Box] {
                guard let dict = any as? [String: Any] else { return [:] }
                var out: [String: Box] = [:]
                for (id, value) in dict {
                    guard let b = value as? [String: Any] else { continue }
                    let n = { (k: String) in (b[k] as? NSNumber)?.doubleValue ?? 0 }
                    if n("w") > 0, n("h") > 0 { out[id] = Box(x: n("x"), y: n("y"), w: n("w"), h: n("h")) }
                }
                return out
            }
            let dict = json as? [String: Any]
            nodes = boxes(dict?["nodes"])
            groups = boxes(dict?["groups"])
        }

        init(nodes: [String: Box], groups: [String: Box]) {
            self.nodes = nodes
            self.groups = groups
        }
    }

    static let colors = ["yellow", "peach", "pink", "green", "blue", "purple", "white"]

    // MARK: Shapes and colours

    /// The board kind of a Mermaid bracket pair.
    static func kind(ofShape shape: String) -> String {
        switch shape {
        case "()": return "rounded"
        case "([])": return "pill"
        case "{}": return "diamond"
        case "(())", "((()))": return "circle"
        case "[()]": return "cylinder"
        case "{{}}": return "hexagon"
        case "[//]", "[\\\\]", "[/\\]", "[\\/]": return "parallelogram"
        case "[[]]": return "subroutine"
        case ">]": return "flag"
        default: return "rect"
        }
    }

    /// The Mermaid brackets for a board kind.
    static func brackets(ofKind kind: String) -> (open: String, close: String) {
        switch kind {
        case "rounded": return ("(", ")")
        case "pill", "stadium": return ("([", "])")
        case "diamond", "decision": return ("{", "}")
        case "circle", "ellipse": return ("((", "))")
        case "cylinder", "database": return ("[(", ")]")
        case "hexagon": return ("{{", "}}")
        case "parallelogram": return ("[/", "/]")
        case "subroutine": return ("[[", "]]")
        case "flag": return (">", "]")
        default: return ("[", "]")
        }
    }

    /// Board colour of a Mermaid fill (`#dbeafe`, `fill:` of a `style` line): the nearest
    /// in hue of the board's colours; nil for none, `class:` fills and greys.
    static func color(ofFill fill: String?) -> String? {
        guard var hex = fill?.trimmingCharacters(in: .whitespaces).lowercased(), hex.hasPrefix("#") else { return nil }
        hex.removeFirst()
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count >= 6, let v = UInt32(hex.prefix(6), radix: 16) else { return nil }
        let r = Double((v >> 16) & 0xff) / 255, g = Double((v >> 8) & 0xff) / 255, b = Double(v & 0xff) / 255
        let maxV = max(r, g, b), minV = min(r, g, b), d = maxV - minV
        if d < 0.04 { return "white" }
        var h: Double
        if maxV == r { h = (g - b) / d } else if maxV == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
        h = (h * 60).truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        switch h {
        case ..<15, 330...: return "pink"
        case ..<40: return "peach"
        case ..<70: return "yellow"
        case ..<170: return "green"
        case ..<255: return "blue"
        default: return "purple"
        }
    }

    /// The `style` of a board colour: FocusEdit's own colours (Properties), peach added.
    static func style(ofColor color: String) -> String? {
        switch color {
        case "blue": return MermaidEdit.Color.blue.style
        case "green": return MermaidEdit.Color.green.style
        case "yellow": return MermaidEdit.Color.yellow.style
        case "pink": return MermaidEdit.Color.red.style
        case "purple": return MermaidEdit.Color.purple.style
        case "peach": return "fill:#ffedd5,stroke:#ea580c,color:#7c2d12"
        default: return nil
        }
    }

    // MARK: Layout without a picture

    /// A plain layered layout: each block one rank after the blocks that point to it
    /// (top-down, or left-right for LR / RL), groups around their blocks.
    static func autoLayout(_ g: DiagramDiff.Graph) -> Layout {
        var rank: [String: Int] = [:]
        for id in g.order { rank[id] = 0 }
        // Longest path, bounded so a cycle can't loop forever.
        for _ in 0..<max(1, g.order.count) {
            var changed = false
            for e in g.edges where e.from != e.to {
                let r = (rank[e.from] ?? 0) + 1
                if r > (rank[e.to] ?? 0), r < g.order.count { rank[e.to] = r; changed = true }
            }
            if !changed { break }
        }
        let horizontal = g.direction == "LR" || g.direction == "RL"
        let w = 160.0, h = 60.0, gapAlong = 60.0, gapAcross = 40.0
        var column: [Int: Int] = [:]
        var nodes: [String: Box] = [:]
        for id in g.order {
            let r = rank[id] ?? 0
            let k = column[r, default: 0]
            column[r] = k + 1
            let along = Double(r) * ((horizontal ? w : h) + gapAlong)
            let across = Double(k) * ((horizontal ? h : w) + gapAcross)
            nodes[id] = horizontal ? Box(x: along, y: across, w: w, h: h) : Box(x: across, y: along, w: w, h: h)
        }
        // Groups: around their blocks (and inner groups), innermost first.
        var groups: [String: Box] = [:]
        func members(_ group: String) -> [Box] {
            g.order.filter { g.parent[$0] == group }.compactMap { nodes[$0] }
                + g.groupOrder.filter { g.parent[$0] == group }.compactMap { box(of: $0) }
        }
        func box(of group: String) -> Box? {
            if let b = groups[group] { return b }
            let inner = members(group)
            guard !inner.isEmpty else { return nil }
            let pad = 20.0
            let minX = inner.map(\.x).min()! - pad, minY = inner.map(\.y).min()! - pad - 20
            let maxX = inner.map { $0.x + $0.w }.max()! + pad, maxY = inner.map { $0.y + $0.h }.max()! + pad
            let b = Box(x: minX, y: minY, w: maxX - minX, h: maxY - minY)
            groups[group] = b
            return b
        }
        g.groupOrder.forEach { _ = box(of: $0) }
        // Shift so nothing is at a negative coordinate.
        let all = Array(nodes.values) + Array(groups.values)
        let dx = -min(0, all.map(\.x).min() ?? 0), dy = -min(0, all.map(\.y).min() ?? 0)
        if dx > 0 || dy > 0 {
            for k in nodes.keys { nodes[k]!.x += dx; nodes[k]!.y += dy }
            for k in groups.keys { groups[k]!.x += dx; groups[k]!.y += dy }
        }
        return Layout(nodes: nodes, groups: groups)
    }

    // MARK: Export

    /// The side of `a` that faces `b`.
    static func side(from a: Box, to b: Box) -> String {
        let dx = b.midX - a.midX, dy = b.midY - a.midY
        if abs(dy) >= abs(dx) { return dy >= 0 ? "bottom" : "top" }
        return dx >= 0 ? "right" : "left"
    }

    /// The board of a flowchart. `layout` is the drawn picture's (else `autoLayout`).
    static func board(source: String, title: String, layout: Layout? = nil) -> [String: Any] {
        let g = DiagramDiff.graph(source)
        let auto = autoLayout(g)
        var nodes = auto.nodes, groups = auto.groups
        if let layout, !layout.nodes.isEmpty {
            nodes = layout.nodes
            for id in g.order where nodes[id] == nil { nodes[id] = auto.nodes[id] }
            groups = layout.groups
            for id in g.groupOrder where groups[id] == nil { groups[id] = auto.groups[id] }
        }
        func num(_ v: Double) -> NSNumber { NSNumber(value: (v * 10).rounded() / 10) }
        func place(_ out: inout [String: Any], _ b: Box) {
            out["x"] = num(b.x); out["y"] = num(b.y); out["w"] = num(b.w); out["h"] = num(b.h)
        }

        var board: [String: Any] = [:]
        var order: [String] = []
        var used = Set<String>()
        func key(_ wanted: String) -> String {
            var k = wanted, n = 2
            while used.contains(k) { k = "\(wanted)_\(n)"; n += 1 }
            used.insert(k)
            return k
        }
        var groupKey: [String: String] = [:]
        for id in g.order { used.insert(id) }
        for id in g.groupOrder { groupKey[id] = key(id) }

        for id in g.groupOrder {
            var e: [String: Any] = ["type": "container", "kind": "rect", "text": g.groups[id] ?? id, "color": "white"]
            if let b = groups[id] { place(&e, b) }
            if let p = g.parent[id], let pk = groupKey[p] { e["parent"] = pk }
            board["elements/\(groupKey[id]!)"] = e
            order.append(groupKey[id]!)
        }
        for id in g.order {
            var e: [String: Any] = ["type": "shape", "kind": kind(ofShape: g.shapes[id] ?? "[]"),
                                    "text": g.nodes[id] ?? id, "color": color(ofFill: g.fills[id]) ?? "white"]
            if let b = nodes[id] { place(&e, b) }
            if let p = g.parent[id], let pk = groupKey[p] { e["parent"] = pk }
            board["elements/\(id)"] = e
            order.append(id)
        }
        var count: [String: Int] = [:]
        for edge in g.edges {
            let base = "a_\(edge.from)_\(edge.to)"
            let n = count[base, default: 0]
            count[base] = n + 1
            let k = key(n == 0 ? base : "\(base)_\(n + 1)")
            var e: [String: Any] = ["type": "arrow", "from": edge.from, "to": edge.to]
            if !edge.label.isEmpty { e["label"] = edge.label }
            if let a = nodes[edge.from], let b = nodes[edge.to], edge.from != edge.to {
                e["fromSide"] = side(from: a, to: b)
                e["toSide"] = side(from: b, to: a)
            }
            board["elements/\(k)"] = e
            order.append(k)
        }
        board["board/meta"] = ["v": 1, "title": title, "order": order, "direction": g.direction] as [String: Any]
        return board
    }

    /// The board as pretty JSON with sorted keys (stable for git and for reading).
    static func data(_ board: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: board, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    // MARK: Import

    struct ImportOptions {
        /// Use the ids of blocks in the current diagram that have the same label.
        var matchLabels = true
        /// Keep notes and what can't be drawn as `%% board:` comments.
        var keepComments = true
    }

    enum ImportError: LocalizedError {
        case notJSON, noElements
        var errorDescription: String? {
            switch self {
            case .notJSON: return "This file is not a Claude Whiteboard board (JSON)."
            case .noElements: return "The board has no blocks to turn into a diagram."
            }
        }
    }

    private struct Element {
        var key: String
        var type: String
        var fields: [String: Any]
        var box: Box?
        var text: String { (fields["text"] as? String) ?? (fields["label"] as? String) ?? "" }
    }

    /// The board's elements: `elements/<id>` entries, or an `elements` object or array.
    private static func elements(_ root: [String: Any]) -> [Element] {
        var raw: [(String, [String: Any])] = []
        for (k, v) in root where k.hasPrefix("elements/") {
            if let d = v as? [String: Any] { raw.append((String(k.dropFirst("elements/".count)), d)) }
        }
        if let dict = root["elements"] as? [String: Any] {
            for (k, v) in dict { if let d = v as? [String: Any] { raw.append((k, d)) } }
        } else if let list = root["elements"] as? [[String: Any]] {
            for (i, d) in list.enumerated() { raw.append(((d["id"] as? String) ?? "e\(i + 1)", d)) }
        }
        return raw.map { key, d in
            let n = { (k: String) in (d[k] as? NSNumber)?.doubleValue }
            var box: Box?
            if let x = n("x"), let y = n("y") { box = Box(x: x, y: y, w: n("w") ?? n("width") ?? 0, h: n("h") ?? n("height") ?? 0) }
            let type = (d["type"] as? String) ?? (d["from"] != nil && d["to"] != nil ? "arrow" : "shape")
            return Element(key: key, type: type, fields: d, box: box)
        }
    }

    /// A Mermaid id for a board id: letters, digits and `_`, not starting with a digit.
    static func mermaidID(_ raw: String) -> String {
        var s = String(raw.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) && $0.isASCII ? Character($0) : "_" })
        while s.contains("__") { s = s.replacingOccurrences(of: "__", with: "_") }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        if s.isEmpty { s = "n" }
        if s.first!.isNumber { s = "n" + s }
        if ["end", "subgraph", "graph", "flowchart", "style", "class", "classDef", "click"].contains(s) { s += "_" }
        return s
    }

    /// A label in Mermaid quotes: `"` as `#quot;`, line breaks as `<br/>`.
    static func quoted(_ text: String) -> String {
        let t = text.replacingOccurrences(of: "\"", with: "#quot;")
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "<br/>")
        return "\"\(t)\""
    }

    /// Mermaid flowchart text for a board. `existing` is the diagram it replaces (for
    /// Match by label).
    static func mermaid(from data: Data, existing: String? = nil, options: ImportOptions = ImportOptions()) throws -> String {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw ImportError.notJSON }
        let meta = root["board/meta"] as? [String: Any] ?? root["meta"] as? [String: Any] ?? [:]
        let all = elements(root)
        let order = (meta["order"] as? [String]) ?? []
        func rank(_ e: Element) -> Int { order.firstIndex(of: e.key) ?? Int.max }

        let shapes = all.filter { $0.type == "shape" || $0.type == "sticky" || $0.type == "note" && $0.fields["kind"] != nil }
        let containers = all.filter { $0.type == "container" || $0.type == "frame" || $0.type == "group" || $0.type == "section" }
        let arrows = all.filter { $0.type == "arrow" || $0.type == "connector" || $0.type == "line" }
        let notes = all.filter { e in !shapes.contains { $0.key == e.key } && !containers.contains { $0.key == e.key }
            && !arrows.contains { $0.key == e.key } }
        guard !shapes.isEmpty else { throw ImportError.noElements }

        // Ids: a block of the current diagram with the same label keeps its id.
        var byLabel: [String: String] = [:]
        if options.matchLabels, let existing {
            let g = DiagramDiff.graph(existing)
            for id in g.order.reversed() { byLabel[DiagramDiff.cleanLabel(g.nodes[id] ?? "")] = id }
        }
        var idOf: [String: String] = [:]
        var taken = Set<String>()
        func unique(_ wanted: String) -> String {
            var k = wanted, n = 2
            while taken.contains(k) { k = "\(wanted)_\(n)"; n += 1 }
            taken.insert(k)
            return k
        }
        let sortedShapes = shapes.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            if ra != rb { return ra < rb }
            return a.key < b.key
        }
        for e in sortedShapes {
            if let id = byLabel[DiagramDiff.cleanLabel(e.text)], !taken.contains(id) {
                taken.insert(id)
                idOf[e.key] = id
            }
        }
        for e in sortedShapes where idOf[e.key] == nil { idOf[e.key] = unique(mermaidID(e.key)) }
        var groupID: [String: String] = [:]
        for c in containers.sorted(by: { rank($0) < rank($1) || rank($0) == rank($1) && $0.key < $1.key }) {
            groupID[c.key] = unique(mermaidID(c.key))
        }

        // Direction: mostly downward arrows → TD, mostly sideways → LR.
        let boxOf = Dictionary(uniqueKeysWithValues: all.compactMap { e in e.box.map { (e.key, $0) } })
        var down = 0.0, across = 0.0
        for a in arrows {
            guard let f = a.fields["from"] as? String, let t = a.fields["to"] as? String,
                  let p = boxOf[f], let q = boxOf[t] else { continue }
            down += abs(q.midY - p.midY)
            across += abs(q.midX - p.midX)
        }
        var direction = across > down * 1.2 ? "LR" : "TD"
        if down == 0, across == 0, let d = meta["direction"] as? String, ["TD", "TB", "LR", "RL", "BT"].contains(d) { direction = d }

        // Who is inside which group: `parent`, else the smallest container around it.
        func parent(of e: Element) -> String? {
            if let p = e.fields["parent"] as? String, groupID[p] != nil, p != e.key { return p }
            guard let b = e.box else { return nil }
            return containers.filter { $0.key != e.key && $0.box.map { $0.contains(b) && $0.w * $0.h > b.w * b.h } == true }
                .min { ($0.box!.w * $0.box!.h) < ($1.box!.w * $1.box!.h) }?.key
        }
        var parentOf: [String: String] = [:]
        for e in shapes + containers { if let p = parent(of: e) { parentOf[e.key] = p } }
        // A container can't end up inside itself through a loop of parents.
        for c in containers {
            var seen = Set([c.key]), p = parentOf[c.key]
            while let q = p {
                if seen.contains(q) { parentOf[c.key] = nil; break }
                seen.insert(q)
                p = parentOf[q]
            }
        }

        // Reading order: by position along the direction, then the board's order.
        func before(_ a: Element, _ b: Element) -> Bool {
            if let p = a.box, let q = b.box {
                let (pa, qa, pc, qc) = direction == "LR" ? (p.x, q.x, p.y, q.y) : (p.y, q.y, p.x, q.x)
                if abs(pa - qa) > 8 { return pa < qa }
                if abs(pc - qc) > 8 { return pc < qc }
            }
            let ra = rank(a), rb = rank(b)
            return ra != rb ? ra < rb : a.key < b.key
        }

        var lines: [String] = []
        if let title = meta["title"] as? String, !title.trimmingCharacters(in: .whitespaces).isEmpty {
            lines += ["---", "title: \(quoted(title.trimmingCharacters(in: .whitespaces)))", "---"]
        }
        lines.append("flowchart \(direction)")

        func shapeLine(_ e: Element, indent: String) -> String {
            let (open, close) = brackets(ofKind: (e.fields["kind"] as? String) ?? "rect")
            let text = e.text.isEmpty ? e.key : e.text
            return "\(indent)\(idOf[e.key]!)\(open)\(quoted(text))\(close)"
        }
        func emit(group: String?, indent: String) {
            for c in containers.filter({ parentOf[$0.key] == group }).sorted(by: before) {
                let title = c.text.isEmpty ? c.key : c.text
                lines.append("\(indent)subgraph \(groupID[c.key]!)[\(quoted(title))]")
                emit(group: c.key, indent: indent + "  ")
                lines.append("\(indent)end")
            }
            for e in shapes.filter({ parentOf[$0.key] == group }).sorted(by: before) {
                lines.append(shapeLine(e, indent: indent))
            }
        }
        emit(group: nil, indent: "  ")

        var skipped: [String] = []
        for a in arrows.sorted(by: { rank($0) < rank($1) || rank($0) == rank($1) && $0.key < $1.key }) {
            let f = a.fields["from"] as? String ?? "", t = a.fields["to"] as? String ?? ""
            let from = idOf[f] ?? groupID[f], to = idOf[t] ?? groupID[t]
            guard let from, let to else { skipped.append(a.key); continue }
            let label = (a.fields["label"] as? String ?? a.fields["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let dashed = (a.fields["style"] as? String).map { $0.contains("dash") || $0.contains("dot") } ?? false
            let link = dashed ? "-.->" : "-->"
            lines.append(label.isEmpty ? "  \(from) \(link) \(to)" : "  \(from) \(link)|\(quoted(label))| \(to)")
        }
        for e in sortedShapes {
            if let color = e.fields["color"] as? String, let style = style(ofColor: color) {
                lines.append("  style \(idOf[e.key]!) \(style)")
            }
        }
        if options.keepComments {
            for n in notes.sorted(by: before) where !n.text.isEmpty {
                lines.append("  %% board: \(n.type) \(quoted(n.text))")
            }
            for k in skipped { lines.append("  %% board: arrow \(k) has no block at one end") }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
