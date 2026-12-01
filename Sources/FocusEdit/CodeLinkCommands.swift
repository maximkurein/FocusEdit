import AppKit

/// Diagram blocks linked to source code (`%% src:` comments, see `CodeLinks`): the code
/// shown over the picture, opening it at its line here or in another editor, and
/// writing a link (Link to Code…).
extension EditorViewController {

    // MARK: Showing the code of a block

    /// What the preview shows for a click on a linked block (`__feDiagrams.showCode`).
    func diagramCodePayload(source: String, id: String) -> [String: Any] {
        var out: [String: Any] = ["id": id]
        let parsed = CodeLinks.parse(source)
        guard let link = parsed.links[id] else {
            out["error"] = "Block \(id) has no %% src: line."
            return out
        }
        out["path"] = link.path
        out["copy"] = (link.path as NSString).lastPathComponent + (link.from.map { ":\($0)" } ?? "")
        out["editors"] = CodeEditor.available.map { ["id": $0.rawValue, "title": $0.title] }
        out["editor"] = CodeEditor.preferred.rawValue
        guard let url = CodeLinks.resolve(link, root: parsed.root, documentURL: document?.fileURL) else {
            out["error"] = "Save this document first: the path \(link.path) is relative to its folder."
            return out
        }
        out["file"] = url.path
        guard let data = try? Data(contentsOf: url) else {
            out["error"] = "No file at \(url.path)."
            return out
        }
        let decoded = CodeLinks.decode(data)
        out["encoding"] = CodeLinks.encodingName(decoded.encoding)
        guard let snippet = CodeLinks.snippet(link, in: decoded.text) else {
            if let anchor = link.anchor, link.from == nil {
                out["error"] = "“\(anchor)” is not in \(link.path)."
            } else {
                out["error"] = "\(link.path) has fewer lines than \(link.from ?? 0)."
            }
            return out
        }
        out["from"] = snippet.from
        out["to"] = snippet.to
        out["copy"] = (link.path as NSString).lastPathComponent + ":\(snippet.from)"
        if let moved = snippet.movedFrom { out["movedFrom"] = moved }
        if snippet.anchorMissing, let anchor = link.anchor { out["anchorMissing"] = anchor }
        out["lines"] = snippet.lines.map { ["n": $0.number, "t": $0.text, "hl": $0.linked] as [String: Any] }
        return out
    }

    /// A button of the code popover: `focusedit`, `external` (with `editor`) or `copy`.
    func diagramCodeAction(_ m: [String: Any]) {
        let action = m["action"] as? String ?? ""
        if action == "copy" {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(m["text"] as? String ?? "", forType: .string)
            return
        }
        guard let path = m["file"] as? String else { NSSound.beep(); return }
        let url = URL(fileURLWithPath: path)
        let line = max(1, (m["line"] as? NSNumber)?.intValue ?? 1)
        let count = max(1, (m["count"] as? NSNumber)?.intValue ?? 1)
        switch action {
        case "focusedit":
            Self.openInFocusEdit(url, line: line, count: count)
        case "external":
            let editor = (m["editor"] as? String).flatMap(CodeEditor.init(rawValue:)) ?? CodeEditor.preferred
            Preferences.codeEditor = editor.rawValue
            editor.open(url, line: line)
        default:
            break
        }
    }

    /// Opens a source file as plain text in its own window, on `line`. A file that is
    /// not UTF-8 is read as Windows-1251 and saved back in it (`FocusDocument.encoding`).
    static func openInFocusEdit(_ url: URL, line: Int, count: Int) {
        let controller = NSDocumentController.shared
        if let open = controller.document(for: url) as? FocusDocument {
            open.showWindows()
            open.reveal(line: line, lineCount: count)
            return
        }
        do {
            let doc = try controller.makeDocument(withContentsOf: url, ofType: "Plain Text")
            controller.addDocument(doc)
            doc.makeWindowControllers()
            doc.showWindows()
            (doc as? FocusDocument)?.reveal(line: line, lineCount: count)
        } catch {
            NSApp.presentError(error)
        }
    }

