import AppKit
import UniformTypeIdentifiers

/// File ▸ Export Diagram as Claude Whiteboard… and File ▸ Import Claude Whiteboard…:
/// a flowchart to a board JSON (`<file>.board.json`, positions from the drawn picture)
/// and a board back to Mermaid, previewed before it is written. See `Whiteboard`.
extension EditorViewController {

    /// The flowchart to export: the one under the cursor, else the document's first one.
    var whiteboardSource: String? {
        if let range = currentDiagramRange {
            let source = (textView.string as NSString).substring(with: range)
            if DiagramDiff.isFlowchart(source) { return source }
        }
        return DiagramDiff.diagrams(in: textView.string, kind: documentKind)
            .first { DiagramDiff.isFlowchart($0.source) }?.source
    }

    private var documentBaseName: String {
        let name = document?.fileURL?.deletingPathExtension().lastPathComponent ?? document?.displayName ?? "Diagram"
        return name.isEmpty ? "Diagram" : name
    }

    /// The board of `source` (else `whiteboardSource`) with the preview's layout, then `done` with its JSON.
    func makeWhiteboard(source given: String? = nil, _ done: @escaping (Data?, Bool) -> Void) {
        guard let source = given ?? whiteboardSource else { return done(nil, false) }
        // The diagram's own title (front matter / `title`), else the file's name.
        var title = MermaidEdit.diagrams(in: source as NSString, kind: .mermaid).first?.title ?? ""
        if title.hasPrefix("flowchart") || title.hasPrefix("graph") { title = "" }
        let ask = onDiagramLayout ?? { _, done in done(nil) }
        ask(source) { [weak self] layoutJSON in
            guard let self else { return }
            let layout = layoutJSON.map { Whiteboard.Layout(json: $0) }
            let board = Whiteboard.board(source: source, title: title.isEmpty ? self.documentBaseName : title, layout: layout)
            done(Whiteboard.data(board), layout?.nodes.isEmpty == false)
        }
    }

    /// `--snapshot … --board out.json`: the export without the save panel.
    func writeWhiteboard(to url: URL) {
        makeWhiteboard { data, drawn in
            guard let data else { return print("board: no flowchart") }
            do {
                try data.write(to: url, options: .atomic)
                print("board: wrote \(url.path) (\(drawn ? "preview layout" : "rows"))")
            } catch {
                print("board: \(error.localizedDescription)")
            }
        }
    }

    @objc func exportDiagramAsWhiteboard(_ sender: Any?) {
        exportWhiteboard(source: nil)
    }

