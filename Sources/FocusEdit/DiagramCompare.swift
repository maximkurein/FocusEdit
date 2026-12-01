import AppKit

/// The file's history in git, for Compare with Last Commit. Runs `/usr/bin/git` in the
/// file's folder; nothing is written to the repository.
enum GitHistory {

    struct Commit: Equatable {
        var hash: String
        var date: String
        var subject: String
        var title: String { "\(hash) · \(date) · \(subject)" }
    }

    static var gitURL = URL(fileURLWithPath: "/usr/bin/git")

    /// Runs git in `folder`; stdout, or nil when git fails or is not there.
    static func run(_ args: [String], in folder: URL) -> Data? {
        let p = Process()
        p.executableURL = gitURL
        p.arguments = ["-C", folder.path] + args
        p.environment = ["GIT_OPTIONAL_LOCKS": "0", "LC_ALL": "C", "PATH": "/usr/bin:/bin"]
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        _ = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? data : nil
    }

    /// The last commits that changed `file`, newest first.
    static func commits(of file: URL, limit: Int = 15) -> [Commit] {
        let folder = file.deletingLastPathComponent()
        guard let data = run(["log", "-n", String(limit), "--format=%h%x09%ad%x09%s", "--date=short", "--",
                              file.lastPathComponent], in: folder),
              let text = String(data: data, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3 else { return nil }
            return Commit(hash: String(parts[0]), date: String(parts[1]), subject: String(parts[2]))
        }
    }

    /// The file's text at `rev` (`HEAD`, a hash); nil when it is not in git there.
    static func text(of file: URL, at rev: String) -> String? {
        let folder = file.deletingLastPathComponent()
        guard let data = run(["show", "\(rev):./\(file.lastPathComponent)"], in: folder) else { return nil }
        return CodeLinks.decode(data).text
    }
}

/// What the diagrams of a document are compared with.
struct DiagramCompareState {
    var rev: String
    var title: String
    var old: String
    var commits: [GitHistory.Commit]
}

extension EditorViewController {

    /// Edit ▸ Diagram ▸ Compare with Last Commit (⌥⌘D): on, or off again.
    @objc func toggleDiagramCompare(_ sender: Any?) {
        if diagramCompare != nil {
            stopDiagramCompare()
        } else {
            startDiagramCompare(rev: nil)
        }
    }

    /// Compare with `rev`, or with the last commit of the file when nil.
    func startDiagramCompare(rev: String?) {
        guard let window = view.window else { return }
        func fail(_ title: String, _ text: String) {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = text
            alert.beginSheetModal(for: window)
        }
        guard let url = document?.fileURL else {
            return fail("Save the document first", "Compare with Last Commit needs a file in a git repository.")
        }
        let commits = GitHistory.commits(of: url)
        guard let first = commits.first else {
            return fail("No commits of this file",
                        "\(url.lastPathComponent) is not in a git repository, or it has not been committed yet.")
        }
        let chosen = rev.flatMap { r in commits.first { $0.hash == r } } ?? first
        // Not committed changes are compared with the last commit; a committed file with
        // no changes since is compared with the commit before, so there is something to see.
        var commit = chosen
        if rev == nil, let head = GitHistory.text(of: url, at: first.hash), head == textView.string, commits.count > 1 {
            commit = commits[1]
        }
        guard let old = GitHistory.text(of: url, at: commit.hash) else {
            return fail("Can’t read \(url.lastPathComponent) at \(commit.hash)", "git show failed for this file.")
        }
        diagramCompare = DiagramCompareState(rev: commit.hash, title: commit.title, old: old, commits: commits)
        onDiagramCompareChanged?()
    }

    func stopDiagramCompare() {
        diagramCompare = nil
        clearCompareMarks()
        onDiagramCompareChanged?()
    }

    /// For the preview: each flowchart of the document with what changed in it.
    func diagramComparePayload() -> [String: Any]? {
        guard let state = diagramCompare else { return nil }
        let now = DiagramDiff.diagrams(in: textView.string, kind: documentKind)
        let before = DiagramDiff.diagrams(in: state.old, kind: documentKind)
        var figures: [[String: Any]] = []
        clearCompareMarks()
        for (i, d) in now.enumerated() where DiagramDiff.isFlowchart(d.source) {
            let old = i < before.count ? before[i].source : ""
            let diff = DiagramDiff.compare(old: old, new: d.source)
            var item = diff.json
            item["source"] = d.source
            figures.append(item)
            markCompareLines(diff, in: d.range, source: d.source)
        }
        return [
            "rev": state.rev,
            "title": state.title,
            "commits": state.commits.map { ["rev": $0.hash, "title": $0.title] },
            "figures": figures,
        ]
    }

    /// Green behind new lines of a diagram, orange behind lines whose block got a new label.
    private func markCompareLines(_ diff: DiagramDiff.Result, in range: NSRange, source: String) {
        guard let lm = textView.layoutManager else { return }
        let text = source as NSString
        var starts: [Int] = [0]
        var i = 0
        while i < text.length {
            let r = text.lineRange(for: NSRange(location: i, length: 0))
            i = NSMaxRange(r)
            starts.append(i)
        }
        let total = (textView.string as NSString).length
        func mark(_ line: Int, _ color: NSColor) {
            guard line + 1 < starts.count else { return }
            let r = NSRange(location: range.location + starts[line], length: starts[line + 1] - starts[line])
            guard NSMaxRange(r) <= total else { return }
            lm.addTemporaryAttributes([.backgroundColor: color], forCharacterRange: r)
        }
        diff.addedLines.forEach { mark($0, NSColor.systemGreen.withAlphaComponent(0.16)) }
        diff.changedLines.forEach { mark($0, NSColor.systemOrange.withAlphaComponent(0.20)) }
    }

    func clearCompareMarks() {
        guard let lm = textView.layoutManager else { return }
        lm.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: (textView.string as NSString).length))
    }

    /// From the compare bar over the picture: another commit, or off.
    func diagramCompareAction(_ m: [String: Any]) {
        switch m["action"] as? String {
        case "rev":
            if let rev = m["rev"] as? String { startDiagramCompare(rev: rev) }
        case "off":
            stopDiagramCompare()
        default:
            break
        }
    }
}
