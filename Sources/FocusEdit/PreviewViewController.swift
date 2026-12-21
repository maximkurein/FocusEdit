import AppKit
import WebKit

/// Live HTML preview beside the text or alone (View ▸ Preview, ⌥⌘P cycles Edit → Split → Preview).
/// The page is loaded once and only its body is replaced while typing, so the
/// scroll position stays where it is.
final class PreviewViewController: NSViewController, WKNavigationDelegate {

    /// Forwards `copyCode`, `diagramView`, `copyDiagram`, the `diagram…` messages and `openBoard` so the web view does not retain this controller.
    private final class CopyBridge: NSObject, WKScriptMessageHandler {
        weak var owner: PreviewViewController?
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            if message.name == "diagramView" {
                let open = (message.body as? Bool) ?? false
                owner?.showsDiagram = open
                // Full size view or a block being renamed: keys go to the page (a click on
                // the block a moment before put the editor first).
                if open, let web = owner?.webView { web.window?.makeFirstResponder(web) }
            } else if message.name == "copyDiagram" {
                Diagrams.copy(message.body)
            } else if message.name == "diagramNode" {
                guard let m = message.body as? [String: Any], let source = m["source"] as? String else { return }
                owner?.onDiagramNode?(source, m["id"] as? String ?? "", m["label"] as? String ?? "")
            } else if message.name == "diagramConnect" {
                guard let m = message.body as? [String: Any], let source = m["source"] as? String,
                      let from = m["from"] as? String, let to = m["to"] as? String else { return }
                owner?.onDiagramConnect?(source, from, to)
            } else if message.name == "diagramNodeAction" {
                guard let m = message.body as? [String: Any], let source = m["source"] as? String,
                      let id = m["id"] as? String, let action = m["action"] as? String else { return }
                owner?.onDiagramNodeAction?(source, id, action)
            } else if message.name == "diagramCode" {
                guard let m = message.body as? [String: Any], let source = m["source"] as? String,
                      let id = m["id"] as? String else { return }
                owner?.onDiagramCode?(source, id)
            } else if message.name == "diagramCodeAction" {
                guard let m = message.body as? [String: Any] else { return }
                owner?.onDiagramCodeAction?(m)
            } else if message.name == "diagramCommand" {
                guard let m = message.body as? [String: Any], let source = m["source"] as? String,
                      let action = m["action"] as? String else { return }
                owner?.onDiagramCommand?(action, source, m["id"] as? String ?? "")
            } else if message.name == "diagramCompare" {
                guard let m = message.body as? [String: Any] else { return }
                owner?.onDiagramCompareAction?(m)
            } else if message.name == "openBoard" {
                guard let m = message.body as? [String: Any], let source = m["source"] as? String else { return }
                Board.open(mermaid: source)
            } else if message.name == "diagramRename" {
                guard let m = message.body as? [String: Any], let source = m["source"] as? String,
                      let id = m["id"] as? String, let text = m["text"] as? String else { return }
                owner?.onDiagramRename?(source, id, text)
            } else if message.name == "diagramError" {
                guard let m = message.body as? [String: Any], let source = m["source"] as? String,
                      let line = (m["line"] as? NSNumber)?.intValue else { return }
                owner?.onDiagramError?(source, line)
            } else {
                owner?.copyCode(message.body)
            }
        }
    }

    /// A diagram is open full size over the page (double-click on it). Esc closes it
    /// instead of leaving Preview.
    private(set) var showsDiagram = false

    func closeDiagram() {
        showsDiagram = false
        webView?.evaluateJavaScript(Diagrams.closeScript, completionHandler: nil)
    }

    private var highlighted: [String]?

    /// Outline the block on the editor's cursor line in its picture (nil, nil clears it).
    /// Boxes of the blocks and groups of the figure drawn from `source`, or nil.
    func diagramLayout(source: String, completion: @escaping (Any?) -> Void) {
        guard ready, let webView, let data = try? JSONSerialization.data(withJSONObject: [source]),
              let json = String(data: data, encoding: .utf8) else { return completion(nil) }
        webView.evaluateJavaScript(
            "(function () { try { return JSON.stringify(window.__feDiagrams.layoutOf.apply(null, \(json))); } catch (e) { return null; } })()"
        ) { result, _ in
            let object = (result as? String)?.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) }
            completion(object)
        }
    }

    func highlightDiagramBlock(source: String?, id: String?) {
        let key = [source ?? "", id ?? ""]
        guard key != highlighted else { return }
        highlighted = key
        guard let data = try? JSONSerialization.data(withJSONObject: key),
              let json = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript(
            "try { window.__feDiagrams && window.__feDiagrams.highlight.apply(null, \(json)); } catch (e) {}",
            completionHandler: nil)
    }

    /// The code of a linked block, shown over the picture (`CodeLinks`, `diagramCodePayload`).
    func showDiagramCode(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript(
            "try { window.__feDiagrams && window.__feDiagrams.showCode(\(json)); } catch (e) {}",
            completionHandler: nil)
    }

    /// Compare with Last Commit: what changed in each flowchart (nil turns it off).
    func compareDiagrams(_ payload: [String: Any]?) {
        var json = "null"
        if let payload, let data = try? JSONSerialization.data(withJSONObject: payload),
           let text = String(data: data, encoding: .utf8) { json = text }
        lastCompare = json
        guard ready else { return }
        webView?.evaluateJavaScript(
            "try { window.__feDiagrams && window.__feDiagrams.compare(\(json)); } catch (e) {}",
            completionHandler: nil)
    }

    /// The last compare sent, sent again after the page reloads (theme change).
    private var lastCompare = "null"

    private let copyBridge = CopyBridge()
    private var webView: WKWebView?

    private var loadedKey: String?
    private var loadedColors = PageColors.plain(dark: false)
    /// The editor's text size; the page follows it without reloading.
    var fontSize: Double = 16 {
        didSet {
            if fontSize != oldValue, ready { applyFontSize() }
        }
    }

    /// Split: the page fills its pane, with the same side margins as the editor.
    /// Preview alone keeps the centred reading measure.
    var fillsPane = false {
        didSet { if fillsPane != oldValue { applyMeasure() } }
    }

    /// Preview alone: the page at the left edge, as the editor's column.
    var atLeft = Preferences.textAtLeft {
        didSet { if atLeft != oldValue { applyMeasure() } }
    }

    private func applyFontSize() {
        webView?.evaluateJavaScript("document.body.style.fontSize = '\(fontSize)px';", completionHandler: nil)
    }

    private func applyMeasure() {
        guard webView != nil else { return }
        let js = fillsPane
            ? "document.body.style.maxWidth='none'; document.body.style.margin='28px 36px 72px'; document.body.style.padding='0';"
            : "document.body.style.maxWidth='45em'; document.body.style.margin='40px auto 40px \(atLeft ? "24px" : "auto")'; document.body.style.padding='0 24px';"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }
    private var ready = false
    private var latest = ""

    /// Called when the reader scrolls the page: 0 is the top, 1 the bottom.
    var onScroll: ((Double) -> Void)?
    /// A block clicked in a diagram: its diagram's source, the block's id and label.
    var onDiagramNode: ((String, String, String) -> Void)?
    /// A diagram Mermaid could not read: its source and the 1-based line of the error.
    var onDiagramError: ((String, Int) -> Void)?
    /// A block renamed in the picture: its diagram's source, the block's id, the new label.
    var onDiagramRename: ((String, String, String) -> Void)?
    /// Dragged from one block to another: source, from id, to id.
    var onDiagramConnect: ((String, String, String) -> Void)?
    /// The block menu in the picture: source, id, `next` / `duplicate` / `delete`.
    var onDiagramNodeAction: ((String, String, String) -> Void)?
    /// A click on a block with a code link: source, id.
    var onDiagramCode: ((String, String) -> Void)?
    /// A button of the code popover (`action`, `file`, `line`, `count`, `editor`, `text`).
    var onDiagramCodeAction: (([String: Any]) -> Void)?
    /// The compare bar: `{action: rev, rev}` or `{action: off}`.
    var onDiagramCompareAction: (([String: Any]) -> Void)?
    /// A button over a flowchart: `compare`, `code`, `export` or `import` (action, source, block id).
    var onDiagramCommand: ((String, String, String) -> Void)?
    private var lastRatio = 0.0
    /// Where the reader is (0 top, 1 bottom), as last read or set.
    var currentRatio: Double { lastRatio }
    /// A scroll asked for while the page was loading, applied when it is ready.
    private var pendingRatio: Double?
    /// The page that was just moved by code ignores its own scrolling for a moment.
    private var quietUntil = Date.distantPast
    private var pollTimer: Timer?

    /// Built on first use, including before `loadView`, so Split can set `fillsPane`
    /// without crashing. Never created from `deinit`.
    @discardableResult
    private func makeWebView() -> WKWebView {
        if let web = webView { return web }
        copyBridge.owner = self
        let config = WKWebViewConfiguration()
        // Markdown is escaped, so a document cannot run a script. JavaScript is on so a
        // click in a code block can copy it; the listener is the app's (installCopy).
        config.userContentController.add(copyBridge, name: "copyCode")
        config.userContentController.add(copyBridge, name: "diagramView")
        config.userContentController.add(copyBridge, name: "copyDiagram")
        config.userContentController.add(copyBridge, name: "diagramNode")
        config.userContentController.add(copyBridge, name: "diagramError")
        config.userContentController.add(copyBridge, name: "diagramRename")
        config.userContentController.add(copyBridge, name: "openBoard")
        config.userContentController.add(copyBridge, name: "diagramConnect")
        config.userContentController.add(copyBridge, name: "diagramNodeAction")
        config.userContentController.add(copyBridge, name: "diagramCode")
        config.userContentController.add(copyBridge, name: "diagramCodeAction")
        config.userContentController.add(copyBridge, name: "diagramCompare")
        config.userContentController.add(copyBridge, name: "diagramCommand")
        // Mermaid and the figure script: ```mermaid blocks are drawn as pictures (Diagrams).
        Diagrams.install(in: config.userContentController)
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        webView = web
        return web
    }

    override func loadView() {
        view = makeWebView()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        guard pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.pollScroll()
        }
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        pollTimer?.invalidate()
        pollTimer = nil
    }

    // MARK: Scrolling together with the editor

    private static let readScroll = """
        (function () { var m = document.documentElement.scrollHeight - window.innerHeight;
                       return m > 0 ? window.scrollY / m : 0; })();
        """

    /// The page has no scripts of its own, so scrolling is read by asking it.
    private func pollScroll() {
        guard ready, Date() >= quietUntil, !view.isHiddenOrHasHiddenAncestor else { return }
        webView?.evaluateJavaScript(Self.readScroll) { [weak self] value, _ in
            guard let self, Date() >= self.quietUntil, let ratio = value as? Double,
                  abs(ratio - self.lastRatio) > 0.002 else { return }
            self.lastRatio = ratio
            self.onScroll?(ratio)
        }
    }

    /// Put the page at the same relative place as the editor.
    func scroll(toRatio ratio: Double) {
        lastRatio = ratio
        guard ready else { pendingRatio = ratio; return }
        quietUntil = Date().addingTimeInterval(0.25)
        webView?.evaluateJavaScript("""
            (function () { var m = document.documentElement.scrollHeight - window.innerHeight;
                           window.scrollTo(0, Math.max(0, m) * \(ratio)); })();
            """, completionHandler: nil)
    }

    func update(markdown: String, colors: PageColors) {
        latest = markdown
        let key = "\(colors.schemeDark)\(colors.background)\(colors.foreground)\(colors.muted)\(colors.accent)"
        if loadedKey != key {
            loadedKey = key
            loadedColors = colors
            ready = false
            makeWebView().loadHTMLString(
                MarkdownToHTML.document(markdown, dark: colors.schemeDark, fontSize: fontSize, fitted: fillsPane, atLeft: atLeft, colors: colors),
                baseURL: nil)
        } else if ready {
            inject(markdown)
        }
    }

    private func inject(_ markdown: String) {
        let html = MarkdownToHTML.render(markdown)
        guard let data = try? JSONSerialization.data(withJSONObject: [html]),
              let json = String(data: data, encoding: .utf8) else { return }
        // Diagrams are swapped in by the same script, before the page is painted, so a
        // drawn diagram does not flicker while typing.
        webView?.evaluateJavaScript("document.body.innerHTML = \(json)[0]; \(Diagrams.refreshScript)") { [weak self] _, error in
            // Could not update in place: load the whole page again.
            guard error != nil, let self else { return }
            self.ready = false
            self.loadedKey = nil
            self.makeWebView().loadHTMLString(
                MarkdownToHTML.document(markdown, dark: self.loadedColors.schemeDark, fontSize: self.fontSize,
                                        fitted: self.fillsPane, atLeft: self.atLeft, colors: self.loadedColors),
                baseURL: nil)
        }
    }

    // MARK: WKNavigationDelegate

    /// Click a fenced code block to copy it. Installed once per page; replacing the
    /// body while typing leaves the listener on `document`.
    private static let copyScript = ##"""
        (function () {
          if (window.__feCopy) return;
          window.__feCopy = true;
          var s = document.createElement('style');
          s.textContent = 'pre{cursor:pointer;position:relative}pre.copied::after{content:"Copied";position:absolute;top:8px;right:10px;font:12px/1.2 -apple-system,system-ui,sans-serif;padding:4px 8px;border-radius:6px;background:rgba(127,127,127,.28)}';
          document.documentElement.appendChild(s);
          document.addEventListener('mouseover', function (e) {
            var t = e.target;
            var pre = t && t.closest && t.closest('pre');
            if (pre && !pre.title) pre.title = 'Click to copy';
          });
          document.addEventListener('click', function (e) {
            var t = e.target;
            if (!t || !t.closest) return;
            if (t.closest('a')) return;
            var pre = t.closest('pre');
            if (!pre) return;
            var sel = window.getSelection();
            if (sel && String(sel).length) return;
            var text = (pre.innerText || '').replace(/\s+$/g, '');
            if (!text) return;
            try { window.webkit.messageHandlers.copyCode.postMessage(text); } catch (err) {}
            pre.classList.add('copied');
            setTimeout(function () { pre.classList.remove('copied'); }, 800);
          });
        })();
        """##

    private func installCopy() {
        webView?.evaluateJavaScript(Self.copyScript, completionHandler: nil)
    }

    fileprivate func copyCode(_ body: Any) {
        guard let text = MarkdownToHTML.copyableFence(body as? String ?? "") else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        showsDiagram = false
        applyFontSize() // zoomed while the page was loading
        applyMeasure()
        installCopy()
        webView.evaluateJavaScript(Diagrams.configureScript(loadedColors), completionHandler: nil)
        inject(latest) // anything typed while the page was loading
        if lastCompare != "null" {
            webView.evaluateJavaScript("try { window.__feDiagrams && window.__feDiagrams.compare(\(lastCompare)); } catch (e) {}",
                                       completionHandler: nil)
        }
        if let ratio = pendingRatio {
            pendingRatio = nil
            scroll(toRatio: ratio)
        }
    }

    /// Only the app's own page load (about:blank) is allowed; every other navigation is
    /// cancelled, and a clicked web link opens in the browser instead.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        if url.scheme?.lowercased() == "about" {
            decisionHandler(.allow)
            return
        }
        if navigationAction.navigationType == .linkActivated,
           ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
    }
}