    /// Saves the board of `source` (from a button over that diagram), else of `whiteboardSource`.
    func exportWhiteboard(source: String?) {
        guard let window = view.window else { return }
        guard source ?? whiteboardSource != nil else {
            let alert = NSAlert()
            alert.messageText = "No flowchart to export"
            alert.informativeText = "Claude Whiteboard export works with flowcharts (flowchart / graph). Put the cursor in one."
            alert.beginSheetModal(for: window)
            return
        }
        makeWhiteboard(source: source) { [weak self] data, drawn in
            guard let self, let data else { NSSound.beep(); return }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "\(self.documentBaseName).board.json"
            if let folder = self.document?.fileURL?.deletingLastPathComponent() { panel.directoryURL = folder }
            panel.message = drawn
                ? "Blocks keep the places they have in the preview."
                : "Blocks are laid out in rows (open the preview first to keep its layout)."
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, let url = panel.url else { return }
                do { try data.write(to: url, options: .atomic) } catch { NSApp.presentError(error) }
            }
        }
    }

    @objc func importWhiteboard(_ sender: Any?) {
        pickWhiteboard(replacing: nil)
    }

    /// Asks for a board, then shows what it becomes; `replacing` is the diagram the
    /// button was over (else the one under the cursor).
    func pickWhiteboard(replacing: String?) {
        guard let window = view.window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a Claude Whiteboard board (.json)"
        panel.prompt = "Import"
        if let folder = document?.fileURL?.deletingLastPathComponent() { panel.directoryURL = folder }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            DispatchQueue.main.async { self.showWhiteboardImport(url, replacing: replacing) }
        }
    }

    /// The Mermaid the board becomes, with the options, and where to put it.
    func showWhiteboardImport(_ url: URL, replacing: String? = nil) {
        guard let window = view.window else { return }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { NSApp.presentError(error); return }
        let replaceRange = replacing.flatMap { range(ofDiagram: $0) } ?? (diagramsAllowed ? currentDiagramRange : nil)
        let existing = replaceRange.map { (textView.string as NSString).substring(with: $0) }
        var options = Whiteboard.ImportOptions()
        var text: String
        do { text = try Whiteboard.mermaid(from: data, existing: existing, options: options) } catch {
            let alert = NSAlert()
            alert.messageText = "Can’t import \(url.lastPathComponent)"
            alert.informativeText = error.localizedDescription
            alert.beginSheetModal(for: window)
            return
        }

        let preview = NSTextView(frame: NSRect(x: 0, y: 0, width: 520, height: 240))
        preview.isEditable = false
        preview.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        preview.string = text
        preview.textContainerInset = NSSize(width: 6, height: 6)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 240))
        scroll.documentView = preview
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        preview.autoresizingMask = [.width]

        let toggles = WhiteboardImportToggles()
        let match = NSButton(checkboxWithTitle: "Match to this diagram by label (keep its block ids)",
                             target: toggles, action: #selector(WhiteboardImportToggles.changed(_:)))
        match.state = .on
        match.isEnabled = existing != nil
        let keep = NSButton(checkboxWithTitle: "Keep notes as %% board: comments",
                            target: toggles, action: #selector(WhiteboardImportToggles.changed(_:)))
        keep.state = .on
        toggles.onChange = {
            options.matchLabels = match.state == .on
            options.keepComments = keep.state == .on
            if let t = try? Whiteboard.mermaid(from: data, existing: existing, options: options) {
                text = t
                preview.string = t
            }
        }
        let stack = NSStackView(views: [match, keep, scroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        scroll.widthAnchor.constraint(equalToConstant: 520).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 240).isActive = true
        stack.frame = NSRect(x: 0, y: 0, width: 520, height: 300)

        let alert = NSAlert()
        alert.messageText = "Import \(url.lastPathComponent) as a Mermaid diagram"
        alert.informativeText = "Blocks, groups and arrows of the board become a flowchart. Check it before it is written."
        alert.accessoryView = stack
        alert.addButton(withTitle: "New .mmd File…")
        if replaceRange != nil { alert.addButton(withTitle: replacing != nil ? "Replace This Diagram" : "Replace Diagram Under Cursor") }
        alert.addButton(withTitle: "Cancel")
        objc_setAssociatedObject(alert, &WhiteboardImportToggles.key, toggles, .OBJC_ASSOCIATION_RETAIN)
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn:
                DispatchQueue.main.async { self.saveImportedDiagram(text, board: url) }
            case .alertSecondButtonReturn where replaceRange != nil:
                self.replaceDiagram(in: replaceRange!, with: text)
            default:
                break
            }
        }
    }

    private func saveImportedDiagram(_ text: String, board: URL) {
        guard let window = view.window else { return }
        var base = board.deletingPathExtension().lastPathComponent
        if base.hasSuffix(".board") { base = String(base.dropLast(".board".count)) }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "mmd") ?? .plainText]
        panel.nameFieldStringValue = "\(base).mmd"
        panel.directoryURL = board.deletingLastPathComponent()
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try Data(text.utf8).write(to: url, options: .atomic)
                NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                    if let error { NSApp.presentError(error) }
                }
            } catch {
                NSApp.presentError(error)
            }
        }
    }

    /// Puts the imported diagram in place of the one under the cursor (⌘Z undoes it).
    private func replaceDiagram(in range: NSRange, with text: String) {
        let old = (textView.string as NSString).substring(with: range)
        var new = text
        if !(old as NSString).hasSuffix("\n"), (new as NSString).hasSuffix("\n") { new = String(new.dropLast()) }
        new = CodeLinks.sameLineEndings(new, as: old)
        guard NSMaxRange(range) <= (textView.string as NSString).length,
              textView.shouldChangeText(in: range, replacementString: new) else { return }
        textView.textStorage?.replaceCharacters(in: range, with: new)
        textView.didChangeText()
        textView.setSelectedRange(NSRange(location: range.location, length: 0))
    }
}

extension EditorViewController {

    /// A button over a flowchart in the preview (`diagramCommand`): Compare, Code (the
    /// block clicked last), To Board, From Board — the same commands as the menus.
    func diagramCommand(_ action: String, source: String, id: String) {
        switch action {
        case "compare":
            toggleDiagramCompare(nil)
        case "code":
            guard !id.isEmpty else { NSSound.beep(); return }
            linkDiagramNode(source: source, id: id)
        case "export":
            exportWhiteboard(source: source)
        case "import":
            pickWhiteboard(replacing: source)
        default:
            break
        }
    }
}

/// Target of the import dialog's check boxes (an alert has no delegate for them).
final class WhiteboardImportToggles: NSObject {
    static var key = 0
    var onChange: (() -> Void)?
    @objc func changed(_ sender: Any?) { onChange?() }
}
