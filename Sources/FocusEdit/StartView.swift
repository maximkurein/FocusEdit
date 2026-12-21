import AppKit

/// The start screen over an empty, untitled, untouched document: New File…,
/// Open…, the command palette, and up to five recent files. The first typed letter removes it.
/// Mirrors `updateStart()` in `windows/src/main.ts`.
final class StartView: NSView {

    var onNewFile: (() -> Void)?
    var onOpen: (() -> Void)?
    var onCommands: (() -> Void)?
    var onOpenRecent: ((URL) -> Void)?

    private let stack = NSStackView()
    private static let width: CGFloat = 400

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 14
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 14, bottom: 14, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            widthAnchor.constraint(equalToConstant: Self.width),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Rebuild with the current recent files and the theme's colours.
    func reload(recent: [URL], foreground: NSColor, dimmed: NSColor, background: NSColor) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        layer?.backgroundColor = background.blended(withFraction: 0.04, of: foreground)?.cgColor
        layer?.borderColor = foreground.withAlphaComponent(0.12).cgColor
        layer?.borderWidth = 1
        // Readable on every theme: the dimmed colour alone is too faint for small text.
        let muted = dimmed.blended(withFraction: 0.35, of: foreground) ?? dimmed

        let title = NSTextField(labelWithString: "Start")
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        title.textColor = foreground
        let hint = NSTextField(labelWithString: "Make a file, open one, or just start typing.")
        hint.textColor = muted
        for label in [title, hint] { stack.addArrangedSubview(inset(label)) }
        stack.setCustomSpacing(4, after: stack.arrangedSubviews[0])
        stack.setCustomSpacing(12, after: stack.arrangedSubviews[1])

        func add(_ name: String, _ symbol: String, _ detail: String, primary: Bool = false, tip: String? = nil,
                 _ action: @escaping () -> Void) {
            stack.addArrangedSubview(StartRow(
                title: name, symbol: symbol, detail: detail, primary: primary, tip: tip,
                color: foreground, muted: muted, width: Self.width - 28, action: action))
        }
        add("New File…", "doc.badge.plus", "⇧⌘N", primary: true) { [weak self] in self?.onNewFile?() }
        add("Open…", "folder", "⌘O") { [weak self] in self?.onOpen?() }
        add("All Commands…", "command", "⇧⌘P") { [weak self] in self?.onCommands?() }

        let files = Array(recent.prefix(5))
        guard !files.isEmpty else { return }
        let header = NSTextField(labelWithString: "Recent")
        header.font = .systemFont(ofSize: 11, weight: .semibold)
        header.textColor = muted
        stack.setCustomSpacing(14, after: stack.arrangedSubviews.last!)
        stack.addArrangedSubview(inset(header))
        stack.setCustomSpacing(4, after: stack.arrangedSubviews.last!)
        for url in files {
            let folder = Self.folder(of: url)
            add(url.lastPathComponent, Self.symbol(for: url), folder, tip: folder) { [weak self] in
                self?.onOpenRecent?(url)
            }
        }
    }

    /// The folder of a file as the list shows it: the home folder is "~".
    static func folder(of url: URL, home: String = FileManager.default.homeDirectoryForCurrentUser.path) -> String {
        let folder = url.deletingLastPathComponent().path
        guard folder == home || folder.hasPrefix(home + "/") else { return folder }
        return "~" + folder.dropFirst(home.count)
    }

    /// The picture beside a recent file, by its kind.
    static func symbol(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mmd", "mermaid": return "point.3.connected.trianglepath.dotted"
        case "excalidraw":     return "scribble"
        case "fountain":       return "film"
        case "rtf":            return "doc.richtext"
        default:               return "doc.text"
        }
    }

    /// Texts line up with the rows' icons.
    private func inset(_ label: NSTextField) -> NSView {
        let box = NSView()
        label.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: box.topAnchor),
            label.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: box.trailingAnchor),
        ])
        return box
    }
}

/// A full-width row: icon, name, and a dim key or folder on the right. Lights up under
/// the mouse; runs a closure and never takes the keyboard from the text.
private final class StartRow: NSButton {
    private let run: () -> Void
    private let hoverColor: NSColor
    private var hoverArea: NSTrackingArea?

    init(title name: String, symbol: String, detail: String, primary: Bool, tip: String?,
         color: NSColor, muted: NSColor, width: CGFloat, action: @escaping () -> Void) {
        run = action
        hoverColor = color.withAlphaComponent(0.08)
        super.init(frame: .zero)
        target = self
        self.action = #selector(fire)
        refusesFirstResponder = true
        isBordered = false
        title = ""
        setButtonType(.momentaryChange)
        toolTip = tip
        setAccessibilityLabel(name)
        wantsLayer = true
        layer?.cornerRadius = 7
        translatesAutoresizingMaskIntoConstraints = false

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 13, weight: .regular)
        icon.contentTintColor = primary ? .controlAccentColor : muted
        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: 13.5, weight: primary ? .semibold : .regular)
        label.textColor = primary ? .controlAccentColor : color
        label.lineBreakMode = .byTruncatingMiddle
        let right = NSTextField(labelWithString: detail)
        right.font = .systemFont(ofSize: 11)
        right.textColor = muted
        right.lineBreakMode = .byTruncatingHead
        right.alignment = .right
        for v in [icon, label, right] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        // A long name gives way only after the folder has.
        label.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        right.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: width),
            heightAnchor.constraint(equalToConstant: 30),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 9),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            right.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 12),
            right.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            right.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func fire() { run() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { layer?.backgroundColor = hoverColor.cgColor }
    override func mouseExited(with event: NSEvent) { layer?.backgroundColor = nil }
}
