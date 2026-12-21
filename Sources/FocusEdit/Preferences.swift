import AppKit

/// Font family choice for the editor (display-only; files stay plain text).
enum FontKind: Int, CaseIterable {
    case system, monospace, serif

    var title: String {
        switch self {
        case .system:    return "System"
        case .monospace: return "Monospace"
        case .serif:     return "Serif"
        }
    }

    func font(ofSize size: CGFloat) -> NSFont {
        switch self {
        case .system:    return .systemFont(ofSize: size)
        case .monospace: return .monospacedSystemFont(ofSize: size, weight: .regular)
        case .serif:     return NSFont(name: "Georgia", size: size) ?? .systemFont(ofSize: size)
        }
    }
}

/// Room between the editor's lines (display-only). Windows: `lineHeight` in `settings.ts`.
enum LineSpacing: Int, CaseIterable {
    case compact, normal, relaxed

    var title: String {
        switch self {
        case .compact: return "Compact"
        case .normal:  return "Normal"
        case .relaxed: return "Relaxed"
        }
    }

    /// Added under each line, for text of `size` points. Compact is the font's own line height.
    func extra(forFontSize size: CGFloat) -> CGFloat {
        switch self {
        case .compact: return 0
        case .normal:  return (size * 0.3).rounded()
        case .relaxed: return (size * 0.6).rounded()
        }
    }
}

/// Thin typed wrapper over UserDefaults so the chosen theme, size, sound,
/// highlighting mode and font survive relaunches.
enum Preferences {
    private static let d = UserDefaults.standard

    /// Up to 1.6.10 the app was `com.example.focusedit`. The first launch under the new
    /// identifier copies those settings (themes, sizes, remembered layouts) once;
    /// the old domain is left as it was, so going back to an old build still works.
    static let previousBundleIdentifier = "com.example.focusedit"

    static func migrateFromPreviousBundleIdentifier() {
        guard let current = Bundle.main.bundleIdentifier, current != previousBundleIdentifier,
              d.persistentDomain(forName: current)?.isEmpty ?? true,
              let old = d.persistentDomain(forName: previousBundleIdentifier), !old.isEmpty else { return }
        d.setPersistentDomain(old, forName: current)
    }

    enum Key {
        static let theme = "theme.name"
        static let previewTheme = "theme.preview"
        static let editorSize = "editor.size"
        static let sounds = "sounds.enabled"
        static let focusMode = "focus.mode"
        static let fontKind = "font.kind"
        static let fontSize = "font.size"
        static let textAtLeft = "text.atLeft"
        static let lineSpacing = "line.spacing"
        static let paletteRecent = "palette.recent"
        static let libraryPath = "library.path"
        static let showLibrary = "show.library"
        static let showOutline = "show.outline"
        static let libraryWidth = "width.library"
        static let outlineWidth = "width.outline"
        static let showStatistics = "show.statistics"
        static let autoPairing = "edit.autoPairing"
        static let autocomplete = "edit.autocomplete"
        static let vimMode = "edit.vimMode"
        static let wordGoal = "session.wordGoal"
        static let liveMarkdown = "edit.liveMarkdown"
        static let codeEditor = "code.editor"
    }

    /// Hide Markdown marks away from the cursor (on unless turned off).
    static var liveMarkdown: Bool {
        get { d.object(forKey: Key.liveMarkdown) as? Bool ?? true }
        set { d.set(newValue, forKey: Key.liveMarkdown) }
    }

    /// Words to write in a session; 0 = no goal.
    static var wordGoal: Int {
        get { max(0, d.integer(forKey: Key.wordGoal)) }
        set { d.set(max(0, newValue), forKey: Key.wordGoal) }
    }

    static var vimMode: Bool {
        get { d.bool(forKey: Key.vimMode) }
        set { d.set(newValue, forKey: Key.vimMode) }
    }

    static var autoPairing: Bool {
        get { d.object(forKey: Key.autoPairing) as? Bool ?? true }
        set { d.set(newValue, forKey: Key.autoPairing) }
    }
    static var autocomplete: Bool {
        get { d.object(forKey: Key.autocomplete) as? Bool ?? true }
        set { d.set(newValue, forKey: Key.autocomplete) }
    }