    /// Selects lines `line`…`line + count − 1` (1-based) and scrolls them into view.
    func revealLine(_ line: Int, count: Int = 1) {
        let text = textView.string as NSString
        var start = 0, current = 1
        while current < line, start < text.length {
            let r = text.lineRange(for: NSRange(location: start, length: 0))
            start = NSMaxRange(r)
            current += 1
        }
        var end = start
        for _ in 0..<max(1, count) where end < text.length {
            end = NSMaxRange(text.lineRange(for: NSRange(location: end, length: 0)))
        }
        var range = NSRange(location: min(start, text.length), length: max(0, min(end, text.length) - min(start, text.length)))
        // Keep the line break out of the selection.
        while range.length > 0, let c = Unicode.Scalar(text.character(at: NSMaxRange(range) - 1)),
              CharacterSet.newlines.contains(c) {
            range.length -= 1
        }
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
        if range.length > 0 { textView.showFindIndicator(for: range) }
        view.window?.makeFirstResponder(textView)
    }

    // MARK: Writing a link

    /// Edit ▸ Diagram ▸ Link Block to Code…: the block on the cursor's line.
    @objc func linkDiagramBlockToCode(_ sender: Any?) {
        guard let block = cursorDiagramBlock else { NSSound.beep(); return }
        linkDiagramNode(source: block.source, id: block.id)
    }

    /// Asks for a file and lines, then writes `%% src: id path:lines` into the diagram.
    func linkDiagramNode(source: String, id: String) {
        guard let window = view.window else { return }
        guard let documentURL = document?.fileURL else {
            let alert = NSAlert()
            alert.messageText = "Save the document first"
            alert.informativeText = "A code link is a path relative to the document’s folder."
            alert.beginSheetModal(for: window)
            return
        }
        let parsed = CodeLinks.parse(source)
        let existing = parsed.links[id]

        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose the source file for block “\(id)”"
        panel.prompt = "Link"
        if let existing, let current = CodeLinks.resolve(existing, root: parsed.root, documentURL: documentURL) {
            panel.directoryURL = current.deletingLastPathComponent()
        } else {
            panel.directoryURL = CodeLinks.resolve(CodeLinks.Link(id: id, path: "."), root: parsed.root,
                                                   documentURL: documentURL) ?? documentURL.deletingLastPathComponent()
        }

        let label = NSTextField(labelWithString: "Lines:")
        let field = NSTextField(string: existing.map { l in l.from.map { "\($0)" + ((l.to ?? $0) != $0 ? "-\(l.to!)" : "") } ?? "" } ?? "")
        field.placeholderString = "104-109"
        field.frame.size.width = 120
        let anchorLabel = NSTextField(labelWithString: "Text on the first line (optional):")
        let anchorField = NSTextField(string: existing?.anchor ?? "")
        anchorField.placeholderString = "p2_out &= 0xDF"
        let row1 = NSStackView(views: [label, field])
        let row2 = NSStackView(views: [anchorLabel, anchorField])
        anchorField.widthAnchor.constraint(equalToConstant: 220).isActive = true
        field.widthAnchor.constraint(equalToConstant: 120).isActive = true
        let stack = NSStackView(views: [row1, row2])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        stack.frame = NSRect(x: 0, y: 0, width: 460, height: 70)
        panel.accessoryView = stack
        panel.isAccessoryViewDisclosed = true

        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let file = panel.url else { return }
            let lines = CodeLinks.parseLines(field.stringValue)
            let anchor = anchorField.stringValue.trimmingCharacters(in: .whitespaces)
            let path = CodeLinks.relativePath(of: file, root: parsed.root, documentURL: documentURL)
            let link = CodeLinks.Link(id: id, path: path, from: lines.from, to: lines.to,
                                      anchor: anchor.isEmpty ? nil : anchor)
            self.writeCodeLink(source: source, id: id, target: link.target)
        }
    }

    /// Puts the `%% src:` line into the document's text of the diagram.
    func writeCodeLink(source: String, id: String, target: String) {
        guard let diagram = range(ofDiagram: source) else { NSSound.beep(); return }
        let text = (textView.string as NSString).substring(with: diagram)
        let lf = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard let edited = CodeLinks.settingLink(lf, id: id, target: target) else { NSSound.beep(); return }
        let changed = CodeLinks.sameLineEndings(edited, as: text)
        guard textView.shouldChangeText(in: diagram, replacementString: changed) else { return }
        textView.textStorage?.replaceCharacters(in: diagram, with: changed)
        textView.didChangeText()
    }
}
