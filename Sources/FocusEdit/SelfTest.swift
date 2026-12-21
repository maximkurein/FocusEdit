import AppKit
import PDFKit

/// `FocusEdit --selftest`: headless checks for the syntax engine, completion
/// engine and the text view's writing aids. Exit code 1 if any check fails.
enum SelfTest {

    private static var failures = 0

    static func run() -> Int32 {
        syntax()
        completion()
        editing()
        rtf()
        markdown()
        palette()
        session()
        outline()
        live()
        newFile()
        focusUnit()
        vim()
        codeLinks()
        diagramDiff()
        whiteboard()
        print(failures == 0 ? "\nAll self-tests passed." : "\n\(failures) self-test(s) FAILED.")
        return failures == 0 ? 0 : 1
    }

    private static func check(_ name: String, _ actual: String?, _ expected: String?) {
        if actual == expected {
            print("  PASS  \(name)")
        } else {
            failures += 1
            print("  FAIL  \(name): got \(actual.map { "\"\($0)\"" } ?? "nil"), "
                  + "expected \(expected.map { "\"\($0)\"" } ?? "nil")")
        }
    }

    // MARK: Syntax

    private static func syntax() {
        let md = """
        # Heading one
        Some **bold** and *italic* and `code` here.
        > a blockquote line
        - a list item
        [a link](https://example.com)
        plain paragraph
        """
        let tokens = SyntaxEngine(highlighter: MarkdownHighlighter()).tokens(for: md as NSString)
        print("Markdown tokens: \(tokens.count)")
        for t in tokens {
            print("  \(t.role)  \(NSStringFromRange(t.range))  \"\((md as NSString).substring(with: t.range))\"")
        }
        // Highlighted spans of one role, as text: "a|b" for two spans.
        func spans(_ text: String, _ role: SyntaxRole) -> String {
            SyntaxEngine(highlighter: MarkdownHighlighter()).tokens(for: text as NSString)
                .filter { $0.role == role }
                .map { (text as NSString).substring(with: $0.range) }
                .joined(separator: "|")
        }
        check("snake_case is not italic", spans("app_keys.json and xui_config.json", .emphasis), "")
        check("_word_ is italic", spans("an _italic_ word", .emphasis), "_italic_")
        check("*word* is italic", spans("an *italic* word", .emphasis), "*italic*")
        check("no italic inside code", spans("`app_*keys*.json` and *real*", .emphasis), "*real*")
        check("no bold inside code", spans("`**x**` **y**", .strong), "**y**")
        check("fenced block is code", spans("a\n```bash\nchmod 600 a_b.json c_d.json\n```\nb", .code),
              "```bash|chmod 600 a_b.json c_d.json|```")
        check("nothing italic in a fence", spans("```\n*not* _this_\n```\n*yes*", .emphasis), "*yes*")
        check("tilde fence closes only on tilde", spans("~~~\n```\n*x*\n~~~\n*y*", .emphasis), "*y*")

        let fountain = "INT. HOUSE - DAY\nMARY\n(whispering)\nHello there.\nCUT TO:"
        let ft = SyntaxEngine(highlighter: FountainHighlighter()).tokens(for: fountain as NSString)
        print("Fountain tokens: \(ft.count)")
        for t in ft { print("  \(t.role)  \"\((fountain as NSString).substring(with: t.range))\"") }
    }

    // MARK: Completion engine

    private static func completion() {
        print("Completion:")
        let md = CompletionEngine()
        md.kind = .markdown
        md.update(text: "Markdown is plain. Markdown is portable. A marker pen.")
        check("most frequent document word", md.suffix(forPrefix: "Mark", linePrefix: "Mark"), "down")
        check("keeps typed case", md.suffix(forPrefix: "mark", linePrefix: "mark"), "down")
        check("no suggestion for 1 letter", md.suffix(forPrefix: "M", linePrefix: "M"), nil)

        let fn = CompletionEngine()
        fn.kind = .fountain
        fn.update(text: "INT. HOUSE - DAY\n\nMARGARET\nHello.\n\nMARGARET (V.O.)\nAgain.\n")
        check("fountain scene heading", fn.suffix(forPrefix: "IN", linePrefix: "IN"), "T. ")
        check("fountain character cue", fn.suffix(forPrefix: "MAR", linePrefix: "MAR"), "GARET")
    }

    // MARK: Vim mode

    /// In-memory buffer with snapshot undo, for driving VimEngine headlessly.
    private final class TestBuffer: VimBuffer {
        let storage: NSMutableString
        var selection = NSRange(location: 0, length: 0)
        private var undoStack: [(String, NSRange)] = []
        private var redoStack: [(String, NSRange)] = []
        private var depth = 0
        private var snapshotTaken = false
        init(_ s: String) { storage = NSMutableString(string: s) }
        var text: NSString { storage }
        func replace(_ range: NSRange, with string: String) {
            if depth == 0 || !snapshotTaken {
                undoStack.append((storage as String, selection)); redoStack = []; snapshotTaken = true
            }
            storage.replaceCharacters(in: range, with: string)
        }
        func undo() {
            guard let (t, sel) = undoStack.popLast() else { return }
            redoStack.append((storage as String, selection))
            storage.setString(t); selection = sel
        }
        func redo() {
            guard let (t, sel) = redoStack.popLast() else { return }
            undoStack.append((storage as String, selection))
            storage.setString(t); selection = sel
        }
        func beginChange() { if depth == 0 { snapshotTaken = false }; depth += 1 }
        func endChange() { depth -= 1 }
    }

    /// Run `keys` (space-separated tokens; typing inside Insert mode with "+text")
    /// on `text` with the cursor at `cursor`; returns "text|cursor".
    @discardableResult
    private static func vimRun(_ text: String, cursor: Int = 0, _ keys: String,
                               engineOut: ((VimEngine) -> Void)? = nil) -> String {
        let buffer = TestBuffer(text)
        buffer.selection = NSRange(location: cursor, length: 0)
        let vim = VimEngine(buffer: buffer)
        for token in keys.split(separator: " ").map(String.init) {
            if token.hasPrefix("+") {
                // Typing in Insert mode: what the text view would insert itself.
                let typed = String(token.dropFirst()).replacingOccurrences(of: "_", with: " ")
                buffer.replace(buffer.selection, with: typed)
                buffer.selection = NSRange(location: buffer.selection.location + (typed as NSString).length, length: 0)
                vim.noteInserted(typed, deletedBackward: 0)
            } else if token.count > 1, token.range(of: #"^<[A-Za-z-]+>$"#, options: .regularExpression) == nil {
                for ch in token { vim.handle(String(ch)) }  // "dw" → d, w
            } else {
                vim.handle(token)
            }
        }
        engineOut?(vim)
        return "\(buffer.text)|\(buffer.selection.location)"
    }

    private static func vim() {
        print("Vim:")
        check("w moves to the next word", vimRun("hello world", "w"), "hello world|6")
        check("b and e", vimRun("one two three", cursor: 8, "b e"), "one two three|6")
        check("3w with a count", vimRun("a b c d e", "3w"), "a b c d e|6")
        check("$ and 0", vimRun("abc\ndef", "$"), "abc\ndef|2")
        check("dw deletes a word", vimRun("hello world", "dw"), "world|0")
        check("dw on the last word keeps the newline", vimRun("one two\nthree", cursor: 4, "dw"), "one \nthree|3")
        check("d2w deletes two words", vimRun("a b c d", "d2w"), "c d|0")
        check("cw + typing", vimRun("hello world", "cw +bye <Esc>"), "bye world|2")
        check("ciw from inside the word", vimRun("hello world", cursor: 8, "ciw +there <Esc>"), "hello there|10")
        check("dd deletes the line", vimRun("a\nb\nc", cursor: 2, "dd"), "a\nc|2")
        check("2dd deletes two lines", vimRun("a\nb\nc", "2dd"), "c|0")
        check("dd on the last line", vimRun("a\nb", cursor: 2, "dd"), "a|0")
        check("yyp duplicates a line", vimRun("a\nb", "yy p"), "a\na\nb|2")
        check("ddp swaps lines", vimRun("a\nb\nc", "dd p"), "b\na\nc|2")
        check("x and . repeat", vimRun("abc", "x ."), "c|0")
        check("3x", vimRun("abcdef", "3x"), "def|0")
        check("dt, deletes up to the comma", vimRun("foo, bar", "dt,"), ", bar|0")
        check("f then ;", vimRun("a,b,c", "f, ;"), "a,b,c|3")
        check("J joins lines", vimRun("a\n  b", "J"), "a b|1")
        check("u undoes, Ctrl-r redoes", vimRun("hello world", "dw u"), "hello world|0")
        check("Ctrl-r", vimRun("hello world", "dw u <C-r>"), "world|0")
        check("di\" inside quotes", vimRun("say \"hi there\" now", cursor: 6, "di\""), "say \"\" now|5")
        check("da( deletes the group", vimRun("f(a, b) x", cursor: 2, "da("), "f x|1")
        check("ci( changes inside", vimRun("f(a, b)", cursor: 3, "ci( +x <Esc>"), "f(x)|2")
        check(">> indents", vimRun("a\nb", ">>"), "\ta\nb|1")
        check("<< unindents", vimRun("\ta", "<<"), "a|0")
        check("~ toggles case", vimRun("abc", "~"), "Abc|1")
        check("r replaces a character", vimRun("abc", "rX"), "Xbc|0")
        check("A appends at the line end", vimRun("ab\ncd", "A +! <Esc>"), "ab!\ncd|2")
        check("i inserts before the cursor", vimRun("ab", cursor: 1, "i +x <Esc>"), "axb|1")
        check("o opens a line + . repeats it", vimRun("a", "o +b <Esc> ."), "a\nb\nb|4")
        check("gg and G", vimRun("a\nb\nc", cursor: 2, "G"), "a\nb\nc|4")
        check("5G goes to a line", vimRun("a\nb\nc\nd\ne", "4G"), "a\nb\nc\nd\ne|6")
        check("} jumps to the blank line", vimRun("a\nb\n\nc", "}"), "a\nb\n\nc|4")
        check("{ jumps back", vimRun("a\n\nb\nc", cursor: 5, "{"), "a\n\nb\nc|2")
        check("v l d deletes the selection", vimRun("abc\ndef", "v l d"), "c\ndef|0")
        check("V d deletes whole lines", vimRun("a\nb\nc", cursor: 2, "V j d"), "a|0")
        check("yiw then P", vimRun("ab cd", cursor: 3, "yiw 0 P"), "cdab cd|1")
        check("/ search", vimRun("hello world wide", "/ w o r <CR>"), "hello world wide|6")
        check("n repeats the search", vimRun("x a x a x", "/ x <CR> n"), "x a x a x|8")

        var action: VimAction?
        vimRun("text", ": w <CR>") { vim in _ = vim }
        let buffer = TestBuffer("text")
        let vim = VimEngine(buffer: buffer)
        vim.onAction = { action = $0 }
        for k in [":", "w", "q", "<CR>"] { vim.handle(k) }
        check(":wq saves and closes", "\(String(describing: action))", "Optional(FocusEdit.VimAction.saveAndClose)")
        for k in [":", "n", "o", "v", "i", "m", "<CR>"] { vim.handle(k) }
        check(":novim leaves Vim mode", "\(String(describing: action))", "Optional(FocusEdit.VimAction.exitVim)")

        vimRun("a b c d", "d2w") { vim in
            check("explains d2w", vim.feedback?.text, "Delete to the start of the next word ×2.")
        }
        vimRun("abcdefgh", "l l l l") { vim in
            check("suggests a count after 4× l", vim.tip, "Pressed l 4 times? 4l does it in one go.")
        }
        vimRun("abc", "q") { vim in
            check("unknown key is an error", vim.feedback?.isError == true ? "error" : "ok", "error")
        }
    }

    // MARK: RTF ↔ Markdown

    private static func rtf() {
        print("RTF:")
        let markdown = """
            # Title
            ## Section
            Some **bold**, *italic*, ***both***, ~~gone~~, a [link](https://example.com) and `code`.
            - one
            - two
                - nested
            1. first
            2. second
            > a quote
            plain line
            """
        do {
            let data = try RTFMarkdown.rtf(fromMarkdown: markdown)
            check("writes RTF", String(decoding: data.prefix(5), as: UTF8.self), "{\\rtf")
            let back = try RTFMarkdown.markdown(fromRTF: data)
            let expected = markdown.components(separatedBy: "\n")
            let actual = back.markdown.components(separatedBy: "\n")
            for (i, line) in expected.enumerated() {
                check("round trip: \(line)", i < actual.count ? actual[i] : nil, line)
            }
            check("round trip loses nothing", back.lostFormatting.joined(separator: ", "), "")

            // Colours and other fonts can't survive as Markdown: the import says so.
            let coloured = NSAttributedString(string: "red words", attributes: [
                .foregroundColor: NSColor.systemRed, .font: NSFont(name: "Helvetica", size: 12)!,
            ])
            let rtfData = try coloured.data(from: NSRange(location: 0, length: coloured.length),
                                            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
            let imported = try RTFMarkdown.markdown(fromRTF: rtfData)
            check("coloured text is kept", imported.markdown, "red words")
            check("colour loss is reported", imported.lostFormatting.joined(separator: ", "), "colours")
        } catch {
            failures += 1
            print("  FAIL  RTF conversion threw: \(error)")
        }
        check("rtf opens as Markdown", "\(DocumentKind(fileExtension: "RTF"))", "markdown")
    }

    // MARK: Focus unit (Paragraph focus)

    // MARK: Markdown preview (cases from windows/tests/markdown-html.test.ts)

    private static func markdown() {
        print("Markdown:")
        func html(_ md: String) -> String {
            MarkdownToHTML.render(md).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func has(_ name: String, _ md: String, _ part: String, _ yes: Bool = true) {
            check(name, html(md).contains(part) ? "yes" : "no", yes ? "yes" : "no")
        }
        check("heading and paragraph", html("# Title\n\nbody text"), "<h1>Title</h1>\n<p>body text</p>")
        check("setext heading", html("Setext\n======"), "<h1>Setext</h1>")
        check("setext h2 over a rule", html("Two\n---"), "<h2>Two</h2>")
        check("inline marks", html("**b** *i* ~~s~~ `c<d>`"),
              "<p><strong>b</strong> <em>i</em> <del>s</del> <code>c&lt;d&gt;</code></p>")
        has("raw HTML is text", "<script>alert(1)</script>", "<script>", false)
        has("inline HTML is text", "a <b>x</b> b", "&lt;b&gt;x&lt;/b&gt;")
        check("web link", html("[x](https://example.com/a?b=1&c=2)"),
              "<p><a href=\"https://example.com/a?b=1&amp;c=2\">x</a></p>")
        check("javascript link is text", html("[x](javascript:alert(1))"), "<p>x</p>")
        check("preview follows the text size",
              MarkdownToHTML.document("x", dark: false, fontSize: 22).contains("font: 22.0px/1.6") ? "yes" : "no", "yes")
        check("preview page keeps a reading measure",
              MarkdownToHTML.document("x", dark: false).contains("max-width: 45em") ? "yes" : "no", "yes")
        check("split preview fills its pane",
              MarkdownToHTML.document("x", dark: false, fitted: true).contains("max-width: none") ? "yes" : "no", "yes")
        check("sepia preview uses sepia paper",
              MarkdownToHTML.document("x", dark: false, colors: Theme.sepia.pageColors).contains(Theme.sepia.pageColors.background) ? "yes" : "no", "yes")
        check("sepia paper is not white", Theme.sepia.pageColors.background == "#ffffff" ? "yes" : "no", "no")
        check("powershell paper is the console blue", Theme.powerShell.pageColors.background, "#012456")
        check("powershell text is light gray", Theme.powerShell.pageColors.foreground, "#cccccc")
        // Mermaid: the block keeps its language class, which the diagram script looks for.
        has("mermaid block is marked for drawing", "```mermaid\nflowchart LR\n  A --> B\n```",
            "<pre><code class=\"language-mermaid\">flowchart LR\n  A --&gt; B</code></pre>")
        check("mermaid script is found", Diagrams.mermaidSource?.contains("mermaid") == true ? "yes" : "no", "yes")
        check("diagram script is found", Diagrams.scriptSource?.contains("__feDiagrams") == true ? "yes" : "no", "yes")
        check("export page takes the drawn body",
              MarkdownToHTML.document("```mermaid\nx\n```", dark: false, body: "<figure class=\"fe-static\"></figure>")
                .contains("<figure class=\"fe-static\"></figure>") ? "yes" : "no", "yes")
        check("export page styles the pictures",
              MarkdownToHTML.document("x", dark: false).contains("figure.fe-static svg") ? "yes" : "no", "yes")
        check("a document with a diagram is drawn for export",
              DiagramPage.hasDiagrams("text\n\n```mermaid\ngraph LR\n  A --> B\n```") ? "yes" : "no", "yes")
        check("a document without one is exported as before", DiagramPage.hasDiagrams("# Title\n\n```js\nx\n```") ? "yes" : "no", "no")
        check("diagram colours are passed as JSON",
              Diagrams.configureScript(Theme.sepia.pageColors).contains("\"background\":\"\(Theme.sepia.pageColors.background)\"") ? "yes" : "no", "yes")
        check("zoom in by 2", "\(EditorViewController.zoomedFontSize(16, by: 2))", "18.0")
        check("zoom stops at 40", "\(EditorViewController.zoomedFontSize(39, by: 2))", "40.0")
        check("zoom stops at 10", "\(EditorViewController.zoomedFontSize(11, by: -2))", "10.0")
        check("file link is text", html("[x](file:///C:/secret.txt)"), "<p>x</p>")
        has("quote can't end the attribute", "[x](\" onmouseover=\"alert(1))", "onmouseover=\"", false)
        has("reference link", "[see][r]\n\n[r]: https://ref.example.com", "<a href=\"https://ref.example.com\">see</a>")
        has("shortcut reference", "[r]\n\n[R]: https://ref.example.com", "<a href=\"https://ref.example.com\">r</a>")
        check("bare URL", html("go to https://auto.example.com now."),
              "<p>go to <a href=\"https://auto.example.com\">https://auto.example.com</a> now.</p>")
        check("link text that is a URL", html("[https://a.b](https://a.b)"),
              "<p><a href=\"https://a.b\">https://a.b</a></p>")
        has("bullet list", "- a\n- b", "<ul>")
        check("tight list", html("- a\n- b"), "<ul>\n<li>a</li>\n<li>b</li>\n</ul>")
        has("loose list", "- a\n\n- b", "<li><p>a</p></li>")
        has("numbered start", "3. x\n4. y", "<ol start=\"3\">")
        check("nested list", html("- a\n  - b\n- c"),
              "<ul>\n<li>a\n<ul>\n<li>b</li>\n</ul></li>\n<li>c</li>\n</ul>")
        has("task done", "- [x] done\n- [ ] todo", "<input type=\"checkbox\" disabled checked> done")
        has("task open", "- [x] done\n- [ ] todo", "<input type=\"checkbox\" disabled> todo")
        has("quote", "> quoted", "<blockquote>")
        check("lazy quote line", html("> a\nb"), "<blockquote>\n<p>a\nb</p>\n</blockquote>")
        check("rule", html("---"), "<hr>")
        check("fenced code with language", html("```ts\nconst a = 1 < 2;\n```"),
              "<pre><code class=\"language-ts\">const a = 1 &lt; 2;</code></pre>")
        check("tilde fence keeps backticks", html("~~~\n```\n~~~"), "<pre><code>```</code></pre>")
        check("indented code", html("    indented"), "<pre><code>indented</code></pre>")
        check("click copies a command", MarkdownToHTML.copyableFence("sftp hiplet-1967\n") ?? "", "sftp hiplet-1967")
        check("a selection is not copied", MarkdownToHTML.copyableFence("cmd", selected: true) == nil ? "yes" : "no", "yes")
        let hintKeys = HintsViewController.catalog(kind: .markdown, vim: false)
            .flatMap { $0.rows.map(\.key) }.joined(separator: " ")
        check("hints use Mac keys", hintKeys.contains("⇧⌘P") && hintKeys.contains("⌥⌘P")
              && hintKeys.contains("⌘?") && !hintKeys.contains("Ctrl+") ? "yes" : "no", "yes")
        check("hints mention copy", hintKeys.contains("Click a code block") ? "yes" : "no", "yes")
        check("hints mention diagrams", hintKeys.contains("```mermaid") ? "yes" : "no", "yes")
        let fountainHints = HintsViewController.catalog(kind: .fountain, vim: false)
            .map(\.title).joined(separator: " ")
        check("fountain hints have no preview", fountainHints.contains("View") ? "yes" : "no", "no")
        let table = html("| a | b |\n|:--|--:|\n| 1 | 2 |")
        check("table header", table.contains("<th style=\"text-align:left\">a</th><th style=\"text-align:right\">b</th>") ? "yes" : "no", "yes")
        check("table cell", table.contains("<td style=\"text-align:left\">1</td>") ? "yes" : "no", "yes")
        has("hard break", "one  \ntwo", "<br>")
        check("escaped marks", html("\\*not em\\*"), "<p>*not em*</p>")
        check("image", html("![alt text](pic.png)"), "<p><img alt=\"alt text\" src=\"pic.png\"></p>")
        check("unsafe image is its alt text", html("![alt](javascript:x)"), "<p>alt</p>")
        check("empty document", html(""), "")
        check("view cycle", "\(ViewMode.edit.next) \(ViewMode.split.next) \(ViewMode.preview.next)", "split preview edit")
        check("split opens at a reading width", "\(Int(ReadingLayout.contentWidth(sidebars: 0, screenWidth: 1800, current: 1600)))", "1120")
        check("split stays on a small screen", "\(Int(ReadingLayout.contentWidth(sidebars: 0, screenWidth: 1000, current: 1180)))", "984")
        check("a wide window is narrowed", "\(Int(ReadingLayout.contentWidth(sidebars: 200, screenWidth: 2200, current: 1800)))", "1320")
        check("a centred column", "\(Int(ReadingLayout.columnInset(available: 1180, width: 650, atLeft: false)))", "265")
        check("a column at the left", "\(Int(ReadingLayout.columnInset(available: 1180, width: 650, atLeft: true)))", "48")
        check("at the left in a narrow pane", "\(Int(ReadingLayout.columnInset(available: 400, width: 352, atLeft: true)))", "24")
        check("the page is centred", MarkdownToHTML.document("a", dark: false).contains("margin: 40px auto 40px auto") ? "yes" : "no", "yes")
        check("the page at the left", MarkdownToHTML.document("a", dark: false, atLeft: true).contains("margin: 40px auto 40px 24px") ? "yes" : "no", "yes")
        check("compact adds no room", "\(Int(LineSpacing.compact.extra(forFontSize: 16)))", "0")
        check("normal line spacing", "\(Int(LineSpacing.normal.extra(forFontSize: 16)))", "5")
        check("relaxed line spacing", "\(Int(LineSpacing.relaxed.extra(forFontSize: 16)))", "10")
        func lineStep(_ extra: CGFloat) -> CGFloat {
            let editor = EditorViewController()
            editor.loadContent("one\ntwo", fileExtension: "txt")
            editor.textView.extraLineSpacing = extra
            guard let lm = editor.textView.layoutManager, let tc = editor.textView.textContainer else { return 0 }
            lm.ensureLayout(for: tc)
            return lm.lineFragmentRect(forGlyphAt: 4, effectiveRange: nil).minY
        }
        check("spacing moves the next line", "\(Int((lineStep(9) - lineStep(0)).rounded()))", "9")
        check("even split", "\(Int(ReadingLayout.editorWidth(available: 1440, share: 0.5)))", "720")
        check("a saved wider editor", "\(Int(ReadingLayout.editorWidth(available: 1400, share: 0.62)))", "868")
        if let scratch = UserDefaults(suiteName: "focusedit.selftest.appearance") {
            scratch.removePersistentDomain(forName: "focusedit.selftest.appearance")
            DocumentAppearanceStore.save(DocumentAppearance(
                mode: "split", editorShare: 0.4, contentWidth: 1400, contentHeight: 900, seenSplit: true,
                libraryWidth: 230, outlineWidth: 300), for: "/tmp/a.md", defaults: scratch)
            let back = DocumentAppearanceStore.load("/tmp/a.md", defaults: scratch)
            check("sidebar widths are remembered", "\(back?.libraryWidth ?? 0) \(back?.outlineWidth ?? 0) \(back?.editorShare ?? 0)", "230.0 300.0 0.4")
            scratch.removePersistentDomain(forName: "focusedit.selftest.appearance")
        }
        let five = "a\nb\nc\nd\ne"
        check("caret line → ratio", String(ViewMode.ratio(forCaret: 4, in: five)), "0.5")
        check("ratio → line start", String(ViewMode.lineStart(forRatio: 0.5, in: five)), "4")
        check("ratio 1 → last line", String(ViewMode.lineStart(forRatio: 1, in: five)), "8")
        check("one-line text", String(ViewMode.ratio(forCaret: 3, in: "abc")), "0.0")
        check("underscores inside words", html("snake_case_name"), "<p>snake_case_name</p>")
        check("emphasis inside strong", html("**a *b* c**"), "<p><strong>a <em>b</em> c</strong></p>")
        check("marks inside code stay", html("`**x**`"), "<p><code>**x**</code></p>")
        check("list after a paragraph", html("text\n- a"), "<p>text</p>\n<ul>\n<li>a</li>\n</ul>")
        check("number in a sentence is not a list", html("year\n2024. was"), "<p>year\n2024. was</p>")
        check("list ends at another marker", html("- a\n+ b"), "<ul>\n<li>a</li>\n</ul>\n<ul>\n<li>b</li>\n</ul>")
        check("code in a list item", html("1. a\n\n   ```\n   x\n   ```"),
              "<ol>\n<li><p>a</p>\n<pre><code>x</code></pre></li>\n</ol>")
        check("mail link", html("[m](mailto:a@b.c)"), "<p><a href=\"mailto:a@b.c\">m</a></p>")
        let big = String(repeating: "## Part\n\nSome **bold** and *italic* text with a [link](https://a.b) and `code`.\n- one\n- two\n\n", count: 2000)
        let started = Date()
        _ = MarkdownToHTML.render(big)
        let seconds = Date().timeIntervalSince(started)
        print("  (\(big.utf8.count / 1024) KB rendered in \(String(format: "%.2f", seconds)) s)")
        check("large document renders quickly", seconds < 1.5 ? "yes" : "no", "yes")
    }

    // MARK: Command palette (cases from windows/tests/palette-session-links.test.ts)

    private static func palette() {
        print("Palette:")
        func cmd(_ title: String, _ keywords: String = "") -> PaletteCommand {
            PaletteCommand(title: title, keywords: keywords) {}
        }
        let all = [cmd("Save"), cmd("Save As…"), cmd("Theme: Dark", "night"), cmd("Theme: Light", "day"),
                   cmd("Theme: Sepia"), cmd("View: Preview"), cmd("Export as HTML…")]
        func titles(_ q: String) -> String { PaletteSearch.filter(all, q).map(\.title).joined(separator: " | ") }
        let everything = all.map(\.title).joined(separator: " | ")
        check("empty query lists all in order", titles(""), everything)
        check("blank query lists all", titles("   "), everything)
        check("letters anywhere, any case", titles("sepia"), "Theme: Sepia")
        check("upper case query", titles("HTML"), "Export as HTML…")
        check("every word must match", titles("theme dark"), "Theme: Dark")
        check("an unknown word matches nothing", titles("theme zebra"), "")
        check("finds by keyword", titles("night"), "Theme: Dark")
        check("start of a title first", PaletteSearch.filter(all, "sa").first?.title, "Save")
        check("save, then save as", titles("save"), "Save | Save As…")
        check("letters in order", titles("thdk"), "Theme: Dark")
        check("no match is nil", PaletteSearch.matchScore("zzz", "Save").map(String.init), nil)
        check("shortcut text", PaletteSearch.format("p", [.command, .shift]), "⇧⌘P")
        check("upper-case key means shift", PaletteSearch.format("N", [.command]), "⇧⌘N")
        check("option key", PaletteSearch.format("p", [.command, .option]), "⌥⌘P")

        // Recent commands and marked letters
        func marks(_ q: String, _ title: String) -> String {
            PaletteSearch.highlights(q, title).map { (title as NSString).substring(with: $0) }.joined(separator: "|")
        }
        check("marks the typed word", marks("dark", "Theme: Dark"), "Dark")
        check("marks every word", marks("dark theme", "Theme: Dark"), "Theme|Dark")
        check("marks letters in order", marks("thdk", "Theme: Dark"), "Th|D|k")
        check("a keyword match marks nothing", marks("night", "Theme: Dark"), "")
        check("no query marks nothing", marks(" ", "Theme: Dark"), "")
        check("a switch has one name", PaletteSearch.recentKey("Outline: show"), PaletteSearch.recentKey("Outline: hide"))
        check("other names stay", PaletteSearch.recentKey("Theme: Dark"), "Theme: Dark")
        check("last command first, once", PaletteSearch.remember("Save", in: ["Open…", "Save"]).joined(separator: "|"), "Save|Open…")
        check("keeps five", String(PaletteSearch.remember("f", in: ["a", "b", "c", "d", "e"]).count), "5")
        let withRecent = PaletteSearch.recentFirst(all, ["Theme: Sepia", "gone", "Save"])
        check("recent first, then the rest", withRecent.prefix(3).map(\.title).joined(separator: "|"), "Theme: Sepia|Save|Save As…")
        check("nothing listed twice", String(withRecent.count), String(all.count))
        check("recent ones are marked", String(withRecent.filter(\.recent).count), "2")
        check("home folder is ~", StartView.folder(of: URL(fileURLWithPath: "/Users/a/Notes/x.md"), home: "/Users/a"), "~/Notes")
        check("another user's folder stays", StartView.folder(of: URL(fileURLWithPath: "/Users/ab/x.md"), home: "/Users/a"), "/Users/ab")

        let editor = EditorViewController()
        editor.loadContent("one\ntwo\nthree", fileExtension: "md")
        editor.goToLine(2)
        check("go to line 2", String(editor.textView.selectedRange().location), "4")
        editor.goToLine(99)
        check("go to a line past the end", String(editor.textView.selectedRange().location), "8")

        check("System theme is first", ThemeStore.allThemes().first?.name, "System")
        check("System follows dark", Theme.system(dark: true).isDark ? "dark" : "light", "dark")
        check("System follows light", Theme.system(dark: false).background == Theme.light.background ? "light" : "?", "light")

        // Print and PDF ignore the theme and the focus fading.
        editor.apply(theme: .dark)
        editor.loadContent(String(repeating: "# Dark theme\n\nSome **text** to print.\n\n", count: 120), fileExtension: "md")
        let info = NSPrintInfo()
        let page = editor.printableView(for: info)
        check("print page is white", page.backgroundColor == .white ? "white" : "not white", "white")
        let ink = page.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        check("print text is black", ink == .black ? "black" : "not black", "black")
        let pdfURL = FileManager.default.temporaryDirectory.appendingPathComponent("focusedit-selftest-\(ProcessInfo.processInfo.processIdentifier).pdf")
        editor.writePDF(to: pdfURL)
        let pages = CGPDFDocument(pdfURL as CFURL)?.numberOfPages ?? 0
        check("PDF has several pages", pages > 1 ? "yes" : "no (\(pages))", "yes")
        let pdfText = PDFDocument(url: pdfURL)?.page(at: 0)?.string ?? ""
        check("PDF has the text", pdfText.contains("Some **text** to print.") ? "yes" : "no", "yes")
        try? FileManager.default.removeItem(at: pdfURL)
    }

    // MARK: Writing session (cases from windows/tests/palette-session-links.test.ts)

    private static func session() {
        print("Session:")
        check("no words", String(Session.countWords("")), "0")
        check("words across spaces and lines", String(Session.countWords("  one  two\nthree\t")), "3")
        check("Russian words", String(Session.countWords("слова по-русски")), "2")

        var s = Session()
        s.reset(words: 100, now: 0)
        s.note(words: 130, now: 1000)
        check("written since the start", String(s.written), "30")
        s.note(words: 60, now: 2000)
        check("never below zero", String(s.written), "0")

        s = Session()
        s.reset(words: 0, now: 0)
        s.note(words: 50, now: 1)
        check("progress", String(s.progress(goal: 200)), "0.25")
        check("no goal, no progress", String(s.progress(goal: 0)), "0.0")
        s.note(words: 500, now: 2)
        check("progress stops at 1", String(s.progress(goal: 200)), "1.0")

        s = Session()
        s.reset(words: 0, now: 0)
        s.tick(now: 1000)
        check("nothing typed, no time", String(s.activeMs), "0")
        s.note(words: 1, now: 1500)
        s.tick(now: 2000)
        s.tick(now: 3000)
        check("seconds spent writing", String(s.activeMs), "2000")
        s.tick(now: 3000 + Session.idleMs + 5000)
        check("idle time not counted", String(s.activeMs), "2000")

        s = Session()
        s.reset(words: 0, now: 0)
        s.note(words: 1, now: 100)
        s.tick(now: 1000)
        s.tick(now: 1000 + 60_000)
        check("a long gap (sleep) not counted", String(s.activeMs), "1000")

        check("0:00", Session.formatDuration(ms: 0), "0:00")
        check("1:15", Session.formatDuration(ms: 75_000), "1:15")
        check("1:02:05", Session.formatDuration(ms: 3_725_000), "1:02:05")

        // Pasting a link over selected text (cases from the same Windows tests).
        print("Link paste:")
        check("selection + address", LinkPaste.link(selected: "my site", clipboard: "https://example.com/a?b=1"),
              "[my site](https://example.com/a?b=1)")
        check("address is trimmed", LinkPaste.link(selected: "x", clipboard: "  http://example.com \n"),
              "[x](http://example.com)")
        check("trailing space stays outside", LinkPaste.link(selected: "click here ", clipboard: "https://a.b"),
              "[click here](https://a.b) ")
        check("leading space stays outside", LinkPaste.link(selected: " word", clipboard: "https://a.b"),
              " [word](https://a.b)")
        check("not an address", LinkPaste.link(selected: "word", clipboard: "just some text"), nil)
        check("address and more", LinkPaste.link(selected: "word", clipboard: "https://a.b and more"), nil)
        check("not a web address", LinkPaste.link(selected: "word", clipboard: "ftp://a.b"), nil)
        check("nothing selected", LinkPaste.link(selected: "", clipboard: "https://a.b"), nil)
        check("two lines selected", LinkPaste.link(selected: "two\nlines", clipboard: "https://a.b"), nil)
        check("brackets and parentheses escaped", LinkPaste.link(selected: "a [b]", clipboard: "https://a.b/x_(y)"),
              "[a \\[b\\]](https://a.b/x_%28y%29)")

        let board = NSPasteboard(name: NSPasteboard.Name("FocusEdit.selftest.\(ProcessInfo.processInfo.processIdentifier)"))
        board.clearContents()
        board.setString("https://a.b", forType: .string)
        let tv = makeView("see this now")
        tv.linkPasteEnabled = true
        tv.setSelectedRange(NSRange(location: 4, length: 5))
        check("paste makes the link", tv.pasteLink(from: board) ? tv.string : nil, "see [this](https://a.b) now")
        check("caret after the link and its space", String(tv.selectedRange().location), "24")
        tv.linkPasteEnabled = false
        tv.setSelectedRange(NSRange(location: 0, length: 3))
        check("off in Fountain", tv.pasteLink(from: board) ? "pasted" : "normal paste", "normal paste")
        board.releaseGlobally()
    }

    // MARK: Outline (cases from windows/tests/outline.test.ts)

    private static func outline() {
        print("Outline:")
        func titles(_ text: String, _ kind: DocumentKind = .markdown) -> String {
            OutlineExtractor.items(from: text as NSString, kind: kind)
                .map { "\($0.level):\($0.line):\($0.title)" }.joined(separator: " | ")
        }
        check("ATX headings", titles("# One\n\ntext\n\n## Two ##\n### Three"), "1:1:One | 2:5:Two | 3:6:Three")
        check("space and text needed", titles("#nospace\n#\n# \n####### seven"), "")
        check("setext headings", titles("Title\n=====\n\nSub\n---\n"), "1:1:Title | 2:4:Sub")
        check("list item and rule are not headings", titles("- item\n---\n\n***\n"), "")
        check("# inside code fences", titles("# Real\n```\n# not a heading\n```\n~~~\n# nor this\n~~~\n## After"),
              "1:1:Real | 2:8:After")
        check("a ~~~ line does not close ```", titles("```\n~~~\n# no\n```\n# yes"), "1:5:yes")
        check("YAML front matter", titles("---\ntitle: x\n---\n# Heading"), "1:4:Heading")
        check("Fountain scenes and sections",
              titles("# Act One\n\nINT. HOUSE - DAY\n\nMARY\nHi.\n\next. street - night", .fountain),
              "1:1:Act One | 2:3:INT. HOUSE - DAY | 2:8:ext. street - night")
        check("Fountain forced scene", titles(".SNIPER SCOPE POV", .fountain), "2:1:SNIPER SCOPE POV")
        check("Windows line endings", titles("# A\r\n\r\n## B\r\n"), "1:1:A | 2:3:B")
        check("plain text has Markdown headings too", titles("# Notes\ntext", .plain), "1:1:Notes")

        let h = OutlineExtractor.items(from: "# A\n\ntext\n\n## B\n\nmore\n\n## C" as NSString, kind: .markdown)
        func active(_ cursor: Int) -> String { OutlineExtractor.active(h, cursor: cursor).map(String.init) ?? "none" }
        check("current heading on its line", active(0), "0")
        check("current heading below it", active(6), "0")
        check("next heading", active(11), "1")
        check("past the end", active(999), "2")
        check("above the first heading",
              OutlineExtractor.active(OutlineExtractor.items(from: "text\n# A", kind: .markdown), cursor: 1)
                .map(String.init) ?? "none", "none")
    }

    // MARK: Live Markdown (cases from windows/tests/live.test.ts)

    private static func live() {
        print("Live markup:")
        /// What is hidden, written as the hidden text itself, sorted.
        func hidden(_ doc: String, _ cursor: Int, _ length: Int = 0) -> String {
            let ns = doc as NSString
            let set = LiveMarkdown.hidden(LiveMarkdown().elements(in: ns),
                                          selection: [NSRange(location: cursor, length: length)])
            return set.rangeView.map { ns.substring(with: NSRange(location: $0.lowerBound, length: $0.count)) }
                .sorted().joined(separator: " | ")
        }
        func headings(_ doc: String) -> String {
            LiveMarkdown().elements(in: doc as NSString).compactMap {
                if case .heading(let level) = $0.kind { return "h\(level)@\($0.range.location)" }
                return nil
            }.joined(separator: " ")
        }
        check("heading # and its space away from the cursor", hidden("# Title\n\ntext", 13), "# ")
        check("shown with the cursor on the line", hidden("# Title\n\ntext", 3), "")
        check("shown with the cursor at the line start", hidden("# Title\n\ntext", 0), "")
        let doc = "# Title\n\nSome **bold**, *it* and `code` here.\n"
        let away = (doc as NSString).length
        check("bold, italic, code marks hidden", hidden(doc, away), "#  | * | * | ** | ** | ` | `")
        let inBold = (doc as NSString).range(of: "bold").location + 1
        check("the touched element shows its marks", hidden(doc, inBold), "#  | * | * | ` | `")
        let edge = NSMaxRange((doc as NSString).range(of: "**bold**"))
        check("touching the edge shows them", hidden(doc, edge).contains("**") ? "hidden" : "shown", "shown")
        let from = (doc as NSString).range(of: "bold").location
        check("a selection reaching it shows them", hidden(doc, from, 2).contains("**") ? "hidden" : "shown", "shown")
        let md = "see [the docs](https://example.com/a) now\n\nend"
        check("link brackets and address hidden", hidden(md, (md as NSString).length), "[ | ](https://example.com/a)")
        check("link shown when touched", hidden(md, (md as NSString).range(of: "docs").location), "")
        let img = "![a cat](cat.png)\n\nend"
        check("image marks hidden", hidden(img, (img as NSString).length), "![ | ](cat.png)")
        let caption = LiveMarkdown().elements(in: img as NSString).compactMap { e -> String? in
            if case .image(let r) = e.kind { return (img as NSString).substring(with: r) }
            return nil
        }.first
        check("image caption styled", caption, "a cat")
        check("autolink brackets hidden", hidden("<https://a.b>\n\nend", 17), "< | >")
        check("heading sizes wherever the cursor is", headings("# One\n\n### Three\n\nend"), "h1@0 h3@7")
        check("setext heading size", headings("Title\n===\n\nSub\n---\n"), "h1@0 h2@11")
        check("lists, quotes, code blocks left alone", hidden("- item\n\n> quote\n\n```\ncode\n```\n\nend", 30), "")
        check("marks inside code stay", hidden("`**x**`\n\nend", 10), "` | `")
        check("strikethrough", hidden("~~gone~~\n\nend", 12), "~~ | ~~")
        check("closing hashes too", hidden("## Two ##\n\nend", 14), "## | ## ")
        check("no heading without a space", hidden("#tag\n\nend", 8), "")
        check("snake_case is not emphasis", hidden("a snake_case_name\n\nend", 20), "")
        check("--- after a fence is not a heading", headings("```\nx\n```\n---"), "")

        // In the text view: hidden marks are .null glyphs and follow edits.
        let tv = makeView("top\n\nSome **bold** here\n\nend")
        tv.syntaxEngine = SyntaxEngine(highlighter: MarkdownHighlighter())
        tv.liveMarkdownEnabled = true
        tv.refreshFocusEffects()
        func glyphs() -> String {
            guard let lm = tv.layoutManager else { return "" }
            lm.ensureGlyphs(forCharacterRange: NSRange(location: 0, length: (tv.string as NSString).length))
            let ns = tv.string as NSString
            return (0..<ns.length).map { i -> String in
                let g = lm.glyphIndexForCharacter(at: i)
                return lm.propertyForGlyph(at: g) == .null ? "·" : ns.substring(with: NSRange(location: i, length: 1))
            }.joined()
        }
        check("marks drawn as nothing", glyphs(), "top\n\nSome ··bold·· here\n\nend")
        // An edit in another paragraph: their glyphs are kept and the set moves with them.
        tv.insertText("x", replacementRange: NSRange(location: 0, length: 0))
        check("glyphs and hidden set move together", glyphs(), "xtop\n\nSome ··bold·· here\n\nend")
        tv.recomputeSyntax()   // as EditorViewController.textDidChange does
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.refreshFocusEffects()
        check("same after the update", glyphs(), "xtop\n\nSome ··bold·· here\n\nend")
        // An edit in their own paragraph: redone at the update.
        tv.insertText("A ", replacementRange: NSRange(location: 6, length: 0))
        tv.recomputeSyntax()
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.refreshFocusEffects()
        check("an edit next to them keeps them hidden", glyphs(), "xtop\n\nA Some ··bold·· here\n\nend")
        tv.setSelectedRange(NSRange(location: 17, length: 0))
        tv.refreshFocusEffects()
        check("the cursor in the word shows them", glyphs(), "xtop\n\nA Some **bold** here\n\nend")
        tv.liveMarkdownEnabled = false
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        tv.refreshFocusEffects()
        check("turned off: all shown", glyphs(), "xtop\n\nA Some **bold** here\n\nend")
    }

    private static func focusUnit() {
        print("Focus unit:")
        let prose = "First line\nsecond line\n\nNext paragraph\nwith two lines" as NSString
        func unit(_ text: NSString, at location: Int) -> String {
            text.substring(with: FocusUnit.range(in: text, around: location))
        }
        check("paragraph covers its lines", unit(prose, at: 3), "First line\nsecond line\n")
        check("second line is the same paragraph", unit(prose, at: 15), "First line\nsecond line\n")
        check("next paragraph", unit(prose, at: 30), "Next paragraph\nwith two lines")
        let heading = "# Title\nText under it\nmore" as NSString
        check("heading is its own block", unit(heading, at: 2), "# Title\n")
        check("text under a heading", unit(heading, at: 12), "Text under it\nmore")
        let list = "- one\n- two\n  still two\n- three" as NSString
        check("first list item", unit(list, at: 1), "- one\n")
        check("list item with continuation", unit(list, at: 8), "- two\n  still two\n")
        check("last list item", unit(list, at: 26), "- three")
        check("empty text", "\(FocusUnit.range(in: "" as NSString, around: 0))", "{0, 0}")
    }

    // MARK: New File…

    private static func newFile() {
        print("New File:")
        check("file name gets the extension", NewFile.fileName("notes", format: .md), "notes.md")
        check("typed extension is not doubled", NewFile.fileName("notes.txt", format: .md), "notes.md")
        check("forbidden characters go", NewFile.cleanName("a<b>c:d/e"), "a b c d e")
        check("empty name becomes Untitled", NewFile.cleanName("  . "), "Untitled")
        check("Russian name is kept", NewFile.cleanName(" Заметка про дом. "), "Заметка про дом")
        check("default name has the date", NewFile.defaultName(.note, date: "2026-10-21"), "Note 2026-10-21")
        check("blank is empty", NewFile.startingText(.blank, format: .md, title: "x", date: "d"), "")
        check("note is Markdown", NewFile.startingText(.note, format: .md, title: "Trip", date: "2026-10-21"),
              "# Trip\n\n2026-10-21\n")
        let plain = NewFile.startingText(.meeting, format: .txt, title: "Weekly", date: "2026-10-21")
        check("plain text has no Markdown marks", "\(plain.contains("#") || plain.contains("**"))", "false")
        check("plain text is headed in capitals", "\(plain.hasPrefix("WEEKLY"))", "true")
        let taken: Set<String> = ["a.md", "a (2).md"]
        let free = NewFile.freeURL(folder: URL(fileURLWithPath: "/tmp"), name: "a.md") {
            taken.contains($0.lastPathComponent)
        }
        check("a taken name is counted up", free.lastPathComponent, "a (3).md")
        do {
            let text = NewFile.startingText(.meeting, format: .rtf, title: "Weekly", date: "2026-10-21")
            let data = try NewFile.data(format: .rtf, text: text)
            check("rtf file is RTF", String(decoding: data.prefix(5), as: UTF8.self), "{\\rtf")
            let back = try RTFMarkdown.markdown(fromRTF: data).markdown
            check("rtf template reads back", "\(back.contains("# Weekly") && back.contains("## Agenda"))", "true")
        } catch {
            failures += 1
            print("  FAIL  New File RTF threw: \(error)")
        }
    }

    // MARK: Text view writing aids

    private static func makeView(_ text: String, caret: Int? = nil) -> FocusTextView {
        let tv = FocusTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        tv.isRichText = false
        tv.string = text
        tv.setSelectedRange(NSRange(location: caret ?? (text as NSString).length, length: 0))
        return tv
    }

    private static func editing() {
        print("Editing:")
        var tv = makeView("- item")
        tv.listContinuationEnabled = true
        tv.insertNewline(nil)
        check("continue bullet list", tv.string, "- item\n- ")
        tv.insertNewline(nil)
        check("Return on empty item ends list", tv.string, "- item\n")

        tv = makeView("9. nine")
        tv.listContinuationEnabled = true
        tv.insertNewline(nil)
        check("continue numbered list", tv.string, "9. nine\n10. ")

        tv = makeView("- [x] done")
        tv.listContinuationEnabled = true
        tv.insertNewline(nil)
        check("continue task list unchecked", tv.string, "- [x] done\n- [ ] ")

        tv = makeView("> quote")
        tv.listContinuationEnabled = true
        tv.insertNewline(nil)
        check("continue blockquote", tv.string, "> quote\n> ")

        tv = makeView("")
        tv.insertText("(", replacementRange: NSRange(location: NSNotFound, length: 0))
        check("auto-close bracket", tv.string, "()")
        check("caret between brackets", NSStringFromRange(tv.selectedRange()), "{1, 0}")
        tv.insertText(")", replacementRange: NSRange(location: NSNotFound, length: 0))
        check("type over closer", tv.string + "|" + NSStringFromRange(tv.selectedRange()), "()|{2, 0}")

        tv = makeView("()", caret: 1)
        tv.deleteBackward(nil)
        check("backspace removes empty pair", tv.string, "")

        tv = makeView("word")
        tv.setSelectedRange(NSRange(location: 0, length: 4))
        tv.insertText("\"", replacementRange: NSRange(location: NSNotFound, length: 0))
        check("wrap selection in quotes", tv.string, "\"word\"")

        tv = makeView("12")
        tv.insertText("\"", replacementRange: NSRange(location: NSNotFound, length: 0))
        check("quote after a word is not paired", tv.string, "12\"")

        tv = makeView("Mark")
        tv.completionProvider = { prefix, _ in prefix == "Mark" ? "down" : nil }
        tv.updateGhost(afterTyping: true)
        check("ghost suggestion shown", tv.ghostSuffix, "down")
        tv.insertTab(nil)
        check("Tab accepts suggestion", tv.string, "Markdown")

        // Save As from Untitled (.txt) to .md switches the document type in place.
        let editor = EditorViewController()
        editor.loadContent("# Title\n- item", fileExtension: "txt")
        check("untitled is plain text", "\(editor.documentKind)", "plain")
        check("plain text can be previewed", DocumentKind.plain.supportsHTML ? "yes" : "no", "yes")
        check("markdown can be previewed", DocumentKind.markdown.supportsHTML ? "yes" : "no", "yes")
        check("fountain is not previewed", DocumentKind.fountain.supportsHTML ? "yes" : "no", "no")
        editor.updateKind(fileExtension: "md")
        check("save as .md turns on Markdown", "\(editor.documentKind)", "markdown")
        check("list continuation follows the type",
              "\(editor.textView.listContinuationEnabled)", "true")
        check("text kept after type switch", editor.plainText, "# Title\n- item")

        // Mermaid diagram files (.mmd / .mermaid).
        check(".mmd is a diagram", "\(DocumentKind(fileExtension: "mmd"))", "mermaid")
        check(".mermaid is a diagram", "\(DocumentKind(fileExtension: "MERMAID"))", "mermaid")
        check("a diagram can be previewed", DocumentKind.mermaid.supportsHTML ? "yes" : "no", "yes")
        check("diagram preview is one mermaid block", DocumentKind.mermaid.previewMarkdown("graph LR\n  A --> B"),
              "```mermaid\ngraph LR\n  A --> B\n```\n")
        check("diagram fence outgrows backticks in it",
              DocumentKind.mermaid.previewMarkdown("graph LR\n  A[\"````\"]").hasPrefix("`````mermaid\n") ? "yes" : "no", "yes")
        check("empty diagram previews nothing", DocumentKind.mermaid.previewMarkdown(" \n"), "")
        check("markdown preview is the text", DocumentKind.markdown.previewMarkdown("# A"), "# A")
        check("diagram is drawn as one figure",
              MarkdownToHTML.render(DocumentKind.mermaid.previewMarkdown("graph LR\n  A --> B")),
              "<pre><code class=\"language-mermaid\">graph LR\n  A --&gt; B</code></pre>\n")
        let mermaid = MermaidHighlighter()
        func roles(_ line: String) -> String {
            mermaid.tokens(forLine: line).map { "\($0.role):\((line as NSString).substring(with: $0.range))" }
                .joined(separator: " ")
        }
        check("diagram kind line", roles("flowchart TB"), "heading:flowchart TB")
        check("arrow and label", roles("  A -->|\"go --> on\"| B"), "link:--> emphasis:|\"go --> on\"|")
        check("keyword", roles("  subgraph mesh[\"Tailnet\"]"), "strong:subgraph emphasis:\"Tailnet\"")
        check("comment line", roles("%% note"), "quote:%% note")
        check("comment after a statement", roles("A --> B %% why"), "link:--> quote:%% why")
        check("dashes in a name are not an arrow", roles("  rust-x --> b"), "link:-->")
        editor.updateKind(fileExtension: "mmd")
        check("diagram file: no list continuation", "\(editor.textView.listContinuationEnabled)", "false")
        check("diagram file: preview text", editor.previewMarkdown.hasPrefix("```mermaid\n") ? "yes" : "no", "yes")
        check("diagram hints", HintsViewController.catalog(kind: .mermaid, vim: false)
              .contains { $0.title == "Mermaid" } ? "yes" : "no", "yes")
        editor.updateKind(fileExtension: "md")

        // Diagram menu (MermaidEdit): settings in the diagram's front matter.
        let flow = "flowchart LR\n  A --> B"
        let hand = MermaidEdit.settingConfig(flow, key: "look", value: "handDrawn")
        check("diagram look adds front matter", hand, "---\nconfig:\n  look: handDrawn\n---\nflowchart LR\n  A --> B")
        check("diagram look is read back", MermaidEdit.configValue(hand, key: "look"), "handDrawn")
        check("diagram without config", MermaidEdit.configValue(flow, key: "look"), nil)
        check("diagram second setting joins config",
              MermaidEdit.settingConfig(hand, key: "layout", value: "elk"),
              "---\nconfig:\n  look: handDrawn\n  layout: elk\n---\nflowchart LR\n  A --> B")
        check("diagram setting is replaced", MermaidEdit.settingConfig(hand, key: "look", value: "classic"),
              "---\nconfig:\n  look: classic\n---\nflowchart LR\n  A --> B")
        check("diagram last setting removes front matter", MermaidEdit.settingConfig(hand, key: "look", value: nil), flow)
        check("diagram removing a missing setting", MermaidEdit.settingConfig(flow, key: "look", value: nil), flow)
        let titled = "---\ntitle: Net\n---\ngraph TD\n  A --> B"
        let themed = MermaidEdit.settingConfig(titled, key: "theme", value: "forest")
        check("diagram title is kept", themed, "---\ntitle: Net\nconfig:\n  theme: forest\n---\ngraph TD\n  A --> B")
        check("diagram title stays after removal", MermaidEdit.settingConfig(themed, key: "theme", value: nil), titled)

        // Direction of a flowchart.
        check("diagram direction TD", MermaidEdit.direction("graph TD\n  A --> B"), "TB")
        check("diagram direction LR", MermaidEdit.direction(hand), "LR")
        check("diagram direction default", MermaidEdit.direction("flowchart\n  A --> B"), "TB")
        check("no direction for a sequence", MermaidEdit.direction("sequenceDiagram\n  A->>B: hi"), nil)
        check("diagram turned LR", MermaidEdit.settingDirection("graph TD\n  A --> B", "LR"), "graph LR\n  A --> B")
        check("diagram given a direction", MermaidEdit.settingDirection("flowchart\n  A", "RL"), "flowchart RL\n  A")
        check("diagram turned under front matter", MermaidEdit.settingDirection(hand, "BT"),
              "---\nconfig:\n  look: handDrawn\n---\nflowchart BT\n  A --> B")
        check("sequence has no direction", MermaidEdit.settingDirection("sequenceDiagram", "LR"), nil)

        // Which diagram the cursor is in.
        let doc = "intro\n```mermaid\ngraph LR\n  A --> B\n```\nafter" as NSString
        func inDiagram(_ cursor: Int, _ kind: DocumentKind = .markdown) -> String? {
            MermaidEdit.diagramRange(in: doc, cursor: cursor, kind: kind).map { doc.substring(with: $0) }
        }
        check("cursor in a mermaid block", inDiagram(20), "graph LR\n  A --> B")
        check("cursor on the fence", inDiagram(8), "graph LR\n  A --> B")
        check("cursor outside the block", inDiagram(2), nil)
        check("cursor after the block", inDiagram(doc.length), nil)
        check("a diagram file is one diagram", inDiagram(0, .mermaid), doc as String)
        let unclosed = "x\n```mermaid\ngraph LR" as NSString
        check("unclosed block runs to the end",
              MermaidEdit.diagramRange(in: unclosed, cursor: unclosed.length, kind: .markdown).map { unclosed.substring(with: $0) },
              "graph LR")
        let other = "```python\nx = 1\n```" as NSString
        check("other code is not a diagram",
              MermaidEdit.diagramRange(in: other, cursor: 12, kind: .markdown).map { _ in "found" }, nil)

        // From the picture back to the text.
        func line(_ source: String, _ range: NSRange?) -> String? {
            range.map { (source as NSString).substring(with: $0) }
        }
        check("clicked block finds its line", line(flow, MermaidEdit.lineRange(in: flow, nodeID: "B", label: "")), "  A --> B")
        let seq = "sequenceDiagram\n  participant A as Alice\n  A->>B: hi"
        check("clicked label finds its line",
              line(seq, MermaidEdit.lineRange(in: seq, nodeID: "", label: "Alice")), "  participant A as Alice")
        check("block id skips front matter",
              line(hand, MermaidEdit.lineRange(in: hand, nodeID: "look", label: "")), nil)
        check("error line", line(flow, MermaidEdit.lineRange(in: flow, line: 2)), "  A --> B")
        check("error line out of range", line(flow, MermaidEdit.lineRange(in: flow, line: 3)), nil)

        // Templates.
        check("diagram templates", "\(MermaidEdit.templates.count)", "10")
        check("template in Markdown is a block",
              MermaidEdit.insertion(MermaidEdit.templates[0], kind: .markdown).hasPrefix("```mermaid\nflowchart LR\n") ? "yes" : "no", "yes")
        check("template in a diagram file is bare",
              MermaidEdit.insertion(MermaidEdit.templates[0], kind: .mermaid).hasPrefix("flowchart LR\n") ? "yes" : "no", "yes")
        check("ELK layout script is found", Diagrams.elkSource?.contains("registerLayoutLoaders") == true ? "yes" : "no", "yes")

        // The Diagrams tab of the outline.
        let several = "# A\n```mermaid\n---\ntitle: Net\n---\nflowchart LR\n  A --> B\n```\ntext\n```mermaid\nsequenceDiagram\n  A->>B: hi\n```\n" as NSString
        let listed = MermaidEdit.diagrams(in: several, kind: .markdown)
        check("diagram list titles", listed.map(\.title).joined(separator: "|"), "Net · flowchart LR|sequenceDiagram")
        check("diagram list lines", listed.map { "\($0.line)" }.joined(separator: ","), "3,11")
        check("diagram list range", listed.count == 2 ? several.substring(with: listed[1].range) : nil, "sequenceDiagram\n  A->>B: hi")
        check("diagram file lists itself", MermaidEdit.diagrams(in: "graph TD\n  A" as NSString, kind: .mermaid).map(\.title).first, "graph TD")
        check("empty diagram file lists nothing", "\(MermaidEdit.diagrams(in: "\n" as NSString, kind: .mermaid).count)", "0")
        check("gantt title in the list", MermaidEdit.summary(MermaidEdit.templates[6].source), "Plan · gantt")

        // Block / Arrow / Group.
        check("diagram kind word", MermaidEdit.diagramType(hand), "flowchart")
        check("flowchart ids", MermaidEdit.nodeIDs(MermaidEdit.templates[0].source).joined(separator: ","), "start,step,check,done")
        check("flowchart ids with groups", MermaidEdit.nodeIDs(MermaidEdit.templates[1].source).joined(separator: ","),
              "client,app,server,api,db")
        func added(_ element: MermaidEdit.Element, _ source: String, _ line: Int) -> String? {
            guard let r = MermaidEdit.inserting(element, in: source, afterLine: line) else { return nil }
            return r.source + " <" + (r.source as NSString).substring(with: r.select) + ">"
        }
        check("add a block", added(.block, flow, 1), "flowchart LR\n  A --> B\n  n1[\"Block\"] <Block>")
        check("add an arrow from the line's block", added(.arrow, flow, 1), "flowchart LR\n  A --> B\n  A --> n1[\"Next\"] <Next>")
        check("add an arrow after the kind line", added(.arrow, flow, 0), "flowchart LR\n    B --> n1[\"Next\"]\n  A --> B <Next>")
        check("add a group", added(.group, flow, 1), "flowchart LR\n  A --> B\n  subgraph g1[\"Group\"]\n      \n  end <Group>")
        check("first arrow of an empty flowchart", added(.arrow, "flowchart LR", 0),
              "flowchart LR\n    n1[\"Start\"] --> n2[\"Next\"] <Next>")
        check("sequence participants", MermaidEdit.participants(seq).joined(separator: ","), "A,B")
        check("add a message", added(.arrow, seq, 2), seq + "\n  A->>B: Message <Message>")
        check("add a participant", added(.block, seq, 0),
              "sequenceDiagram\n    participant P1 as Name\n  participant A as Alice\n  A->>B: hi <Name>")
        check("add a loop", added(.group, seq, 2), seq + "\n  loop Every minute\n      \n  end <Every minute>")
        check("class diagrams have no buttons", added(.block, "classDiagram\n  class A", 1), nil)
        check("buttons know flowcharts", MermaidEdit.canInsertElements(flow) ? "yes" : "no", "yes")

        // Renaming a block from the picture.
        check("rename a quoted label", MermaidEdit.renaming("flowchart LR\n  A[\"Old\"] --> B", id: "A", to: "New"),
              "flowchart LR\n  A[\"New\"] --> B")
        check("rename a plain label", MermaidEdit.renaming("graph TD\n  A(Hi) --> B", id: "A", to: "New"),
              "graph TD\n  A(\"New\") --> B")
        check("rename a block without a label", MermaidEdit.renaming(flow, id: "B", to: "New"),
              "flowchart LR\n  A --> B[\"New\"]")
        check("rename where the label is", MermaidEdit.renaming("flowchart LR\n  A --> B\n  B{Ask}", id: "B", to: "New"),
              "flowchart LR\n  A --> B\n  B{\"New\"}")
        check("rename a group", MermaidEdit.renaming("flowchart TB\n  subgraph s1 [Old]\n  end", id: "s1", to: "New"),
              "flowchart TB\n  subgraph s1 [\"New\"]\n  end")
        check("rename with quotes", MermaidEdit.renaming("flowchart LR\n  A[x]", id: "A", to: "Say \"hi\""),
              "flowchart LR\n  A[\"Say #quot;hi#quot;\"]")
        check("rename skips labels", MermaidEdit.renaming("flowchart LR\n  X[\"A note\"] --> A", id: "A", to: "New"),
              "flowchart LR\n  X[\"A note\"] --> A[\"New\"]")
        check("rename an unknown block", MermaidEdit.renaming(flow, id: "Z", to: "New"), nil)

        // Mouse editing and Properties.
        let blocks = "flowchart LR\n  A[\"Start\"] --> B(Go)\n  B --> C"
        check("shape of a labelled block", MermaidEdit.shape(blocks, id: "A")?.title, "Rectangle")
        check("shape of a round block", MermaidEdit.shape(blocks, id: "B")?.title, "Rounded")
        check("shape of a bare block", MermaidEdit.shape(blocks, id: "C")?.title, "Rectangle")
        check("shape of an unknown block", MermaidEdit.shape(blocks, id: "Z")?.title, nil)
        check("block becomes a decision", MermaidEdit.settingShape(blocks, id: "A", .decision),
              "flowchart LR\n  A{\"Start\"} --> B(Go)\n  B --> C")
        check("block becomes a database", MermaidEdit.settingShape(blocks, id: "B", .database),
              "flowchart LR\n  A[\"Start\"] --> B[(Go)]\n  B --> C")
        check("bare block gets a shape", MermaidEdit.settingShape(blocks, id: "C", .circle),
              "flowchart LR\n  A[\"Start\"] --> B(Go)\n  B --> C((\"C\"))")
        let blue = MermaidEdit.settingColor(blocks, id: "A", .blue)
        check("block colour adds a style line", blue, blocks + "\n  style A fill:#dbeafe,stroke:#2563eb,color:#1e3a8a")
        check("block colour is read back", MermaidEdit.color(blue, id: "A")?.title, "Blue")
        check("block colour is replaced", MermaidEdit.settingColor(blue, id: "A", .red),
              blocks + "\n  style A fill:#fee2e2,stroke:#dc2626,color:#7f1d1d")
        check("block colour is removed", MermaidEdit.settingColor(blue, id: "A", nil), blocks)
        check("other style is not ours", MermaidEdit.color(blocks + "\n  style A fill:#fff", id: "A")?.title, nil)
        check("drag connects blocks", MermaidEdit.connecting(blocks, from: "C", to: "A"), blocks + "\n  C --> A")
        check("no arrow to itself", MermaidEdit.connecting(blocks, from: "A", to: "A"), nil)
        check("add next block",
              MermaidEdit.addingNext(blocks, id: "B").map { $0.source + " <" + ($0.source as NSString).substring(with: $0.select) + ">" },
              "flowchart LR\n  A[\"Start\"] --> B(Go)\n  B --> n1[\"Next\"]\n  B --> C <Next>")
        check("duplicate a block", MermaidEdit.duplicating(blocks, id: "A").map { $0.source + " " + $0.id },
              "flowchart LR\n  A[\"Start\"] --> B(Go)\n  n1[\"Start\"]\n  B --> C n1")
        check("duplicate a bare block", MermaidEdit.duplicating(blocks, id: "C").map(\.source),
              "flowchart LR\n  A[\"Start\"] --> B(Go)\n  B --> C\n  n1[\"C\"]")
        check("delete a block keeps its neighbours", MermaidEdit.deleting(blocks + "\n  style B fill:#fff", id: "B"),
              "flowchart LR\n  A[\"Start\"]")
        check("delete a group is refused",
              MermaidEdit.deleting("flowchart TB\n  subgraph s1[\"G\"]\n    A\n  end", id: "s1"), nil)
        check("delete an unknown block", MermaidEdit.deleting(blocks, id: "Z"), nil)
        check("arrow kind", MermaidEdit.arrow(blocks, line: 1)?.title, "Arrow  -->")
        check("no arrow on the kind line", MermaidEdit.arrow(blocks, line: 0)?.title, nil)
        check("arrow made dotted", MermaidEdit.settingArrow(blocks, line: 1, .dotted),
              "flowchart LR\n  A[\"Start\"] -.-> B(Go)\n  B --> C")
        let worded = "flowchart LR\n  A -- yes --> B"
        check("labelled arrow kind", MermaidEdit.arrow(worded, line: 1)?.title, "Arrow  -->")
        check("labelled arrow made thick", MermaidEdit.settingArrow(worded, line: 1, .thick), "flowchart LR\n  A ==>|yes| B")
        check("dotted arrow read", MermaidEdit.arrow("graph TD\n  A -.-> B", line: 1)?.title, "Dotted  -.->")
        check("plain line read", MermaidEdit.arrow("graph TD\n  A --- B", line: 1)?.title, "Line  ---")
        check("two-way arrow read", MermaidEdit.arrow("graph TD\n  A <--> B", line: 1)?.title, "Both Ways  <-->")
        check("block on a line", MermaidEdit.block(blocks, line: 2), "B")
        check("block on its style line", MermaidEdit.block(blue, line: 3), "A")

        // Completion inside a diagram.
        check("diagram kinds on the first line",
              MermaidEdit.completions(prefix: "fl", linePrefix: "fl", source: "fl", line: 0).joined(separator: ","), "flowchart")
        check("block ids then words",
              MermaidEdit.completions(prefix: "st", linePrefix: "  st", source: "flowchart LR\n  start --> stop\n  st", line: 2)
                .joined(separator: ","), "start,stop,style")
        check("sequence words",
              MermaidEdit.completions(prefix: "pa", linePrefix: "  pa", source: seq + "\n  pa", line: 3).joined(separator: ","),
              "participant,par")
        check("config words in front matter",
              MermaidEdit.completions(prefix: "lo", linePrefix: "  lo", source: "---\nconfig:\n  lo\n---\nflowchart LR", line: 2)
                .joined(separator: ","), "look")

        // New File ▸ Mermaid diagram.
        check("diagram file name", NewFile.fileName("Diagram", format: .mmd), "Diagram.mmd")
        check("typed .mmd is not doubled", NewFile.fileName("net.mmd", format: .mmd), "net.mmd")
        check("new diagram starts from its template", NewFile.startingDiagram(2), MermaidEdit.templates[2].source + "\n")
        check("unknown template falls back to the first", NewFile.startingDiagram(99), MermaidEdit.templates[0].source + "\n")

        // Excalidraw boards.
        check("board folder is found", Board.isAvailable ? "yes" : "no", "yes")
        if let root = Board.folderURL {
            let script = (try? String(contentsOf: root.appendingPathComponent("board.js"), encoding: .utf8)) ?? ""
            check("board script has its API", script.contains("__feBoard") ? "yes" : "no", "yes")
            check("board page file is served",
                  BoardScheme.file(for: URL(string: "fe-board://app/index.html"), in: root)?.lastPathComponent, "index.html")
            check("board font path is served",
                  BoardScheme.file(for: URL(string: "fe-board://app/fonts/Excalifont/a.woff2"), in: root)?.lastPathComponent,
                  "a.woff2")
            check("board scheme refuses ..",
                  BoardScheme.file(for: URL(string: "fe-board://app/../Info.plist"), in: root)?.path, nil)
            check("board scheme refuses other schemes",
                  BoardScheme.file(for: URL(string: "file:///etc/passwd"), in: root)?.path, nil)
        }

        // Regression: a document opening with a heading must not turn bold.
        tv = makeView("# Heading\nbody text")
        tv.editorFont = .systemFont(ofSize: 16)
        tv.syntaxEngine = SyntaxEngine(highlighter: MarkdownHighlighter())
        tv.recomputeSyntax()
        tv.recomputeSyntax()
        let bodyFont = tv.textStorage?.attribute(.font, at: 12, effectiveRange: nil) as? NSFont
        let bold = bodyFont?.fontDescriptor.symbolicTraits.contains(.bold) ?? true
        check("body stays regular after a heading", bold ? "bold" : "regular", "regular")

        tv = makeView("Mark")
        tv.completionProvider = { _, _ in "down" }
        tv.updateGhost(afterTyping: true)
        tv.cancelOperation(nil)
        check("Esc dismisses suggestion", tv.ghostSuffix, "")
        tv.insertTab(nil)
        check("Tab without suggestion inserts tab", tv.string, "Mark\t")
    }

    // MARK: Code links in diagrams (%% src:)

    private static func codeLinks() {
        print("\nCode links")
        let diagram = """
            flowchart TD
              %% src-root: ../fw
              D{"DATA?"} -- да --> E1["эхо P2.5 = 0"]
              %% src: E1 PriborTL7/SPI.c:104-109
              D -- нет --> E0["бит 0"]
              %% src: E0 PriborTL7/SPI.c:110#"DATA_CKP << 1"
              %% src: CT SPI.c#"COUNT_TAKT++"
              %% src: BAD
            """
        let parsed = CodeLinks.parse(diagram)
        check("src-root", parsed.root, "../fw")
        check("linked ids", CodeLinks.linkedIDs(diagram).joined(separator: ","), "CT,E0,E1")
        check("range", parsed.links["E1"].map { "\($0.path) \($0.from ?? 0)-\($0.to ?? 0)" }, "PriborTL7/SPI.c 104-109")
        check("line and anchor", parsed.links["E0"].map { "\($0.from ?? 0)-\($0.to ?? 0) \($0.anchor ?? "")" }, "110-110 DATA_CKP << 1")
        check("anchor only", parsed.links["CT"].map { "\($0.from.map(String.init) ?? "-") \($0.anchor ?? "")" }, "- COUNT_TAKT++")
        check("target text", parsed.links["E0"]?.target, "PriborTL7/SPI.c:110#\"DATA_CKP << 1\"")
        check("target range", parsed.links["E1"]?.target, "PriborTL7/SPI.c:104-109")
        check("reversed range", CodeLinks.parseTarget("a.c:9-3", id: "X").map { "\($0.from!)-\($0.to!)" }, "9-9")

        let doc = URL(fileURLWithPath: "/w/repo/docs/flow.md")
        check("resolve with root", CodeLinks.resolve(parsed.links["E1"]!, root: "../fw", documentURL: doc)?.path,
              "/w/repo/fw/PriborTL7/SPI.c")
        check("resolve from document", CodeLinks.resolve(parsed.links["E1"]!, root: nil, documentURL: doc)?.path,
              "/w/repo/docs/PriborTL7/SPI.c")
        check("resolve untitled", CodeLinks.resolve(parsed.links["E1"]!, root: nil, documentURL: nil)?.path, nil)
        check("relative path", CodeLinks.relativePath(of: URL(fileURLWithPath: "/w/repo/fw/a/b.c"), root: "../fw",
                                                      documentURL: doc), "a/b.c")
        check("outside path", CodeLinks.relativePath(of: URL(fileURLWithPath: "/etc/x.c"), root: nil, documentURL: doc),
              "/etc/x.c")
        check("lines 104-109", { let l = CodeLinks.parseLines(" 104 – 109 "); return "\(l.from ?? 0)-\(l.to ?? 0)" }(), "104-109")
        check("lines empty", CodeLinks.parseLines("").from.map(String.init), nil)

        let code = (1...20).map { $0 == 14 ? "  x = DATA_CKP << 1;" : ($0 == 18 ? "COUNT_TAKT++;" : "line \($0)") }
            .joined(separator: "\r\n") + "\r\n"
        func show(_ s: CodeLinks.Snippet?) -> String? {
            s.map { s in
                "\(s.from)-\(s.to) [" + s.lines.map { ($0.linked ? "*" : "") + "\($0.number)" }.joined(separator: " ") + "]"
                    + (s.movedFrom.map { " moved \($0)" } ?? "") + (s.anchorMissing ? " missing" : "")
            }
        }
        let link = { (t: String) in CodeLinks.parseTarget(t, id: "X")! }
        check("snippet range", show(CodeLinks.snippet(link("a.c:3-5"), in: code)), "3-5 [2 *3 *4 *5 6]")
        check("snippet first line", show(CodeLinks.snippet(link("a.c:1"), in: code)), "1-1 [*1 2]")
        check("snippet clamps end", show(CodeLinks.snippet(link("a.c:19-40"), in: code)), "19-20 [18 *19 *20]")
        check("snippet past end", show(CodeLinks.snippet(link("a.c:21"), in: code)), nil)
        check("snippet CRLF text", CodeLinks.snippet(link("a.c:14"), in: code)?.lines[1].text, "  x = DATA_CKP << 1;")
        check("anchor in place", show(CodeLinks.snippet(link("a.c:14#\"DATA_CKP\""), in: code)), "14-14 [13 *14 15]")
        check("anchor moved", show(CodeLinks.snippet(link("a.c:11-12#\"DATA_CKP\""), in: code)), "14-15 [13 *14 *15 16] moved 11")
        check("anchor missing", show(CodeLinks.snippet(link("a.c:5#\"nowhere\""), in: code)), "5-5 [4 *5 6] missing")
        check("anchor only", show(CodeLinks.snippet(link("a.c#\"COUNT_TAKT\""), in: code)), "18-20 [17 *18 *19 *20]")
        check("anchor only not found", show(CodeLinks.snippet(link("a.c#\"nowhere\""), in: code)), nil)

        let cp = Data([0xC1, 0xE8, 0xF2, 0x0D, 0x0A])   // "Бит\r\n" in Windows-1251
        let decoded = CodeLinks.decode(cp)
        check("cp1251 decode", decoded.text, "Бит\r\n")
        check("cp1251 name", CodeLinks.encodingName(decoded.encoding), "cp1251")
        check("utf8 decode", CodeLinks.encodingName(CodeLinks.decode(Data("Бит".utf8)).encoding), "UTF-8")

        let flow = "flowchart TD\n  A[\"a\"] --> B[\"b\"]\n  B --> C\n"
        check("link inserted after block", CodeLinks.settingLink(flow, id: "B", target: "x.c:3"),
              "flowchart TD\n  A[\"a\"] --> B[\"b\"]\n  %% src: B x.c:3\n  B --> C\n")
        let linked = CodeLinks.settingLink(flow, id: "B", target: "x.c:3")!
        check("link replaced", CodeLinks.settingLink(linked, id: "B", target: "y.c:9-10"),
              "flowchart TD\n  A[\"a\"] --> B[\"b\"]\n  %% src: B y.c:9-10\n  B --> C\n")
        check("link for unknown block", CodeLinks.settingLink(flow, id: "Z", target: "x.c"), nil)

        // The document keeps a Windows-1251 file's encoding.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("fe-selftest-cp1251.c")
        try? cp.write(to: tmp)
        let doc1251 = FocusDocument()
        try? doc1251.read(from: cp, ofType: "Plain Text")
        check("document reads cp1251", doc1251.encoding == .windowsCP1251 ? "cp1251" : "utf8", "cp1251")
        check("document writes cp1251", (try? doc1251.data(ofType: "Plain Text")).map { $0 == cp ? "same bytes" : "changed" },
              "same bytes")
        let opened = try? FocusDocument(contentsOf: tmp, ofType: "Plain Text")
        check("C source opens as plain text", opened.map { $0.encoding == .windowsCP1251 ? "cp1251" : "utf8" }, "cp1251")
        try? FileManager.default.removeItem(at: tmp)
    }

    // MARK: Compare with Last Commit (DiagramDiff)

    private static func whiteboard() {
        print("\nClaude Whiteboard")
        let source = """
            flowchart TD
              subgraph RD["Чтение"]
                R1["чтение 1"] --> D{"DATA = 1?"}
              end
              D -- да --> E1(["эхо"])
              D -- нет --> E0[("бит 0")]
              style E1 fill:#dcfce7,stroke:#16a34a,color:#14532d
            """
        let board = Whiteboard.board(source: source, title: "readSPIbit")
        let meta = board["board/meta"] as? [String: Any]
        check("board: title", meta?["title"] as? String, "readSPIbit")
        check("board: order", (meta?["order"] as? [String])?.joined(separator: ","), "RD,R1,D,E1,E0,a_R1_D,a_D_E1,a_D_E0")
        let d = board["elements/D"] as? [String: Any]
        check("board: diamond", d?["kind"] as? String, "diamond")
        check("board: parent", d?["parent"] as? String, "RD")
        check("board: pill", (board["elements/E1"] as? [String: Any])?["kind"] as? String, "pill")
        check("board: cylinder", (board["elements/E0"] as? [String: Any])?["kind"] as? String, "cylinder")
        check("board: green", (board["elements/E1"] as? [String: Any])?["color"] as? String, "green")
        check("board: container", (board["elements/RD"] as? [String: Any])?["text"] as? String, "Чтение")
        let arrow = board["elements/a_D_E1"] as? [String: Any]
        check("board: arrow label", arrow?["label"] as? String, "да")
        check("board: arrow sides", "\(arrow?["fromSide"] ?? "")/\(arrow?["toSide"] ?? "")", "bottom/top")
        check("board: auto layout D below R1", String(((d?["y"] as? NSNumber)?.doubleValue ?? 0)
            > (((board["elements/R1"] as? [String: Any])?["y"] as? NSNumber)?.doubleValue ?? 0)), "true")
        check("board: colour of red fill", Whiteboard.color(ofFill: "#fee2e2"), "pink")
        check("board: colour of blue fill", Whiteboard.color(ofFill: "#dbeafe"), "blue")
        check("board: colour of grey", Whiteboard.color(ofFill: "#f3f4f6"), "white")
        check("board: class fill", Whiteboard.color(ofFill: "class:warm"), nil)
        check("board: mermaid id", Whiteboard.mermaidID("3 step-x"), "n3_step_x")
        // A file with CRLF line endings (Windows) gives the same board.
        let crlf = Whiteboard.board(source: source.replacingOccurrences(of: "\n", with: "\r\n"), title: "readSPIbit")
        check("board: CRLF same as LF", Whiteboard.data(crlf).map { String(decoding: $0, as: UTF8.self) },
              Whiteboard.data(board).map { String(decoding: $0, as: UTF8.self) })
        check("line endings: CRLF kept", CodeLinks.sameLineEndings("a\nb\n", as: "x\r\ny"), "a\r\nb\r\n")
        check("line endings: LF kept", CodeLinks.sameLineEndings("a\nb\n", as: "x\ny"), "a\nb\n")
        check("line endings: no doubling", CodeLinks.sameLineEndings("a\r\nb", as: "x\r\ny"), "a\r\nb")
        check("board: CRLF is a flowchart", String(DiagramDiff.isFlowchart("flowchart TD\r\n  A --> B\r\n")), "true")

        // Round trip: the board back to Mermaid has the same blocks, arrows and groups.
        let data = Whiteboard.data(board) ?? Data()
        let back = (try? Whiteboard.mermaid(from: data)) ?? ""
        let g0 = DiagramDiff.graph(source), g1 = DiagramDiff.graph(back)
        check("import: blocks", g1.order.sorted().map { "\($0)=\(g1.nodes[$0]!)" }.joined(separator: ","),
              g0.order.sorted().map { "\($0)=\(g0.nodes[$0]!)" }.joined(separator: ","))
        check("import: arrows", g1.edges.map { "\($0.from)>\($0.to):\($0.label)" }.sorted().joined(separator: ","),
              g0.edges.map { "\($0.from)>\($0.to):\($0.label)" }.sorted().joined(separator: ","))
        check("import: group", g1.parent["R1"].flatMap { g1.groups[$0] }, "Чтение")
        check("import: shapes", ["D", "E1", "E0"].map { g1.shapes[$0] ?? "" }.joined(separator: " "), "{} ([]) [()]")
        check("import: colour", String(back.contains("style E1 \(MermaidEdit.Color.green.style)")), "true")
        check("import: direction", String(back.contains("flowchart TD")), "true")
        check("import: title", String(back.hasPrefix("---\ntitle: \"readSPIbit\"\n---\n")), "true")

        // A board drawn by hand: ids from labels of the diagram it replaces, notes kept.
        let hand = """
            {"board/meta": {"v": 1, "title": "", "order": ["s1", "s2", "t1", "a1"]},
             "elements/s1": {"type": "shape", "kind": "rect", "x": 0, "y": 0, "w": 100, "h": 40, "text": "Start", "color": "yellow"},
             "elements/s2": {"type": "shape", "kind": "diamond", "x": 300, "y": 0, "w": 100, "h": 60, "text": "Say \\"hi\\"\\nnow"},
             "elements/t1": {"type": "text", "x": 0, "y": 200, "text": "remember"},
             "elements/a1": {"type": "arrow", "from": "s1", "to": "s2", "label": "go"},
             "elements/a2": {"type": "arrow", "from": "s1", "to": "zz"}}
            """
        let existing = "flowchart LR\n  A[\"Start\"] --> B\n"
        let imported = (try? Whiteboard.mermaid(from: Data(hand.utf8), existing: existing)) ?? ""
        check("import: sideways is LR", String(imported.contains("flowchart LR")), "true")
        check("import: matched id", String(imported.contains("  A[\"Start\"]")), "true")
        check("import: quotes and breaks", String(imported.contains("s2{\"Say #quot;hi#quot;<br/>now\"}")), "true")
        check("import: arrow label", String(imported.contains("A -->|\"go\"| s2")), "true")
        check("import: note", String(imported.contains("%% board: text \"remember\"")), "true")
        check("import: dangling arrow", String(imported.contains("%% board: arrow a2")), "true")
        check("import: yellow", String(imported.contains("style A \(MermaidEdit.Color.yellow.style)")), "true")
        var plain = Whiteboard.ImportOptions()
        plain.matchLabels = false
        plain.keepComments = false
        let unmatched = (try? Whiteboard.mermaid(from: Data(hand.utf8), existing: existing, options: plain)) ?? ""
        check("import: own ids", String(unmatched.contains("  s1[\"Start\"]")), "true")
        check("import: no notes", String(unmatched.contains("%%")), "false")
        check("import: not JSON", String((try? Whiteboard.mermaid(from: Data("x".utf8))) == nil), "true")
        check("import: parses back", String(DiagramDiff.graph(imported).edges.count), "1")
    }

    private static func diagramDiff() {
        print("\nDiagram diff")
        let g = DiagramDiff.graph("""
            ---
            title: T
            ---
            flowchart LR
              %% comment
              A["Start"] -- да --> B{"OK?"}
              B -->|нет| C(["End"]) & D
              E --> F --- G
              A -.-> G
              H[(DB)]:::warm ==> A
              subgraph S1["Group one"]
                C
              end
              classDef warm fill:#fd8
              class D warm
              style G fill:#cfe
            """)
        check("direction", g.direction, "LR")
        check("nodes", g.order.joined(separator: ","), "A,B,C,D,E,F,G,H")
        check("labels", g.order.map { g.nodes[$0]! }.joined(separator: "|"), "Start|OK?|End|D|E|F|G|DB")
        check("edges", g.edges.map { "\($0.from)>\($0.to)" + ($0.label.isEmpty ? "" : ":\($0.label)") }.joined(separator: " "),
              "A>B:да B>C:нет B>D:нет E>F F>G A>G H>A")
        check("groups", g.groupOrder.map { "\($0)=\(g.groups[$0]!)" }.joined(separator: ","), "S1=Group one")
        check("parent", g.parent["C"], nil)
        check("fills", ["D", "G"].map { g.fills[$0] ?? "-" }.joined(separator: ","), "class:warm,#cfe")
        check("not a flowchart", String(DiagramDiff.isFlowchart("sequenceDiagram\n  A->>B: hi")), "false")
        check("ids with dashes", DiagramDiff.graph("flowchart TD\n  my-node --> other_node\n").order.joined(separator: ","),
              "my-node,other_node")
        check("label with br and quotes", DiagramDiff.graph("flowchart TD\n  A[\"one<br/>two #quot;x#quot;\"]\n").nodes["A"],
              "one two \"x\"")
        check("nested group parent", DiagramDiff.graph("flowchart TD\n subgraph G1[\"a\"]\n X --> Y\n end\n").parent["X"], "G1")

        let old = """
            flowchart TD
              R1["чтение 1"] --> D{"DATA = 1?"}
              D -- да --> E1["эхо"]
              E1 --> CT["COUNT"]
              D -- нет --> E0["бит 0"]
              E0 --> CT
              X["лишний"]
            """
        let new = """
            flowchart TD
              R1["чтение 1"] --> D{"DATA P2.3 = 1?"}
              D -- да --> E1["эхо"]
              E1 --> W["3 × SKIP"]
              W --> CT["COUNT"]
              D -- нет --> E0["бит 0"]
              E0 -- сдвиг --> CT
            """
        let r = DiagramDiff.compare(old: old, new: new)
        check("added blocks", r.addedNodes.joined(separator: ","), "W")
        check("removed blocks", r.removedNodes.map { "\($0.id)=\($0.label)" }.joined(separator: ","), "X=лишний")
        check("relabelled", r.changedNodes.map { "\($0.id) was \($0.was)" }.joined(separator: ","), "D was DATA = 1?")
        check("added arrows", r.addedEdges.map { "\($0.from)>\($0.to)" }.joined(separator: ","), "E1>W,W>CT")
        check("removed arrows", r.removedEdges.map { "\($0.from)>\($0.to)" }.joined(separator: ","), "E1>CT")
        check("arrow label changed", r.changedEdges.map { "\($0.edge.from)>\($0.edge.to) was '\($0.was)'" }.joined(separator: ","),
              "E0>CT was ''")
        check("added lines", r.addedLines.map(String.init).joined(separator: ","), "3,4,6")
        check("changed lines", r.changedLines.map(String.init).joined(separator: ","), "1")
        check("no change", DiagramDiff.compare(old: old, new: old).isEmpty ? "empty" : "changes", "empty")
        check("all new", DiagramDiff.compare(old: "", new: "flowchart TD\n A --> B\n").addedNodes.joined(separator: ","), "A,B")

        let md = "# T\n\n```mermaid\nflowchart TD\n A --> B\n```\n\ntext\n\n```mermaid\nsequenceDiagram\n A->>B: x\n```\n"
        let found = DiagramDiff.diagrams(in: md, kind: .markdown)
        check("diagrams in markdown", found.map { $0.source.components(separatedBy: "\n")[0] }.joined(separator: ","),
              "flowchart TD,sequenceDiagram")
        check("diagram file", DiagramDiff.diagrams(in: "flowchart LR\n A\n", kind: .mermaid).count.description, "1")
    }
}