    static var libraryPath: String? {
        get { d.string(forKey: Key.libraryPath) }
        set { d.set(newValue, forKey: Key.libraryPath) }
    }
    static var showLibrary: Bool {
        get { d.bool(forKey: Key.showLibrary) }
        set { d.set(newValue, forKey: Key.showLibrary) }
    }
    static var showOutline: Bool {
        get { d.bool(forKey: Key.showOutline) }
        set { d.set(newValue, forKey: Key.showOutline) }
    }
    /// Last width the library / outline was dragged to, for files with no saved look (0 = none).
    static var libraryWidth: Double {
        get { d.double(forKey: Key.libraryWidth) }
        set { d.set(newValue, forKey: Key.libraryWidth) }
    }
    static var outlineWidth: Double {
        get { d.double(forKey: Key.outlineWidth) }
        set { d.set(newValue, forKey: Key.outlineWidth) }
    }
    static var showStatistics: Bool {
        get { d.object(forKey: Key.showStatistics) as? Bool ?? true }
        set { d.set(newValue, forKey: Key.showStatistics) }
    }

    static var themeName: String {
        get { d.string(forKey: Key.theme) ?? Theme.light.name }
        set { d.set(newValue, forKey: Key.theme) }
    }

    /// Nil means the preview uses the editor's theme. A name is its own theme, remembered.
    static var previewThemeName: String? {
        get { d.string(forKey: Key.previewTheme) }
        set {
            if let newValue { d.set(newValue, forKey: Key.previewTheme) }
            else { d.removeObject(forKey: Key.previewTheme) }
        }
    }

    /// The app a diagram's code link opens in ("Open in …"), a `CodeEditor` raw value.
    static var codeEditor: String? {
        get { d.string(forKey: Key.codeEditor) }
        set {
            if let newValue { d.set(newValue, forKey: Key.codeEditor) }
            else { d.removeObject(forKey: Key.codeEditor) }
        }
    }

    static var editorSize: EditorSize {
        get {
            let raw = d.object(forKey: Key.editorSize) as? Double
            return raw.flatMap { EditorSize(rawValue: CGFloat($0)) } ?? .medium
        }
        set { d.set(Double(newValue.rawValue), forKey: Key.editorSize) }
    }

    static var soundsEnabled: Bool {
        get { d.bool(forKey: Key.sounds) }
        set { d.set(newValue, forKey: Key.sounds) }
    }

    static var focusMode: FocusTextView.FocusMode {
        get { FocusTextView.FocusMode(rawValue: d.object(forKey: Key.focusMode) as? Int ?? FocusTextView.FocusMode.paragraph.rawValue) ?? .paragraph }
        set { d.set(newValue.rawValue, forKey: Key.focusMode) }
    }

    static var fontKind: FontKind {
        get { FontKind(rawValue: d.integer(forKey: Key.fontKind)) ?? .monospace }
        set { d.set(newValue.rawValue, forKey: Key.fontKind) }
    }

    static var fontSize: CGFloat {
        get {
            let v = d.object(forKey: Key.fontSize) as? Double ?? 16
            return CGFloat(min(max(v, 10), 40))
        }
        set { d.set(Double(newValue), forKey: Key.fontSize) }
    }

    static var lineSpacing: LineSpacing {
        get { d.object(forKey: Key.lineSpacing) == nil ? .normal : LineSpacing(rawValue: d.integer(forKey: Key.lineSpacing)) ?? .normal }
        set { d.set(newValue.rawValue, forKey: Key.lineSpacing) }
    }

    /// The writing column (and the Preview page) at the left edge instead of the middle.
    static var textAtLeft: Bool {
        get { d.bool(forKey: Key.textAtLeft) }
        set { d.set(newValue, forKey: Key.textAtLeft) }
    }

    /// Commands run from the palette, the last one first (`PaletteSearch.recentKey`).
    static var paletteRecent: [String] {
        get { d.stringArray(forKey: Key.paletteRecent) ?? [] }
        set { d.set(newValue, forKey: Key.paletteRecent) }
    }

    /// Resolve the stored theme name to one of the presets.
    static func resolvedTheme() -> Theme {
        ThemeStore.allThemes().first { $0.name == themeName } ?? .light
    }
}
