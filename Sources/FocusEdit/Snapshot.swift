import AppKit
import WebKit

/// `FocusEdit <file> --snapshot out.png`: opens the document, types a short
/// demo (list continuation + grey completion), renders the window including
/// the toolbar to PNG and quits. Checks the UI without a screen-recording
/// permission. The demo typing is discarded, never saved.
enum Snapshot {

    /// In snapshot mode the window is invisible and the app never activates,
    /// so it can't steal keyboard focus (or keystrokes) from the user.
    static let isActive = CommandLine.arguments.contains("--snapshot")

    static func schedule(to path: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { typeDemo() }
        // `--diagram-code ID` clicks a block in the preview first: give it time to draw.
        let wait = CommandLine.arguments.contains("--diagram-code") || CommandLine.arguments.contains("--compare")
            || CommandLine.arguments.contains("--board") ? 4.0 : 2.4
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            capturePreview {
                render(to: path)
                if let savedGoal { Preferences.wordGoal = savedGoal }
                NSDocumentController.shared.documents.forEach { $0.updateChangeCount(.changeCleared) }
                NSApp.terminate(nil)
            }
        }
    }

    /// The web preview draws out of process: ask it for a picture first.
    private static var previewImage: NSImage?
    private static var paletteQuery: String?
    /// `--goal N` sets a word goal for the shot only; the saved one is put back.
    private static var savedGoal: Int?

    private static func capturePreview(then done: @escaping () -> Void) {
        guard let split = window?.contentViewController as? MainSplitViewController,
              split.viewMode != .edit, let web = split.preview.view as? WKWebView else { return done() }
        web.takeSnapshot(with: nil) { image, _ in
            previewImage = image
            done()
        }
    }

    private static var window: NSWindow? {
        NSApp.windows.first { $0.contentViewController is MainSplitViewController }
    }

    private static func typeDemo() {
        guard let split = window?.contentViewController as? MainSplitViewController else { return }
        // Optional `--theme Dark`: applied for the shot only, not saved.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--theme"), i + 1 < args.count,
           let theme = ThemeStore.allThemes().first(where: { $0.name.lowercased() == args[i + 1].lowercased() }) {
            split.editor.apply(theme: theme)
        }
        let tv = split.editor.textView
        window?.makeFirstResponder(tv)
        if let i = args.firstIndex(of: "--goal"), i + 1 < args.count, let goal = Int(args[i + 1]) {
            savedGoal = Preferences.wordGoal
            split.editor.setWordGoal(goal)
        }
        // `--toast TEXT`: a notice at the bottom of the editor.
        if let i = args.firstIndex(of: "--toast"), i + 1 < args.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { split.notify(args[i + 1]) }
        }
        // `--library`: the Library sidebar open for the shot (the saved setting is not changed).
        if args.contains("--library") { split.libraryItem.isCollapsed = false }
        // `--start` (no file): the start screen over the empty document, nothing typed.
        if args.contains("--start") { split.editor.updateStart(); return }
        // `--palette QUERY`: the command palette over the window.
        if let i = args.firstIndex(of: "--palette"), i + 1 < args.count {
            split.showCommandPalette(nil)
            paletteQuery = args[i + 1]
            return
        }
        // `--view split|preview`: the preview beside the text, or alone.
        if let i = args.firstIndex(of: "--view"), i + 1 < args.count {
            split.setView(args[i + 1] == "preview" ? .preview : args[i + 1] == "split" ? .split : .edit)
            // `--board out.json`: the export to Claude Whiteboard, with the preview's layout.
            if let j = args.firstIndex(of: "--board"), j + 1 < args.count {
                let out = URL(fileURLWithPath: args[j + 1])
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                    split.editor.writeWhiteboard(to: out)
                }
            }
            // `--compare`: Compare with Last Commit turned on.
            if args.contains("--compare") { split.editor.startDiagramCompare(rev: nil) }
            // `--diagram-code ID`: a click on block ID of the first diagram (its code popover).
            if let j = args.firstIndex(of: "--diagram-code"), j + 1 < args.count,
               let web = split.preview.view as? WKWebView,
               let data = try? JSONSerialization.data(withJSONObject: [args[j + 1]]),
               let json = String(data: data, encoding: .utf8) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                    web.evaluateJavaScript("""
                        (function (id) {
                          var el = Array.prototype.find.call(document.querySelectorAll('.fe-diagram g.node'),
                            function (n) { return new RegExp('-flowchart-' + id + '-\\\\d+$').test(n.id); });
                          if (el) el.dispatchEvent(new MouseEvent('click', { bubbles: true, detail: 1 }));
                        }).apply(null, \(json));
                        """, completionHandler: nil)
                }
            }
            return
        }
        // `--vim`: show the coach after a couple of Normal-mode commands instead of typing.
        if args.contains("--vim") {
            split.editor.showVimForSnapshot(keys: ["g", "g", "j", "j", "j", "2", "w", "c", "i", "w"])
            return
        }
        tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
        let typing = NSRange(location: NSNotFound, length: 0)
        for ch in "\n- First idea" { tv.insertText(String(ch), replacementRange: typing) }
        tv.insertNewline(nil)
        for ch in "Mark" { tv.insertText(String(ch), replacementRange: typing) }
    }

    /// On macOS 26 the scroll view composites its document layer separately,
    /// so caching the window frame alone leaves the editor blank. Draw the
    /// frame (toolbar, sidebars), then the text view's visible area on top,
    /// clipped to the content area below the toolbar.
    private static func render(to path: String) {
        guard let window, let frameView = window.contentView?.superview,
              let frameRep = capture(frameView, frameView.bounds) else {
            print("snapshot: no document window")
            return
        }
        var content = frameView.convert(window.contentLayoutRect, from: nil)
        if frameView.isFlipped { content.origin.y = frameView.bounds.height - content.maxY }

        if let split = window.contentViewController as? MainSplitViewController {
            let tv = split.editor.textView
            if let textRep = capture(tv, tv.visibleRect) {
                var target = tv.convert(tv.visibleRect, to: frameView)
                if frameView.isFlipped { target.origin.y = frameView.bounds.height - target.maxY }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: frameRep)
                NSBezierPath(rect: content).addClip()
                tv.backgroundColor.setFill()            // covers the scroller gutter too
                NSBezierPath(rect: content).fill()
                textRep.draw(in: target)
                let library = split.library.view
                if !split.libraryItem.isCollapsed, let libraryRep = capture(library, library.bounds) {
                    var rect = library.convert(library.bounds, to: frameView)
                    if frameView.isFlipped { rect.origin.y = frameView.bounds.height - rect.maxY }
                    NSColor.windowBackgroundColor.setFill()
                    rect.fill()
                    libraryRep.draw(in: rect)
                }
                let start = split.editor.startView
                if !start.isHidden, let startRep = capture(start, start.bounds) {
                    var rect = start.convert(start.bounds, to: frameView)
                    if frameView.isFlipped { rect.origin.y = frameView.bounds.height - rect.maxY }
                    startRep.draw(in: rect)
                }
                let bar = split.editor.goalBar
                if !bar.isHidden, let barRep = capture(bar, bar.bounds) {
                    var rect = bar.convert(bar.bounds, to: frameView)
                    if frameView.isFlipped { rect.origin.y = frameView.bounds.height - rect.maxY }
                    barRep.draw(in: rect)
                }
                if let toast = split.visibleToast, let toastRep = capture(toast, toast.bounds) {
                    var rect = toast.convert(toast.bounds, to: frameView)
                    if frameView.isFlipped { rect.origin.y = frameView.bounds.height - rect.maxY }
                    toastRep.draw(in: rect)
                }
                // The Vim coach bar sits in the content area too.
                let coach = split.editor.vimCoach
                if !coach.isHidden, let coachRep = capture(coach, coach.bounds) {
                    var rect = coach.convert(coach.bounds, to: frameView)
                    if frameView.isFlipped { rect.origin.y = frameView.bounds.height - rect.maxY }
                    coachRep.draw(in: rect)
                }
                NSGraphicsContext.restoreGraphicsState()
            }
            if let image = previewImage, !split.preview.view.isHiddenOrHasHiddenAncestor {
                let web = split.preview.view
                var rect = web.convert(web.bounds, to: frameView)
                if frameView.isFlipped { rect.origin.y = frameView.bounds.height - rect.maxY }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: frameRep)
                NSBezierPath(rect: content).addClip()
                image.draw(in: rect)
                NSGraphicsContext.restoreGraphicsState()
            }
        }

        if let query = paletteQuery, let split = window.contentViewController as? MainSplitViewController,
           let (rep, frame) = split.palette.snapshot(query: query) {
            var rect = NSRect(origin: window.convertPoint(fromScreen: frame.origin), size: frame.size)
            rect = frameView.convert(rect, from: nil)
            if frameView.isFlipped { rect.origin.y = frameView.bounds.height - rect.maxY }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: frameRep)
            rep.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
        }

        // `--content`: keep only the area below the toolbar. The toolbar glass
        // can't be captured off-screen in dark appearance.
        var outRep = frameRep
        if CommandLine.arguments.contains("--content") {
            let scale = CGFloat(frameRep.pixelsWide) / frameRep.size.width
            let crop = CGRect(x: content.minX * scale,
                              y: (frameRep.size.height - content.maxY) * scale,
                              width: content.width * scale, height: content.height * scale)
            if let cg = frameRep.cgImage?.cropping(to: crop) { outRep = NSBitmapImageRep(cgImage: cg) }
        }

        guard let png = outRep.representation(using: .png, properties: [:]) else { return }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            print("snapshot: wrote \(path) (\(outRep.pixelsWide)×\(outRep.pixelsHigh))")
        } catch {
            print("snapshot: \(error.localizedDescription)")
        }
    }

    private static func capture(_ view: NSView, _ rect: NSRect) -> NSBitmapImageRep? {
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        view.cacheDisplay(in: rect, to: rep)
        return rep
    }
}
